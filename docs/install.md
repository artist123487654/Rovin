# 安装与维护

| 选择 | 识别方式 | 主机数据目录 | 本地端口 |
| --- | --- | --- | --- |
| [Windows x64 安装版](#windows-安装版) | `%LOCALAPPDATA%\Programs\Rovin\app\launcher.py` | `%LOCALAPPDATA%\Rovin\Data` | 18787 |
| [Windows 源码部署](#windows-源码部署) | `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` | `%USERPROFILE%\.yourradar` | 8787 |
| [Linux 用户模式](#linux-主机) | `~/.local/bin/rovin-host` | `~/.yourradar` | 8787 |
| [Linux 系统服务](#linux-主机) | `yourradar.service` | `/var/lib/yourradar` | 8787 |
| [Android](#android) | `dev.rovin.rovin` | 使用配对主机的数据 | 由主机提供 |

表中是 0.1.0 Beta 的默认值。已有主机要保留订阅和历史，见[升级与迁移](#升级与迁移)。

## 下载安装包

在 [Rovin Releases](https://github.com/artist123487654/Rovin/releases) 中选择目标版本。以 `v0.1.0-beta` 为例，下载对应的安装包和同一版的 `Installers-SHA256.txt`。

| 平台 | 下载文件 |
| --- | --- |
| Windows 10/11 x64 | `Rovin-0.1.0-beta-windows-x64-setup.exe` |
| Android | `Rovin-0.1.0-beta-universal.apk` |

在下载目录用 PowerShell 校验。检查 APK 时将第一行换成 APK 文件名。Linux 可用 `sha256sum` 与清单比对。

```powershell
$file = 'Rovin-0.1.0-beta-windows-x64-setup.exe'
$pattern = '^([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($file) + '$'
$rows = @(Get-Content -LiteralPath 'Installers-SHA256.txt' -ErrorAction Stop | Where-Object { $_ -cmatch $pattern })
if ($rows.Count -ne 1) { throw '找不到唯一对应的校验记录' }
$hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
if ($hash -ne $rows[0].Substring(0, 64)) { throw 'SHA-256 不匹配' }
"SHA-256 OK  $file"
```

## Windows 安装版

1. [校验 EXE](#下载安装包) 后双击安装。当前用户即可安装，已带 Python 和 Electron。Beta 尚无 Windows 代码签名，系统可能显示「未知发布者」。
2. 从桌面「Rovin Beta」打开设置，确认已连到本地主机。要检查监听，可在 PowerShell 运行 `Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet`，预期返回 `True`。
3. 关掉窗口后，主机仍可供手机连接。需要完全退出时，在开始菜单选择「停止 Rovin 主机」。

## Android

1. [校验通用 APK](#下载安装包) 后在手机打开安装。旧实验包可并存，新包首次使用需要配对。
2. 在电脑「设置 → 主机连接 → 连接其他设备」创建邀请，手机打开设置扫码或粘贴邀请。核对两端的主机名称和订阅。同一 Tailscale 账号下的无标签个人设备也可以用主机名称或 Tailscale IP 和端口直连。

## Linux 主机

从[仓库](https://github.com/artist123487654/Rovin) 取得目标版本，在源码根目录选一种方式。安装器会复用或隔离安装 Python、Node.js 和 OpenCode。要连接 Tailscale 设备，先安装并登录 Tailscale，在所选安装命令末尾加 `--tailscale`。

**用户模式**适合试用。第二条命令启动前台主机，保持终端打开。

```bash
bash install.sh --user --source "$PWD"
~/.local/bin/rovin-host
```

**系统服务**适合开机自启。安装器创建服务账户，第二条命令应返回 `active`。

```bash
sudo bash install.sh --source "$PWD"
systemctl is-active yourradar.service
```

在 Linux 主机生成配对邀请时，用户模式运行 `~/.local/bin/yourradar-pair`，系统模式运行 `yourradar-pair`。在手机上扫码或粘贴邀请，确认显示的主机名称。

## Windows 源码部署

准备 Python 3.11+（含 SQLite FTS5）、Node.js 24+ 和 npm。从选定版本的仓库根目录执行，先检查环境，再安装。

```powershell
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

运行 `%LOCALAPPDATA%\Rovin\app\Rovin.cmd`，检查本地主机连接。自定义数据目录用 `-DataDir`，启动前核对 `.rovin-home` 和 `YOURRADAR_HOME`。代码和数据目录不能相同或相互嵌套。

## 升级与迁移

1. **停机备份**。记下原主机和订阅数。Windows 安装版用开始菜单停止主机，再完整复制数据目录。Linux 系统服务用 `sudo systemctl stop yourradar.service`。源码部署也可用[快照](#源码部署的备份与恢复)。
2. **原地升级**。Windows 运行新版 EXE，Android 安装同签名、更高构建号的 APK。源码部署在新版源码根目录执行下表对应命令，沿用原目录和参数。
3. **重新打开**。核对原订阅、历史文章和设备连接。若看到空库，先检查当前主机和数据目录。

| 源码部署 | 更新命令 |
| --- | --- |
| Windows | `powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Source .` |
| Linux 用户模式 | `bash deploy/install-server.sh upgrade --user --source "$PWD"` |
| Linux 系统服务 | `sudo bash deploy/install-server.sh upgrade --source "$PWD"` |

**换机器或从源码版转到安装版**时，两边分别停机备份。新安装不会自动导入旧库。把源数据目录的完整副本放入空的目标数据目录，检查目标账户权限后启动。Windows 跨账户或跨机器要重设模型密钥，原生 CLI 可能需要重新登录。

### 源码部署的备份与恢复

以下命令使用默认目录，在源码根目录运行。自定义目录加 `-DataDir` 或 `--data-dir`。Linux 用户模式去掉 `sudo`，加 `--user` 并选用自己可写的路径。

| 平台 | 创建快照 |
| --- | --- |
| Windows | `powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action backup -Output .\rovin-backup.tar.gz` |
| Linux 系统服务 | `sudo bash deploy/install-server.sh backup --output /var/backups/yourradar/manual.tar.gz` |

归档和同名 `.sha256` 一起保存。恢复会替换目标数据，先另存当前目录。以下为恢复命令。

```powershell
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action restore -BackupFile .\rovin-backup.tar.gz -Sha256 .\rovin-backup.tar.gz.sha256 -Force
```

```bash
sudo bash deploy/install-server.sh restore --backup /var/backups/yourradar/manual.tar.gz --sha256 /var/backups/yourradar/manual.tar.gz.sha256 --force
```

仅需退回上一版代码且保留了 `.previous` 时，改用 Windows 脚本的 `-Action rollback` 或 Linux 脚本的 `rollback`。恢复后再检查服务和数据。

## 卸载

- Windows 安装版先停止主机，再从系统应用列表卸载 Rovin。数据目录会保留。
- Android 卸载应用即可，主机数据保留。设备不再使用时，可在主机撤销授权。
- Linux 系统服务用 `sudo systemctl disable --now yourradar.service` 停用并取消自启。程序和数据仍留在原目录。
