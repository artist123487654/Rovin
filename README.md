<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="196">
</p>

<p align="center"><strong>一份由你和 Agent 共同编辑的私人报纸。</strong></p>

<p align="center">
  <a href="docs/install.md">安装</a>　·　<a href="docs/guide.md">开始阅读</a>　·　<a href="ARCHITECTURE.md">工作原理</a>　·　<a href="https://github.com/artist123487654/Rovin/releases">版本发布</a>　·　<a href="README.en.md">English</a>
</p>

![同一份日报，分别在 Windows 和 Android 上阅读](docs/images/rovin.png)

你在维护一个论文检索工具。两家媒体先后报道同一家出版社的网站停摆，其中一篇说三天，另一篇说五天。

**这会影响你昨晚的同步吗？**

Rovin 可以替你对照报道的时间、追查原始声明，再把调查结果送到你的首页。比如，先保留上次同步成功的记录，别把访问失败当成论文下架。至于哪些接口真的受影响，仍然需要核实。

这是一次实际测试里的例子。你还可以点开报道，带着原文继续问，或者请它明天再查一次。

## 从一件在意的事开始

> 我在维护一个 Python 包。留意发布工具和依赖管理的变化，尤其是会让现有构建失败的改动。招聘和推广就不用了。

**你的偏好是一份能读能改的文档。** 在「关于我」里写下正在做的事，或直接和 Agent 聊。你可以检查它记住了什么，随时改主意。初筛只接收单独的兴趣摘要，对话模型可以按需阅读你保存在主机上的资料。

**让 Agent 找到新的作者。** 它可以打开网站、试读订阅、把合适的来源加入信息流。遇到没有 RSS 的站点，还可以接入公开 JSON 或写一个小型拉取器。

**把时间留给阅读。** 常开的主机负责采集、去重和初筛。你可以在桌面切换多篇报道，在手机上读简报，或直接翻看初筛留下的原始线索。

## 在自己的主机上运行

以下步骤使用 Git 从源码安装。Windows 需要 Python 3.11 或更高版本、Node.js 24 或更高版本和 npm。安装前可以先看 [环境检查与备份说明](docs/install.md)。

```powershell
git clone https://github.com/artist123487654/Rovin.git
cd Rovin
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

双击 `%LOCALAPPDATA%\Rovin\app\start.cmd`。在设置里可切换简体中文和 English。可以先浏览全库，再接入模型。API 对话需要主机装有 OpenCode，也可以使用已登录的本机 Agent。初筛单独选模型，按所用服务商计费。

如果你有一台常开的 Linux 主机，可以让它持续收集消息，电脑和 Android 手机连接同一个资料库。参见 [主机部署与迁移](docs/install.md) 和 [连接与权限](docs/guide.md)。

## 深入了解

- [如何让 Agent 记住偏好、追踪变化](docs/guide.md)
- [接入新来源和自定义拉取器](docs/sources.md)
- [唤醒、暂停和故障恢复](docs/runtime.md)
- [每天两千条新闻的开销](docs/cost.md)
- [架构和开发指南](ARCHITECTURE.md)

[MIT License](LICENSE)
