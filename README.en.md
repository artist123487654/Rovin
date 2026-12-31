<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="210">
</p>

<h3 align="center">A personal newspaper you edit with your agent</h3>

<p align="center">
  <a href="#download-and-install">Download</a> ·
  <a href="#ask-your-agent-to-install-rovin">Install with an agent</a> ·
  <a href="#costs-and-resources">Costs</a> ·
  <a href="#data-and-privacy">Privacy</a> ·
  <a href="README.md">简体中文</a>
</p>

Rovin collects news from your feeds on your own computer and groups stories about the same event. Read the originals, or ask an agent to pick out changes that matter to you, write a daily brief, and follow up on open questions.

<p align="center">
  <img alt="The same Highlights page on Windows and Android" src="docs/images/rovin.png" width="100%">
</p>

**You can read the original articles without a model key.** The Windows app includes a host. Connect your Android phone to that computer to read the same edition on both devices.

## Download and install

Find **0.1.0 Beta** on [GitHub Releases](https://github.com/artist123487654/Rovin/releases) and choose the package for your device.

| Device | What to install |
| --- | --- |
| Windows 10/11 x64 | Run `Rovin-0.1.0-beta-windows-x64-setup.exe`. You can skip installing Python and Node.js separately. |
| Android | Install `Rovin-0.1.0-beta-universal.apk` and [connect to a running host](docs/guide.md#连接设备). |
| Linux | For round-the-clock collection, [run the host on an always-on server](docs/install.md#linux-主机). |

The Windows installer is unsigned, so Windows may show an unknown publisher prompt. You can [verify either download](docs/install.md#下载安装包) against `Installers-SHA256.txt` from the same release.

### Ask your agent to install Rovin

Copy this request into an agent that can operate your device. [AGENTS.md](AGENTS.md) points it to the relevant installation and verification steps.

```text
Please install Rovin from https://github.com/artist123487654/Rovin
Read AGENTS.md in the repository root first. Check for an existing installation
and keep my subscriptions and data. Choose the right package for this device,
launch it, and check the connection. I'll set up models and automatic collection later.
```

### Read your first article

Rovin starts with [20 public feeds](core/tools/radar/sources.json). Automatic collection is off by default. You can switch to English in Settings. Under **Settings → Collection & Analysis**, turn on **Automatic collection and screening**. After the first fetch, open **News Feed → All**. If you haven't set up a screening model, Rovin just collects articles.

To read on your phone, set up Tailscale on both devices. On your computer, open **Connect Other Devices** in the host settings, create an invitation, and scan it with your phone. The host keeps running when you close the window. Your phone loses the connection if the computer sleeps or shuts down.

## Follow a story

Suppose your build failed last night. This morning, three of your feeds report an outage at the same package registry. Open the coverage and ask your agent to check the timing.

> Which mirror was affected between 10 and 11 last night? Check the official status page. Tomorrow at 9 a.m., see if the team has posted a postmortem.

<p align="center">
  <img alt="Asking a follow-up question about an article in the Windows sidebar" src="docs/images/desktop-chat.png" width="100%">
</p>

- **Describe your interests.** In *About Me*, tell your agent what you're working on and what to skip. For example, “I maintain a Python tool. Flag changes that could break support for older versions.”
- **Choose your models.** Screening and translation share a model. For research, briefs, and chat, connect a local agent you're signed in to or use an API through OpenCode. [Set up models and preferences](docs/guide.md#模型与偏好)
- **Go back to the sources.** Your agent publishes stories and briefs in *Highlights*. Search the full library to see what it skipped, or [add your own RSS, Atom, and JSON sources](docs/sources.md).

<details>
<summary>See the daily brief and news feed on Android</summary>

<p align="center">
  <img alt="Expanded daily brief on Android in dark mode" src="docs/images/mobile-home-dark.png" width="38%">
  <img alt="Android news feed in dark mode" src="docs/images/mobile-news-dark.png" width="38%">
</p>

</details>

## Costs and resources

| Daily use | Estimated model cost for 30 days (CNY) |
| --- | ---: |
| Collect RSS feeds and read the originals | ¥0 |
| Screen 2,000 story groups with Qwen Flash | About ¥7–8 |
| Add four rounds of research with DeepSeek Flash | About ¥11–15 total |

Several articles about one event can form a single group. These estimates use a small sample from December 2026. Costs vary with the model, article length, and cache hit rate. Chat, translation, search tools, and server rental are extra. [See the calculations](docs/cost.md)

- **Storage.** At 2,000 articles a day, 90 days of titles and summaries take about 437 MiB. Full text, conversations, and backups take additional space.
- **Bandwidth.** Polling 20 feeds hourly would use about 18 MB a day if each fetch returned the full feed at the sizes we sampled.
- **Memory.** The Python process peaked at about 43 MiB in a simulated screening test. The desktop app, browser, and research agent use additional memory.

<details>
<summary>See model usage and background tasks in Activity</summary>

Activity shows separate usage totals for screening, automatic research, and chat. On Windows, you can also inspect and stop running background tasks.

<table>
  <tr>
    <td width="72%" valign="top"><img alt="Activity and recent background tasks on Windows" src="docs/images/desktop-stats.png" width="100%"></td>
    <td width="28%" valign="top"><img alt="Usage breakdown on Android" src="docs/images/mobile-stats.png" width="100%"></td>
  </tr>
</table>

</details>

## Data and privacy

Your host stores your subscriptions, articles, notes, and conversations. **Screening sends candidate stories, instructions, and a separate summary of your interests to the screening model.** Your research agent can read *About Me* and your notes as needed. If it uses a cloud model, the provider may receive that context.

Turning off automatic collection and screening pauses scheduled fetching, screening, and automatic news analysis. Follow-ups you scheduled separately keep running until you [pause or cancel them](docs/guide.md#自动任务).

Most guides are in Chinese. [Data handling](docs/privacy.md) · [Upgrades and backups](docs/install.md#升级与迁移) · [Troubleshooting](docs/troubleshooting.md) · [Development](ARCHITECTURE.md) · [Changelog](CHANGELOG.md)

---

<sub>Screenshots show the Windows and Android apps with sample data. Both support English and Simplified Chinese. · <a href="LICENSE">MIT License</a> · <a href="THIRD_PARTY.md">Third-party notices</a></sub>
