# 安装、升级与备份

> [English](install.en.md)

| 平台 | 推荐方式 | 默认端口 | 默认数据目录 |
| --- | --- | --- | --- |
| **Windows 10/11 x64** | [安装包（内置环境）](#windows-安装版) | `18787` | `%LOCALAPPDATA%\Rovin\Data` |
| **Android** | [通用 APK](#android-客户端) | 连主机 | 保存在主机 |
| **Linux 主机** | [一键脚本](#linux-主机) | `8787` | `~/.yourradar` 或 `/var/lib/yourradar` |
| **Windows（源码）** | [源码脚本](#windows-源码部署) | `8787` | `%USERPROFILE%\.yourradar` |

---

## Windows 安装版

1. 从 [Releases](https://github.com/artist123487654/Rovin/releases) 下载 `Rovin-0.1.4-beta-windows-x64-setup.exe` 并双击安装（内置 Python 与 Electron，无需管理员权限）。
2. 打开桌面 **Rovin Beta**，在「设置」确认已连接本地主机（或 PowerShell 验证：`Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet` 返回 `True`）。
3. 关掉窗口后主机仍在后台运行以供手机连接；彻底退出请点开始菜单 **「停止 Rovin 主机」**。

常用远程主机时，在「设置 → 主机连接」关闭「启动 Rovin 时运行本地主机」。已运行的本机服务可从开始菜单单独停止。下次打开会重连上次使用的主机。点「启动本机」只启动一次，开关保持关闭。

## Android 客户端

1. 从 [Releases](https://github.com/artist123487654/Rovin/releases) 下载 `Rovin-0.1.4-beta-universal.apk` 安装。
2. 两台个人设备登录同一 Tailscale 账号，主机开启直连（Linux 安装参数 `--tailscale`）。手机输入 Tailscale IPv4 或 MagicDNS 主机名即可，无需令牌。默认端口 `8787`，连接 Windows 安装版时加 `:18787`。手机保存解析后的 IP，主机换 IP 时重新添加。
   - 也可扫码或粘贴邀请，需要 Tailscale HTTPS（`*.ts.net`）。在 Linux 主机执行 `yourradar-pair` 或在 Windows 本机的「设置 → 主机连接 → 连接其他设备」生成邀请，5 分钟内使用。
3. 其他主机请展开「手动连接」，填写可信的 HTTPS 服务地址和访问令牌。

## Linux 主机

在仓库根目录执行（需远程访问时先登录 Tailscale，并在命令末尾加 `--tailscale`）：

```bash
# 系统服务（推荐，开机自启）
sudo bash install.sh --source "$PWD"
systemctl is-active yourradar.service   # 应返回 active
yourradar-pair                          # 生成手机配对邀请

# 用户模式（适合个人试用）
bash install.sh --user --source "$PWD"
~/.local/bin/rovin-host
~/.local/bin/yourradar-pair
```

## Windows 源码部署

需 Python 3.11+（含 FTS5）和 Node.js 24+，在仓库根目录执行：

```powershell
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

运行 `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` 启动。自定义目录用 `-DataDir`（不可与代码目录相同或嵌套）。

---

## 升级、备份与迁移

1. **先停机再备份**：Windows 点开始菜单「停止 Rovin 主机」并复制数据目录；Linux 执行 `sudo systemctl stop yourradar.service`。
2. **原地升级**：Windows 直接装新版 EXE；Android 直接装新版 APK；源码版在新版目录运行：
   - Windows：`powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Source .`
   - Linux 系统服务：`sudo bash deploy/install-server.sh upgrade --source "$PWD"`（用户模式去掉 `sudo` 加 `--user`）
   - Linux 用户模式从发布归档升级：`bash deploy/install-server.sh upgrade --user --version v0.1.4-beta --allow-prerelease`
3. **跨机迁移**：两边停机后，把旧数据目录完整复制到新主机的空数据目录即可。Windows 下模型密钥受当前账户 DPAPI 保护，换机或换账户后需在设置里重新填一次 API Key。
4. **源码版快照备份 / 恢复**：
   - Windows：`deploy\install-windows.ps1 -Action backup -Output .\rovin.tar.gz` / `-Action restore -BackupFile .\rovin.tar.gz -Sha256 .\rovin.tar.gz.sha256 -Force`
   - Linux：`sudo bash deploy/install-server.sh backup --output /var/backups/yourradar/manual.tar.gz` / `restore --backup ... --sha256 ... --force`

> 校验安装包（可选）：从 Releases 同时下载 `Installers-SHA256.txt`，用 `Get-FileHash <文件> -Algorithm SHA256`（Windows）或 `sha256sum -c`（Linux）核对。

## 卸载

- **Windows**：先「停止 Rovin 主机」，再从系统应用列表卸载（数据目录保留）。
- **Android**：直接卸载，并在主机端撤销该设备授权。
- **Linux**：`sudo systemctl disable --now yourradar.service`（程序与数据目录保留）。
