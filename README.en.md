<p align="center">
  <img alt="Rovin" src="docs/images/masthead.svg" width="196">
</p>

<p align="center"><strong>A personal newspaper you edit with your agent.</strong></p>

<p align="center">
  <a href="#get-started">Get started</a>　·　<a href="https://github.com/artist123487654/Rovin/releases">Releases</a>　·　<a href="README.md">简体中文</a>
</p>

![The same edition on Windows and Android, shown in Chinese](docs/images/rovin.png)

Imagine you maintain a search engine for research papers. Two outlets report an outage at a publisher. One says three days. The other says five.

**What happened to last night's sync?**

Rovin can compare the dates, check the original statement and explain what to watch for. When we tested this example, the agent recommended keeping the last successful snapshot so a failed fetch wouldn't look like a paper had been withdrawn. It also noted which endpoints it hadn't been able to verify.

Open the reporting, ask a follow-up with the sources attached, or ask the agent to check back tomorrow.

## Start with something you care about

> I maintain a Python package. Watch for changes to packaging and dependency tools that might break existing builds. Skip recruiting and promotions.

**Edit what Rovin knows.** Write in About Me or tell your agent what changed. Your profile is a Markdown document on your host. The screening model gets a separate interest summary. Your chat model can see the context your agent reads.

**Find new voices.** The agent can inspect a site, sample its RSS or Atom feed and add a subscription. It can also map a public JSON endpoint or write a small collector.

**Read at your own pace.** Your host collects, groups and screens articles. Browse the full feed, open several stories on Windows or catch up on your phone. The decision to investigate or publish a brief belongs to the agent.

## Get started

For Windows, install Git, Python 3.11+ with SQLite FTS5, Node.js 24+ and npm. Run the following commands from PowerShell.

```powershell
git clone https://github.com/artist123487654/Rovin.git
cd Rovin
powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1 -Action install -Source .
```

Open `%LOCALAPPDATA%\Rovin\app\start.cmd`. Choose English in Settings. Interface language is local to each device. Articles and messages stay in their original language.

You can browse collected articles before connecting a model. API chat requires OpenCode on the host. Alternatively, use a supported CLI with its own login. Screening uses a separate model ID. Check provider pricing before enabling scheduled runs.

The host can also run on Linux. Only connect trusted devices and use a dedicated, unprivileged account. The agent operates with the permissions of its host account and native tools.

## Further reading

The detailed guides are in Chinese. See [installation and backups](docs/install.md), [connecting devices](docs/guide.md), [adding sources](docs/sources.md), [scheduling](docs/runtime.md), [operating costs](docs/cost.md) and [architecture](ARCHITECTURE.md).

[MIT License](LICENSE)
