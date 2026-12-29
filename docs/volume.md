# Rovin 初筛故障恢复与 2,000 条/天资源开销评估

本文记录 Rovin（原 YourRadar）在隔离测试环境下对 **初筛故障恢复/防重复扣费机制** 的实测修复结果，以及 **2,000 条/天** 规模下的 CPU、内存、SQLite 体积、耗时、批次数与少量公开 RSS 实网测量数据。所有测试均使用合成新闻或公开 RSS 源在独立临时目录执行，未读取私有数据、未启动生产服务、未调用付费模型接口（真实模型 token 核实与计价由外部单列，本文不估算费用）。

## 一、初筛故障恢复与防重复扣费修复

对照 `yourradar.py` 每 60 秒轮询 `triage` 的后台循环，检查 [triage.py](../core/tools/radar/triage.py) 后定位并修复了以下 5 类实际问题（回归验证见 [test_triage_recovery.py](../tests/test_triage_recovery.py)）：

1. **全批失败无冷却导致每分钟重试风暴（防重复扣费）**：原逻辑只查询 `triage_runs` 中 `batches_ok > 0` 的记录来计算间隔，当所有批次失败（`batches_ok = 0, batches_failed > 0`）时，60 秒后即重新全量请求。现增加指数退避失败冷却 `failure_cooldown_minutes`（默认 `5.0` 分钟，按 `5 → 10 → 20 → 30` 分钟递增并封顶于 `max(triage_interval_minutes, failure_cooldown_minutes)`）；遇到不可重试的 `HTTP 400/401/402/403/404/422` 直接按满间隔冷却；`--force` 可手动跳过冷却。
2. **单轮多批连环失败熔断与空 `content` 崩溃修复**：扩展不可重试状态码至 `400/401/402/403/404/422`（不再在单次调用内重试或继续后续批次）；网络超时 / `429` / `5xx` 在批内重试耗尽后立即中止本轮剩余批次；响应格式或编号校验连续失败 2 批即熔断。修复模型返回 `"content": null` 时抛出未捕获 `AttributeError` 的问题，并收紧 `group_id` 为严格 ASCII 数字校验。
3. **失败/重试已扣费 token 记账补全**：原逻辑在 `_validate_keep()` 之后才累加 `usage`，导致编号校验失败或批内重试前的已计费响应被丢账。现改为收到 HTTP 200 JSON 后即累加各次尝试的 `prompt/cached/completion/total_tokens`，校验失败时仍如实记入 `triage_runs`。
4. **同库并发初筛锁（防重叠重复扣费）**：新增进程内线程锁 + 跨进程非阻塞文件锁（`<db>.triage.lock`，Windows `msvcrt.locking` / POSIX `fcntl.flock`），并发触发时后到者直接返回 `skipped=True, skip_reason="in_progress"`，避免后台循环与手动/Agent 调用重复筛选同一批条目。
5. **空结果误唤醒修复**：当模型合法返回 `keep: []`（全部丢弃）且当前 `pending_count == 0` 时，原 `evaluate_and_trigger_wake()` 因 `scanned_this_run > 0` 仍会触发 `timeout` 唤醒高级 Agent。现要求 `pending_count > 0` 才允许超时唤醒；同时保持已丢弃条目写入 `last_triaged_seq`，后续增量轮次不再重复送审。

## 二、2,000 条/天规模本地资源实测

### 测试条件
- 环境：Windows 11 / Python 3.12.16（SQLite FTS5 + WAL），本地桩模型（零付费调用，保留率 40.8%）。
- 负载：24 轮小时采集（每小时 83–84 条，合计 2,000 条/天），每小时入库后立即执行一次初筛，间隔 30 分钟执行一次空增量检查；默认参数 `batch_size=80`、`max_groups=500`、`lookback_hours=24`。
- 补充验证：另测 40 源 × 2 天（4,000 条）线性增长与 `prune_old_items(keep_days=1, vacuum=True)` 回收耗时。

### 核心实测数据

