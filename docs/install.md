# 安装、升级与备份

Rovin 采用 **主机（Host）+ 客户端（Client）** 架构：

- **日常个人使用**：直接安装 **Windows 安装版** 即可（内置桌面端和本地主机，双击安装、开箱即用）。
- **手机随身阅读**：安装 **Android APK**，扫码连接你的电脑或 Linux 主机。
- **24 小时云端/家庭服务器采集**：部署 **Linux 主机**，让电脑和手机都连到这台常开服务器。

---

## 快速选择

| 平台 | 推荐方式 | 依赖要求 | 默认端口 | 默认数据目录 |
| --- | --- | --- | --- | --- |
| **Windows 10/11 x64** | [安装包（推荐）](#windows-安装版) | 无（内置 Python 与 Electron） | `18787` | `%LOCALAPPDATA%\Rovin\Data` |
| **Android** | [通用 APK](#android-客户端) | 需连接一台运行中的主机 | 由主机提供 | 保存在主机 |
| **Linux** | [一键脚本](#linux-主机) | 脚本自动处理 | `8787` | `~/.yourradar` 或 `/var/lib/yourradar` |
| **Windows（开发者）** | [源码部署](#windows-源码部署) | Python 3.11+、Node.js 24+ | `8787` | `%USERPROFILE%\.yourradar` |

---

## Windows 安装版

1. 前往 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 下载对应版本的 `Rovin-0.1.0-beta-windows-x64-setup.exe`。
2. 双击安装（当前用户即可安装，无需管理员权限）。Beta 版暂未购买 Windows 代码签名证书，SmartScreen 可能提示「未知发布者」，选择「仍要运行」即可。
3. 从桌面打开 **Rovin Beta**，进入「设置」确认已连接本地主机。
4. 关闭桌面窗口后，本地主机仍会留在后台继续为手机提供服务；如需彻底关闭，在开始菜单点击 **「停止 Rovin 主机」**。

> **命令行检查本地主机是否监听（可选）：**
> ```powershell
> Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet
> # 返回 True 即表示正常监听
> ```

---

## Android 客户端

1. 从 [GitHub Releases](https://github.com/artist123487654/Rovin/releases) 下载 `Rovin-0.1.0-beta-universal.apk` 并在手机上安装（包名 `dev.rovin.rovin`，与旧实验包可并存）。
2. 在电脑打开 **「设置 → 主机连接 → 连接其他设备」** 生成配对二维码（Linux 主机运行 `yourradar-pair`）。
3. 在手机打开 Rovin，扫码或粘贴配对邀请码即可完成连接。

> 如果电脑与手机登录在同一个 Tailscale 账号下（且为无标签个人设备），也可以在手机端直接填写主机名或 Tailscale IP 与端口连接。

---

## Linux 主机

从 [GitHub 仓库](https://github.com/artist123487654/Rovin) 拉取目标版本，在仓库根目录选择一种模式运行。安装脚本会自动复用或隔离安装 Python、Node.js 与 OpenCode。

> **需要跨网络访问时**：请先在 Linux 主机安装并登录 Tailscale，然后在下方安装命令末尾加上 `--tailscale`。

### 方式一：系统服务（推荐，适合服务器开机自启）

```bash
sudo bash install.sh --source "$PWD"
systemctl is-active yourradar.service
# 输出 active 表示运行正常
```

生成手机配对邀请码：

```bash
yourradar-pair
```

### 方式二：用户模式（适合个人试用）

```bash
bash install.sh --user --source "$PWD"
~/.local/bin/rovin-host
```

生成手机配对邀请码：

```bash
~/.local/bin/yourradar-pair
```

---

## Windows 源码部署

适用于希望直接修改源码或在 Windows 上运行开发版的用户。需预先准备 **Python 3.11+**（含 SQLite FTS5）与 **Node.js 24+**。

在仓库根目录执行：

```powershell
# 1. 检查依赖环境
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check

# 2. 执行安装
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

安装完成后运行 `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` 启动。如需自定义数据目录，传入 `-DataDir`（注意：代码目录与数据目录不可相同或相互嵌套）。

---

## 校验安装包（可选但推荐）

下载安装包时，可同时下载同版本的 `Installers-SHA256.txt`，在下载目录用 PowerShell 校验完整性（校验 APK 时替换第一行文件名即可；Linux 可直接用 `sha256sum -c`）：

```powershell
$file = 'Rovin-0.1.0-beta-windows-x64-setup.exe'
$pattern = '^([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($file) + '$'
$rows = @(Get-Content -LiteralPath 'Installers-SHA256.txt' -ErrorAction Stop | Where-Object { $_ -cmatch $pattern })
if ($rows.Count -ne 1) { throw '找不到唯一对应的校验记录' }
$hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
if ($hash -ne $rows[0].Substring(0, 64)) { throw 'SHA-256 不匹配' }
"SHA-256 OK  $file"
```

---

## 升级与迁移

### 原地升级（保留所有数据）

1. **先停止主机并备份**：
   - Windows 安装版：开始菜单点击「停止 Rovin 主机」，复制备份 `%LOCALAPPDATA%\Rovin\Data`。
   - Linux 系统服务：执行 `sudo systemctl stop yourradar.service`。
2. **执行升级**：
   - **Windows 安装版**：直接双击运行新版 EXE。
   - **Android**：直接覆盖安装新版 APK。
   - **源码部署**：在新版源码根目录执行对应命令：

| 部署方式 | 升级命令 |
| --- | --- |
| Windows 源码版 | `powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Source .` |
| Linux 用户模式 | `bash deploy/install-server.sh upgrade --user --source "$PWD"` |
| Linux 系统服务 | `sudo bash deploy/install-server.sh upgrade --source "$PWD"` |

3. **重启验收**：打开客户端核对原有订阅、历史新闻与设备连接是否正常。

### 换机器 / 从源码版迁移到安装版

新安装不会自动导入旧版目录。请按以下步骤操作：

1. 两边都先停止主机，分别备份数据目录。
2. 将旧主机的**完整数据目录内容**复制到新主机的空数据目录中，确保运行账户有读写权限。
3. 启动新主机并核对数据。注意：Windows 下模型密钥由当前系统账户的 DPAPI 加密保护，跨机器或跨账户迁移后需要在「设置」中重新填入 API Key（本机 CLI 也可能需要重新登录）。

### 源码部署的快照备份与恢复

在源码根目录运行（自定义数据目录时附加 `-DataDir` 或 `--data-dir`）：

```powershell
# Windows 备份与恢复
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action backup -Output .\rovin-backup.tar.gz
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action restore -BackupFile .\rovin-backup.tar.gz -Sha256 .\rovin-backup.tar.gz.sha256 -Force
```

```bash
# Linux 系统服务备份与恢复（用户模式去掉 sudo 并加 --user）
sudo bash deploy/install-server.sh backup --output /var/backups/yourradar/manual.tar.gz
sudo bash deploy/install-server.sh restore --backup /var/backups/yourradar/manual.tar.gz --sha256 /var/backups/yourradar/manual.tar.gz.sha256 --force
```

> 备份归档请连同同名的 `.sha256` 文件一起妥善保管。如果仅需回退上一版代码，可将命令中的动作改为 `rollback`。

---

## 卸载

- **Windows 安装版**：先在开始菜单点击「停止 Rovin 主机」，再到系统「已安装的应用」中卸载 Rovin。卸载**不会删除**数据目录。
- **Android**：直接卸载应用即可，主机数据不受影响。如设备不再使用，可在主机端撤销该设备授权。
- **Linux 系统服务**：运行 `sudo systemctl disable --now yourradar.service` 停止并取消开机自启（程序与数据目录保留，需彻底清理时手动删除）。
