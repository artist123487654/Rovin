<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="240">
</p>

<h3 align="center">一份每天为你重新编辑的私人报纸。</h3>

<p align="center">
  <strong>Personal · Proactive · Self-hosted</strong>
</p>

<p align="center">
  A self-hosted AI RSS reader and research agent for personalized news filtering and daily briefings.
</p>

<p align="center">
  <a href="https://github.com/artist123487654/Rovin/releases"><img alt="Release" src="https://img.shields.io/github/v/release/artist123487654/Rovin?include_prereleases&style=flat-square&label=release&color=111111&labelColor=555555"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-111111?style=flat-square&labelColor=555555"></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%20%7C%20Android%20%7C%20Linux-111111?style=flat-square&labelColor=555555">
  <a href="https://github.com/artist123487654/Rovin/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/artist123487654/Rovin?style=flat-square&color=111111&labelColor=555555"></a>
</p>

<p align="center">
  <a href="https://artist123487654.github.io/Rovin/">官网</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#核心能力">核心能力</a> ·
  <a href="#工作原理">工作原理</a> ·
  <a href="#运行成本">运行成本</a> ·
  <a href="docs/guide.md">使用指南</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center">
  <img alt="Rovin 桌面端与移动端界面：今日重点、今日简报与潜在机会" src="docs/images/rovin.png" width="100%">
</p>

---

开发文档编辑器时，你会想到去研究一款给律师用的 IDE 吗？Rovin 的作者原本没往这个方向想。Agent 在订阅中发现了这款工具，还结合编辑器的需求，指出了几条值得借鉴的技术思路。

**Rovin 是一款自托管的 AI RSS 阅读器，内置个人研究 Agent。** 用自然语言告诉它你正在做什么。开启自动采集和研究后，它会从订阅的新闻、论文和开源项目动态中筛选线索，核对原文，整理每日简报，还可以定期回访未解决的问题。

**你不必事先知道该搜索什么，也能发现对自己有价值的信息。**

---

## 核心能力

### 不止于订阅

在 Windows 或 Linux 上运行主机，用 Windows 桌面端或 Android 客户端阅读同一份报纸。只想读 RSS 原文时，可以跳过模型配置。

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/radar-dark.svg">
          <img alt="主动发现" src="docs/images/icons/radar-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>主动发现</strong><br>
      从数千条新闻、论文和开源动态中，发现与你的项目、研究和兴趣真正相关的线索，不靠死板的关键词规则。
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg">
          <img alt="深入研究" src="docs/images/icons/search-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>深入研究</strong><br>
      跨来源核实原文、关联历史事件、保留反证与出处，并对尚未解决的问题安排持续追踪。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/adapt-dark.svg">
          <img alt="持续适应" src="docs/images/icons/adapt-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>持续适应</strong><br>
      Agent 自主发现与管理信源、维护个人兴趣档案、复盘漏报并微调筛选策略。
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/host-dark.svg">
          <img alt="完全自主" src="docs/images/icons/host-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>完全自主</strong><br>
      自托管、自带模型密钥（BYOK）、原生接入本机 Agent、支持 Windows / Android / Linux 跨设备同步。
    </td>
  </tr>
</table>

> 如果你在跟踪一家 AI 芯片公司，可以请 Agent 同时留意下游云厂商的支出计划和上游封装厂的产能变化，记录支持和反驳你判断的证据，在下次财报前复查。

[查看使用案例](docs/use-cases.md) · 从 119 条新闻到 3 条重点和 2 条值得继续研究的线索

### 你的私人编辑

Rovin 把不同加工深度的信息组织为四个彼此独立的阅读空间，既保留深度编辑的节奏，也不丢失原始全貌：

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <strong>今日重点</strong><br>
      从海量信息中提炼出的高优先级头条，打开第一眼 3 分钟掌握今天最重要的事。
    </td>
    <td width="50%" valign="top">
      <strong>今日简报</strong><br>
      经 Agent 交叉核对、结合你个人背景整理的深度编辑内容，附原始出处与判断依据。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>潜在机会</strong><br>
      值得长期跟踪的技术拐点、研究方向与市场变化，连同反证和下一步要查的问题一起留下。
    </td>
    <td width="50%" valign="top">
      <strong>初筛新闻</strong><br>
      经 AI 初筛与去重后的候选列表，支持一键切换查看完整原库、按来源检索或复查漏网之鱼。
    </td>
  </tr>
</table>

每一条简报都不是终点。你可以直接打开原文对照阅读，在侧栏追问 Agent、补充自己的判断，或者随口让它「三天后再查一次进展」。

<p align="center">
  <img alt="Rovin 桌面端：文章阅读与右侧 Agent 核对来源、安排定时跟进" src="docs/images/desktop-chat.png" width="100%">
