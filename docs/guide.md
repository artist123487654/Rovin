# 配置主机

新装默认暂停采集。想先读几篇原文，可以直接从第一行开始。

| 目标 | 最少需要做什么 | 如何验收 |
| --- | --- | --- |
| 只看原文 | [启用采集](#只读原文)，初筛模型保持未配置 | 「初筛新闻 → 全库」出现标题和来源 |
| 过滤新闻或翻译 | [配置初筛模型](#模型与偏好)，按需写兴趣摘要 | 下一轮初筛有处理记录，或按需翻译成功 |
| 对话或生成简报 | [连接研究模型或本机 Agent](#模型与偏好) | 用户发起的对话有回复，发布后再检查首页 |
| 在手机阅读 | [连接已有主机](#连接设备) | 两端显示同一台主机的内容 |
| 安排跟进或暂停任务 | [核对自动任务](#自动任务) | 检查开关、独立计划和正在运行的任务 |

## 运行命令前

在目标主机上执行。CLI 启动时会自动补齐模板，先按[安装方式](install.md)找到已有数据目录。

下文的 `radar`、`runtime` 指该主机数据目录下 `workspace/bin/` 中的命令。用主机账户，在独立终端显式绑定 `YOURRADAR_HOME`。若已有 `YOURRADAR_DB` 或 `YOURRADAR_SOURCES` 覆盖，先核对其指向。

Windows 安装版示例，源码版需换成实际数据目录。

```powershell
$env:YOURRADAR_HOME = Join-Path $env:LOCALAPPDATA 'Rovin\Data'
$bin = Join-Path $env:YOURRADAR_HOME 'workspace\bin'
& "$bin\radar.cmd" triage-config
& "$bin\runtime.cmd" list
```

Linux 用户模式示例，系统服务需使用服务账户和实际服务数据目录。

```bash
export YOURRADAR_HOME="$HOME/.yourradar"
"$YOURRADAR_HOME/workspace/bin/radar" triage-config
"$YOURRADAR_HOME/workspace/bin/runtime" list
```

源码环境也可在对应版本根目录用 `python rovin.py radar` 或 `python rovin.py runtime` 替代命令名。下方各项按需单独执行。

## 只读原文

1. 新主机有 20 个起步来源。打开设置，查看初筛模型是否已配置。
2. 在「设置 → 采集与分析」打开「自动采集与初筛」。未配置初筛模型时只采集。若已有模型且用户只想试读一次，保持自动化关闭，按[来源指南](sources.md)单独抓取一个源。
3. 等一轮采集后看「初筛新闻 → 全库」，或用 `radar latest --limit 3` 核对。首页重点和简报需要研究 Agent 发布。全库也为空时看[排障](troubleshooting.md)。

## 模型与偏好

- **初筛与翻译**共用连接。在设置中填写对应服务的地址、模型和密钥。初筛使用候选新闻、提示词和独立的兴趣摘要。`radar interests` 查看摘要，`radar interests --set "关注开源数据库的重大版本升级"` 会替换摘要。只写适合发给初筛模型的兴趣。
- **研究与对话**可选择已经登录的本机 CLI，或在主机安装 OpenCode 后配置 API。确认主机账户能找到相应程序，所选实例已登录。更换服务地址时重新输入对应密钥。环境变量托管的连接在客户端只读。
- **个人背景**在小鸟图标打开的「关于我」里维护，对应 `workspace/docs/ME.md`。这部分可能进入研究对话。初筛摘要单独保存在 `screening-profile.md`。详见[数据去向](privacy.md)。
- **查看用量**。按「运行统计」区分初筛、自动研究和用户对话。缓存命中已计入输入，部分服务不返回完整用量。以服务商账单为准。`radar triage --dry-run` 仍会调用模型。

## 连接设备

先确认主机在线。Windows 打开「设置 → 主机连接 → 连接其他设备」。Linux 参考[安装参数](install.md#linux-主机)启用 Tailscale。两端需能互相访问。

- **同账号直连**。使用同一 Tailscale 账号的无标签个人设备，在客户端添加主机，填写主机名称或 Tailscale IP 和主机显示的端口。
- **邀请连接**。在主机生成 HTTPS 配对邀请，Android 在设置中扫码或粘贴。无界面 Linux 主机可在受信任的终端运行安装器生成的 `yourradar-pair`，用户模式为 `~/.local/bin/yourradar-pair`。请在 5 分钟内用目标设备扫码，邀请只能使用一次。

连接后检查主机名和同一篇文章。新库无文章时比较订阅列表。语言按设备保存，切换界面语言不会翻译文章或对话。

## 自动任务

先用 `radar triage-config`、`runtime list` 和 `runtime status --limit 20` 分别查采集配置、计划和执行状态。

| 目标 | 操作 | 检查 |
| --- | --- | --- |
| 调整采集节奏 | `radar triage-config --set-fetch-interval 60` | 统一拉取间隔为 60 分钟 |
| 暂停或恢复新闻自动化 | `radar triage-config --pause` 或 `--resume` | 开关与设置页一致。已发出的请求可能完成 |
| 安排一次跟进 | `runtime wake --after 30m --reason "核对项目发布结果"` | `runtime list` 中出现到期时间和正数 ID |
| 周期跟进 | `runtime wake --every 7d --reason "核对每周发行说明"` | 先查同类任务，避免重复安排 |
| 调整独立计划 | `runtime update ID --every 6h`、`runtime pause ID`、`runtime resume ID` 或 `runtime cancel ID` | 用实际正数 ID，操作后重新列出 |

`id=-1` 由系统管理，在采集与分析设置中调整。关闭新闻自动化后，独立计划和手动对话仍可运行。用户要停止所有自动调用时，逐项核对独立计划，并在桌面「运行统计 → 最近自动任务」检查在途任务。过期计划恢复后可能立即触发，想延后可以先用 `runtime update ID --after 45m` 改期。