| 指标 | 10 源 × 24h（2,000 条/天全量初筛） | 40 源 × 2 天（4,000 条扩展/清理） | 说明 |
| --- | --- | --- | --- |
| 入库 / 主题组 / 初筛数 | 2,000 / 2,000 / 2,000 | 4,000 / 4,000 / 增量全覆盖 | 保留 816 条、丢弃 1,184 条 |
| 批次数（`batch_size=80`） | **48 批/天**（含 24 个 3–4 条尾批） | 同比例 | 突发集中为 **25 批/天**；`batch_size=100` 时小时流降为 **24 批/天** |
| Prompt 字符量 | system 1,748 字；user 695,994 字/天 | — | 每批重复发送 system prompt，尾批越多固定前缀开销越大 |
| 本地总墙钟耗时（不含 LLM 网络） | **35.83s/天**（入库 34.65s + 初筛 0.75s + 24 次空检查 0.086s） | Day 1 入库 105.19s（960 次独立源事务） | Windows NTFS 下单源事务 `fsync` 是墙钟主因，不阻塞网络 |
| 进程 CPU 耗时 | **12.91s/天**（入库 12.56s + 初筛 0.27s + 空检查 <0.02s） | 40 源入库 CPU 36.95s/天 | 折合全天均值 **<0.05% 单核** |
| 内存占用 | Python 堆峰值 **3.54 MiB**；进程 Working Set 29.70 → 38.89 MiB，峰值 **43.14 MiB** | 同量级稳定 | `tracemalloc` + Windows `GetProcessMemoryInfo` |
| SQLite 库体积 | checkpoint 前 9.18 MiB（含 4.47 MiB WAL）；checkpoint 后 **5.00 MiB**（2.62 KB/条） | 2 天 **9.62 MiB**（边际 **4.86 MiB/天**） | `prune` 删 2,000 条 + `VACUUM` 耗时 **2.06s**，回落至 **5.23 MiB** |

### 长期存储与批次数建议
- **90 天库体量推算**：按边际 4.86 MiB/天线性推算，2,000 条/天（仅标题+摘要，不含按需抓取全文）30 天约 **146 MiB**，默认 90 天保留约 **437 MiB**；配合每日自动 `prune` 与按需 `VACUUM` 可控。
- **尾批优化提示**：每小时 83–84 条刚好超过默认 `batch_size=80`，会产生 24 个 3–4 条的尾批，使日批次数从 24 批翻倍到 48 批并多发 24 次系统提示词。高流量订阅可将 `TRIAGE_CONFIG.json` 中 `batch_size` 调至 `100`（或将 `fetch_interval_minutes` 与 `triage_interval_minutes` 错峰/拉齐）以减少尾批。

## 三、少量公开 RSS 实时网络测量

从内置模板 [sources.json](../core/tools/radar/sources.json)（共 254 源、模板默认启用 156 源）选取 5 个公开源在隔离库中实测：

| 来源 | HTTP 状态 | 响应体 | 单源耗时 | 缓存头 |
| --- | --- | --- | --- | --- |
| BBC News World | 200 | 19.5 KB | 0.90s | 无 |
| NPR News | 200 | 14.5 KB | 1.86s | 无 |
| Hacker News Frontpage | 200 | 15.8 KB | 2.32s | `Last-Modified` |
| Simon Willison | 200 | 65.1 KB | 3.05s | `Last-Modified` |
| Ars Technica | 200 | 74.6 KB | 2.47s | `ETag` + `Last-Modified` |

- **并发冷抓（`concurrency=5`）**：墙钟 **6.18s**、CPU **0.42s**，5/5 成功，入库 **105 条 / 105 组**，库大小 **606 KB**（约 5.77 KB/条，含初始表与 FTS5 索引）。真实条目均长：标题 **54.7 字**、摘要 **242.0 字**，80 条单批 `user_prompt` 为 **24,698 字符**（约 309 字/条）。
- **条件热重抓**：墙钟 **3.37s**，3/5 命中 **HTTP 304 Not Modified**，2/5 经去重跳过（**0 新增 / 35 重复**）。
- **外网波动观察**：第二次复测同一批 5 源时，Simon Willison 出现 19.8s 读超时、Ars Technica 出现 TLS EOF，证明公网 RSS 存在偶发抖动；抓取端单源失败隔离正常生效，不影响其余来源入库。

## 四、已知限制

- 本地基准不含真实 LLM 推理网络延迟（若单批 RTT 3–10s，24–48 批/天的网络等待总计约 1.2–8 分钟，分散在全天 24 小时内）。
- 仅抽测 5 个公开 RSS 源，未全量拉取模板全部 156 个启用源，也未实测长周期（>24h）无人值守守护进程或实体高并发多客户端负载。
- 库体积推算基于不含全文 `content` 的默认抓取模式；若高频使用 `--fetch-body` 或正文翻译缓存，单条存储占用将相应上升。
