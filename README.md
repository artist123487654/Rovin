<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="240">
</p>

<h3 align="center">一份每天为你重新编辑的私人报纸。</h3>

<p align="center">
  <strong>Personal · Proactive · Self-hosted</strong>
</p>

<p align="center">
  Windows · Android · Linux Host · <a href="LICENSE">MIT License</a>
</p>

<p align="center">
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

每天，成千上万条新闻、论文和开源项目更新涌入互联网；真正与你此刻的工作、研究和判断有关的，往往只有寥寥几条。

**Rovin 是一个由 Agent 驱动的私人信息与研究系统。** 告诉它你正在做什么、关心什么、有哪些问题想持续追踪——它会在后台持续阅读海量来源，筛选真正重要的线索，交叉核对原文，并每天为你编辑成一份干净、克制的私人报纸。

**你不必事先知道该搜索什么，也能发现对自己有价值的信息。**

---

## 核心能力

### 不止于订阅

传统 RSS 阅读器只负责把信息搬到你面前；Rovin 更进一步，尝试理解每一条信息与你之间的关系。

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

> **举个例子：** 你在追踪一家数据中心液冷供应商的年底交付，传统订阅只会盯住这家公司的名字；而 Rovin 看到当地电网推迟新机房通电的公告后，会关联上个月的中标记录，提醒你核查年底这批货到底用于一期还是二期，并自动约好下周再查一次工程进度。

你不需要维护一套复杂的过滤规则。把正在做的事告诉 Agent，剩下的交给它。

### 你的私人编辑

Rovin 把不同加工深度的信息组织为四个彼此独立的阅读空间，既保留深度编辑的节奏，也不丢失原始全貌：

| 空间 | 定位 | 适合什么时候看 |
| --- | --- | --- |
| **今日重点** | 从海量信息中提炼出的高优先级头条 | 每天打开的第一眼，3 分钟掌握最重要的事 |
| **今日简报** | 经 Agent 交叉核对、关联你个人背景的深度编辑内容 | 喝杯咖啡的时间，读清来龙去脉与行动建议 |
| **潜在机会** | 值得继续验证的技术拐点、研究方向与市场变化（附反证与下一步） | 需要长期跟踪、做判断或找切入点时 |
| **初筛新闻** | 经 AI 初筛与去重后的候选列表，支持切换查看完整原库与搜索 | 想自己翻原文、按来源检索或复查漏网之鱼时 |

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

Rovin 采用**双层模型分工架构**：把「高吞吐初筛」和「深度研究编辑」彻底拆开，让不同层级的模型各司其职。

```mermaid
flowchart TD
    A["RSS / Atom / JSON / 本地导入"] --> B["自动采集与事件去重"]
    B --> C["本地新闻库 (SQLite + FTS5)"]
    C --> D["轻量模型初筛与翻译"]
    D --> E["研究 Agent (深度调查与编辑)"]
    P["关于我 / 兴趣摘要 / 动态雷达"] --> D
    P --> E
    E --> F["今日重点"]
    E --> G["今日简报"]
    E --> H["潜在机会"]
    E --> I["定时跟进任务"]
    I --> E
    E -.-> J["自主调整信源与筛选策略"]
    J -.-> B
    J -.-> D
```

- **轻量模型**（如 Qwen Flash、DeepSeek Flash 等）负责每天处理数千条原始新闻，完成相关性过滤、优先级分级与外文标题翻译。
- **研究 Agent**（如 Codex、Claude Code、Cursor Agent、OpenCode 等）只读取初筛后的少量高价值候选，把推理预算集中在交叉查证、关联历史、撰写简报与安排后续追踪上。

这种分层设计让 Rovin 既能以极低成本吞吐海量信息，又能保持接近专业研究员的编辑质量。

---

## 自带模型与 Agent（Bring Your Own Agent）

Rovin 不绑定任何单一模型厂商，也不要求购买额外订阅。你可以直接复用电脑或服务器上已有的 Agent，或填写自己的 API 密钥：

| Agent / 模型 | 支持方式 | 适用场景 |
| --- | --- | --- |
| **Codex** | 直连主机已登录的本机 CLI | 深度研究、对话与系统管理 |
| **Claude Code** | 直连主机已登录的本机 CLI | 深度研究、对话与系统管理 |
| **Cursor Agent** | 直连主机已登录的本机 CLI | 深度研究、对话与系统管理 |
| **OpenCode** | 原生接入，支持任意 OpenAI 兼容 API | 深度研究、自定义模型与无 CLI 服务器部署 |
| **Qwen / DeepSeek 等 API 模型** | 填写 Base URL、模型名与 API Key | 低成本初筛、外文翻译及轻量研究 |

初筛模型与研究 Agent 完全独立配置。你也可以**暂不配置任何模型**，直接把 Rovin 当作一款干净、支持多端同步的本地 RSS 阅读器使用。

---

## 跨端阅读（Read Anywhere）

**在电脑上深入研究，在手机上随时阅读。**

Rovin 采用清晰的 **Host（主机）+ Client（客户端）** 架构。所有客户端连接到你自己的主机，实时共享同一份新闻库、研究笔记、收藏与对话记录。

