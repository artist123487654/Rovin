# Data & Privacy

> [简体中文](privacy.md)

Rovin is self-hosted by design: your news library, subscriptions, research notes, bookmarks, and chat history **stay on your chosen host** and never pass through any official Rovin relay server.

> If you connect a client to a remote server or someone else's host, your data lives on that host and its administrator can access it.

## Data Flow Overview

| Action | Where Data Goes | How You Control It |
| --- | --- | --- |
| **Fetching feeds & opening originals** | Target news websites (they see requests and your IP) | Automatic collection starts paused; network requests only happen when enabled or opened manually |
| **AI screening & translation** | Your configured screening provider (candidate stories, prompts, and short interest summary) | Your full *About Me* is **never** sent to the screening model; keep `screening-profile.md` free of private details |
| **Research, chat & follow-ups** | Your chosen research provider or local CLI's cloud service (may include *About Me* and notes) | Choose trusted providers and host permissions; automatic runs reject new high-risk approvals |
| **Update checks & remote pairing** | GitHub Releases for version checks; Tailscale for mesh networking when enabled | Pair only trusted devices; never expose host ports directly to the public internet |

## Keys & Backup Security

- **Windows keys**: Protected with current-user Windows DPAPI; re-enter API keys after migrating machines or Windows accounts.
- **Linux keys**: Stored in `connection.json` (`0600` permissions). **Backup archives may include this file**—encrypt backups and restrict access.
- **Retention & revocation**: News retention defaults to 90 days and does not delete chats, notes, or backups; uninstalling clients never deletes host data. Revoke lost devices on the host and rotate compromised API keys with your provider.
- **Issue reports**: Never attach `radar.db`, full logs, API keys, pairing QR codes, or screenshots containing personal data.
