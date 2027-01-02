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

While I was building a document editor, Rovin spotted an IDE for lawyers in my feeds and suggested a few technical ideas I could borrow. I’d never thought to look at legal software.

**Rovin is a self-hosted AI RSS reader with a personal research agent.** Describe what you want to read and turn on automatic collection and screening. A model picks out stories from your feeds. The agent can then check the originals, write a briefing around your project and revisit a question on a schedule.

**I built Rovin to find things I wouldn’t have thought to search for.**

---

## Core Capabilities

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
      Describe your interests in plain language to surface relevant articles, papers and open-source releases from your feeds.
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg">
          <img alt="Deep Research" src="docs/images/icons/search-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Deep Research</strong><br>
      Ask the agent to compare reports with earlier notes and flag conflicting evidence or open questions.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/adapt-dark.svg">
          <img alt="" src="docs/images/icons/adapt-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Adjustable Filters</strong><br>
      Show the agent a story it missed and ask it to adjust your feeds or screening rules.
    </td>
    <td width="50%" valign="top">
      <p>
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/host-dark.svg">
          <img alt="" src="docs/images/icons/host-light.svg" width="24" height="24">
        </picture>
      </p>
      <strong>Model Choice</strong><br>
      Bring your own API key for screening. For research, use an agent on your host or a model API through OpenCode.
    </td>
  </tr>
</table>

> Following a chipmaker? Ask the agent to watch for changes in cloud providers’ spending plans and chip packaging capacity, record evidence for and against your assumptions, and check again before the next earnings report.

[See Rovin in use](docs/use-cases.en.md) · How one test run turned 119 articles into three highlights and two leads.

### Your Personal Editor

Start with the highlights, then open the brief or the original story for more context.

<table width="100%">
  <tr>
    <td width="50%" valign="top">
      <strong>Highlights</strong><br>
      Skim the stories the agent picked for this edition.
    </td>
    <td width="50%" valign="top">
      <strong>Daily Brief</strong><br>
      See why a story might matter to your project and follow the links back to the sources.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>Opportunities</strong><br>
      Keep track of promising ideas, market shifts and questions worth another look.
    </td>
    <td width="50%" valign="top">
      <strong>News Feed</strong><br>
      Browse the shortlist or switch to the full library to see what the first pass skipped.
    </td>
  </tr>
</table>

On desktop, ask the agent questions in the sidebar as you read, or ask it to check the story again next week.

<p align="center">
  <img alt="Asking Rovin to recheck two package mirrors in the morning" src="docs/images/desktop-chat-en.png" width="100%">
</p>

### Adjust Your Feeds and Preferences in Chat

As your interests change, you can update your setup in chat. Rovin prompts you to confirm actions that need approval.

- **Manage sources** — Discover RSS/Atom feeds, connect public JSON endpoints, and disable noisy or duplicate feeds.
- **Review missed stories** — Check what the model skipped and adjust the rules for the next round.
- **Update your project notes** — Record what you’re working on in *About Me* and keep research notes and open questions on the workdesk.

---

## How It Works

Screening and research run in two stages. You can choose a different model for each.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-en-dark.svg">
    <img alt="Rovin System Architecture: Sources, Ingestion, Screening, Research Agent, Edition and Follow-ups" src="docs/images/architecture-en-light.svg" width="100%">
  </picture>
</p>

- **A screening model** such as Qwen Flash filters stories by relevance, assigns priorities and can translate headlines.
- **A research agent** can open the original articles, consult earlier notes, write a brief and review stories the first pass dropped.

---

## Bring Your Own Agent

For research, use Codex, Claude Code or Cursor Agent already signed in on the host, or connect a model API through OpenCode.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/agents-en-dark.svg">
    <img alt="Bring Your Own Agent: Local CLI, OpenCode custom API, and lightweight screening models" src="docs/images/agents-en-light.svg" width="100%">
  </picture>
</p>

To read RSS without AI, skip model setup, enable collection and open **News Feed → All**.

---

## Read Anywhere

**Research on desktop. Read on mobile.**

Run the host on Windows or Linux. Connect your desktop and phone to the same host to access the same library, bookmarks and conversations.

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
      Run a background service on a home server or VM to collect feeds and research stories on a schedule.
    </td>
  </tr>
</table>

Connect over LAN or **Tailscale** without exposing ports to the public internet.

---

## Running Costs

**Reading RSS feeds without AI has no model costs.** We estimate **$1.50–$2.00 for 30 days** of screening 2,000 story groups a day with Qwen Flash and running four research sessions a day with DeepSeek Flash.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/cost-en-dark.svg">
    <img alt="Estimated monthly model costs in USD, plus storage, bandwidth and host memory" src="docs/images/cost-en-light.svg" width="100%">
  </picture>
</p>

<sub>USD estimates for 30 days based on December 2026 samples. Your provider’s rates, article length and cache hits affect the total. Extra chat, on-demand translation, external search and hosting are excluded. <a href="docs/faq.en.md#2-running-costs-and-resource-footprint">See the cost breakdown</a>.</sub>

The **Activity** view shows recent background runs and breaks down token usage by screening, scheduled research and chat.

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
- **Automatic collection** — Fresh installs start with collection paused. Scheduled follow-ups run independently of the news collection schedule.
- **Starter feeds** — Enable collection to read articles from [20 public feeds](core/tools/radar/sources.json) without setting up a model.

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

If your agent can operate this computer, ask it to follow the [installation runbook](AGENTS.en.md). Here’s a sample prompt.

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

When I open Rovin in the morning, I want to see a few stories that matter to the work in front of me. Every now and then, I hope one surprises me the way that IDE for lawyers did.

---

## License

Rovin is open source under the [MIT License](LICENSE). Third-party notices are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

<p align="center">
  <strong>Rovin</strong><br>
  <em>Less noise. More discovery.</em>
</p>
