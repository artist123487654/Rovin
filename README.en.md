<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="240">
</p>

<h3 align="center">A private newspaper, edited for you every day.</h3>

<p align="center">
  <strong>Personal · Proactive · Self-hosted</strong>
</p>

<p align="center">
  <a href="https://github.com/artist123487654/Rovin/releases"><img alt="Release" src="https://img.shields.io/github/v/release/artist123487654/Rovin?include_prereleases&style=flat-square&label=release&color=111111&labelColor=555555"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-111111?style=flat-square&labelColor=555555"></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%20%7C%20Android%20%7C%20Linux-111111?style=flat-square&labelColor=555555">
  <a href="https://github.com/artist123487654/Rovin/stargazers"><img alt="GitHub Stars" src="https://img.shields.io/github/stars/artist123487654/Rovin?style=flat-square&color=111111&labelColor=555555"></a>
</p>

<p align="center">
  <a href="https://artist123487654.github.io/Rovin/en/">Website</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#core-capabilities">Core Capabilities</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#running-costs">Running Costs</a> ·
  <a href="docs/guide.en.md">Guide</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">
  <img alt="Rovin on Windows and Android showing the same daily brief" src="docs/images/rovin-en.png" width="100%"><br>
  <sub>Windows and Android. All screenshots use sample data.</sub>
</p>

---

Would you look at an IDE for lawyers while building a document editor? Rovin’s developer hadn’t thought to. The agent spotted one in the feeds and pointed out technical ideas worth exploring for the editor.

**Rovin is a self-hosted AI RSS reader with a personal research agent.** Describe your project and news filtering preferences in plain language. Once you enable automation, Rovin screens your feeds for relevant news, papers and open-source releases. The agent checks original sources, prepares a personalized daily briefing and can schedule follow-ups on open questions.

**Discover what matters before you know what to search for.**

---

## Core Capabilities

### Beyond Subscriptions

Host Rovin on Windows or Linux and read the same newspaper on Windows and Android. You can also read the original RSS articles without configuring a model.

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

> Following a chipmaker? Ask the agent to watch for changes in cloud providers’ spending plans and chip packaging capacity, record evidence for and against your assumptions, and check again before the next earnings report.

[See Rovin in use](docs/use-cases.en.md) · How one test run turned 119 articles into three highlights and two leads.

### Your Personal Editor

Rovin organizes information by depth of analysis across four distinct reading spaces:

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <strong>Highlights</strong><br>
      High-priority stories distilled from the day's stream—catch up on what matters in 3 minutes.
    </td>
    <td width="50%" valign="top">
      <strong>Daily Brief</strong><br>
      Agent-researched, cross-checked items linked to your context, complete with sources and reasoning.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Opportunities</strong><br>
      Technical shifts, research leads, and market changes tracked alongside counter-evidence and next questions.
    </td>
    <td width="50%" valign="top">
      <strong>News Feed</strong><br>
      AI-screened candidates with instant switching to the full library, search, and dropped-item audits.
    </td>
  </tr>
</table>

No brief is a dead end. Open the original article side by side, ask follow-up questions in the agent sidebar, add your own judgment, or tell it to re-check the story next week.

<p align="center">
  <img alt="Asking Rovin to recheck two package mirrors in the morning" src="docs/images/desktop-chat-en.png" width="100%">
</p>

### A Newspaper That Evolves With You

Rovin's agent is not just a chat box—it has native tools to operate the entire system:

- **Manage sources** — Discover RSS/Atom feeds, connect public JSON endpoints, and disable noisy or duplicate feeds.
- **Calibrate screening** — Audit dropped items and refine screening criteria when important signals nearly slip through.
- **Maintain living context** — Keep your *About Me* profile and workdesk notes up to date so the paper adapts as your priorities change.

---

## How It Works

Rovin separates **high-throughput screening** from **deep research**, assigning each layer to the right class of model.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-en-dark.svg">
    <img alt="Rovin System Architecture: Sources, Ingestion, Screening, Research Agent, Edition and Autonomous Loop" src="docs/images/architecture-en-light.svg" width="100%">
  </picture>
</p>

- **Lightweight models** (e.g., Qwen Flash, DeepSeek Flash) process thousands of candidate stories per day for relevance filtering, priority grading, and title translation.
- **Research agents** (Codex, Claude Code, Cursor Agent, OpenCode) investigate the shortlist, check sources, write the briefing and plan follow-ups. They can also review articles the first pass dropped.

---

## Bring Your Own Agent

Rovin does not lock you into a single provider or require a separate AI subscription. Reuse the agent already installed on your host, or bring your own API keys:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/agents-en-dark.svg">
    <img alt="Bring Your Own Agent: Local CLI, OpenCode custom API, and lightweight screening models" src="docs/images/agents-en-light.svg" width="100%">
  </picture>
</p>

Screening and research models are configured independently. You can also skip model setup entirely and use Rovin as a clean, self-hosted RSS reader.

---

## Read Anywhere

**Research on desktop. Read on mobile.**

Rovin uses a clean **Host + Client** architecture. Every client connects to your chosen host and shares one news library, research notes, bookmarks, and chat history.

<p align="center">
  <img alt="Android dark mode: Daily Brief" src="docs/images/mobile-home-dark-en.png" width="38%">&nbsp;&nbsp;
  <img alt="Android dark mode: Screened News Feed" src="docs/images/mobile-news-dark-en.png" width="38%">
</p>

