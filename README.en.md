<h1 align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="224">
</h1>

<h3 align="center">A private newspaper, edited for you every day.</h3>

<p align="center"><em>Personal. Proactive. Self-hosted.</em></p>

**Discover things that matter to you before you know what to search for.**

Rovin gives you a research agent that edits your own daily paper. Tell it what you're building, where you're stuck, and which questions you want to keep open. It reads news, papers, and open-source release notes with those questions in mind, checks the sources, and writes up the few things worth your time.

<p align="center">
  Windows · Android · Linux Host · <a href="LICENSE">MIT</a> &nbsp; / &nbsp;
  <a href="#get-started">Get started</a> · <a href="#running-costs">Running costs</a> · <a href="README.md">简体中文</a>
</p>

<p align="center">
  <img alt="One edition of Rovin on Windows and Android, with highlights, a daily brief, and a research lead" src="docs/images/rovin.png" width="100%">
</p>

## Why Rovin?

Search starts with a query. A feed starts with a source you know. Sometimes the person who solved your problem works in a field you've never thought to follow.

Say you're building a media library for designers. To preview a single image, they have to download a multi-gigabyte ZIP archive from the office NAS. You mention it to your agent and get back to work.

A few days later, you might find this in your morning paper.

> **Daily Brief · An open-source comic reader might solve your preview problem**
>
> This reader can now open a comic on a remote server and download just the page you're reading. I checked the code. It reads the directory at the end of the ZIP file, then fetches the bytes for a single image.
>
> Your designers use ZIP files too. I'd check whether the office NAS can serve a byte range. If it can, you could show a preview without downloading the whole archive.

You probably wouldn't subscribe to a comic reader's release notes. You'd want to see that code.

## Your personal editor

Imagine you're researching a stock. The company supplies liquid cooling equipment to data centers, and you're tracking a large order due by year-end. The most useful news this week comes from a local utility. It never mentions the company.

> **Opportunities · A power delay at the new data center puts December deliveries in question**
>
> The utility moved the power connection for Phase 2 to January. I went back to last month's contract award. The supplier won work on both phases.
>
> Phase 1 is still on schedule. The missing piece is which phase gets the December shipment. I'll check the customer's construction updates and the supplier's announcements again next week.

<sub>Both excerpts are fictional examples of what a research brief can look like.</sub>

Write about your projects and open questions in *About Me*, or tell the agent in a conversation. Rovin groups reports about the same event and screens them against your interests. With automatic research enabled, your agent can pick up a lead, look up earlier coverage, and check the original sources.

New findings go into the *Daily Brief*. In *Opportunities*, the agent can keep a longer-running idea alongside the evidence against it and what would settle the question. Open the sources and pick up the conversation whenever you like.

<p align="center">
  <img alt="Checking sources side by side and scheduling a follow-up in the Windows app" src="docs/images/desktop-chat.png" width="100%">
</p>

## Built to evolve

If that utility notice nearly slipped through, your agent can change how it works next time.

- **Find a better source.** Discover the local utility's feed, sample it, and subscribe if it covers the right projects. The agent can also connect public JSON feeds and retire sources that mostly repeat other coverage.
- **Look at what got filtered out.** If screening by company name missed the customer's construction updates, the agent can revise its instructions to include project names, customers, and delivery milestones.
- **Come back when the evidence changes.** The agent can leave research notes, schedule a one-off or recurring check, and update its assessment with an explanation of what changed.

You can edit those notes and subscriptions yourself, or just say, “We've shipped this project. From now on, only flag compatibility issues.”

<details>
<summary>See the daily brief and news feed on Android</summary>

<p align="center">
  <img alt="Expanded daily brief on Android in dark mode" src="docs/images/mobile-home-dark.png" width="38%">
  <img alt="Android news feed in dark mode" src="docs/images/mobile-news-dark.png" width="38%">
</p>

</details>

## Make it yours

**Run your own host.** The Windows app includes one. You can also run Rovin on an always-on Linux server. Connect your Android phone to the running host to share the same articles, notes, and conversations.

**Bring your own models.** Use an inexpensive model for screening and translation. For research and chat, connect an existing Codex, Claude Code, Cursor Agent, or OpenCode login on the host, or bring your own API key through OpenCode.

**Choose what you share.** The screening model receives candidate stories, instructions, and a separate summary of your interests. Your full *About Me* profile stays on the host. A cloud provider may receive notes or conversations your research agent reads. [How Rovin handles data](docs/privacy.md)

## Get started

[0.1.0 Beta · Windows x64 installer and universal Android APK](https://github.com/artist123487654/Rovin/releases) · [Linux host](docs/install.md#linux-主机) · [Install with an agent](AGENTS.md)

Rovin includes [20 public feeds](core/tools/radar/sources.json). Automatic collection is off by default. [Enable collection](docs/guide.md#只读原文) to read the originals without a model key. For a personal brief, [connect a model and research agent](docs/guide.md#模型与偏好).

<details>
<summary>Copy this request to an agent with access to your device</summary>

```text
Install Rovin from https://github.com/artist123487654/Rovin
Read AGENTS.md in the repository root first. Keep my existing feeds and data.
Launch the app and check the host connection.
```

</details>

## Running costs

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

## Documentation

[Installation, upgrades and backups](docs/install.md) · [Models and preferences](docs/guide.md#模型与偏好) · [Connect a phone](docs/guide.md#连接设备) · [Sources](docs/sources.md) · [Scheduled research](docs/guide.md#自动任务)

[Privacy](docs/privacy.md) · [Troubleshooting](docs/troubleshooting.md) · [Development](ARCHITECTURE.md) · [Changelog](CHANGELOG.md)

---

<sub>Most guides are in Chinese. Screenshots show the Windows and Android apps with sample data. Both support English and Simplified Chinese. · <a href="LICENSE">MIT License</a> · <a href="THIRD_PARTY.md">Third-party notices</a></sub>
