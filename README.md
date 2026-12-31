<h1 align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="224">
</h1>

<h3 align="center">一份每天为你重新编辑的私人报纸。</h3>

<p align="center"><em>Personal. Proactive. Self-hosted.</em></p>

**你不必事先知道该搜什么，也能发现对自己有价值的信息。**

Rovin 是一个由 Agent 驱动的个人信息系统。告诉它你在做什么，最近卡在哪儿，还有哪些问题想长期跟进。它会带着这些问题读新闻、论文和开源项目动态，核对原文，把值得你花时间的几件事写进今天的报纸。

<p align="center">
  Windows · Android · Linux Host · <a href="LICENSE">MIT</a> &nbsp; / &nbsp;
  <a href="#开始使用">开始使用</a> · <a href="#运行成本">运行成本</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img alt="Rovin 的今日重点、简报和潜在机会，在电脑和手机上读同一份报纸" src="docs/images/rovin.png" width="100%">
</p>

## 为什么做 Rovin

搜索要有个关键词，订阅要先知道该关注谁。可有时候，解决你眼前这个问题的人，恰好在做一件你从没关注过的事。

比如你在开发一款素材管理器。设计师想从 NAS 上几十 GB 的压缩包里挑一张图，每次都得等整个包下载完。你跟 Agent 聊过这件事，就继续忙别的去了。

几天后，你的早报里可能会出现这样一条消息。

> **今日简报 · 一个开源漫画阅读器，可能解决你的素材预览问题**
>
> 这个阅读器现在能直接翻看服务器上的漫画了，翻到哪一页才下载哪一页。我翻了翻代码，发现它先读 ZIP 末尾的文件目录，再按位置取出选中的图片。
>
> 你们的素材包也是 ZIP。先试试办公室的 NAS 支不支持分段读取。如果支持，就可以试着用同样的办法做单图预览。

你大概不会去订阅漫画阅读器的更新。但你会想看看这段代码。

## 你的私人编辑

假设你在研究一只股票，最关心的是这家液冷设备公司能不能在年底前交付一笔大订单。今天，最值得你看的却是一份当地电网的施工公告，通篇没提这家公司。

> **潜在机会 · 客户的新机房推迟通电了，这笔订单会受影响吗？**
>
> 电网最新的施工安排把二期通电时间推到了明年一月。我翻了上个月的中标公告，这家供应商的合同同时覆盖一期和二期。
>
> 一期仍按原计划通电。现在还得弄清楚，年底要交的这批设备究竟用在哪一期。我把这件事记下了，下周再查客户发布的工程进度和供应商公告。

<sub>以上两段是为说明研究过程而写的虚构示例。</sub>

你可以把手头的项目、关注的公司和想验证的判断写进「关于我」，也可以在对话里直接告诉 Agent。

Rovin 把同一件事的多篇报道归在一起，按你的兴趣做初筛。启用自动研究后，Agent 会从这些线索出发，翻查旧闻，核对出处。它可以把新进展追加到「今日简报」，把还需要时间验证的判断放进「潜在机会」，连同反证和下一步要查的事一起留下。你随时可以打开原文，接着问下去。

<p align="center">
  <img alt="Windows 桌面端在文章旁核对不同来源，并约好第二天重新查证" src="docs/images/desktop-chat.png" width="100%">
</p>

## 这份报纸会跟着你变

如果那份电网公告差点被漏掉，Agent 可以自己调整下一轮的工作方式。

- **补上消息源。** 找到项目所在地的公告网站，试读它的 RSS，合适就加入订阅。Agent 也能接入公开 JSON 接口，停用反复转载的来源。
- **回头看漏了什么。** 抽查被初筛略过的文章。假如只看公司名会漏掉客户的建设进度，Agent 可以把项目名、客户和交付节点写进筛选规则。
- **到时间再查。** Agent 可以把尚未核实的问题记进研究笔记，安排一次或周期性跟进。新证据出现后，它能更新原来的判断，写清楚哪里变了。

这些资料留在你的主机上。你可以随时改偏好、调整订阅，或告诉它「这个项目已经上线了，以后只跟进兼容性问题」。

<details>
<summary>在手机上读今日简报和初筛新闻</summary>

<p align="center">
  <img alt="Android 深色模式下展开的今日简报" src="docs/images/mobile-home-dark.png" width="38%">
  <img alt="Android 深色模式下的初筛新闻列表" src="docs/images/mobile-news-dark.png" width="38%">
</p>

</details>

## 你的信息，你的模型，你的主机

**自己托管。** Windows 版自带主机，也可以把 Rovin 放在常开的 Linux 服务器上。Android 手机连上运行中的主机，就能和电脑共用一份新闻库、笔记和对话。

**自己选模型。** 初筛和翻译可以用便宜的小模型。深入研究和对话可以接入主机上已登录的 Codex、Claude Code、Cursor Agent 或 OpenCode，也可以通过 OpenCode 使用自己的 API 密钥。

**自己决定分享什么。** 初筛模型收到候选新闻、提示词和单独整理的兴趣摘要，完整的「关于我」保存在主机上。研究 Agent 读到的笔记和对话可能随请求发给你选的模型服务商。[了解数据去向](docs/privacy.md)

## 开始使用

[0.1.0 Beta · Windows x64 安装包和 Android 通用 APK](https://github.com/artist123487654/Rovin/releases) · [部署 Linux 主机](docs/install.md#linux-主机) · [让 Agent 安装](AGENTS.md)

新装自带 [20 个公开来源](core/tools/radar/sources.json)，自动采集默认关闭。[开启采集](docs/guide.md#只读原文)就能读原文，无需模型密钥。想收到个人简报，再[接入模型和研究 Agent](docs/guide.md#模型与偏好)。

<details>
<summary>复制给能操作你设备的 Agent</summary>

```text
帮我安装 https://github.com/artist123487654/Rovin
先读仓库根目录的 AGENTS.md。保留已有订阅和资料，装好后检查主机连接。
```

</details>

## 运行成本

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

## 文档

[安装、升级与备份](docs/install.md) · [模型与个性化](docs/guide.md#模型与偏好) · [连接手机](docs/guide.md#连接设备) · [管理信源](docs/sources.md) · [定时跟进](docs/guide.md#自动任务)

[隐私](docs/privacy.md) · [故障排查](docs/troubleshooting.md) · [开发指南](ARCHITECTURE.md) · [版本记录](CHANGELOG.md)

---

<sub>截图取自 Windows 和 Android 客户端，使用演示数据。两端均支持简体中文和英文。 · <a href="LICENSE">MIT 许可</a> · <a href="THIRD_PARTY.md">第三方许可</a></sub>