<table width="100%">
  <tr>
    <td width="33%" valign="top">
      <strong>Windows 10/11 x64</strong><br>
      Desktop client and built-in host. The host stays available to your phone after you close the window.
    </td>
    <td width="33%" valign="top">
      <strong>Android</strong><br>
      Mobile client. Connect to a running Windows or Linux host via Tailscale, a QR invite or manual HTTPS setup.
    </td>
    <td width="33%" valign="top">
      <strong>Linux Host</strong><br>
      Always-on self-hosted background service. Ideal for home servers, NAS boxes, or cloud VMs.
    </td>
  </tr>
</table>

Connect over LAN or **Tailscale** without exposing ports to the public internet.

---

## Running Costs

**Reading RSS feeds requires no paid model.** In our sample, screening 2,000 story groups a day with Qwen Flash cost about **$1 a month**. Adding four DeepSeek Flash research runs a day brought the estimated total to **$1.50–$2.00 a month**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/cost-en-dark.svg">
    <img alt="Estimated monthly model costs in USD, plus storage, bandwidth and host memory" src="docs/images/cost-en-light.svg" width="100%">
  </picture>
</p>

<sub>USD estimates for 30 days based on December 2026 samples. Your provider’s rates, article length and cache hits affect the total. Extra chat, on-demand translation, external search and hosting are excluded. <a href="docs/faq.en.md#2-running-costs-and-resource-footprint">See the cost breakdown</a>.</sub>

The built-in **Activity** view breaks down token usage across screening, automatic research, and chat, and lets you inspect or stop background runs at any time.

<details>
<summary>View Activity & Usage Statistics on Windows and Android</summary>

<table>
  <tr>
    <td width="72%" valign="top"><img alt="Windows Activity & background tasks" src="docs/images/desktop-stats-en.png" width="100%"></td>
    <td width="28%" valign="top"><img alt="Android Activity & usage details" src="docs/images/mobile-stats-en.png" width="100%"></td>
  </tr>
</table>

</details>

---

## Your Data. Your Rules.

Rovin stores your library on your own host. If you use cloud models, they receive the content needed for their tasks.

- **Self-hosted by default** — News, feeds, notes, bookmarks, and chats live on your host.
- **Bring your own keys** — Protected by Windows DPAPI on desktop and `0600` file permissions on Linux.
- **Separate contexts** — Screening uses candidate stories, prompts and a short interest summary. The research provider may also receive your *About Me* profile and notes.
- **Explicit automation controls** — Automatic collection starts paused on fresh installs; every job can be paused or canceled anytime.
- **Works without AI** — Ships with [20 starter public feeds](core/tools/radar/sources.json) so you can start reading immediately.

See [Data & Privacy](docs/privacy.en.md) for full details.

---

## Quick Start

Download the beta installers and checksums from [GitHub Releases](https://github.com/artist123487654/Rovin/releases). The examples below use **v0.1.4-beta**.

<table width="100%">
  <tr>
    <td width="33%" valign="top">
      <strong>Windows 10/11 x64</strong><br>
      Run <code>Rovin-0.1.4-beta-windows-x64-setup.exe</code>. Bundles Python and Electron—no external runtime needed.
    </td>
    <td width="33%" valign="top">
      <strong>Android</strong><br>
      Install <code>Rovin-0.1.4-beta-universal.apk</code> and enter the hostname or IP of a direct host on your Tailscale account. QR invites and HTTPS with a token also work.
    </td>
    <td width="33%" valign="top">
      <strong>Linux Host</strong><br>
      Try <code>bash install.sh --user --source "$PWD"</code> from the repo root. See the <a href="docs/install.en.md#linux-host">install guide</a> for service and remote access options.
    </td>
  </tr>
</table>

### Your first edition

Windows and Android start in the device language, with English as the fallback. You can change it in Settings, or tap the globe on the Android connection screen. To get new screening results and scheduled research in English, check **Host content language** under **Models** on Windows or **Model Settings** on Android. This setting applies to everyone connected to that host.

1. **Choose your models.** Set up a screening model and a research agent in Settings. Skip this if you only want to read the original articles.
2. **Start collecting.** Under **Settings → Schedule → Collection & Analysis**, enable **Automatic collection and screening**. Without a model, read the originals under **News Feed → All**. Set how often to fetch and analyze stories and how long to keep them.
3. **Tell Rovin what you’re working on.** Try this in chat and review the proposed changes.

> I’m building an offline voice notes app. Add that project to About Me and put on-device speech recognition and Android battery use in my screening interests. Update the screening prompt to favor open-source projects with real device benchmarks and give paper abstracts lower priority.

You can also edit `workspace/docs/ME.md` (About Me), `screening-profile.md` (interests), and `TRIAGE_PROMPT.md` (screening rules) in the connected host’s data directory. Changes to interests and rules take effect on the next screening run. [User guide](docs/guide.en.md)

### Let Your Agent Install It

Rovin ships a dedicated agent runbook in [AGENTS.en.md](AGENTS.en.md). Hand this prompt to any computer-using agent:

```text
Install Rovin for me.

Repository: https://github.com/artist123487654/Rovin

Read AGENTS.en.md (or AGENTS.md) in the repository root first, then install, start, and verify host connectivity
for this machine. If an older installation exists, preserve all existing subscriptions and data.
```

---

## Documentation

- [Install, Upgrade & Backup](docs/install.en.md) · [Usage, Sources & CLI Guide](docs/guide.en.md) · [FAQ, Troubleshooting & Costs](docs/faq.en.md)
- [Data & Privacy](docs/privacy.en.md) · [Agent Runbook](AGENTS.en.md) · [Architecture](docs/architecture.en.md) · [Changelog](docs/changelog.en.md)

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
