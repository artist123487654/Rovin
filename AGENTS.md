# AGENTS.md — Rovin 安装与维护执行手册

> [English](AGENTS.en.md)

本文件面向能够操作计算机的 **AI Agent**，帮助你安全、准确地完成 Rovin 的安装、升级、配置、连接验证与排障。

> 注：Rovin 内部研究 Agent 的工作区规范位于 [core/AGENTS.md](core/AGENTS.md)，与本文件职责不同。

---

## 1. 安全红线（执行任何操作前必读）

1. **先探测，再动手**：严禁在未检查本机已有安装的情况下直接覆盖或初始化目录。
2. **绝不丢失用户数据**：升级、迁移或重装前，**必须先停止主机进程并完整备份数据目录**；严禁删除用户的数据目录（含 `radar.db`、`sources.json`、`workspace/docs/ME.md`、`workspace/docs/workdesk/`）。
3. **不泄露凭据**：严禁在终端日志、回复或 Issue 中打印 API Key、配对邀请码、`connection.json` 或私钥。
4. **默认不擅自开启计费自动化**：新装默认保持自动采集/初筛暂停；除非用户明确要求开启并提供了模型配置，否则安装完成后保持默认关闭。
5. **代码目录与数据目录分离**：严禁将代码目录和数据目录设为同一目录或相互嵌套。

---

## 2. 环境识别表（先确定当前机器形态）

在动手前，先检查目标机器是否存在以下特征：

| 部署形态 | 识别特征 | 默认数据目录 | 默认本地端口 | 停止方式 |
| --- | --- | --- | --- | --- |
| **Windows 安装版** | `%LOCALAPPDATA%\Programs\Rovin\app\launcher.py` | `%LOCALAPPDATA%\Rovin\Data` | `18787` | 开始菜单「停止 Rovin 主机」或结束对应 Python/Electron 进程 |
| **Windows 源码版** | `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` | `%USERPROFILE%\.yourradar` | `8787` | 关闭启动终端或结束对应主机进程 |
| **Linux 用户模式** | `~/.local/bin/rovin-host` | `~/.yourradar` | `8787` | 停止前台 `rovin-host` 进程 |
| **Linux 系统服务** | `systemctl list-unit-files yourradar.service` | `/var/lib/yourradar` | `8787` | `sudo systemctl stop yourradar.service` |
| **Android 客户端** | 应用包名 `dev.rovin.rovin` | 无独立库，连主机 | 由主机提供 | 手机端直接退出 |

---

## 3. 标准安装与验收流程

### A. Windows 10/11 x64（优先推荐安装版）

1. **检查旧版**：若已存在 `%LOCALAPPDATA%\Rovin\Data` 或 `%USERPROFILE%\.yourradar`，先停止运行中的主机并备份该目录。
2. **下载并校验**：从 [Releases](https://github.com/artist123487654/Rovin/releases) 下载对应版本的 `Rovin-<ver>-windows-x64-setup.exe` 与 `Installers-SHA256.txt`，按 [docs/install.md](docs/install.md) 校验 SHA-256。
3. **执行安装**：运行安装程序（内置 Python 与 Electron，无需额外依赖）。
4. **验收标准（Definition of Done）**：
   - 应用可正常启动，设置页显示已连接到本地主机；
   - PowerShell 执行 `Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet` 返回 `True`；
   - 若为升级，原有订阅数、文章和「关于我」完整保留。

> 如需在 Windows 上使用源码部署，见 [docs/install.md](docs/install.md#windows-源码部署)。

### B. Linux 主机

在仓库根目录执行（如需 Tailscale 远程访问，先登录 Tailscale 并在安装命令末尾追加 `--tailscale`）：

- **个人试用（用户模式）**：
  ```bash
  bash install.sh --user --source "$PWD"
  ~/.local/bin/rovin-host
  ```
- **常驻服务（系统模式，推荐服务器使用）**：
  ```bash
  sudo bash install.sh --source "$PWD"
  systemctl is-active yourradar.service
  ```
- **验收标准**：
  - 系统模式 `systemctl is-active yourradar.service` 返回 `active`；用户模式 `rovin-host` 正常监听 `8787`；
  - 选择扫码配对时，生成配对邀请（系统模式 `yourradar-pair` / 用户模式 `~/.local/bin/yourradar-pair`）可用。

### C. Android 客户端

1. 从 [Releases](https://github.com/artist123487654/Rovin/releases) 下载 `Rovin-<ver>-universal.apk` 并安装。
2. 优先使用同一 Tailscale 个人账号直连。确认主机已开启直连（Linux 启动参数 `--tailscale`），在手机输入 Tailscale IPv4 或 MagicDNS 主机名。Linux 默认端口 `8787`，Windows 安装版使用 `:18787`。用直连时无需生成邀请或读取主机令牌。
   扫码与粘贴邀请都需要 Tailscale HTTPS（https://*.ts.net），请先让两端加入同一 Tailscale 网络。其他主机请展开「手动连接」，填写可信的 HTTPS 服务地址和访问令牌。
   在运行中的主机生成一次性配对邀请（Windows「设置 → 主机连接 → 连接其他设备」，或 Linux 运行 `yourradar-pair`），5 分钟内用手机扫码或粘贴。
3. **验收标准**：手机端显示与主机一致的主机名和订阅/新闻内容。

---

## 4. 常用运维命令速查

执行 CLI 前，先显式绑定 `YOURRADAR_HOME` 到目标主机的数据目录，再调用 `<数据目录>/workspace/bin/` 下的 `radar` 和 `runtime`（源码根目录也可用 `python rovin.py radar|runtime`）：

```powershell
# Windows 安装版示例
$env:YOURRADAR_HOME = Join-Path $env:LOCALAPPDATA 'Rovin\Data'
$bin = Join-Path $env:YOURRADAR_HOME 'workspace\bin'
& "$bin\radar.cmd" triage-config
& "$bin\runtime.cmd" list
```

```bash
# Linux 用户模式示例
export YOURRADAR_HOME="$HOME/.yourradar"
"$YOURRADAR_HOME/workspace/bin/radar" triage-config
"$YOURRADAR_HOME/workspace/bin/runtime" list
```

| 场景 | 命令 |
| --- | --- |
| 查看采集与初筛配置 | `radar triage-config` |
| 暂停 / 恢复新闻自动化 | `radar triage-config --pause` / `--resume` |
| 查看最新入库文章 | `radar latest --limit 5` |
| 查看失败信源 | `radar sources --failing-only` |
| 查看所有定时任务 | `runtime list` |
| 查看任务执行历史 | `runtime status --limit 20` |
| 查看/修改初筛兴趣摘要 | `radar interests` / `radar interests --set "..."` |

---

## 5. 按任务查详细文档

| 用户需求 | 查阅文档 |
| --- | --- |
| 安装、升级、备份与迁移 | [docs/install.md](docs/install.md) |
| 配置模型、手机配对、信源管理与定时任务 | [docs/guide.md](docs/guide.md) |
| 故障排查与费用说明 | [docs/faq.md](docs/faq.md) |
| 数据去向与隐私安全 | [docs/privacy.md](docs/privacy.md) |
| 代码架构、构建与测试 | [docs/architecture.md](docs/architecture.md) |