<p align="center">
  <img alt="Android 深色模式：今日简报" src="docs/images/mobile-home-dark.png" width="38%">&nbsp;&nbsp;
  <img alt="Android 深色模式：初筛新闻" src="docs/images/mobile-news-dark.png" width="38%">
</p>

| 平台 | 角色与能力 | 说明 |
| --- | --- | --- |
| **Windows 10/11 x64** | 桌面客户端 + 内置本地主机 | 安装即用，关闭窗口后主机可继续在后台为手机提供服务 |
| **Android** | 独立移动客户端（深浅双色主题） | 扫码配对或通过 Tailscale 连接主机，随时随地阅读与追问 |
| **Linux** | 24 小时常驻自托管主机 | 适合部署在家庭服务器、NAS 或云主机，全天候采集与研究 |

支持局域网与 **Tailscale** 安全组网，无需将主机端口暴露到公网。详细配对方式见 [连接设备](docs/guide.md#4-连接手机与其他设备)。

---

## 运行成本

**每天处理数千条信息，每月只需十几元模型费用。**

| 使用方式 | 预计每月模型费用（30 天） |
| --- | ---: |
| 仅 RSS 采集与原文阅读（不配模型） | **¥0** |
| Qwen Flash，每日初筛 2,000 组新闻 | **约 ¥7–8** |
| 初筛 + 每日 4 轮 DeepSeek Flash 自动研究 | **约 ¥11–15** |

<sub>按 2026 年 12 月小样本测算，实际费用取决于模型定价、文章长度、研究频率与缓存命中率；不含额外对话、翻译、搜索工具与服务器费用。详见 [费用与资源测算](docs/cost.md)。</sub>

- **磁盘占用**：每日入库 2,000 篇（标题与摘要），保留 90 天约占 **437 MiB**。
- **网络流量**：20 个订阅源每小时抓取一次，约 **18 MB / 天**。
- **后台内存**：Python 主机进程模拟初筛峰值约 **43 MiB**（桌面端与外部 Agent 另计）。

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

Rovin 从第一天起就围绕自托管与透明边界设计：

- **数据留在你的主机上** — 新闻库、订阅表、个人笔记、收藏与对话全部保存在你指定的主机目录。
- **自主选择模型与密钥** — 密钥在 Windows 使用系统 DPAPI 加密保护，Linux 严格限定 `0600` 文件权限。
- **初筛与隐私隔离** — 初筛模型只接收候选新闻、提示词与独立的简短兴趣摘要，完整的「关于我」仅保留在主机，按需供研究 Agent 使用。
- **自动化完全可控** — 新装默认暂停自动采集，所有采集、初筛、研究与定时计划均可随时暂停或取消。
- **零门槛起步** — 内置 [20 个高质量公开来源](core/tools/radar/sources.json)，无需配置模型也能立刻开始阅读。

详细的数据流向与权限边界说明见 [数据与隐私](docs/privacy.md)。

---

## 快速开始

当前版本：**v0.1.0 Beta** · 前往 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 下载对应安装包。

| 平台 | 获取与安装方式 | 说明 |
| --- | --- | --- |
| **Windows 10/11 x64** | 下载 `Rovin-0.1.0-beta-windows-x64-setup.exe` 双击安装 | 内置 Python 与运行环境，无需额外安装任何依赖 |
| **Android** | 下载 `Rovin-0.1.0-beta-universal.apk` 安装 | 打开设置扫码即可连接电脑或 Linux 主机 |
| **Linux 主机** | 克隆仓库后运行 `bash install.sh --user` 或 `sudo bash install.sh` | 自动准备依赖并注册用户/系统服务，详见 [安装指南](docs/install.md#linux-主机) |

首次打开后，在「设置 → 采集与分析」开启自动采集即可阅读原文；需要 AI 初筛和私人简报时，再填入初筛模型或接入研究 Agent。完整上手流程见 [使用指南](docs/guide.md)。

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

| 文档 | 内容说明 |
| --- | --- |
| [安装、升级与备份](docs/install.md) | Windows / Android / Linux 安装、SHA-256 校验、升级迁移与数据备份 |
| [使用与配置指南](docs/guide.md) | 开启采集、配置初筛与研究模型、手机配对、定时跟进与命令行速查 |
| [信源管理指南](docs/sources.md) | 订阅 RSS / Atom、接入公开 JSON 接口、导入本地文章 |
| [故障排查](docs/troubleshooting.md) | 安装失败、手机连不上、没出简报、任务未执行等常见症状定位 |
| [费用与资源测算](docs/cost.md) | 模型月费计算方法、小样本数据、磁盘/流量/内存占用说明 |
| [数据与隐私](docs/privacy.md) | 各类操作的数据去向、密钥存储机制与安全建议 |
| [Agent 安装与维护手册](AGENTS.md) | 面向 AI Agent 的环境探测、安全安装与运维规范 |
| [系统架构](ARCHITECTURE.md) | 代码结构、模块职责、开发与测试指南 |
| [版本记录](CHANGELOG.md) | 各版本更新内容与变更历史 |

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
