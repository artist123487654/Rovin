# Runtime 任务调度与恢复

`core/runtime/jobs.py` 使用单库 `YOURRADAR_HOME/runtime.db`（SQLite WAL + `busy_timeout=10000`）管理定时唤醒（`jobs`）、对话队列（`turns`）和执行租约（`turn_leases`），保持轻量，不引入额外 Harness，也不改变既有用户授权策略（自动唤醒始终拒绝额外权限审批）。

## 自动研究与用量

「自动采集与初筛」和 `radar triage-config --pause`、`--resume` 控制同一开关。关闭时暂停后续自动拉取、初筛和新闻分析，已发出的请求可能完成。独立计划和手动对话照常运行。用 `--set-fetch-interval 60` 设置每 60 分钟采集一次。

用户聊天沿用所属会话。自动任务使用全新上下文，由独立的后台线程执行。定时唤醒、初筛唤醒与外部事件都可在桌面「运行统计 → 最近自动任务」中查看或停止。升级后，既有的自动记录也会移到这里，保留回复和用量。Codex 自动任务以 ephemeral 模式启动，手动对话保留原生会话。API 和 OpenCode 自动任务结束后使用 OpenCode 自带的会话删除命令，清理失败后保留队列并在一小时后重试。其他原生客户端的历史归档由相应客户端管理。

初筛触发和固定周期分析都会在调用模型前检查候选。没有新增或更新的待研究候选时跳过本轮。用户安排的计划任务和手动对话不受影响。

每轮初筛研究开始前记录候选编号和版本，任务成功时在同一个 Runtime 事务里写入最近一次快照。失败、取消和执行中断均不推进。新候选、已更新版本和紧急事件参与后续判断。旧版升级时按最近一次成功研究开始时间识别历史候选。默认的 radar triage-list 展示新增部分，--all 可查全部。独立定时任务仍按原计划执行。

计划任务用自然语言说明要做的事，到时唤醒 Agent。runtime list 显示本地到期时间。重复提交相同说明、相同间隔的启用中周期任务会沿用原计划和下次到期时间。一次性任务独立安排。

工作区 docs/ME.md 和 docs/workdesk 由用户和 Agent 共同维护。radar triage-prompt 查看初筛指引，--file、--set 修改，--restore 回退，下一轮初筛生效。初筛只接收独立兴趣摘要。简报按北京时间分日，同一天每次发布都会追加，完全相同的正文去重。

「运行统计」按初筛、自动研究和用户对话分别汇总 Token 用量。本月累计从月初算至所选日期。缓存命中属于输入的一部分，计算合计时只加输入和输出。旧记录和部分接口缺少用量明细，实际消费请查看供应商账单。

## CLI 命令

所有命令可通过 `python rovin.py runtime ...` 或工作区 `workspace/bin/runtime(.cmd)` 调用：

```powershell
# 1. 创建一次/周期唤醒
runtime wake --after 30m --reason "核对今日跟踪项"
runtime wake --every 2h --reason "巡检变化"

# 2. 查看计划列表（只读，自动呈现系统托管分析任务 id=-1）
runtime list

# 3. 暂停、恢复、修改时间/原因、取消（仅限正数独立计划）
runtime pause 1
runtime resume 1
runtime update 1 --reason "改为核对发布结果"
runtime update 1 --after 45m --reason "推迟一次执行"
runtime update 1 --every 6h
runtime cancel 1

# 4. 查看运行态、排队与异常中断（默认只读；加 --recover 才落盘恢复）
runtime status --limit 20
runtime status --recover

# 5. 外部脚本触发事件（原因上限 16000 字，与对话输入一致）
runtime signal --reason "发现外部变化"
```

行为约束：
- 对不存在的编号执行 `pause` / `resume` / `update` / `cancel` 返回退出码 `1` 并提示错误，不再静默成功。
- `pause` / `cancel` 以及修改时间的 `update` 会清理该计划尚未开始的 `queued` 唤醒，避免已取消或已改期的旧唤醒误触发；仅修改 `--reason` 时同步更新未开始队列项的提示词。
- 暂停期间过期的任务在 `resume` 后会在下一次调度周期触发一次；若需推迟，请先 `update` 改期。

## 系统托管分析任务一致性（`id=-1`）

