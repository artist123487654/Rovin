# AGENTS.en.md — Rovin Install & Maintenance Runbook

> [简体中文](AGENTS.md)

This runbook is written for computer-using **AI Agents** to safely install, upgrade, configure, verify, and troubleshoot Rovin.

> Note: The workspace instructions for Rovin's built-in research agent live in [core/AGENTS.md](core/AGENTS.md).

---

## 1. Safety Rules (Read Before Running Anything)

1. **Detect before acting**: Never overwrite or initialize a directory without first checking for an existing Rovin installation.
2. **Never lose user data**: Before upgrading, migrating, or reinstalling, **stop the running host and back up the full data directory** (`radar.db`, `sources.json`, `workspace/docs/ME.md`, `workspace/docs/workdesk/`). Never delete user data directories.
3. **Never leak secrets**: Never print API keys, pairing invites, `connection.json`, or private keys in terminal output, replies, or issues.
4. **Do not auto-enable billed automation**: Fresh installs keep automatic collection/screening paused by default. Leave them off unless the user explicitly asks to enable them and supplies model credentials.
5. **Keep code and data separate**: Never point the data directory to the source directory or nest one inside the other.

---

## 2. Environment Detection Table

Inspect the target machine for these signatures before taking action:

| Deployment Mode | Signature | Default Data Dir | Default Port | How to Stop |
| --- | --- | --- | --- | --- |
| **Windows Installer** | `%LOCALAPPDATA%\Programs\Rovin\app\launcher.py` | `%LOCALAPPDATA%\Rovin\Data` | `18787` | Start Menu "Stop Rovin Host" or terminate matching Python/Electron process |
| **Windows Source** | `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` | `%USERPROFILE%\.yourradar` | `8787` | Close launcher terminal or stop host process |
| **Linux User Mode** | `~/.local/bin/rovin-host` | `~/.yourradar` | `8787` | Stop foreground `rovin-host` process |
| **Linux System Service** | `systemctl list-unit-files yourradar.service` | `/var/lib/yourradar` | `8787` | `sudo systemctl stop yourradar.service` |
| **Android Client** | Package `dev.rovin.rovin` | Stored on host | Provided by host | Close app |

---

## 3. Standard Install & Verification Flows

### A. Windows 10/11 x64 (Installer Recommended)

1. **Check for existing data**: If `%LOCALAPPDATA%\Rovin\Data` or `%USERPROFILE%\.yourradar` exists, stop the host and back it up first.
2. **Download & verify**: Download `Rovin-<ver>-windows-x64-setup.exe` and `Installers-SHA256.txt` from [Releases](https://github.com/artist123487654/Rovin/releases) and verify SHA-256 (see [docs/install.en.md](docs/install.en.md)).
3. **Install**: Run the installer (bundles Python and Electron; no extra runtime needed).
4. **Definition of Done**:
   - The app opens and Settings shows connected to the local host;
   - `Test-NetConnection 127.0.0.1 -Port 18787 -InformationLevel Quiet` returns `True`;
   - On upgrades, existing feeds, articles, and *About Me* remain intact.

### B. Linux Host

Run from the repository root (if remote Tailscale access is needed, log into Tailscale first and append `--tailscale`):

- **User mode (trial)**:
  ```bash
  bash install.sh --user --source "$PWD"
  ~/.local/bin/rovin-host
  ```
- **System service (recommended for servers)**:
  ```bash
  sudo bash install.sh --source "$PWD"
  systemctl is-active yourradar.service
  ```
- **Definition of Done**: `systemctl is-active yourradar.service` returns `active` (or `rovin-host` listens on `8787`), and, when pairing via invite, `yourradar-pair` / `~/.local/bin/yourradar-pair` generates a valid invite.

### C. Android Client

1. Download and install `Rovin-<ver>-universal.apk` from [Releases](https://github.com/artist123487654/Rovin/releases).
2. Prefer same-account Tailscale direct access. Verify that the host has enabled it (`--tailscale` on Linux), then enter the Tailscale IPv4 address or MagicDNS hostname. The default port is `8787`. Append `:18787` for installed Windows hosts. Skip invite generation and token access for direct connections.
   QR and pasted invites require Tailscale HTTPS (https://*.ts.net) and both devices on the same Tailscale network. For other hosts, choose **Manual connection** and enter a trusted HTTPS URL and access token.
   Generate a one-time pairing invite on the running host (Windows: **Settings → Hosts → Connect another device**; Linux: `yourradar-pair`) and scan/paste on Android within 5 minutes.
3. **Definition of Done**: Android shows the same host name and subscriptions/articles as the host.

---

## 4. Common CLI Commands

Bind `YOURRADAR_HOME` to the target host's data directory, then invoke `radar` / `runtime` from `<data-dir>/workspace/bin/` (or `python rovin.py radar|runtime` from source root):

```powershell
# Windows Installer example
$env:YOURRADAR_HOME = Join-Path $env:LOCALAPPDATA 'Rovin\Data'
$bin = Join-Path $env:YOURRADAR_HOME 'workspace\bin'
& "$bin\radar.cmd" triage-config
& "$bin\runtime.cmd" list
```

```bash
# Linux User Mode example
export YOURRADAR_HOME="$HOME/.yourradar"
"$YOURRADAR_HOME/workspace/bin/radar" triage-config
"$YOURRADAR_HOME/workspace/bin/runtime" list
```

| Task | Command |
| --- | --- |
| Check screening/collection config | `radar triage-config` |
| Pause / resume news automation | `radar triage-config --pause` / `--resume` |
| Inspect latest articles / failing feeds | `radar latest --limit 5` / `radar sources --failing-only` |
| List scheduled jobs / recent runs | `runtime list` / `runtime status --limit 20` |
| View / replace screening interests | `radar interests` / `radar interests --set "..."` |

---

## 5. Detailed Documentation

| Need | Guide |
| --- | --- |
| Install, upgrade, backup & migration | [docs/install.en.md](docs/install.en.md) |
| Model setup, mobile pairing, sources & schedules | [docs/guide.en.md](docs/guide.en.md) |
| Troubleshooting & cost breakdown | [docs/faq.en.md](docs/faq.en.md) |
| Data flow & privacy boundaries | [docs/privacy.en.md](docs/privacy.en.md) |
| Architecture, build & tests | [docs/architecture.en.md](docs/architecture.en.md) |
