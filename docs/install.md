# Rovin 正式安装、升级与备份指南

本方案适用于 Windows 桌面端与 Linux 服务端，核心原则：

- **只装干净源码**：由 [rovin_deploy.py](../deploy/rovin_deploy.py) 过滤打包，不复制 `.git`、`client/mobile`、`preview`、`tests`、`node_modules`、运行库和 `.env`。
- **数据严格隔离**：应用代码目录与数据目录（默认 `.yourradar` 或 `/var/lib/yourradar`，可用 `YOURRADAR_HOME` 覆盖）禁止重合或嵌套；升级保留全部用户资料、订阅、配置与数据库。
- **可信源 + SHA-256 校验，不污染系统环境**：Linux 安装器直接从 GitHub 仓库拉取干净源码（无需提前发布 Release），优先复用本机已有的 Python 3.11+（含 FTS5）、Node.js 24+ 与兼容 ACP 的 OpenCode（1.x）；缺失时仅从官方发行源下载并校验 SHA-256，安装到独立隔离目录（默认 `/opt/yourradar-runtime`），不覆盖系统 Python/Node，不执行未校验远端安装脚本。
- **升级前自动一致性备份**：通过 SQLite 原生 `backup()` API 生成可校验快照，升级或健康检查失败时自动回滚，重复执行安全。

## 0.1.0 Beta

首次安装默认关闭自动采集与初筛，在主机设置中启用后才会定期访问 20 个起步来源。升级不会替换已有订阅和采集设置。安装预发布版请用对应标签的本地源码，或在发布后用指定版本和显式预发布选项。Windows 使用 `-Version v0.1.0-beta -AllowPrerelease`，Linux 使用 `--version v0.1.0-beta --allow-prerelease`。首次公开前，请从本地源码安装。

## 前置依赖检查

- **必选**：Python 3.11+（需包含 SQLite FTS5）。
- **Windows 桌面端构建 / 原生 Agent 对话**：Node.js 24+ 与 npm。
- **可选**：Tailscale（同账号直连 / HTTPS 配对）、原生 CLI（`opencode`、`codex`、`claude`、`cursor`）。

检查当前机器环境（不改动磁盘）：

```powershell
# Windows
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check
```

```bash
# Linux
bash deploy/install-server.sh check
```

## Windows 安装与升级

默认应用目录为 `%LOCALAPPDATA%\Rovin\app`，数据目录为 `%USERPROFILE%\.yourradar`（升级自动保留）。

1. **从干净源码安装**（自动在临时 staging 目录执行 `npm ci && npm run build`，构建通过后原子切换）：

```powershell
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

2. **启动桌面端**：安装后双击 `%LOCALAPPDATA%\Rovin\app\Rovin.cmd`（或命令行运行）。

3. **安全升级**（先关闭正在运行的 Rovin 窗口和主机，升级前自动备份 `.yourradar`，并默认保留 `app.previous` 支持回滚；若使用自定义 `-DataDir`，安装器会写入 `.rovin-home` 供 `Rovin.cmd` 自动读取）：

```powershell
# 方式 A：升级到固定 GitHub 仓库（artist123487654/Rovin）的正式 Release 标签（支持 v0.1.0-beta，兼容 rovin-v*）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Version v0.1.0-beta -AllowPrerelease

