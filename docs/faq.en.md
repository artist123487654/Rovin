# FAQ, Troubleshooting & Costs

> [简体中文](faq.md)

---

## 1. Common Issues & Fixes

| Symptom | Cause & Fix |
| --- | --- |
| **Windows installer/uninstaller fails** | The local host stays running after closing the window. Click **Stop Rovin Host** in the Start Menu and retry. |
| **Port already in use** | Installer uses `18787`, source deploy uses `8787`. Check with `Get-NetTCPConnection -State Listen -LocalPort 18787`. |
| **Feeds or notes disappeared after upgrade** | Check which host is selected and verify the data directory (installer and source builds use different directories; see [Install Guide](install.en.md)). |
| **Android cannot connect** | Verify: ① host is online; ② same LAN or Tailscale network; ③ QR invite is < 5 min old and unused; ④ correct port (`18787` or `8787`). |
| **Linux service not running** | Run `systemctl is-active yourradar.service` and `journalctl -u yourradar.service -n 30 --no-pager`. |
| **Screening works, but chat fails** | Check research agent settings: local CLIs must be logged in under the host user; API chat requires OpenCode and re-entering the key after changing endpoints. |
| **Model calls continue after pausing collection** | Check `runtime list` (standalone follow-ups run independently) and **Activity → Recent background tasks**. |

### Articles exist, but no Daily Brief appears? Check the 4 stages:
1. **Library**: Check **News Feed → All** or `radar latest --limit 3`. If empty, ensure automatic collection is enabled and check `radar sources --failing-only`.
2. **Screening**: Library has articles but Screened is empty → verify complete screening model config. Auto-screening only processes story groups first seen on the current Beijing calendar day.
3. **Research**: Run `radar triage-list --all`; automatic research skips if there are no new or updated candidates.
4. **Publishing**: If nothing in the batch is worth publishing, the agent won't force filler. Also check the selected edition date (briefs append per Beijing day).

---

## 2. Running Costs and Resource Footprint

| Usage Profile | Estimated model cost for 30 days (USD) | Notes |
| --- | ---: | --- |
| **RSS reading only** | **$0** | No models configured |
| **Qwen Flash screening** (2,000 groups/day) | **~$1** | About 120 input and 68 output tokens per group, or 7.2M input and 4.08M output tokens over 30 days. |
| **Screening + 4 DeepSeek Flash research runs/day** | **~$1.50–$2.00** | Includes screening and 120 research runs. The sample averaged 153k input tokens (139k cached) and 2.9k output tokens. |

<sub>These rounded USD estimates use the same December 2026 samples as the <a href="faq.md#2-运行成本与资源占用">original calculations in CNY</a>. Prices vary by provider and region. The estimate excludes extra chat, on-demand translation, external search and hosting. Check Activity for token usage and your provider’s invoice for actual charges.</sub>

- **Local storage**: ~**437 MiB / 90 days** at 2,000 titles & summaries per day (excludes full-text cache, images, and backups).
- **Feed bandwidth**: ~**18 MB / day** for 20 feeds polled hourly (less when servers return HTTP 304).
- **Host memory**: ~**43 MiB peak** for the Python host during simulated screening (desktop UI and external agents separate).
