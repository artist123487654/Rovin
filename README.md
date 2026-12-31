<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="210">
</p>

<h3 align="center">一份由你和 Agent 共同编辑的自托管私人报纸</h3>

<p align="center">
  自托管单用户情报主机 · Windows 桌面端 &amp; Android 移动端 · 原生 Agent 协作
</p>

<p align="center">
  <a href="https://github.com/artist123487654/Rovin/releases"><img alt="Version 0.1.0-beta" src="https://img.shields.io/badge/version-0.1.0--beta-191918?style=flat-square"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-4c4c4a?style=flat-square"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20Android-6b6b68?style=flat-square">
  <a href="docs/privacy.md"><img alt="Privacy" src="https://img.shields.io/badge/privacy-docs%2Fprivacy.md-2f6f4e?style=flat-square"></a>
</p>

<p align="center">
  <a href="#定位与理念">定位与理念</a> ·
  <a href="#核心能力">核心能力</a> ·
  <a href="#系统架构">系统架构</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="docs/privacy.md">隐私与安全</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center">
  <img alt="Rovin 电脑端与手机端同一份今日重点界面" src="docs/images/rovin.png" width="100%">
</p>

> 新安装预置 20 个公开来源。先在[设置里开启采集](#快速上手)，再到「初筛新闻 → 全库」看第一批文章。只读原文无需模型密钥。[了解数据流向](docs/privacy.md)

---

## 定位与理念

你关心的项目发了新版，三家媒体都写了报道。你真正想知道的可能只有一件事，昨晚失败的构建和这次更新有没有关系？Rovin 把相关报道放在一起，让研究 Agent 带着你的问题核对原文、记录判断，并在有新证据时继续跟进。

- **偏好是一份可读可改的文档**：在「关于我」（`workspace/docs/ME.md`）里用自然语言写下你在做什么、在意什么、排除什么。初筛仅接收独立的兴趣摘要（`screening-profile.md`），不把全部个人笔记直接塞给初筛模型。
- **先可控、再自动**：新装默认关闭「自动采集与初筛」，你可以先浏览、核对来源与模型，再按需开启定时拉取与分析；关闭开关后，自动采集、初筛与新闻自动分析会一起暂停。
- **研究工具由你选**。你可以连接已经登录的本机 Agent，或用 OpenCode 通过 API 调用研究模型。
- **数据归你自己**：新闻库（`radar.db`）、调度与会话（`runtime.db`）和 Markdown 工作区全部落在你的主机目录，支持一致性快照备份与校验恢复。

---

## 一个典型场景

假设你在维护一个开源构建与依赖管理工具。凌晨，两家社区媒体先后报道某个包管理器镜像出现同步延迟，一家说恢复需要 40 分钟，另一家说可能影响全天同步。

**昨晚的依赖同步会受影响吗？**

1. **自动去重与初筛**：主机按统一周期抓取 RSS / JSON 来源，按事件跨源归并并结合你的兴趣摘要完成初筛。
2. **核查与落版**：Agent 对照两篇报道的时间线与上游状态页公告，在「今日重点」推送重点报道并按时间追加到「今日简报」——提醒你先保留上次成功快照，别把临时 503 误判为包版本撤回。
3. **带着原文追问与定时复查**：你在桌面端或手机端打开报道继续追问，或直接让 Agent 明天上午 9 点再复查一次追平状态（`runtime wake`）。

---

## 核心能力

### 1. 报刊式阅读与多端一致体验
- **今日重点与时间线简报**：每日重点报道、按时间追加的「今日简报」（同日多次发布自动追加并去重，支持手机端展开完整简报区）与「潜在机会」追踪。
- **当天初筛与全库检索**：基于 SQLite FTS5 的本地检索，支持按来源、优先级浏览原始线索，可随时打开多篇原文或译文（新闻翻译复用初筛/翻译模型）。
- **双端、多主题与双语**：Windows 桌面端（Electron）与 Android 手机端（Flutter）连接同一台主机，支持纸白 / 暖米 / 炭黑深色主题，界面可按设备独立切换简体中文 / English，同时保留新闻、笔记与对话原文。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img alt="Rovin 手机端深色模式：今日重点（展开简报区）" src="docs/images/mobile-home-dark.png" width="320"><br>
      <sub>手机深色模式：今日重点（展开完整简报区）</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img alt="Rovin 手机端深色模式：初筛新闻列表" src="docs/images/mobile-news-dark.png" width="320"><br>
      <sub>手机深色模式：初筛新闻列表（优先级与精选标记）</sub>
    </td>
  </tr>
</table>

### 2. 边读边问的原生 Agent 侧栏
- 在桌面端随时展开对话侧栏，一边浏览「今日重点」或「初筛新闻」，一边带着报道引用继续追问。
- 支持 **OpenCode API 模式**（独立配置初筛/翻译模型与研究/对话模型）或已登录的本机原生 CLI。
- 消息与回复一键复制，可展开查看每一轮的工具调用命令与执行状态，保留敏感操作的人工审批边界。

<p align="center">
  <img alt="Rovin 桌面端深色模式：初筛新闻与右侧 Agent 对话侧栏" src="docs/images/desktop-chat.png" width="100%">
</p>

### 3. 透明的运行统计与后台任务控制
- **分用途 Token 明细**：在「运行统计」按 **初筛 / 自动研究 / 用户对话** 分别汇总当日与本月累计用量（含输入、缓存命中、未命中与输出）；桌面端悬停或手机端点按总数即可展开明细。
- **后台自动任务可见可控**：在桌面端「运行统计 → 最近自动任务」查看定时唤醒与初筛唤醒的执行结果，或随时停止正在运行的后台任务；没有新增或更新候选时，自动研究会自动跳过本轮，避免无效消耗。

<table>
  <tr>
    <td width="72%" valign="top">
      <img alt="Rovin 桌面端运行统计与 Token 明细" src="docs/images/desktop-stats.png" width="100%">
    </td>
    <td width="28%" valign="top">
      <img alt="Rovin 手机端运行统计与 Token 展开明细" src="docs/images/mobile-stats.png" width="100%">
    </td>
  </tr>
</table>

### 4. 添加自己的信息源
- **20 个起步源**：开箱即可验证抓取与浏览流程，无需从零配置。
- **RSS / Atom & 公开 JSON**：内置发现与试读命令（`radar source discover / test / add`），支持声明式 JSON 字段映射（`--json-map`）。
- **自定义拉取器导入**：Agent 可在工作区编写脚本，通过 `radar import` 将标准 JSON 数组校验并入库，Core 绝不执行订阅内容里的脚本。详见 [来源管理与自定义导入](docs/sources.md)。

---

## 系统架构

Rovin 采用**单用户主机 + 多端阅读器**架构：采集与初筛可独立于 Agent 运行，代码目录与用户数据目录严格隔离。

```mermaid
flowchart LR
  subgraph Sources["信息来源"]
    S1["20 个起步源 / RSS & Atom"]
    S2["公开 JSON / radar import"]
  end

  subgraph Host["自托管主机 (Windows 或 Linux)"]
    R["core/tools/radar<br/>采集 · 去重分组 · FTS5 · 初筛"]
    DB[("SQLite<br/>radar.db + runtime.db<br/>+ workspace/ Markdown")]
    RT["core/runtime/jobs.py<br/>定时唤醒 · 队列 · 租约恢复"]
    H["core/harness<br/>原生 Agent (OpenCode / CLI)"]
    API["server/host.py<br/>认证 · 直连 · 移动与桌面 API"]
    R <--> DB
    RT <--> DB
    RT --> H
    H <--> DB
    DB <--> API
  end

  subgraph Clients["阅读与交互客户端"]
    D["Windows 桌面端 (Electron)"]
    M["Android 移动端 (Flutter)"]
  end

  S1 --> R
  S2 --> R
  API <--> D
  API <--> M
```

| 模块 | 路径 | 职责边界 |
| --- | --- | --- |
| 入口与配置 | `rovin.py`、`core/settings.py` | 初始化、启动与后台调度，源码与数据目录（`YOURRADAR_HOME`）分离 |
| 情报引擎 | `core/tools/radar/` | 来源管理、采集、跨源归并、SQLite FTS5 检索、初筛与发布 |
| 运行时调度 | `core/runtime/jobs.py` | 定时唤醒（`runtime wake`）、任务队列、执行租约与中断保护 |
| Agent 桥接 | `core/harness/` | 在工作区驱动原生 Agent，转发会话、工具事件、审批与用量 |
| 主机服务 | `server/host.py`、`server/tailnet.py` | 设备认证、Tailscale 直连与客户端读写路由 |
| 客户端 | `client/desktop`、`client/mobile` | Windows（Electron）与 Android（Flutter）阅读、对话与统计界面 |

更多工程细节与开发验收方式见 [架构与开发指南](ARCHITECTURE.md)。

---

## 快速上手

### 前置要求

- **Windows 桌面版**：Git、Python 3.11+（含 SQLite FTS5）、Node.js 24+ 与 npm。
- **Linux 服务端**：支持 systemd 的 Linux 主机（安装脚本会自动复用或隔离准备 Python 3.11+、Node.js 24+ 与兼容 ACP 的 OpenCode，不污染系统环境）。

### 方式一：Windows 桌面版（从源码安装）

先克隆仓库，可选执行环境检查（不改动磁盘），再运行正式安装脚本：

```powershell
git clone https://github.com/artist123487654/Rovin.git
cd Rovin

# 可选：检查当前机器前置依赖
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check

# 安装到 %LOCALAPPDATA%\Rovin\app（数据独立存放在 %USERPROFILE%\.yourradar）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

安装完成后，双击 `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` 启动：

1. 在「设置」里选择语言。首次打开时新闻列表为空，可先[查看 20 个起步源](core/tools/radar/sources.json)。
2. **配置模型**：在「设置」里分别配置「初筛 / 翻译」与「研究 / 对话」模型（API 对话需本机装有 OpenCode，或使用已登录的本机原生 CLI）。
3. **主动启用自动化**：确认模型计费与 [隐私与数据说明](docs/privacy.md) 后，在「设置 → 采集与分析」手动打开 **自动采集与初筛**。

### 方式二：Linux 主机

已有常开服务器时，可以让它负责采集和研究。下载对应版本的源码，检查安装脚本，再以当前用户运行。

```bash
git clone https://github.com/artist123487654/Rovin.git
cd Rovin
bash install.sh --user
~/.local/bin/rovin-host
```

需要开机自启时，按[安装指南](docs/install.md)部署 systemd 服务。用户模式下请保持主机进程运行。

### 在 Android 上阅读

1. 从 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 的 Beta 版本下载通用 APK，核对 `SHA256SUMS.txt` 后安装。手机需要连接运行中的主机。
2. 电脑打开「设置 → 主机连接 → 连接其他设备」，按页面提示配置 Tailscale 并创建邀请。手机打开「设置」，选择「扫码连接」或「粘贴邀请」。
3. 首次使用公测包需要重新配对。它可以和旧实验包并存。请勿公开配对二维码或邀请内容。

[升级与备份](docs/install.md) · [版本说明](CHANGELOG.md) · [第三方许可](THIRD_PARTY.md)

---

## 隐私、安全与可控性

- **新装默认关闭自动采集与初筛**：避免在未配置偏好或未核对模型计费前自动发请求；开启与暂停由单个开关统一控制。
- **最小化上下文传递**：初筛会发送新闻内容、初筛提示和独立维护的兴趣摘要；完整个人资料（`ME.md`）保存在你的主机工作区，由对话 Agent 按需读取。
- **凭据与权限边界**：Windows 使用系统 DPAPI 加密保存密钥，Linux 使用服务账号独占 `0600` 文件或运维环境变量；自动唤醒默认拒绝额外权限审批，请仅连接受信任的个人设备，不要将主机端口直接暴露到公网。
- 完整说明请阅读 **[隐私与数据说明](docs/privacy.md)**。

---

## 截图演示条件说明

本页展示的全部界面截图均来自当前版本真实的 Windows 桌面端（Electron）与 Android 移动端（Flutter）界面渲染：

- **运行方式**：在完全隔离的临时用户目录与本地 Mock Fixture 环境下捕获，未连接任何真实在线主机或个人资料库。
- **演示数据**：所有报道标题、简报内容、来源名称、对话记录、模型占位名（`example-chat-model`）与 Token 统计均为虚构的中性示例数据，不包含任何个人路径、真实凭据或隐私信息。

---

## 深入文档

- [安装、升级、备份与回滚](docs/install.md)
- [隐私与数据说明](docs/privacy.md)
- [开始阅读：偏好维护、多端连接与语言切换](docs/guide.md)
- [来源管理、JSON 映射与自定义拉取器](docs/sources.md)
- [定时唤醒、任务调度与故障恢复](docs/runtime.md)
- [每日两千条新闻的成本估算](docs/cost.md) · [吞吐量与恢复测试](docs/volume.md)
- [架构与开发指南](ARCHITECTURE.md)

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
