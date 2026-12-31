# Install, Upgrade & Backup

> [简体中文](install.md)

| Platform | Recommended Method | Default Port | Default Data Dir |
| --- | --- | --- | --- |
| **Windows 10/11 x64** | [Installer (bundled runtime)](#windows-installer) | `18787` | `%LOCALAPPDATA%\Rovin\Data` |
| **Android** | [Universal APK](#android-client) | Host-provided | Stored on host |
| **Linux Host** | [One-command script](#linux-host) | `8787` | `~/.yourradar` or `/var/lib/yourradar` |
| **Windows (Source)** | [Source script](#windows-source-deploy) | `8787` | `%USERPROFILE%\.yourradar` |

---

## Windows Installer

1. Download `Rovin-0.1.1-beta-windows-x64-setup.exe` from [Releases](https://github.com/artist123487654/Rovin/releases) and run it (bundles Python and Electron; no admin privileges required).
2. Open **Rovin Beta** from the desktop and verify the local host connection in **Settings** (or run `Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet` in PowerShell; expect `True`).
3. Closing the window keeps the local host running for mobile devices. To exit completely, click **Stop Rovin Host** in the Start Menu.

## Android Client

1. Download and install `Rovin-0.1.1-beta-universal.apk` from [Releases](https://github.com/artist123487654/Rovin/releases).
2. QR and pasted invites require Tailscale HTTPS (https://*.ts.net) and both devices on the same Tailscale network. On desktop, open **Settings → Hosts → Connect another device** to generate a QR code (on Linux, run `yourradar-pair`), then scan it in Android. Devices on the same Tailscale account can also connect directly by hostname/IP and port.
3. For other hosts, choose **Manual connection** and enter a trusted HTTPS URL and access token.

## Linux Host

Run from the repository root (for remote access, log into Tailscale first and append `--tailscale`):

```bash
# System service (recommended, starts on boot)
sudo bash install.sh --source "$PWD"
systemctl is-active yourradar.service   # should print active
yourradar-pair                          # generate mobile pairing invite

# User mode (quick trial)
bash install.sh --user --source "$PWD"
~/.local/bin/rovin-host
~/.local/bin/yourradar-pair
```

## Windows Source Deploy

Requires Python 3.11+ (with SQLite FTS5) and Node.js 24+. From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

Start with `%LOCALAPPDATA%\Rovin\app\Rovin.cmd`. Use `-DataDir` for a custom data path (must not equal or nest inside the source directory).

---

## Upgrade, Backup & Migration

1. **Stop host and back up**: On Windows, click **Stop Rovin Host** and copy the data directory; on Linux, run `sudo systemctl stop yourradar.service`.
2. **In-place upgrade**: Run the new EXE on Windows, install the new APK on Android, or run from the new source root:
   - Windows source: `powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action upgrade -Source .`
   - Linux system service: `sudo bash deploy/install-server.sh upgrade --source "$PWD"` (drop `sudo` and add `--user` for user mode)
   - Linux user install from the published Beta archive: `bash deploy/install-server.sh upgrade --user --version v0.1.1-beta --allow-prerelease`
3. **Cross-machine migration**: Stop both hosts and copy the full old data directory into the new host's empty data directory. On Windows, API keys are encrypted with Windows DPAPI, so re-enter your API key in Settings after moving machines or accounts.
4. **Source snapshot backup / restore**:
   - Windows: `deploy\install-windows.ps1 -Action backup -Output .\rovin.tar.gz` / `-Action restore -BackupFile .\rovin.tar.gz -Sha256 .\rovin.tar.gz.sha256 -Force`
   - Linux: `sudo bash deploy/install-server.sh backup --output /var/backups/yourradar/manual.tar.gz` / `restore --backup ... --sha256 ... --force`

> Optional integrity check: Download `Installers-SHA256.txt` from Releases and verify with `Get-FileHash <file> -Algorithm SHA256` (Windows) or `sha256sum -c` (Linux).

## Uninstall

- **Windows**: Click **Stop Rovin Host** first, then uninstall Rovin from Windows Installed Apps (data directory is preserved).
- **Android**: Uninstall the app and revoke the device on the host.
- **Linux**: Run `sudo systemctl disable --now yourradar.service` (program and data directories are preserved).
