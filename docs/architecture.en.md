# Architecture & Development

> [简体中文](architecture.md)

Rovin is a single-user host serving multiple reading clients. Collection and screening can run independently of any agent. The host delegates chat, scheduled follow-ups, and event wakes to the user's chosen native agent, which can read/write Markdown, browse sources, call CLI tools, or decide nothing is worth publishing.

## Code Map

| Area | Entry Points | Boundary |
| --- | --- | --- |
| Startup, init & background loops | `rovin.py`, `core/settings.py` | User data dir kept separate from source |
| Feeds, ingestion, screening, search & publishing | `core/tools/radar/` | Shared across CLI, host API, and scheduled jobs |
| Messages, schedules & events | `core/runtime/jobs.py` | Queue and run state; does not hardcode research workflows |
| Native agents | `core/harness/turn.ts`, `agents.ts` | Launches CLI in workspace; streams tool events, approvals & usage |
| Host & device pairing | `server/host.py`, `server/tailnet.py` | Auth, direct connect & mobile routes (`core/tools/radar/mobile.py`) |
| Clients | `client/desktop`, `client/mobile` | Electron on Windows, Flutter on Android |

Agents run with isolated context. OpenCode API mode forwards requests using short-lived local credentials; native CLIs reuse existing logins and sessions. Prefer native agent capabilities over building duplicate search, planning, or memory subsystems inside the host.

## File Lifecycle

- Windows source deploy uses `Rovin.cmd` / `rovin.py` (`start.cmd` and `yourradar.py` kept for compatibility), honoring `YOURRADAR_HOME` and `.yourradar`. Windows installer paths are listed in [Install Guide](install.en.md).
- `core/docs/`, `core/AGENTS.md`, and `core/skills/` are seed templates copied into `workspace/` on first init without overwriting user edits.
- `workspace/bin` exposes `radar` and `runtime` wrappers for the agent (equivalent to `python rovin.py radar|runtime`).
- `radar.db` stores news, dedup groups, screening, reading state, and published briefs; `runtime.db` stores schedules, queues, chats, and session bindings.
- Custom feed scripts and schedules ([Usage Guide](guide.en.md)) require no core code changes.

## Isolated Verification

From the repository root in PowerShell (keeping test data separate from production):

```powershell
$env:YOURRADAR_HOME = Join-Path $env:TEMP ("rovin-test-" + [guid]::NewGuid())
python rovin.py init
python rovin.py radar sources --match BBC
python rovin.py runtime status
python -m unittest discover -s tests
node --test core/harness/opencode-runtime.test.ts client/desktop/update.test.cjs client/desktop/i18n.test.cjs
```

- Desktop: `cd client/desktop && npm ci && npm run build`
- Mobile: `cd client/mobile && flutter pub get && flutter analyze && flutter test`

## Localization

UI language is a per-device preference and only translates interface chrome (never news content, model IDs, or user notes). Windows dictionaries live in `client/desktop/i18n/` (`node --test client/desktop/i18n.test.cjs`); Android dictionaries live in `client/mobile/lib/l10n/` (`flutter test test/l10n_test.dart`).

## Release Checklist

Align semantic versions across desktop `package.json`, mobile `pubspec.yaml`, and Git tags. Increment Android `versionCode` and reuse the release signing key. Verify backup, upgrade, and restore before publishing a GitHub Release. Never commit host data, tokens, certificates, or signing keys.

### Content language and upgrades

`core/language.py` persists `LANGUAGE.json` per host. The authenticated `control/language` action updates this preference independently of device settings. Requests can specify `Accept-Language` for localized errors. A device locale never rewrites a shared host. Keep generated system notes separate from user text.
Schema 7 adds translated title metadata and an article translation cache keyed by article, target and source kind. A source hash must match before a translation is reused. The host still returns the legacy Chinese fields. No upgrade starts a translation job.
For Windows packaging, build the desktop from the lockfile, then run `python deploy/windows/stage.py RELEASE.tar.gz DESKTOP_DIR PYTHON_EMBED.zip NEW_DIR` with the adjacent SHA-256 file and the pinned embedded runtime. Run `makensis setup.nsi` in the new directory.
