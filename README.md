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
  <img alt="Rovin 桌面端与移动端界面：今日重点、今日简报与潜在机会" src="docs/images/rovin.png" width="100%"><br>
  <sub>Windows 和 Android 界面，截图使用示例数据。</sub>
</p>

---

我在做文档编辑器的时候，Rovin 从订阅里挑出了一款律师用的 IDE，还建议我研究它的几种实现方式。我自己大概不会想到去搜法律软件。

**Rovin 是一款自托管的 AI RSS 阅读器，内置个人研究 Agent。** 写下你想读什么，开启自动采集和初筛，Rovin 就会从订阅里挑出候选文章。研究 Agent 可以结合你正在做的项目，查阅原文、整理简报，或按约定的时间再查一次。

**我做 Rovin，就是希望多碰到几次这样的发现。**

---

## 核心能力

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
      用自己的话描述项目和兴趣，让模型从订阅的新闻、论文和开源动态里挑出相关线索。
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg">
          <img alt="深入研究" src="docs/images/icons/search-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>深入研究</strong><br>
      让 Agent 对照几篇报道和过去的笔记，列出依据、相反的证据和尚未解决的问题。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/adapt-dark.svg">
          <img alt="" src="docs/images/icons/adapt-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>调整偏好</strong><br>
      告诉 Agent 哪些文章选得准、哪些漏了，请它调整订阅或初筛规则。
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/host-dark.svg">
          <img alt="" src="docs/images/icons/host-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>自选模型</strong><br>
      初筛用自己的 API 密钥，研究可以接入主机上已有的 Agent，或通过 OpenCode 使用模型 API。
    </td>
  </tr>
</table>

> 如果你在跟踪一家 AI 芯片公司，可以请 Agent 同时留意下游云厂商的支出计划和上游封装厂的产能变化，记录支持和反驳你判断的证据，在下次财报前复查。

[查看使用案例](docs/use-cases.md) · 一次实测中，119 篇文章经过初筛和研究，生成了 3 条重点和 2 条待查线索。

### 你的私人编辑

你可以先看今天的重点，想知道为什么入选，再去读简报和原文。

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <strong>今日重点</strong><br>
      快速浏览这一期挑出的几条新闻。
    </td>
    <td width="50%" valign="top">
      <strong>今日简报</strong><br>
      阅读 Agent 结合你的项目背景写下的分析，沿着出处回到原文。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>潜在机会</strong><br>
      留下值得继续研究的技术变化、市场动向和下一步要查的问题。
    </td>
    <td width="50%" valign="top">
      <strong>初筛新闻</strong><br>
      查看初筛保留的文章，或切换到全库，看看有哪些内容被跳过。
    </td>
  </tr>
</table>

在桌面端，你可以边读原文边在侧栏追问 Agent，或者让它「三天后再查一次进展」。

<p align="center">
  <img alt="Rovin 桌面端：文章阅读与右侧 Agent 核对来源、安排定时跟进" src="docs/images/desktop-chat.png" width="100%">
</p>

### 在对话里调整订阅和偏好

当你的关注点变了，可以在对话里请 Agent 做这些调整。需要审批的操作会提示你确认。

- **管理信源** — 查找网站的 RSS / Atom 订阅，接入公开 JSON 接口，停用经常重复报道的来源。
- **复查初筛** — 抽查被过滤的文章，找出漏选的原因，再调整兴趣摘要或初筛提示词。
- **更新项目背景** — 把项目近况写入「关于我」，在工作台记下研究进展和下次要查的问题。

---

## 工作原理

初筛和研究分两步进行，可以分别选择模型。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-zh-dark.svg">
    <img alt="Rovin 工作流架构：信息来源、采集去重、轻量初筛、研究 Agent、每日报纸与定时跟进" src="docs/images/architecture-zh-light.svg" width="100%">
  </picture>
</p>

- **初筛模型**（如 Qwen Flash）按你的兴趣筛选候选文章、标注优先级，也可以翻译标题。
- **研究 Agent** 可以打开候选文章的原文，结合历史记录撰写简报，也能回看被过滤的条目。

---

## 自带模型与 Agent

研究可以复用主机上已登录的 Codex、Claude Code 或 Cursor Agent，也可以通过 OpenCode 接入模型 API。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/agents-zh-dark.svg">
    <img alt="自带模型与 Agent：本机 CLI、OpenCode 自定义 API 与轻量初筛模型" src="docs/images/agents-zh-light.svg" width="100%">
  </picture>
</p>

只想读 RSS 原文时，可以跳过模型配置，开启采集后在「初筛新闻 → 全库」阅读。

---

## 跨端阅读

**在电脑上深入研究，在手机上随时阅读。**

在 Windows 或 Linux 上运行主机。电脑和手机连接同一台主机，就能访问同一份新闻库、收藏和对话记录。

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
      可在家庭服务器或云主机上作为后台服务运行，按你设置的时间采集和研究。
    </td>
  </tr>
</table>

支持局域网与 **Tailscale** 安全组网，无需将主机端口暴露到公网。详细配对方式见 [使用指南](docs/guide.md#1-四步上手)。

---

## 运行成本

**只读 RSS 原文没有模型费用。** 按每天用 Qwen Flash 初筛 2,000 组新闻、用 DeepSeek Flash 研究 4 轮估算，30 天模型费用约 **¥11–15**。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/cost-zh-dark.svg">
    <img alt="Rovin 运行成本估算与资源占用" src="docs/images/cost-zh-light.svg" width="100%">
  </picture>
</p>

<sub>按 2026 年 12 月小样本测算，实际费用取决于模型定价、文章长度、研究频率与缓存命中率；不含额外对话、翻译、搜索工具与服务器费用。详见 [常见问题与费用说明](docs/faq.md#2-运行成本与资源占用)。</sub>

在**运行统计**里可以分别查看初筛、自动研究和对话的 Token 用量，以及近期后台任务。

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
- **自动采集** — 新装默认暂停。新闻采集和单独安排的定时跟进分开管理。
- **内置订阅** — 预置 [20 个公开来源](core/tools/radar/sources.json)，开启采集后即可阅读原文。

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

如果你的 Agent 能操作这台电脑，可以请它参照 [AGENTS.md](AGENTS.md) 安装和验证连接。把下面这段话发给它。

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

我希望早上打开 Rovin 时，能看到几条跟手头的事有关的消息，偶尔还能遇到一点意外之喜。

---

## License

Rovin 基于 [MIT License](LICENSE) 开源。第三方组件许可详见 [THIRD_PARTY.md](THIRD_PARTY.md)。

<p align="center">
  <strong>Rovin</strong><br>
  <em>Less noise. More discovery.</em>
</p>
