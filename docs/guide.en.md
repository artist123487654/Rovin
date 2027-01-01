# Usage, Sources & CLI Guide

> [简体中文](guide.md)

Fresh installs keep automatic collection paused by default. Enable each layer whenever you are ready:

### Language and region

- Device language controls menus and alerts. On Android, tap the globe on the connection screen to change it before pairing. On Windows, open Settings with the gear icon.
- Open **Settings → Models → Host content language** on Windows or **Settings → Model Settings** on Android. Choose English or Simplified Chinese for new screening results, scheduled research and the default article translation. Check the host name first. Changes apply across devices. Chat follows the language of your question unless you ask otherwise.
- For a new headless host, set `ROVIN_CONTENT_LANGUAGE=en` or `zh` before the first initialization. Existing installations keep Chinese until changed explicitly. Update the host to 0.1.4 or later to use this setting. Custom prompts and old briefings stay as written.
- Use the translation control on an article to request a translation with the screening model. Changing the interface does not start a paid task. Older translations without a verifiable source may require a manual retry.
- Starter feeds include multiple languages. Choose sources to suit your interests. Check the API region against your key, especially for Qwen. Use a custom endpoint if needed. Daily editions use UTC+8.

---

## 1. Four-Step Setup

1. **Read originals only ($0)**
   - Ships with 20 starter public feeds. Open **Settings → Schedule → Collection & Analysis** and turn on **Automatic collection and screening** (with no screening model set, it only fetches originals). Browse in **News Feed → All**.
2. **Enable AI screening & translation**
   - In **Settings → Models**, enter your screening model's Base URL, model name, and API key (Qwen Flash or DeepSeek Flash recommended).
   - Add a short **screening interest summary** (`screening-profile.md`, kept separate from private notes).
3. **Connect a Research Agent & *About Me***
   - In **Settings → Models**, select a logged-in local CLI (**Codex / Claude Code / Cursor Agent**) or configure an API key via **OpenCode**.
   - Click the bird icon to edit **About Me** (`workspace/docs/ME.md`) with your projects and open questions—or just tell the agent in chat.
   - The connected host stores screening rules in `TRIAGE_PROMPT.md` and interests in `screening-profile.md`. Ask in chat to edit them or change the files directly. Blank interests use general criteria. The settings header identifies the host that receives changes.
4. **Connect Android**
   - Enable direct access on the host and enter its Tailscale IPv4 address or MagicDNS name on the phone. Use the same personal account on both devices. The default port is `8787`. Use `:18787` for the Windows installer.
   - In chat, use **Command approval** to review operations on the connected host. Approve once or decline in the dialog. A text reply does not authorize a command.
   - QR and pasted invites require Tailscale HTTPS (https://*.ts.net) and both devices on the same Tailscale network.
   - On Windows, open **Settings → Hosts → Connect another device** to generate a QR code (on Linux, run `yourradar-pair`). Scan on Android within 5 minutes (one-time invite).
   - For other hosts, choose **Manual connection** and enter a trusted HTTPS URL and access token.

---

## 2. Managing Sources (RSS / JSON / Local Import)

In daily use, simply ask the agent (e.g., *"Subscribe to this blog's RSS"*). For exact CLI control (see Section 4 for environment setup):

On the first successful fetch, Rovin keeps articles published in the past 24 hours, plus up to 60 distinct undated items in feed order. A preview may show a larger count. Rovin remembers which items it skipped. Later fetches can catch up after downtime without a rolling 24-hour cutoff or a 60-item cap.

On HTTP 429, Rovin respects the feed’s retry time. Otherwise it waits five minutes and doubles the delay on repeated 429s, up to six hours. Other feeds continue normally. Even `--force` respects the cooldown. Check `radar sources --failing-only` for retry times. Manually disabled feeds stay disabled until you re-enable them.

### Subscribe to RSS / Atom
```text
radar sources --match example.org                                     # 1. Check duplicates
radar source discover https://example.org                             # 2. Discover feed URL (optional)
radar source test https://example.org/feed.xml                        # 3. Preview feed
radar source add https://example.org/feed.xml --name "Project News"   # 4. Add subscription
radar fetch --source SOURCE_ID --force                                # 5. Fetch immediately (optional)
```
Maintenance: `radar source update ID --name "New Name"` · `radar source disable ID` · `radar source enable ID` · `radar source restore` (revert to previous `sources.json`).

### Subscribe to a Public JSON Endpoint
Create a UTF-8 `map.json` (`title` and `url` required; omit `items` if the top level is already an array):
```json
{"items": "data.posts", "title": "headline", "url": "link", "id": "id"}
```
```text
radar source test https://api.example.org/posts --json-map map.json
radar source add https://api.example.org/posts --json-map map.json --name "Announcements"
```

### Import Local Articles (Custom Scripts)
Output a UTF-8 JSON array (max 5 MiB; `--file -` reads stdin):
```json
[{"title": "Release 1.0", "url": "https://example.org/1", "id": "rel-1", "summary": "Offline support"}]
```
```text
radar import --source custom-demo --name "Local Feed" --file items.json --dry-run
radar import --source custom-demo --name "Local Feed" --file items.json --json
```
> Local imports do not create recurring subscriptions (`radar sources` won't list them). Inspect with `radar latest --source custom-demo`.

---

## 3. Automation & Scheduled Follow-ups

Rovin runs two kinds of background automation:
- **News automation (Fetch → Screen → Deep Research)**: Controlled in **Settings → Schedule → Collection & Analysis**, supporting candidate-triggered or fixed-interval research (system schedule `id=-1`).
- **Standalone follow-ups**: Ask the agent in chat (e.g., *"Check this again in 3 days"*). Standalone schedules continue running even when news automation is paused.

Monitor token usage and inspect or stop active runs anytime in **Activity**.

---

## 4. CLI Quick Reference (Power Users & Agents)

Set `YOURRADAR_HOME` to the target host's data directory, then invoke `radar` / `runtime` from `<data-dir>/workspace/bin/` (or `python rovin.py radar|runtime` from source root):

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

| Action | Command |
| --- | --- |
| Pause / resume news automation | `radar triage-config --pause` / `--resume` |
| Set fetch interval (minutes) | `radar triage-config --set-fetch-interval 60` |
| Check latest items / failing feeds | `radar latest --limit 5` / `radar sources --failing-only` |
| View / replace screening interests | `radar interests` / `radar interests --set "..."` |
| List schedules / recent runs | `runtime list` / `runtime status --limit 20` |
| Schedule one-off / recurring follow-up | `runtime wake --after 30m --reason "..."` / `--every 7d --reason "..."` |
| Update / pause / resume / cancel job | `runtime update ID --every 6h` / `pause ID` / `resume ID` / `cancel ID` |
| Recover interrupted job state | `runtime status --recover` (verify outputs first to avoid duplicates) |