- 固定间隔深入分析由 `TRIAGE_CONFIG.json`（`radar triage-config` 或桌面端「采集与分析」）托管，对应保留任务 `id=-1`。
- `runtime list` 与 `runtime status` 默认只读不改库，按 `TRIAGE_CONFIG.json` 实时呈现一致的 `id=-1` 视图；后台调度器 `take()`（或显式 `runtime status --recover`）负责落盘同步与清理。
- 重启或异常修复时保留原有 `due` 期限，不重置倒计时；若误标暂停会自动恢复为运行状态。
- 开启固定分析间隔（`analysis_interval_hours > 0`）或关闭自动唤醒（`--disable-wake`）时，抑制并清理未开始的候选触发 `radar` 队列项，避免重复触发；独立计划（`id > 0`）不受影响。
- `pause` / `resume` / `update` / `cancel` 拒绝 `id <= 0`，引导通过 `radar triage-config` 统一管理。

## 多 Worker 隔离与异常中断恢复

- 每次执行由 `take(..., worker_id=...)` 在 `BEGIN IMMEDIATE` 事务中原子抢占，并写入 `turn_leases(turn_id, worker_id, pid, lease_until, cancel_requested)`；运行期间后台心跳续期，并每 0.5s 轮询跨进程取消标记。
- **不抢占/不误标活跃任务**：新 Worker 启动或轮询只恢复**无租约、租约过期或本机进程已退出**的 `running` 任务；活跃 Worker 持有的任务不会被误标为 `interrupted`，同会话（`thread`）的后续队列项也不会被并发抢占。
- **失租隔离与会话保护**：`execute()` 启动 `turn.ts` 前及每次写进度/更新 `sessions.native_id` 前均在 `BEGIN IMMEDIATE` 事务内校验租约，失租后立即中止，既不拉起子进程也不覆盖新 Worker 的原生会话 ID。
- **按回合隔离停止信号**：停止事件按 `turn_id` 注册并在 `finally` 回收，`stop(thread)` 会先清理过期僵尸回合，避免残留停止标记误杀后续新回合；`proc.stdin` 写入统一加锁串行。
- **不漏任务、不重复入队**：重启后已到期的独立/周期/托管任务均会在首次调度时入队一次（过期多轮的周期任务仅合并触发一次）；同一周期任务已有 `queued` 或 `running` 回合时不会重复堆叠；即使 `connection.json` 暂时未配置完成，到期任务仍会持久化入队等待就绪。
- **避免盲重放副作用**：异常中断的任务统一转为 `status='interrupted'`，同步将残留的 `activity.tools[*].status == "running"` 收敛为 `"interrupted"`，保留已有部分回复、`started` 时间与工具线索并附加未自动重放提示；调度器**不会**自动重跑 `interrupted` 回合。请先通过 `runtime status` 查看 `interrupted[].side_effects_possible` 与 `tools`，核实真实外部状态后再决定是否重新发起。

## 真实 Agent 实测建议命令

在真实配置好 Agent 的主机（或隔离 `YOURRADAR_HOME`）上可按以下顺序验证：

```powershell
# A. 生命周期全链路（创建 -> 查看 -> 改原因/改期 -> 暂停 -> 恢复 -> 取消）
python rovin.py runtime wake --after 20m --reason "实测唤醒"
python rovin.py runtime list
python rovin.py runtime update 1 --every 1h --reason "实测周期唤醒"
python rovin.py runtime pause 1
python rovin.py runtime resume 1
python rovin.py runtime cancel 1

# B. 系统托管分析一致性（与 radar triage-config 联动）
python rovin.py radar triage-config --set-analysis-hours 2
python rovin.py runtime list
python rovin.py runtime pause -1   # 预期拒绝并提示用 radar triage-config
python rovin.py radar triage-config --disable-wake
python rovin.py runtime list       # id=-1 应立即消失
python rovin.py radar triage-config --enable-wake --set-analysis-hours 0

# C. 真实唤醒 + 中断排查（触发一次 5s 唤醒，观察运行与状态，核实无盲重放）
python rovin.py runtime wake --after 5s --reason "用一句话回报当前工作区状态，不修改任何文件"
python rovin.py runtime status --limit 10
```

## 已知限制

- 租约按墙钟时间计算（默认 15 秒）；若本机休眠唤醒导致系统墙钟跳跃超过租约时长，活跃任务可能被误判为 `lease_expired` 并中止。
- 客户端（Windows / 手机端）对 `interrupted` 的独立告警样式与空回复文案不在本次 Runtime 范围内。
- 本次离线验收使用本地测试桩与真实多进程 CLI 验证调度、租约、崩溃恢复及复验报告全部 8 项复现用例，未调用真实付费模型或远端主机的真实 Agent 对话。
