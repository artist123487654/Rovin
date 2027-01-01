---
name: yourradar
description: Search news, write personal briefs, track opportunities, manage sources and schedule research in Rovin.
---

Work from the current directory. Use radar and runtime (also radar.cmd and runtime.cmd on Windows). Each subcommand accepts --help.

## Resume research

- Read and organize docs/ME.md for the reader's background and docs/workdesk for research notes.
- radar interests shows a separate screening profile. Use --set "topics and exclusions" or --clear. Only include information suitable for sharing with the screening model.
- radar triage-list --brief shows pending candidates. Use --all for history and --dropped to sample skipped items. Successful wake-ups checkpoint candidate versions. Use --consume-ids 2 14 to mark individual items.

## Find evidence

- radar latest --brief and radar search "keywords" --brief query the local archive. Use --since to narrow the time range.
- radar batch-read 12 34 56 retrieves summaries. Add --full for articles. Use radar read 12 for a single item or radar related 12 for related coverage.
- radar brief shows today's brief. Use --date YYYY-MM-DD for another day and radar opportunity --list to review previous judgments.

## Publish to the reader

radar brief --set "New evidence" appends to today's brief (UTC+8). Use radar publish --file payload.json for one or more sections. Use --file - for stdin and --dry-run to validate.

```json
{
  "brief": "A new finding",
  "reviews": [{"group_id": 12, "decision": "selected", "why": "Why it matters"}],
  "opportunities": [{
    "id": "stable-slug", "title": "The main finding", "kind": "challenge",
    "thesis": "How the evidence affects this reader",
    "counter": "Contrary evidence", "verify": "What to check next", "story_ids": [12, 34]
  }]
}
```

Reuse the same ID when revising an opportunity. Briefs keep each addition and suppress identical entries on the same day.

## Refine coverage

Search the web, discover feeds, run analysis and write tools as needed.

- radar sources --match name domain searches subscriptions. Use --failing-only for failures. Preview with radar source test URL and register with radar source add URL --name Name --category Category. Use radar source discover URL to find feeds linked from a site. Both preview and registration support --json-map FILE for public JSON.
- On first collection only articles published within 24 hours are kept, plus up to 60 distinct undated items in feed order. Preview and ingestion counts can differ.
- radar fetch --source ID --force requests a refresh. HTTP 429 triggers backoff even with --force. Leave rate-limited feeds enabled. radar source disable ID preserves history. Use enable ID, update ID or restore ID to resume, modify or undo the last change.
- Keep custom tools in tools/custom. radar import --source custom-blog --name Blog --file posts.json imports an array with title and url plus optional id, summary and date. Preview with --dry-run.
- radar triage-prompt shows screening instructions. Use --file prompt.md or --set "complete instructions" to refine them for the next round. Use --restore for the last revision and --reset for defaults. The host separately appends interests, short-term topics and the JSON format.
- radar triage-config --set-fetch-interval 60 collects hourly and screens each batch. Use --pause to suspend automatic collection, screening and analysis, and --resume to restart. See --help for analysis and retention. Under YOURRADAR_HOME, TRIAGE_PROMPT.md holds screening guidance, RADAR.json tracks current topics and TRIAGE_CONFIG.json holds runtime settings. Shorter retention deletes older items. radar triage --dry-run still calls the model.

## Schedule follow-up

Each wake-up starts a new session. Give the task and any useful path to notes in --reason.

- runtime wake --after 2h --reason "Check earnings against docs/workdesk/orders.md" schedules one run. Use --every 7d for recurring work.
- runtime list shows plans. runtime status shows execution. Use runtime update ID --every 3d to reschedule, or pause ID, resume ID and cancel ID.
