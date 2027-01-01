# 使用指南

> [English](guide.en.md)

新装默认暂停自动采集。按需一步步开启即可：

### 语言与地区

- 界面语言按设备保存。主机内容语言在桌面端「设置 → 模型」或手机「设置 → 模型设置」中更改，影响同一主机后续初筛、定时研究和默认译文。对话默认跟随提问语言。
- 全新无界面主机可在第一次初始化前指定 `ROVIN_CONTENT_LANGUAGE=zh` 或 `en`。旧主机升级到 0.1.4 后保留中文。已有资料、用户自定义提示和历史内容不会被自动翻译。
- 文章翻译按需调用初筛模型。旧版无法确认来源的缓存可手动重译。切换语言不触发付费任务。每日分组使用 UTC+8。配置 API 时请核对密钥对应的区域与地址。

---

## 1. 四步上手

1. **只读原文（¥0）**
   - 内置 20 个公开来源。打开「设置 → 采集与分析」，开启 **自动采集与初筛**（未配模型时只拉原文），稍后在「初筛新闻 → 全库」阅读。
2. **开启 AI 初筛与翻译**
   - 在「设置 → 模型 / API 连接」填入初筛模型的 Base URL、模型名与 API Key（推荐 Qwen Flash / DeepSeek Flash）。
   - 填写简短的**兴趣摘要**（`screening-profile.md`，仅用于初筛，勿写隐私信息）。
3. **接入研究 Agent 与「关于我」**
   - 在「设置 → 模型」选用主机已登录的 **Codex / Claude Code / Cursor Agent**，或通过 **OpenCode** 填入 API Key。
   - 点击左上角小鸟图标打开 **「关于我」**（`workspace/docs/ME.md`），写下你的项目与长期关注问题（也可直接在侧栏告诉 Agent 帮写）。
   - 当前主机的 `TRIAGE_PROMPT.md` 存放初筛规则，`screening-profile.md` 存放初筛兴趣。可以让 Agent 修改，也可以手动编辑。兴趣留空时使用通用标准。保存设置前看一眼顶部主机名。
4. **连接手机（Android）**
   - 两台设备用同一 Tailscale 个人账号，主机开启直连后，手机输入 Tailscale IPv4 或 MagicDNS 主机名即可。默认端口 `8787`，Windows 安装版加 `:18787`。
   - 手机对话中的「命令审批」默认逐次询问。在弹窗中核对主机和操作，选择「允许一次」或「拒绝」。聊天文字不能代替审批。
   - 扫码与粘贴邀请都需要 Tailscale HTTPS（https://*.ts.net），请先让两端加入同一 Tailscale 网络。
   - Windows 打开「设置 → 主机连接 → 连接其他设备」生成二维码（Linux 运行 `yourradar-pair`），5 分钟内用手机扫码即可（一次性有效）。
   - 其他主机请展开「手动连接」，填写可信的 HTTPS 服务地址和访问令牌。

---

## 2. 管理信源（RSS / JSON / 本地导入）

日常直接告诉 Agent「帮我订阅这个网站」即可；需要命令行精确操作时如下（CLI 环境设置见第 4 节）：

新订阅首次采集时，只收最近 24 小时发布的文章。缺少有效时间的条目按信源返回顺序去重，另取前 60 条。试读可以看到完整列表的数量，首次跳过的旧条目以后也不会重复导入。后续增量采集不受这个数量限制，长时间离线也能补收新内容。

遇到 HTTP 429 时，Rovin 会按信源指定的时间重试。没有有效等待时间时，从 5 分钟开始逐次翻倍，最长 6 小时。等待期间其他信源照常采集，`--force` 也会遵守等待时间。用 `radar sources --failing-only` 查看重试时间。已手动停用的信源需要先重新启用。

### 订阅 RSS / Atom
```text
radar sources --match example.org                                     # 1. 查重
radar source discover https://example.org                             # 2. 自动发现订阅（可选）
radar source test https://example.org/feed.xml                        # 3. 试读验证
radar source add https://example.org/feed.xml --name "项目动态"        # 4. 添加订阅
radar fetch --source SOURCE_ID --force                                # 5. 立即抓取（可选）
```
常用维护：`radar source update ID --name "新名"` · `radar source disable ID` · `radar source enable ID` · `radar source restore`（回退上次订阅表）。

### 接入公开 JSON 接口
准备 `map.json`（`title`、`url` 必填；顶层就是数组时省略 `items`）：
```json
{"items": "data.posts", "title": "headline", "url": "link", "id": "id"}
```
```text
radar source test https://api.example.org/posts --json-map map.json
radar source add https://api.example.org/posts --json-map map.json --name "项目公告"
```

### 导入本地文章（自定义脚本）
准备 UTF-8 JSON 数组（最大 5 MiB，支持 `--file -` 读标准输入）：
```json
[{"title": "示例发布", "url": "https://example.org/1", "id": "rel-1", "summary": "摘要"}]
```
```text
radar import --source custom-demo --name "本地公告" --file items.json --dry-run
radar import --source custom-demo --name "本地公告" --file items.json --json
```
> 本地导入不创建周期订阅（`radar sources` 中不显示），用 `radar latest --source custom-demo` 查看。

---

## 3. 自动任务与定时跟进

Rovin 有两类后台任务：
- **新闻自动化（采集 → 初筛 → 深度分析）**：在「设置 → 采集与分析」统一开关，支持「按候选触发」或「固定周期分析」（系统计划 `id=-1`）。
- **独立定时跟进**：在对话中直接让 Agent「三天后再查一次」即可；关闭新闻自动化后，独立跟进仍会按时运行。

所有后台任务和 Token 用量均可在 **「运行统计」** 中实时查看或停止。

---

## 4. 命令行速查（进阶用户与 Agent）

先绑定 `YOURRADAR_HOME` 到目标主机数据目录，再调用 `<数据目录>/workspace/bin/` 下的 `radar` 和 `runtime`（源码根目录可用 `python rovin.py radar|runtime`）：

```powershell
# Windows 安装版示例
$env:YOURRADAR_HOME = Join-Path $env:LOCALAPPDATA 'Rovin\Data'
$bin = Join-Path $env:YOURRADAR_HOME 'workspace\bin'
& "$bin\radar.cmd" triage-config
& "$bin\runtime.cmd" list
```

```bash
# Linux 用户模式示例
export YOURRADAR_HOME="$HOME/.yourradar"
"$YOURRADAR_HOME/workspace/bin/radar" triage-config
"$YOURRADAR_HOME/workspace/bin/runtime" list
```

| 需求 | 命令 |
| --- | --- |
| 暂停 / 恢复新闻自动化 | `radar triage-config --pause` / `--resume` |
| 修改采集间隔（分钟） | `radar triage-config --set-fetch-interval 60` |
| 查看最新入库 / 失败信源 | `radar latest --limit 5` / `radar sources --failing-only` |
| 查看 / 替换初筛兴趣摘要 | `radar interests` / `radar interests --set "..."` |
| 查看所有定时计划与状态 | `runtime list` / `runtime status --limit 20` |
| 安排单次 / 周期跟进 | `runtime wake --after 30m --reason "..."` / `--every 7d --reason "..."` |
| 改期 / 暂停 / 恢复 / 取消 | `runtime update ID --every 6h` / `pause ID` / `resume ID` / `cancel ID` |
| 修复中断任务状态 | `runtime status --recover`（先核对产出避免重复执行） |
