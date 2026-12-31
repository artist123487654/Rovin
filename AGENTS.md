# 用 Agent 安装和维护 Rovin

Windows 安装包自带主机和桌面端。Android 连接已有主机。想让电脑关机后仍能采集，可以把主机部署在常开的 Linux 服务器上。

| 用户想做什么 | 读哪一节 |
| --- | --- |
| 在电脑或手机上安装 | [Windows](docs/install.md#windows-安装版) · [Android](docs/install.md#android) · [Linux](docs/install.md#linux-主机) |
| 升级、备份、换机器或卸载 | [升级与迁移](docs/install.md#升级与迁移) · [卸载](docs/install.md#卸载) |
| 只看 RSS、接模型、改偏好 | [配置主机](docs/guide.md) |
| 连接手机、安排跟进 | [连接设备](docs/guide.md#连接设备) · [自动任务](docs/guide.md#自动任务) |
| 添加订阅、接入 JSON、导入文章 | [管理来源](docs/sources.md) |
| 连不上、没有新闻或任务没跑 | [按症状排查](docs/troubleshooting.md) |
| 估算费用、核对数据去向 | [费用与规模](docs/cost.md) · [数据与隐私](docs/privacy.md) |
| 改代码、构建、测试 | [开发指南](ARCHITECTURE.md) |

先看用户正在用哪台主机。Windows 安装版和源码版有各自的[数据目录和端口](docs/install.md)。新装能打开设置、连到目标主机，就算安装完成。采集和模型按用户需要再开。

[core/AGENTS.md](core/AGENTS.md) 是 Rovin 内置研究员的工作区模板。
