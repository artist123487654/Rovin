<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="240">
</p>

<h3 align="center">A private newspaper, edited for you every day.</h3>

<p align="center">
  <strong>Personal · Proactive · Self-hosted</strong>
</p>

<p align="center">
  Windows · Android · Linux Host · <a href="LICENSE">MIT License</a>
</p>

<p align="center">
  <a href="#quick-start">Quick Start</a> ·
  <a href="#core-capabilities">Core Capabilities</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#running-costs">Running Costs</a> ·
  <a href="docs/guide.md">Guide (ZH)</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">
  <img alt="Rovin on Windows and Android: Daily Highlights, Daily Brief, and Opportunities" src="docs/images/rovin.png" width="100%">
</p>

---

Thousands of articles, papers, and open-source releases land on the internet every day. Only a handful actually matter to what you are building, researching, or deciding right now.

**Rovin is an agent-driven personal intelligence and reading system.** Tell it what you are working on, what you care about, and which open questions deserve follow-up. It reads across your sources in the background, surfaces meaningful leads, cross-checks original reporting, and edits a calm, focused newspaper just for you.

**Discover what matters before you know what to search for.**

---

## Core Capabilities

### Beyond Subscriptions

Traditional RSS readers collect feeds and leave the reading to you. Rovin goes further by understanding how incoming information connects to your context.

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/radar-dark.svg">
          <img alt="Proactive Discovery" src="docs/images/icons/radar-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Proactive Discovery</strong><br>
      Surface leads from thousands of articles, papers, and releases related to your projects and research—without brittle keyword rules.
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg">
          <img alt="Deep Research" src="docs/images/icons/search-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Deep Research</strong><br>
      Cross-check original sources, link historical context, record counter-evidence, and schedule follow-ups on open questions.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/adapt-dark.svg">
          <img alt="Continuous Adaptation" src="docs/images/icons/adapt-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Continuous Adaptation</strong><br>
      Your agent discovers and manages feeds, updates your interest profile, audits missed items, and refines screening strategy.
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/host-dark.svg">
          <img alt="Full Ownership" src="docs/images/icons/host-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Full Ownership</strong><br>
      Self-hosted, bring your own keys (BYOK), native local agent support, and cross-device sync across Windows, Android, and Linux.
    </td>
  </tr>
</table>

> **Example:** Suppose you are tracking year-end deliveries from a data-center cooling supplier. A keyword feed only watches the supplier's name. Rovin spots a local utility notice delaying power to a new facility, links it to last month's contract award, flags the delivery risk for you, and schedules a follow-up check next week.

You don't have to maintain complex filter rules. Tell the agent what you're working on and let it handle the rest.

### Your Personal Editor

Rovin organizes information by depth of analysis across four distinct reading spaces:

| Space | Purpose | Best for |
| --- | --- | --- |
| **Highlights** | High-priority stories distilled from the day's stream | Your first 3 minutes of the day |
| **Daily Brief** | Agent-researched, cross-checked items linked to your context | Understanding the full picture and next steps |
| **Opportunities** | Technical shifts, research leads, and market changes with counter-evidence | Long-horizon tracking and decision making |
| **News Feed** | AI-screened candidates plus full-library browsing and search | Reading originals, searching by source, or auditing drops |

No brief is a dead end. Open the original article side by side, ask follow-up questions in the agent sidebar, add your own judgment, or tell it to re-check the story next week.

<p align="center">
  <img alt="Rovin Desktop: reading an article alongside the Research Agent sidebar" src="docs/images/desktop-chat.png" width="100%">
</p>

### A Newspaper That Evolves With You

Rovin's agent is not just a chat box—it has native tools to operate the entire system:

- **Manage sources** — Discover RSS/Atom feeds, connect public JSON endpoints, and disable noisy or duplicate feeds.
- **Calibrate screening** — Audit dropped items and refine screening criteria when important signals nearly slip through.
- **Maintain living context** — Keep your *About Me* profile and workdesk notes up to date so the paper adapts as your priorities change.

---

## How It Works

Rovin separates **high-throughput screening** from **deep research**, assigning each layer to the right class of model.

```mermaid
flowchart TD
    A["RSS / Atom / JSON / Local Import"] --> B["Collection & Event Deduplication"]
    B --> C["Local News Library (SQLite + FTS5)"]
    C --> D["Lightweight AI Screening & Translation"]
    D --> E["Research Agent (Deep Investigation & Editing)"]
    P["About Me / Interests / Active Radar"] --> D
    P --> E
    E --> F["Highlights"]
    E --> G["Daily Brief"]
    E --> H["Opportunities"]
    E --> I["Scheduled Follow-ups"]
    I --> E
    E -.-> J["Refine Sources & Screening Rules"]
    J -.-> B
    J -.-> D
```

- **Lightweight models** (e.g., Qwen Flash, DeepSeek Flash) process thousands of candidate stories per day for relevance filtering, priority grading, and title translation.
- **Research agents** (Codex, Claude Code, Cursor Agent, OpenCode) only inspect the small set of high-signal candidates, spending reasoning budget on verification, synthesis, and follow-up.

---

## Bring Your Own Agent

Rovin does not lock you into a single provider or require a separate AI subscription. Reuse the agent already installed on your host, or bring your own API keys:

| Agent / Model | Integration | Role |
| --- | --- | --- |
| **Codex** | Uses your logged-in local CLI on the host | Deep research, chat, and system management |
| **Claude Code** | Uses your logged-in local CLI on the host | Deep research, chat, and system management |
| **Cursor Agent** | Uses your logged-in local CLI on the host | Deep research, chat, and system management |
| **OpenCode** | Native agent runtime with any OpenAI-compatible API | Deep research and headless server setups |
| **Qwen / DeepSeek / OpenAI-compatible APIs** | Base URL + model + API key | Low-cost screening, translation, and lightweight research |