</p>

### 一份不断演化的报纸

Rovin 里的 Agent 不只是一个聊天窗口，它拥有管理整套信息系统的原生工具：

- **自主管理信源** — 发现网站的 RSS / Atom 订阅，接入公开 JSON 接口，停用低质或重复转载的来源。
- **持续校准筛选** — 抽查被初筛过滤掉的条目，发现漏报后自动调整兴趣摘要和筛选侧重。
- **沉淀长期记忆** — 维护你的「关于我」与工作台研究笔记，当你的项目上线或方向切换时，报纸内容随之变化。

---

## 工作原理

Rovin 采用**双层模型分工架构**：把「高吞吐初筛」和「深度研究编辑」拆开，让不同层级的模型各司其职。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-zh-dark.svg">
    <img alt="Rovin 工作流架构：信息来源、采集去重、轻量初筛、研究 Agent、每日报纸与自主运行闭环" src="docs/images/architecture-zh-light.svg" width="100%">
  </picture>
</p>

- **轻量模型**（如 Qwen Flash、DeepSeek Flash 等）负责每天处理数千条原始新闻，完成相关性过滤、优先级分级与外文标题翻译。
- **研究 Agent**（如 Codex、Claude Code、Cursor Agent、OpenCode 等）重点查证初筛保留的候选，关联历史、撰写简报、安排后续追踪，也可以回看被过滤的条目。

---

## 自带模型与 Agent

Rovin 不绑定任何单一模型厂商，也不要求购买额外订阅。你可以直接复用电脑或服务器上已有的 Agent，或填写自己的 API 密钥：

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/agents-zh-dark.svg">
    <img alt="自带模型与 Agent：本机 CLI、OpenCode 自定义 API 与轻量初筛模型" src="docs/images/agents-zh-light.svg" width="100%">
  </picture>
</p>

初筛模型与研究 Agent 完全独立配置。你也可以**暂不配置任何模型**，直接把 Rovin 当作一款干净、支持多端同步的本地 RSS 阅读器使用。

---

## 跨端阅读

**在电脑上深入研究，在手机上随时阅读。**

Rovin 采用清晰的 **Host（主机）+ Client（客户端）** 架构。所有客户端连接到你自己的主机，实时共享同一份新闻库、研究笔记、收藏与对话记录。

<p align="center">
  <img alt="Android 深色模式：今日简报" src="docs/images/mobile-home-dark.png" width="38%">&nbsp;&nbsp;
  <img alt="Android 深色模式：初筛新闻" src="docs/images/mobile-news-dark.png" width="38%">
</p>

<table width="100%">
  <tr>
    <td width="33%" valign="top">
      <strong>Windows 10/11 x64</strong><br>
      桌面客户端 + 内置本地主机。双击安装即用，关闭窗口后主机可继续在后台为手机提供服务。
    </td>
    <td width="33%" valign="top">
      <strong>Android</strong><br>
      手机端需要连接运行中的 Windows 或 Linux 主机。支持 Tailscale 直连、扫码配对和手动连接。
    </td>
    <td width="33%" valign="top">
      <strong>Linux 主机</strong><br>
      24 小时常驻自托管服务。适合部署在家庭服务器、NAS 或云主机，全天候采集与研究。
    </td>
  </tr>
</table>

