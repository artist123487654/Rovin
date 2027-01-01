# Release notes

> [简体中文](changelog.md)

## Rovin 0.1.4 Beta

- Choose English or Simplified Chinese per host for screening and scheduled research. Each device keeps its own interface language.
- Article translations now follow the requested language, article and text revision. Incomplete translations can be retried.
- Updated installation, pairing, permissions and upgrade guidance. Upgrade the host and clients together for all language controls.

## Rovin 0.1.3 Beta

- New feeds start with the last 24 hours of published stories plus up to 60 distinct undated items in feed order.
- Previously collected feeds and local imports retain their existing behavior. Later polls remember the items skipped on the first fetch.
- The host schedules retries per feed after HTTP 429, including across restarts. Update the Windows or Linux host to use these changes.

## Rovin 0.1.2 Beta

- Android connects by Tailscale IPv4 or MagicDNS name with same-account direct access enabled. QR, pasted invites and tokens remain available.
- Review commands in Android chats. The host distinguishes disabled review, denial and timeout.
- Windows can reopen a remote connection without starting the local host. Settings identifies the active host.
- Blank screening interests use a general filter. Existing preferences are preserved.
- Desktop and Android show client and host versions separately. Older hosts may report no version. Host upgrades remain manual.

## Rovin 0.1.1 Beta

- Windows and Android Beta clients fall back to GitHub’s public release feed when the API rate limit is reached. The fallback opens the release page.
- Android explains the Tailscale HTTPS requirement before scanning or pasting an invite and points to manual connection for other hosts.
- Linux checks the HTTPS forwarding target before generating an invite. Pinned Beta upgrades can use the published archive and checksum when the API is throttled.

## Rovin 0.1.0 Beta

First public beta release. Ships Windows desktop installer & source deploy, Linux self-hosted host, and Android universal APK.

- Starts with 20 public feeds; enable automatic collection and screening on demand. Each round fetches new articles and screens story groups first seen on the current Beijing calendar day.
- Research agents follow open questions and publish highlights, daily briefs, and opportunities to desktop and mobile. Automatic research runs independently of chat and skips when there are no new candidates.
- Separate configuration for screening and research models, with per-category token usage tracking. Works with API keys or logged-in host agents.
- Pair Android with a running Windows or Linux host via QR code or Tailscale.

## Upgrade & Compatibility

Stop the old host and back up data before upgrading; reusing the existing data directory preserves subscriptions and research notes. The Android beta uses a dedicated package ID and signing key, can coexist with earlier experimental builds, and requires pairing on first launch.

[Install & Backup](install.en.md) · [Usage Guide](guide.en.md) · [Privacy](privacy.en.md)
