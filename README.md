<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="210">
</p>

<h3 align="center">一份由你和 Agent 共同编辑的私人报纸</h3>

<p align="center">
  <a href="#下载安装">下载安装</a> ·
  <a href="#让-agent-帮你安装">让 Agent 帮你安装</a> ·
  <a href="#费用与资源">费用与资源</a> ·
  <a href="#数据与隐私">数据与隐私</a> ·
  <a href="README.en.md">English</a>
</p>

Rovin 把你订阅的新闻收在自己的电脑上，把同一件事的多篇报道放在一起。你可以自己读原文，也可以让 Agent 每天挑出值得看的变化，写成简报，继续追踪你关心的问题。

<p align="center">
  <img alt="Windows 和 Android 上的同一份「今日重点」" src="docs/images/rovin.png" width="100%">
</p>

**只读原文，不需要模型密钥。** Windows 版自带主机，装好就能用。Android 手机连到这台电脑，就能接着读同一份报纸。

## 下载安装

在 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 找到 **0.1.0 Beta**，按设备选择安装包。

| 设备 | 下载与使用 |
| --- | --- |
| Windows 10/11 x64 | 双击 `Rovin-0.1.0-beta-windows-x64-setup.exe`。无需另装 Python 或 Node.js |
| Android | 安装 `Rovin-0.1.0-beta-universal.apk`，再[连接一台运行中的主机](docs/guide.md#连接设备) |
| Linux | 需要全天采集时，可以把主机[装在常开的服务器上](docs/install.md#linux-主机) |

Windows 安装包暂未签名，系统可能提示「未知发布者」。两个安装包都可以用同一版的 `Installers-SHA256.txt` [核对文件](docs/install.md#下载安装包)。

### 让 Agent 帮你安装

把下面这段话复制给能操作你设备的 Agent。它可以从 [AGENTS.md](AGENTS.md) 找到对应的安装和验证步骤。

```text
帮我安装 Rovin，仓库在 https://github.com/artist123487654/Rovin
先读仓库根目录的 AGENTS.md，看看这台设备上有没有旧版，保留原来的订阅和资料。
选择适合这台设备的版本，装好后启动并检查连接。模型和自动采集我稍后自己设置。
```

### 读到第一篇新闻

新装自带 [20 个公开来源](core/tools/radar/sources.json)，自动采集默认关闭。打开「设置 → 采集与分析 → 自动采集与初筛」，等第一轮采集结束，再到 **「初筛新闻 → 全库」** 看原文。没配初筛模型时，Rovin 只采集。

手机和电脑装好 Tailscale 后，在电脑「设置 → 主机连接 → 连接其他设备」创建邀请，用手机扫码。关掉桌面窗口后主机仍在运行，电脑休眠或关机后手机就连不上了。

## 跟进一条新闻

假设你昨晚的构建失败了。早上，三个订阅源都在报道同一个软件仓库故障。打开这组报道，就可以让 Agent 帮你核对时间。

> 昨晚十点到十一点，哪个镜像站受了影响？对照官方公告查一下。明早九点再看看有没有复盘。

<p align="center">
  <img alt="在 Windows 侧栏里带着当前报道追问 Agent" src="docs/images/desktop-chat.png" width="100%">
</p>

- **告诉它你关心什么。** 在「关于我」写下手头的项目和想忽略的内容。比如「我维护一个 Python 工具，优先看会影响旧版兼容性的改动」。
- **选用合适的模型。** 初筛和翻译共用一个模型。做研究、写简报和聊天，可以连接已登录的本机 Agent，也可以通过 OpenCode 使用 API。[配置模型与偏好](docs/guide.md#模型与偏好)
- **随时回到原文。** Agent 发布的内容会出现在「今日重点」和「今日简报」里。想看它略过了什么，可以搜索全库。你还可以[添加自己的 RSS、Atom 和 JSON 来源](docs/sources.md)。

<details>
<summary>看看手机上的今日简报和新闻列表</summary>

<p align="center">
  <img alt="Android 深色模式下展开的今日简报" src="docs/images/mobile-home-dark.png" width="38%">
  <img alt="Android 深色模式下的初筛新闻列表" src="docs/images/mobile-news-dark.png" width="38%">
</p>

</details>

## 费用与资源

| 每天怎么用 | 30 天模型费用估算 |
| --- | ---: |
| 订阅 RSS，自己读原文 | ¥0 |
| 用 Qwen Flash 初筛 2,000 组新闻 | 约 ¥7–8 |
| 加上每天 4 轮 DeepSeek Flash 研究 | 合计约 ¥11–15 |

同一事件的多篇报道可能合成一组。上表按 2026 年 12 月的小样本推算，实际费用随模型、文章长度和缓存命中率变化。聊天、翻译、搜索工具和服务器租金另计。[查看测算依据](docs/cost.md)

- **存储**　每天收录 2,000 篇文章，只存标题和摘要，保留 90 天约占 437 MiB。全文、对话和备份另算。
- **流量**　20 个订阅源每小时抓取一次，按样本站点每次返回完整内容估算，约 18 MB/天。
- **内存**　模拟初筛测试中，Python 后台进程峰值约 43 MiB，桌面端、浏览器和研究 Agent 还会单独占用内存。

<details>
<summary>查看「运行统计」里的模型用量和后台任务</summary>

「运行统计」分别列出初筛、自动研究和对话的用量。桌面端还能查看和停止正在运行的自动任务。

<table>
  <tr>
    <td width="72%" valign="top"><img alt="Windows 运行统计和近期自动任务" src="docs/images/desktop-stats.png" width="100%"></td>
    <td width="28%" valign="top"><img alt="Android 运行统计和用量明细" src="docs/images/mobile-stats.png" width="100%"></td>
  </tr>
</table>

</details>

## 数据与隐私

订阅、新闻、个人笔记和对话保存在你选的主机上。**初筛模型收到的是候选新闻、提示词和单独整理的兴趣摘要。** 研究 Agent 会按需读取「关于我」和笔记，用云端模型时，它读到的内容可能随对话发给服务商。

关掉「自动采集与初筛」后，定时采集、初筛和新闻自动分析会一起暂停。你另外约好的跟进仍按计划执行，可以[单独暂停或取消](docs/guide.md#自动任务)。

[数据去向](docs/privacy.md) · [升级与备份](docs/install.md#升级与迁移) · [故障排查](docs/troubleshooting.md) · [开发指南](ARCHITECTURE.md) · [版本记录](CHANGELOG.md)

---

<sub>截图取自 Windows 和 Android 客户端，使用演示数据。两端均支持简体中文和英文。 · <a href="LICENSE">MIT 许可</a> · <a href="THIRD_PARTY.md">第三方许可</a></sub>
