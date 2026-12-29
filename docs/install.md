# Rovin 正式安装、升级与备份指南

本方案适用于 Windows 桌面端与 Linux 服务端，核心原则：

- **只装干净源码**：由 [rovin_deploy.py](../deploy/rovin_deploy.py) 过滤打包，不复制 `.git`、`client/mobile`、`preview`、`tests`、`node_modules`、运行库和 `.env`。
- **数据严格隔离**：应用代码目录与数据目录（默认 `.yourradar` 或 `/var/lib/yourradar`，可用 `YOURRADAR_HOME` 覆盖）禁止重合或嵌套；升级保留全部用户资料、订阅、配置与数据库。
- **不执行未验证远端脚本**：禁止 `curl | sh` / `iwr | iex`；固定从官方 GitHub Release 或已校验的本地源码包安装与升级，支持复用最新源码包。
- **升级前自动一致性备份**：通过 SQLite 原生 `backup()` API 生成可校验快照，升级或健康检查失败时自动回滚。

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

2. **启动桌面端**：安装后双击 `%LOCALAPPDATA%\Rovin\app\start.cmd`（或命令行运行）。

3. **安全升级**（先关闭正在运行的 Rovin 窗口和主机，升级前自动备份 `.yourradar`，并默认保留 `app.previous` 支持回滚；若使用自定义 `-DataDir`，安装器会写入 `.rovin-home` 供 `start.cmd` 自动读取）：

```powershell
# 方式 A：升级到固定 GitHub 仓库（artist123487654/Rovin）的正式 Release 标签（支持 v1.7.0，兼容 rovin-v*）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Version v1.7.0

# 方式 B：复用本地已下载/导出的源码包（可附带 .sha256 校验）
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Archive .\rovin-1.7.0.tar.gz -Sha256 .\rovin-1.7.0.tar.gz.sha256
```

> 隔离多实例或已有其他主机占用 `8787` 时，可显式传 `-Port <自定义端口>` 或 `-Port 0`。

## Linux 服务端安装与升级

### 1. 系统模式（推荐，systemd + 独立非 root 用户 `yourradar`）

服务以专用非 root 账户 `yourradar` 运行，代码目录 `/opt/yourradar` 对服务只读，数据隔离在 `/var/lib/yourradar`（`0700`），凭据位于 `/etc/yourradar/env`（`0640 root:yourradar`，升级不覆盖；若自定义 `YOURRADAR_ENV_FILE` 到已有共享目录如 `/etc`，脚本仅改凭据文件自身权限，不改父目录权限；若数据目录位于 `/home`，脚本会显式提示并放宽 `ProtectHome=no`，建议生产使用 `/var/lib/yourradar`）。

```bash
# 从本地干净源码安装（加 --install-deps 可仅通过 apt/dnf 安装 python3/qrencode 等系统包）
sudo bash deploy/install-server.sh install --source . --tailscale

# 升级到固定 GitHub 仓库（artist123487654/Rovin）的正式 Release（自动沿用旧 --tailscale 配置，升级前停服做 SQLite 备份，失败自动恢复原服务或回滚）
sudo bash deploy/install-server.sh upgrade --version v1.7.0

# 复用本地源码包升级
sudo bash deploy/install-server.sh upgrade --archive /path/to/rovin-1.7.0.tar.gz --sha256 /path/to/rovin-1.7.0.tar.gz.sha256
```

### 2. 免 root 用户模式（无 sudo 环境 / 隔离验证）

```bash
bash deploy/install-server.sh install --user --source .
bash deploy/install-server.sh upgrade --user --archive /path/to/rovin-1.7.0.tar.gz
```

Node.js 24+、Tailscale 与原生 CLI 请通过发行版官方签名仓库或官方安装包手动安装，脚本不会自动执行未校验的远端安装脚本。

## 导出干净源码包（供多机复用或发布 Release）

```bash
python3 deploy/rovin_deploy.py package --source . --output /tmp/rovin-1.7.0.tar.gz --version 1.7.0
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

> **迁移提示**：Windows 上保存的 API 密钥使用当前系统账户的 DPAPI 加密，跨账户或跨机器恢复备份后需重新设置 API 密钥；Linux 主机通过 `/etc/yourradar/env` 环境变量管理 `YOURRADAR_API_URL` 与 `YOURRADAR_API_KEY`。
