# 使用与配置指南

新安装的 Rovin 默认**暂停自动采集**，避免在你还没配置好时产生任何网络请求或模型费用。你可以按自己的节奏，一步步解锁能力：

| 你想实现什么 | 需要做什么 | 完成标志 |
| --- | --- | --- |
| **只看 RSS 原文（零费用）** | 开启自动采集，不配模型 | 「初筛新闻 → 全库」出现新文章 |
| **AI 自动初筛与标题翻译** | 配置初筛模型 + 填写兴趣摘要 | 「初筛新闻」出现筛选与翻译结果 |
| **每日私人简报与对话研究** | 接入研究 Agent + 填写「关于我」 | 侧栏可对话，首页出现今日重点与简报 |
| **手机随时阅读** | 电脑/Linux 主机生成邀请，手机扫码 | 两端看到同一份订阅与新闻 |

---

## 1. 只读原文（零成本起步）

Rovin 内置了 20 个精选公开来源，不配任何 AI 模型也能立刻当 RSS 阅读器用：

1. 打开 **「设置 → 采集与分析」**。
2. 打开 **「自动采集与初筛」** 开关（此时初筛模型为空，只会拉取原文，不会调用任何模型）。
3. 等待一轮采集完成，进入 **「初筛新闻 → 全库」** 即可浏览原文。

> 如果你已经配好了模型，但只想先测试抓取某一个源，请保持自动开关关闭，参考 [信源管理指南](sources.md) 单源抓取。

---

## 2. 配置初筛模型与兴趣

初筛模型负责每天以极低成本处理大量候选新闻，并兼顾文章按需翻译：

1. 在 **「设置 → 模型 / API 连接」** 中填写初筛服务的 **Base URL、模型名与 API Key**（推荐使用 Qwen Flash、DeepSeek Flash 等高性价比模型）。
2. 填写简短的**兴趣摘要**（保存在 `screening-profile.md`），告诉初筛模型你关注哪些领域、想排除哪些噪音。
   - 注意：为了保护隐私，初筛模型只接收这条简短摘要，不会接收完整的「关于我」。请勿在初筛摘要中写入敏感个人信息。

---

## 3. 接入研究 Agent 与「关于我」

首页的 **「今日重点」「今日简报」「潜在机会」** 以及右侧的对话研究，都由研究 Agent 完成：

1. **选择研究引擎**：在「设置 → 模型」中，可以直接选用主机上已登录的本机 CLI（**Codex / Claude Code / Cursor Agent**），或者通过 **OpenCode** 接入你自己的 API Key。
   - 更换 API 服务地址后，请重新填入对应的密钥。
   - 若某连接由服务器环境变量托管，在客户端会显示为只读。
2. **填写「关于我」**：点击左上角小鸟图标打开 **「关于我」**（对应主机上的 `workspace/docs/ME.md`），写下你正在做的项目、长期关注的公司/技术方向、以及最近卡住的问题。你也可以在右侧对话里直接告诉 Agent，让它帮你更新。
3. **查看用量**：在 **「运行统计」** 中可以分别查看「初筛」「自动研究」「对话」的 Token 消耗（含缓存命中）与近期后台任务。实际扣费请以模型服务商账单为准。

---

## 4. 连接手机与其他设备

确保主机处于运行状态，且两端网络互通（同一局域网，或同在 Tailscale 网络内）：

- **方式一：扫码配对（推荐）**
  - **Windows 主机**：打开「设置 → 主机连接 → 连接其他设备」，点击生成邀请二维码。
  - **Linux 主机**：在受信任的终端运行 `yourradar-pair`（用户模式为 `~/.local/bin/yourradar-pair`）。
  - **Android 手机**：打开设置扫码或粘贴邀请码。邀请码有效期 5 分钟且仅可使用一次。
- **方式二：Tailscale 同账号直连**
  - 两端登录同一 Tailscale 账号（无标签个人设备）时，可直接在客户端添加主机，填写主机名或 Tailscale IP 与端口。

> **小提示**：界面语言（简体中文 / English）按设备独立保存，切换界面语言不会改写新闻正文或对话记录。

---

## 5. 自动任务与定时跟进

Rovin 支持两种后台自动化：

- **新闻自动化（采集 → 初筛 → 深度分析）**：在「设置 → 采集与分析」中统一开关，并可调整拉取间隔、初筛间隔、分析触发方式与新闻保留天数。
- **独立定时跟进**：你可以在对话里直接让 Agent「三天后复查这个项目的发布进展」或「每周一检查一次版本更新」。关闭新闻自动化后，独立的定时跟进与手动对话仍会正常运行。

在桌面端的 **「运行统计 → 最近自动任务」** 中，你可以随时查看正在运行的后台任务或手动停止。

---

## 6. 命令行速查（供进阶用户与 Agent 使用）

如需在终端直接操作主机，先在**目标主机**上显式设置 `YOURRADAR_HOME` 到该主机的数据目录，再调用 `<数据目录>/workspace/bin/` 下的 `radar` 与 `runtime`（源码根目录也可用 `python rovin.py radar|runtime`）：

```powershell
# Windows 安装版示例（源码版请替换为实际数据目录）
$env:YOURRADAR_HOME = Join-Path $env:LOCALAPPDATA 'Rovin\Data'
$bin = Join-Path $env:YOURRADAR_HOME 'workspace\bin'
& "$bin\radar.cmd" triage-config
& "$bin\runtime.cmd" list
```

```bash
# Linux 用户模式示例（系统服务请使用服务账户与 /var/lib/yourradar）
export YOURRADAR_HOME="$HOME/.yourradar"
"$YOURRADAR_HOME/workspace/bin/radar" triage-config
"$YOURRADAR_HOME/workspace/bin/runtime" list
```

| 常见操作 | 命令 | 说明 |
| --- | --- | --- |
| 查看/修改采集间隔 | `radar triage-config --set-fetch-interval 60` | 单位为分钟 |
| 暂停/恢复新闻自动化 | `radar triage-config --pause` / `--resume` | 与设置页开关同步 |
| 查看最新入库文章 | `radar latest --limit 5` | 快速验证采集是否正常 |
| 查看/更新初筛兴趣 | `radar interests` / `radar interests --set "..."` | `--set` 会替换当前摘要 |
| 查看独立计划列表 | `runtime list` | 列出到期时间与正数 ID（`id=-1` 为系统周期分析） |
| 安排一次性跟进 | `runtime wake --after 30m --reason "核对发布结果"` | 到期后唤醒研究 Agent |
| 安排周期跟进 | `runtime wake --every 7d --reason "检查每周发行说明"` | 先用 `runtime list` 确认无重复 |
| 调整/暂停/取消计划 | `runtime update ID --every 6h` / `pause ID` / `resume ID` / `cancel ID` | 替换 `ID` 为实际正数 ID |
| 查看近期任务状态 | `runtime status --limit 20` | 查看运行、排队与中断记录 |

> 注意：`radar triage --dry-run` 虽不写入数据库，但**仍会实际调用初筛模型并产生 Token 消耗**。更多调度细节见 [调度与恢复](runtime.md)。
