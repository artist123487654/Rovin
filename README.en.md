<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="210">
</p>

<h3 align="center">A Self-Hosted Personal Newspaper You Edit Together with Your Agent</h3>

<p align="center">
  Single-User Intelligence Host · Windows Desktop &amp; Android Mobile · Native Agent Collaboration
</p>

<p align="center">
  <a href="https://github.com/artist123487654/Rovin/releases"><img alt="Version 0.1.0-beta" src="https://img.shields.io/badge/version-0.1.0--beta-191918?style=flat-square"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-4c4c4a?style=flat-square"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20Android-6b6b68?style=flat-square">
  <a href="docs/privacy.md"><img alt="Privacy" src="https://img.shields.io/badge/privacy-docs%2Fprivacy.md-2f6f4e?style=flat-square"></a>
</p>

<p align="center">
  <a href="#positioning--philosophy">Philosophy</a> ·
  <a href="#key-capabilities">Capabilities</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="docs/privacy.md">Privacy &amp; Safety</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">
  <img alt="The same Rovin edition on Windows Desktop and Android Mobile" src="docs/images/rovin.png" width="100%">
</p>

> New installations start with 20 public feeds and automatic collection turned off. [Turn it on](#quick-start) to see the first articles in the full library. Reading the feeds requires no model key. [Data and privacy](docs/privacy.md)

---

## Positioning & Philosophy

Three outlets cover a new release of a tool you use. You want to know whether it explains last night’s failed build. Rovin groups the stories and lets your agent check the original sources, keep notes, and follow up when more evidence arrives.

- **Your preferences are readable, editable Markdown**: Describe what you are building, what matters, and what to ignore in *About Me* (`workspace/docs/ME.md`). Screening receives news excerpts, screening instructions, and a separate interest summary (`screening-profile.md`), keeping your full personal notes out of the screening pipeline.
- **Opt-in automation by default**: On a fresh install, *Automatic Collection & Screening* starts **disabled**. Browse first, review sources and model pricing, and enable scheduled runs when you are ready. Turning the switch off pauses scheduled collection, screening, and automatic news analysis together.
- **Choose your research tools.** Connect a local agent you already use or configure an API model through OpenCode.
- **Local-first data ownership**: Your article database (`radar.db`), runtime queue (`runtime.db`), and Markdown workspace stay on your own host with verifiable SQLite snapshot backups and rollback support.

---

## A Concrete Scenario

Imagine you maintain an open-source build and dependency tool. Overnight, two community outlets report a sync lag on a package registry mirror—one claims a 40-minute delay, the other warns of a full-day outage.

**Was last night's dependency sync affected?**

1. **Deduplication & Screening**: Your host fetches RSS and JSON sources on schedule, groups cross-source coverage by event, and screens candidates against your interest summary.
2. **Verification & Edition Publishing**: Your Agent compares the timelines against upstream status notices, publishes the lead story to *Today's Edition*, and appends a timestamped update to *Today's Brief*—recommending that you keep the last successful snapshot instead of treating transient `503` responses as withdrawn packages.
3. **Follow-up with Sources Attached**: Open the story on Windows or Android to ask follow-up questions with the original sources attached, or ask the Agent to check back at 9:00 AM tomorrow (`runtime wake`).

---

## Key Capabilities

### 1. Editorial Reading Across Desktop & Mobile
- **Today's Edition & Timestamped Briefs**: Lead stories, chronologically appended daily briefs (deduplicated per Beijing-time day, expandable inline on mobile), and tracked opportunities.
- **Full Screened Archive & Search**: Local full-text search powered by SQLite FTS5, filterable by source and priority, with on-demand translation using your configured screening/translation model.
- **Multi-Theme & Bilingual UI**: Windows Desktop (Electron) and Android Mobile (Flutter) connect to the same host, with Paper, Sand, and Charcoal Dark themes. Each device switches independently between English and Simplified Chinese while preserving original article text, notes, and messages.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img alt="Rovin Mobile Dark Mode: Today's Edition with expanded daily brief" src="docs/images/mobile-home-dark.png" width="320"><br>
      <sub>Mobile Dark Mode: Today's Edition (expanded brief)</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img alt="Rovin Mobile Dark Mode: Screened News feed" src="docs/images/mobile-news-dark.png" width="320"><br>
      <sub>Mobile Dark Mode: Screened News feed</sub>
    </td>
  </tr>
</table>

### 2. Side-by-Side Native Agent Collaboration
- Open the chat sidebar alongside *Today's Edition* or *Screened News* to ask follow-ups with article citations attached.
- Use **OpenCode API mode** (with separate providers/credentials for screening vs. chat) or a locally logged-in native CLI.
- Copy user prompts and replies with one click, expand tool execution logs to inspect commands and status, and keep human approval boundaries for sensitive actions.

<p align="center">
  <img alt="Rovin Desktop Dark Mode: Screened News alongside the Agent chat sidebar" src="docs/images/desktop-chat.png" width="100%">
</p>

### 3. Transparent Usage Metrics & Background Task Control
- **Token Breakdown by Purpose**: *Runtime Stats* separates daily and month-to-date token usage across **Screening**, **Automatic Research**, and **User Chat** (input, cache hit/miss, and output). Hover on desktop or tap on mobile to inspect details.
- **Controllable Background Jobs**: Inspect or stop recent scheduled and screening-triggered background runs from desktop *Runtime Stats → Recent Background Tasks*. When no new or updated candidates exist, automatic research skips the run to avoid wasted tokens.

<table>
  <tr>
    <td width="72%" valign="top">
      <img alt="Rovin Desktop Runtime Stats with token breakdown and recent background tasks" src="docs/images/desktop-stats.png" width="100%">
    </td>
    <td width="28%" valign="top">
      <img alt="Rovin Mobile Runtime Stats with expanded token breakdown" src="docs/images/mobile-stats.png" width="100%">
    </td>
  </tr>
</table>

### 4. Adding Your Own Sources
- **20 Starter Sources**: Ready out of the box so you can verify ingestion and browsing immediately.
- **RSS / Atom & Public JSON**: Built-in discovery and testing (`radar source discover / test / add`), plus declarative JSON field mapping (`--json-map`).
- **Custom Collector Import**: Your Agent can write a local script in the workspace and pipe a standard JSON array into `radar import`—the core engine never executes scripts embedded in feeds. See [Sources & Custom Import](docs/sources.md).

---

## Architecture

Rovin uses a **single-user host + multi-device client** design: collection and screening run independently of the Agent, and application code is strictly separated from user data (`YOURRADAR_HOME`).

```mermaid
flowchart LR
  subgraph Sources["Information Sources"]
    S1["20 Starter Sources / RSS & Atom"]
    S2["Public JSON / radar import"]
  end

  subgraph Host["Self-Hosted Host (Windows or Linux)"]
    R["core/tools/radar<br/>Fetch · Group · FTS5 · Screen"]
    DB[("SQLite<br/>radar.db + runtime.db<br/>+ workspace/ Markdown")]
    RT["core/runtime/jobs.py<br/>Wakeups · Queue · Lease Recovery"]
    H["core/harness<br/>Native Agent (OpenCode / CLI)"]
    API["server/host.py<br/>Auth · Direct Sync · Client API"]
    R <--> DB
    RT <--> DB
    RT --> H
    H <--> DB
    DB <--> API
  end

  subgraph Clients["Reading & Interaction Clients"]
    D["Windows Desktop (Electron)"]
    M["Android Mobile (Flutter)"]
  end

  S1 --> R
  S2 --> R
  API <--> D
  API <--> M
```

| Layer | Entry Point | Responsibility |
| --- | --- | --- |
| Entry & Config | `rovin.py`, `core/settings.py` | Initialization, startup, and scheduling; separates source code from `YOURRADAR_HOME` |
| Radar Engine | `core/tools/radar/` | Sources, fetching, cross-source grouping, SQLite FTS5 search, screening, publishing |
| Runtime Scheduler | `core/runtime/jobs.py` | Scheduled wakeups (`runtime wake`), turn queue, execution leases, interrupt recovery |
| Agent Harness | `core/harness/` | Launches native Agents in the workspace; streams sessions, tool logs, approvals, and usage |
| Host Server | `server/host.py`, `server/tailnet.py` | Authentication, Tailscale direct connection, and desktop/mobile API routes |
| Clients | `client/desktop`, `client/mobile` | Windows (Electron) and Android (Flutter) reading, chat, and usage interfaces |

See [Architecture & Developer Guide](ARCHITECTURE.md) for development and verification details.

---

## Quick Start

### Prerequisites

- **Windows Desktop**: Git, Python 3.11+ (with SQLite FTS5), Node.js 24+, and npm.
- **Linux Server**: A systemd-based Linux host (the installer reuses or installs isolated Python 3.11+ with FTS5, Node.js 24+, and ACP-compatible OpenCode without modifying system runtimes).

### Option 1: Windows Desktop (Install from Source)

Clone the repository, optionally run the non-destructive environment check, and install:

```powershell
git clone https://github.com/artist123487654/Rovin.git
cd Rovin

# Optional: check local prerequisites without modifying disk
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action check

# Install into %LOCALAPPDATA%\Rovin\app (user data stays isolated in %USERPROFILE%\.yourradar)
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

Double-click `%LOCALAPPDATA%\Rovin\app\Rovin.cmd` to launch:

1. Switch to English in Settings. The library starts empty. [Review the 20 included feeds](core/tools/radar/sources.json) before enabling collection.
2. **Connect models**: Configure *Screening / Translation* and *Research / Chat* independently in Settings (API chat requires OpenCode on the host, or choose a locally logged-in native CLI).
3. **Opt in to automation**: After reviewing provider pricing and [Privacy & Data Handling](docs/privacy.md), manually enable **Automatic Collection & Screening** under *Settings → Collection & Analysis*.

### Option 2: Linux host

An always-on Linux machine can collect news and run research tasks. Review the installer and run it as your own user.

```bash
git clone https://github.com/artist123487654/Rovin.git
cd Rovin
bash install.sh --user
~/.local/bin/rovin-host
```

Keep this process running or [install a systemd service](docs/install.md) to start at boot.

### Read on Android

1. Download the universal APK from the Beta entry on [GitHub Releases](https://github.com/artist123487654/Rovin/releases). Check `SHA256SUMS.txt` before installation. Keep your host running.
2. Open the host connection panel in desktop Settings. Follow the instructions to set up Tailscale and create an invitation. Scan the code or paste the invitation in Android Settings.
3. Pair again if you used the experimental package. The two apps can coexist. Keep pairing codes private.

[Upgrades and backups](docs/install.md) · [Release notes](CHANGELOG.md) · [Third-party notices](THIRD_PARTY.md)

---

## Privacy, Safety & Opt-In Controls

- **Off by default on fresh install**: Automatic collection and initial screening stay disabled until you explicitly enable them; toggling the switch off pauses collection, screening, and automatic news analysis together.
- **Minimal context sharing**: Screening receives article excerpts, the screening prompt, and a separate interest summary. Your full profile (`ME.md`) remains in your host workspace and is read on demand by your chat Agent.
- **Credential & trust boundaries**: Windows encrypts keys with OS DPAPI; Linux stores host-bound credentials in a `0600` file owned by the unprivileged service user (or optional host env vars). Scheduled wakeups reject extra permission prompts. Connect only trusted personal devices and never expose the host port directly to the public internet.
- Read the full details in **[Privacy & Data Handling](docs/privacy.md)**.

---

## Screenshot Demo Conditions

All screenshots in this README were captured directly from the real Windows Desktop (Electron) and Android Mobile (Flutter) interfaces:

- **Capture environment**: Executed in isolated temporary user directories against local mock fixtures, with zero connection to any live service or personal data directory.
- **Demo dataset**: All headlines, briefs, source names, chat turns, placeholder model IDs (`example-chat-model`), and token counts are 100% fictional, neutral demonstration data—no personal paths, credentials, or user information are present. (Screenshots show the Chinese UI; interface language can be switched to English per device in Settings.)

---

## Further Reading

Most detailed guides are currently written in Chinese:

- [Installation, Upgrade, Backup & Rollback](docs/install.md)
- [Privacy & Data Handling](docs/privacy.md)
- [Getting Started: Preferences, Device Pairing & Language](docs/guide.md)
- [Sources, JSON Mapping & Custom Importers](docs/sources.md)
- [Scheduled Wakeups, Runtime & Recovery](docs/runtime.md)
- [Cost Estimate for 2,000 Articles/Day](docs/cost.md) · [Throughput & Recovery](docs/volume.md)
- [Architecture & Developer Guide](ARCHITECTURE.md)

## License

Released under the [MIT License](LICENSE).