支持局域网与 **Tailscale** 安全组网，无需将主机端口暴露到公网。详细配对方式见 [使用指南](docs/guide.md#1-四步上手)。

---

## 运行成本

**每天处理数千条信息，每月只需十几元模型费用。**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/cost-zh-dark.svg">
    <img alt="Rovin 运行成本估算与资源占用" src="docs/images/cost-zh-light.svg" width="100%">
  </picture>
</p>

<sub>按 2026 年 12 月小样本测算，实际费用取决于模型定价、文章长度、研究频率与缓存命中率；不含额外对话、翻译、搜索工具与服务器费用。详见 [常见问题与费用说明](docs/faq.md#2-运行成本与资源占用)。</sub>

应用内自带**运行统计**面板，按初筛、自动研究、对话分别记录 Token 用量与近期后台任务，随时可查、随时可停。

<details>
<summary>查看桌面端与移动端的「运行统计」界面</summary>

<table>
  <tr>
    <td width="72%" valign="top"><img alt="Windows 桌面端运行统计与后台任务" src="docs/images/desktop-stats.png" width="100%"></td>
    <td width="28%" valign="top"><img alt="Android 端运行统计明细" src="docs/images/mobile-stats.png" width="100%"></td>
  </tr>
</table>

</details>

---

## 你的数据，你做主

Rovin 把新闻库保存在你的主机上。使用云模型时，相关内容会发送给你选择的服务商。

- **数据留在你的主机上** — 新闻库、订阅表、个人笔记、收藏与对话全部保存在你指定的主机目录。
- **自主选择模型与密钥** — 密钥在 Windows 使用系统 DPAPI 加密保护，Linux 严格限定 `0600` 文件权限。
- **初筛与研究分开** — 初筛模型接收候选新闻、提示词与简短的兴趣摘要。研究 Agent 使用的模型还可能读到「关于我」和研究笔记。
- **自动化完全可控** — 新装默认暂停自动采集，所有采集、初筛、研究与定时计划均可随时暂停或取消。
- **零门槛起步** — 内置 [20 个高质量公开来源](core/tools/radar/sources.json)，无需配置模型也能立刻开始阅读。

详细的数据流向与权限边界说明见 [数据与隐私](docs/privacy.md)。

---

## 快速开始

从 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 下载 Beta 安装包和校验文件。下面以 **v0.1.4-beta** 为例。

<table width="100%">
  <tr>
    <td width="33%" valign="top">
      <strong>Windows 10/11 x64</strong><br>
      下载 <code>Rovin-0.1.4-beta-windows-x64-setup.exe</code> 双击安装。内置 Python 与运行环境，无需额外依赖。
    </td>
    <td width="33%" valign="top">
      <strong>Android</strong><br>
      下载 <code>Rovin-0.1.4-beta-universal.apk</code> 安装。同一 Tailscale 账号下，输入已开启直连的主机名或 IP 即可。也可以扫码或使用 HTTPS 地址和令牌。
    </td>
    <td width="33%" valign="top">
      <strong>Linux 主机</strong><br>
      在仓库根目录运行 <code>bash install.sh --user --source "$PWD"</code> 试用。常驻服务与远程访问见 <a href="docs/install.md#linux-主机">安装指南</a>。
    </td>
  </tr>
</table>

### 第一次使用

界面语言跟随设备，可在设置里更改。初筛和定时研究使用主机的内容语言，可在桌面端「设置 → 模型」或手机「模型设置」里选择。连接同一台主机的设备共享这个设置，旧主机升级后仍用中文。

1. **配置模型**。在设置里选好初筛模型和研究 Agent。只读原文可以跳过这一步。
2. **打开自动采集**。在「采集与分析」开启「自动采集与初筛」，设好采集频率、分析间隔和保留天数。
3. **告诉 Rovin 你在做什么**。直接在对话里说，按提示确认修改。例如

> 我在做一款离线语音笔记应用。请把项目背景写进「关于我」，把端侧语音识别和安卓功耗写进初筛兴趣。调整初筛提示词，优先保留有真机测试的开源项目，降低纯论文摘要的优先级。

也可以手动编辑当前主机数据目录里的 `workspace/docs/ME.md`（关于我）、`screening-profile.md`（初筛兴趣）和 `TRIAGE_PROMPT.md`（筛选规则）。初筛兴趣和规则从下一轮生效。[使用指南](docs/guide.md)

### 让 Agent 帮你安装

Rovin 为能操作电脑的 AI Agent 准备了完整的执行手册 [AGENTS.md](AGENTS.md)。直接把下面这段话发给你的 Agent 即可自动完成安装、保留旧数据并验证连接：

```text
帮我安装 Rovin。

仓库：https://github.com/artist123487654/Rovin

请先阅读仓库根目录的 AGENTS.md，根据我当前设备完成安装、启动与连接验证。
如果本机已有旧版，务必保留原有订阅与数据。
```

---

## 文档导航

- [安装、升级与备份](docs/install.md) — Windows / Android / Linux 安装、升级迁移与数据备份
- [使用指南](docs/guide.md) — 四步上手、模型配置、手机配对、信源管理（RSS / JSON / 本地导入）与命令行速查
- [常见问题与费用说明](docs/faq.md) — 安装、连接、简报与定时任务排障，以及模型费用与资源测算
- [数据与隐私](docs/privacy.md) · [Agent 安装与维护手册](AGENTS.md) · [系统架构](docs/architecture.md) · [版本记录](docs/changelog.md)

---

## 理念

互联网从来不缺少信息，缺少的是在合适的时间发现与自己有关的信息的能力。

Rovin 希望把信息获取从一项不断消耗注意力的体力活，变成一个在后台安静运转的研究过程。

**让 Agent 阅读更多，让你阅读更少。把时间留给真正值得思考的事。**

---

## License

Rovin 基于 [MIT License](LICENSE) 开源。第三方组件许可详见 [THIRD_PARTY.md](THIRD_PARTY.md)。

<p align="center">
  <strong>Rovin</strong><br>
  <em>Less noise. More discovery.</em>
</p>