Screening and research models are configured independently. You can also skip model setup entirely and use Rovin as a clean, self-hosted RSS reader.

---

## Read Anywhere

**Research on desktop. Read on mobile.**

Rovin uses a clean **Host + Client** architecture. Every client connects to your chosen host and shares one news library, research notes, bookmarks, and chat history.

<p align="center">
  <img alt="Android dark mode: Daily Brief" src="docs/images/mobile-home-dark.png" width="38%">&nbsp;&nbsp;
  <img alt="Android dark mode: Screened News Feed" src="docs/images/mobile-news-dark.png" width="38%">
</p>

| Platform | Role | Notes |
| --- | --- | --- |
| **Windows 10/11 x64** | Desktop client + built-in local host | Ready out of the box; host stays available for mobile even after closing the window |
| **Android** | Standalone mobile client (light & dark themes) | Pair via QR code or connect over Tailscale |
| **Linux** | Always-on self-hosted background host | Ideal for home servers, NAS boxes, or cloud VMs |

Connect over LAN or **Tailscale** without exposing ports to the public internet.

---

## Running Costs

**Process thousands of stories a day for a couple of dollars a month.**

| Usage Profile | Estimated Monthly Model Cost (30 days) |
| --- | ---: |
| RSS collection & original reading only | **¥0 ($0)** |
| Qwen Flash screening 2,000 story groups/day | **~¥7–8 (~$1)** |
| Screening + 4 DeepSeek Flash research rounds/day | **~¥11–15 (~$1.5–2)** |

<sub>Estimated from Dec 2026 sample runs. Actual costs depend on model pricing, article length, research frequency, and prompt cache hit rate; excludes ad-hoc chat, translation, external search tools, and server hosting. See [cost breakdown](docs/cost.md).</sub>

- **Storage**: ~**437 MiB** for 90 days of titles & summaries at 2,000 articles/day.
- **Bandwidth**: ~**18 MB/day** for 20 feeds polled hourly.
- **Memory**: ~**43 MiB** peak Python host footprint during simulated screening (desktop UI and external agents separate).

The built-in **Activity** view breaks down token usage across screening, automatic research, and chat, and lets you inspect or stop background runs at any time.

<details>
<summary>View Activity & Usage Statistics on Windows and Android</summary>

<table>
  <tr>
    <td width="72%" valign="top"><img alt="Windows Activity & background tasks" src="docs/images/desktop-stats.png" width="100%"></td>
    <td width="28%" valign="top"><img alt="Android Activity & usage details" src="docs/images/mobile-stats.png" width="100%"></td>
  </tr>
</table>

</details>

---

## Your Data. Your Rules.

- **Self-hosted by default** — News, feeds, notes, bookmarks, and chats live on your host.
- **Bring your own keys** — Protected by Windows DPAPI on desktop and `0600` file permissions on Linux.
- **Privacy boundary for screening** — The screening model only sees candidate stories, prompts, and a separate short interest summary; your full *About Me* stays on the host for your research agent.
- **Explicit automation controls** — Automatic collection starts paused on fresh installs; every job can be paused or canceled anytime.
- **Works without AI** — Ships with [20 starter public feeds](core/tools/radar/sources.json) so you can start reading immediately.

See [Data & Privacy](docs/privacy.md) for full details.

---

## Quick Start

Current release: **v0.1.0 Beta** · Download from [GitHub Releases](https://github.com/artist123487654/Rovin/releases).

| Platform | Installation | Notes |
| --- | --- | --- |
| **Windows 10/11 x64** | Run `Rovin-0.1.0-beta-windows-x64-setup.exe` | Bundles Python and Electron—no external runtime needed |
| **Android** | Install `Rovin-0.1.0-beta-universal.apk` | Scan the pairing QR code from your Windows or Linux host |
| **Linux Host** | Run `bash install.sh --user` or `sudo bash install.sh` | Sets up runtime & service automatically ([install guide](docs/install.md#linux-主机)) |

After installing, open **Settings → Collection & Analysis** and turn on automatic collection to start reading. Enable screening and research models whenever you are ready.

### Let Your Agent Install It

Rovin ships a dedicated agent runbook in [AGENTS.md](AGENTS.md). Hand this prompt to any computer-using agent:

```text
Install Rovin for me.

Repository: https://github.com/artist123487654/Rovin

Read AGENTS.md in the repository root first, then install, start, and verify host connectivity
for this machine. If an older installation exists, preserve all existing subscriptions and data.
```

---

## Documentation

> Note: Detailed guides in `docs/` are currently maintained in Simplified Chinese.

- [Install, Upgrade & Backup](docs/install.md)
- [Configuration & Usage Guide](docs/guide.md)
- [Managing Sources (RSS, JSON, Local Import)](docs/sources.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Cost & Resource Breakdown](docs/cost.md)
- [Data & Privacy](docs/privacy.md)
- [Agent Install & Maintenance Runbook](AGENTS.md)
- [Architecture & Development](ARCHITECTURE.md)
- [Changelog](CHANGELOG.md)

---

## Philosophy

The internet has never lacked information. What is scarce is the ability to notice what actually matters to you.

Rovin turns information gathering from an endless manual chore into a quiet background research process.

**Let your agent read more, so you can read less.**

---

## License

Rovin is open source under the [MIT License](LICENSE). Third-party notices are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

<p align="center">
  <strong>Rovin</strong><br>
  <em>Less noise. More discovery.</em>
</p>