# 方式 B：复用本地已下载/导出的源码包（可附带 .sha256 校验）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Archive .\rovin-0.1.0-beta.tar.gz -Sha256 .\rovin-0.1.0-beta.tar.gz.sha256
```

> 隔离多实例或已有其他主机占用 `8787` 时，可显式传 `-Port <自定义端口>` 或 `-Port 0`。

## Linux 服务端一条命令安装与升级

### 1. 一条命令系统模式安装（推荐，systemd + 独立非 root 用户 `yourradar`）

在全新 Linux 主机上无需先克隆仓库、无需已有 Release，也**无需在安装时填写 API Key**（部署后通过客户端连接即可直接保存配置）：

```bash
curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash
```

如偏好先查看再执行：

```bash
curl -fsSL -o install.sh https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh
sudo bash install.sh
```

脚本会自动完成以下工作（重复执行安全）：

- 从 GitHub 仓库（`artist123487654/Rovin`，默认 `main`，支持 `--ref <分支/提交>` 或发布后的 `--version <Tag>`）拉取干净服务端源码并安装到 `/opt/yourradar`。
- 检测并优先复用本机对服务账号可读的 Python 3.11+（含 FTS5）、Node.js 24+ 与兼容现有 ACP 的 OpenCode 1.x（对应 npm 包 `opencode-ai@1.19.6`，官方预编译包 `anomalyco/opencode` `v1.19.6`）；缺失项自动经 SHA-256 校验后装入隔离目录 `/opt/yourradar-runtime`，绝不覆盖系统 Python/Node 或影响其他项目。
- 创建非 root 服务用户 `yourradar`，隔离数据在 `/var/lib/yourradar`（`0700`），凭据位于 `/etc/yourradar/env`（`0640 root:yourradar`，升级保留不覆盖），为 systemd 注入隔离 `PATH` 与可写 `HOME`/`XDG_*`，以非 root 服务账号验证 Python / Node 24+ / OpenCode ACP 发现，再启动 systemd 并执行 `/v1/mobile` 健康检查（失败自动回滚）。
- **Tailscale 为可选第三方**：脚本不安装也不强制启用 Tailscale；若你已自行按 Tailscale 官方方式安装并登录，按需追加 `--tailscale` 即可启用同账号直连（升级默认沿用旧设置，显式关闭用 `--no-tailscale`）：

```bash
curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | sudo bash -s -- --tailscale
```

### 2. 日常升级、自定义来源与免 root 用户模式

```bash
# 从仓库最新 main 安全升级（升级前停服做 SQLite 快照，保留 .previous，健康检查失败自动回滚）
sudo bash /opt/yourradar/deploy/install-server.sh upgrade --ref main

# 仓库发布 Release 后，按标签升级（或复用本地导出源码包）
sudo bash /opt/yourradar/deploy/install-server.sh upgrade --version v0.1.0-beta --allow-prerelease
sudo bash /opt/yourradar/deploy/install-server.sh upgrade --archive /path/to/rovin-0.1.0-beta.tar.gz --sha256 /path/to/rovin-0.1.0-beta.tar.gz.sha256

# 免 root 用户模式（默认 ~/.local/share/rovin/{app,runtime} 与 ~/.yourradar，生成 ~/.local/bin/rovin-host）
curl -fsSL https://raw.githubusercontent.com/artist123487654/Rovin/main/install.sh | bash -s -- --user
~/.local/bin/rovin-host
```

用户模式以前台进程启动，不注册系统服务。启动器和配对命令都会读取安装时生成的认证文件，重启后原有连接仍可使用。自定义 `--runtime-dir` 时请指定独立目录，避免与系统软件共用。

> 若自定义 `YOURRADAR_ENV_FILE` 到已有共享目录（如 `/etc`），脚本仅改凭据文件自身权限，不改父目录权限；若目录位于 `/home`，脚本会显式提示并放宽 `ProtectHome=no`（建议生产使用 `/opt/yourradar` 与 `/var/lib/yourradar`）。

## 导出干净源码包（供多机复用或发布 Release）

```bash
python3 deploy/rovin_deploy.py package --source . --output /tmp/rovin-0.1.0-beta.tar.gz --version 0.1.0-beta
```

命令会同时生成 `.tar.gz` 与 `.sha256`，仅包含 Rovin 服务端与桌面端干净源码，不含 `.git`、测试、数据库与密钥。

## 数据备份、恢复与回滚

- **手动一致性备份**（SQLite `backup()` 快照 + 全文件 SHA-256 清单）：

```powershell
# Windows
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action backup -Output .\rovin-backup.tar.gz
```

```bash
# Linux
sudo bash deploy/install-server.sh backup --output /var/backups/yourradar/manual.tar.gz
```

- **校验并恢复数据**（先校验所有文件哈希与 SQLite `PRAGMA integrity_check`，并将原目录另存为 `.pre-restore-*`）：

```powershell
# Windows（先关闭 Rovin）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action restore -BackupFile .\rovin-backup.tar.gz -Sha256 .\rovin-backup.tar.gz.sha256 -Force
```

```bash
# Linux
sudo bash deploy/install-server.sh restore --backup /var/backups/yourradar/manual.tar.gz --sha256 /var/backups/yourradar/manual.tar.gz.sha256 --force
```

- **快速回滚应用代码**（保留了 `.previous` 时）：

```bash
sudo bash deploy/install-server.sh rollback
```

> **迁移提示**：Windows 上保存的 API 密钥使用当前系统账户的 DPAPI 加密，跨账户或跨机器恢复备份后需重新设置 API 密钥；Linux 主机默认无需 SSH 手动配置环境变量，安装完成后直接用客户端连接并在设置里保存 API 地址和密钥即可（仅在需要由运维统一托管凭据时，才可选在 `/etc/yourradar/env` 中设置 `YOURRADAR_API_URL` 与 `YOURRADAR_API_KEY`）。
