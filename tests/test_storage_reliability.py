"""Regression tests for storage reliability: deduplication, retention, concurrency, and query parity."""

from __future__ import annotations

import threading
import time
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import TemporaryDirectory

from core.tools.radar.db import IntelligenceDB
from core.tools.radar.feed_parser import ParsedEntry
from core.tools.radar.text_utils import format_iso_utc, normalize_url


def _make_source(sid: str, name: str | None = None, category: str = "tech") -> dict:
    return {
        "id": sid,
        "name": name or f"Source {sid}",
        "url": f"https://{sid}.example.com/rss",
        "category": category,
        "interval_minutes": 60,
        "enabled": True,
    }


def _make_entry(
    *,
    title: str,
    url: str,
    published_at: str = "",
    guid: str | None = None,
    has_explicit_guid: bool = True,
    summary: str = "Default summary",
    content: str = "",
    author: str = "Reporter",
) -> ParsedEntry:
    norm_url = normalize_url(url)
    eff_guid = guid if guid is not None else (norm_url if not has_explicit_guid else f"guid:{norm_url}")
    return ParsedEntry(
        guid=eff_guid,
        url=url,
        norm_url=norm_url,
        title=title,
        summary=summary,
        content=content,
        author=author,
        published_at=published_at,
        has_explicit_guid=has_explicit_guid,
    )


class TestStorageReliability(unittest.TestCase):
    def test_duplicate_scraping_and_revisions(self) -> None:
        with TemporaryDirectory() as tmp:
            db = IntelligenceDB(Path(tmp) / "radar.db")
            try:
                src = _make_source("s1")
                db.sync_sources([src])
                t1 = "2026-12-28T10:00:00Z"
                t2 = "2026-12-28T11:00:00Z"

                # Duplicate GUIDs inside the same batch are deduplicated without ping-ponging
                e1 = _make_entry(
                    title="OpenAI launches model Alpha",
                    url="https://s1.example.com/alpha?utm_source=rss",
                    published_at="",
                    guid="post-alpha",
                    summary="Initial summary",
                )
                e1_dup = _make_entry(
                    title="OpenAI launches model Alpha",
                    url="https://s1.example.com/alpha?utm_source=rss",
                    published_at="",
                    guid="post-alpha",
                    summary="Should be ignored in same batch",
                )
                e_no_guid = _make_entry(
                    title="Anthropic publishes safety note",
                    url="https://s1.example.com/safety?utm_medium=feed&ref=home",
                    published_at=t1,
                    has_explicit_guid=False,
                    summary="Safety summary",
                )
                res1 = db.ingest_entries(src, [e1, e1_dup, e_no_guid], fetched_at=t1)
                self.assertEqual(res1["inserted"], 2)
                self.assertEqual(res1["duplicates"], 1)
                self.assertEqual(res1["new_groups"], 2)

                # Cache on-demand full body on item 1; subsequent identical fetch must preserve it
                item1_id = int(
                    db.conn.execute(
                        "SELECT id FROM items WHERE guid = 'post-alpha'"
                    ).fetchone()["id"]
                )
                self.assertTrue(db.update_item_content(item1_id, "Full extracted article body"))

                # Re-fetch: e1 gets published_at backfilled (no revision), e_no_guid changes only tracking params
                e1_backfill = _make_entry(
                    title="OpenAI launches model Alpha",
                    url="https://s1.example.com/alpha?utm_source=rss",
                    published_at=t1,
                    guid="post-alpha",
                    summary="Initial summary",
                )
                e_no_guid_clean = _make_entry(
                    title="Anthropic publishes safety note",
                    url="https://s1.example.com/safety",
                    published_at=t1,
                    has_explicit_guid=False,
                    summary="Safety summary",
                )
                res2 = db.ingest_entries(src, [e1_backfill, e_no_guid_clean], fetched_at=t2)
                self.assertEqual(res2["inserted"], 0)
                self.assertEqual(res2["updated"], 1)
                self.assertEqual(res2["duplicates"], 1)

                row1 = db.conn.execute(
                    "SELECT published_at, content FROM items WHERE id = ?", (item1_id,)
                ).fetchone()
                self.assertEqual(row1["published_at"], t1)
                self.assertEqual(row1["content"], "Full extracted article body")

                # Actual title/summary correction records an item_revision and updates group canonical_title
                e1_edited = _make_entry(
                    title="OpenAI launches model Alpha v2",
                    url="https://s1.example.com/alpha",
                    published_at=t1,
                    guid="post-alpha",
                    summary="Updated summary text",
                )
                res3 = db.ingest_entries(src, [e1_edited], fetched_at=t2)
                self.assertEqual(res3["updated"], 1)
                revs = db.conn.execute(
                    "SELECT title, summary FROM item_revisions WHERE item_id = ?",
                    (item1_id,),
                ).fetchall()
                self.assertEqual(len(revs), 1)
                self.assertEqual(revs[0]["title"], "OpenAI launches model Alpha")
                story = db.get_story(item1_id, by_item=True)
                self.assertIsNotNone(story)
                assert story is not None
                self.assertEqual(story["title"], "OpenAI launches model Alpha v2")
            finally:
                db.close()

    def test_cross_source_grouping_with_batch_cache_and_archive_fallback(self) -> None:
        with TemporaryDirectory() as tmp:
            db = IntelligenceDB(Path(tmp) / "radar.db")
            try:
                s1 = _make_source("s1")
                s2 = _make_source("s2")
                db.sync_sources([s1, s2])
                recent_ts = "2026-12-28T08:00:00Z"
                archive_ts = "2026-06-01T08:00:00Z"

                db.ingest_entries(
                    s1,
                    [
                        _make_entry(
                            title="Quantum chip breakthrough reaches 1000 logical qubits",
                            url="https://s1.example.com/q1",
                            published_at=recent_ts,
                        ),
                        _make_entry(
                            title="Historic summit signs global climate treaty",
                            url="https://s1.example.com/old1",
                            published_at=archive_ts,
                        ),
                    ],
                    fetched_at=recent_ts,
                )

                # s2 batch has: (1) near-dup of recent story, (2) conflicting number (must NOT merge),
                # (3) same-source duplicate candidate (must NOT merge with #1),
                # (4) out-of-window archival near-dup (falls back to SQL token recall)
                res = db.ingest_entries(
                    s2,
                    [
                        _make_entry(
                            title="Quantum chip breakthrough reaches 1000 logical qubits today",
                            url="https://s2.example.com/q1-copy",
                            published_at="2026-12-28T09:00:00Z",
                        ),
                        _make_entry(
                            title="Quantum chip breakthrough reaches 2000 logical qubits",
                            url="https://s2.example.com/q2",
                            published_at="2026-12-28T09:05:00Z",
                        ),
                        _make_entry(
                            title="Quantum chip breakthrough reaches 1000 logical qubits report",
                            url="https://s2.example.com/q1-second-from-s2",
                            published_at="2026-12-28T09:10:00Z",
                        ),
                        _make_entry(
                            title="Historic summit signs global climate treaty agreement",
                            url="https://s2.example.com/old1-copy",
                            published_at="2026-06-02T08:00:00Z",
                        ),
                    ],
                    fetched_at="2026-12-28T10:00:00Z",
                )
                self.assertEqual(res["inserted"], 4)
                # 2 merged into s1's recent & archive groups; 2 created new groups
                self.assertEqual(res["new_groups"], 2)

                multi_groups = db.conn.execute(
                    "SELECT id, source_count, item_count FROM story_groups WHERE source_count > 1"
                ).fetchall()
                self.assertEqual(len(multi_groups), 2)
                for g in multi_groups:
                    self.assertEqual(g["source_count"], 2)
                    self.assertEqual(g["item_count"], 2)
            finally:
                db.close()

    def test_prune_partial_group_refreshes_lead_metadata_and_tokens(self) -> None:
        with TemporaryDirectory() as tmp:
            db = IntelligenceDB(Path(tmp) / "radar.db")
            try:
                s1 = _make_source("s1")
                s2 = _make_source("s2")
                s3 = _make_source("s3")
                db.sync_sources([s1, s2, s3])

                old_ts = "2026-01-01T00:00:00Z"
                new_ts = "2026-12-20T00:00:00Z"
                now_dt = datetime(2026, 12, 29, 0, 0, 0, tzinfo=timezone.utc)

                # Group 1: old lead item + newer surviving item (partial prune)
                db.ingest_entries(
                    s1,
                    [
                        _make_entry(
                            title="Old Lead Alpha Beta Gamma",
                            url="https://shared.example.com/story-1",
                            published_at=old_ts,
                        )
                    ],
                    fetched_at=old_ts,
                )
                db.ingest_entries(
                    s2,
                    [
                        _make_entry(
                            title="New Surviving Delta Epsilon Zeta",
                            url="https://shared.example.com/story-1",
                            published_at=new_ts,
                        )
                    ],
                    fetched_at=new_ts,
                )

                # Group 2: completely old group with a read_mark (full prune)
                db.ingest_entries(
                    s1,
                    [
                        _make_entry(
                            title="Completely Expired Story Theta Iota",
                            url="https://s1.example.com/expired",
                            published_at=old_ts,
                        )
                    ],
                    fetched_at=old_ts,
                )
                expired_gid = int(
                    db.conn.execute(
                        "SELECT id FROM story_groups WHERE canonical_title LIKE 'Completely Expired%'"
                    ).fetchone()["id"]
                )
                db.mark_group_read(expired_gid, cursor_name="default")

                dry = db.prune_old_items(keep_days=90, dry_run=True, now=now_dt)
                real = db.prune_old_items(keep_days=90, dry_run=False, now=now_dt)

                self.assertEqual(dry["deleted_items"], 2)
                self.assertEqual(dry["deleted_groups"], 1)
                self.assertEqual(dry["updated_groups"], 1)
                self.assertEqual(dry["deleted_read_marks"], 1)

                self.assertEqual(real["deleted_items"], dry["deleted_items"])
                self.assertEqual(real["deleted_groups"], dry["deleted_groups"])
                self.assertEqual(real["updated_groups"], dry["updated_groups"])
                self.assertEqual(real["deleted_read_marks"], dry["deleted_read_marks"])

                # Surviving group must have canonical_title, norm_title, tokens, and last_updated_at refreshed
                groups = db.list_latest(include_future=True)["groups"]
                self.assertEqual(len(groups), 1)
                surv = groups[0]
                self.assertEqual(surv["title"], "New Surviving Delta Epsilon Zeta")
                self.assertEqual(surv["item_count"], 1)
                self.assertEqual(surv["source_count"], 1)
                self.assertEqual(surv["last_updated_at"], new_ts)

                tokens = {
                    r[0]
                    for r in db.conn.execute(
                        "SELECT token FROM group_title_tokens WHERE group_id = ?",
                        (surv["group_id"],),
                    ).fetchall()
                }
                self.assertIn("delta", tokens)
                self.assertIn("epsilon", tokens)
                self.assertNotIn("alpha", tokens)

                # A new item from s3 matching the surviving title should now group with it
                res_s3 = db.ingest_entries(
                    s3,
                    [
                        _make_entry(
                            title="New Surviving Delta Epsilon Zeta update",
                            url="https://s3.example.com/delta-story",
                            published_at="2026-12-21T00:00:00Z",
                        )
                    ],
                    fetched_at="2026-12-21T00:00:00Z",
                )
                self.assertEqual(res_s3["new_groups"], 0)
            finally:
                db.close()

    def test_busy_timeout_and_concurrent_open_under_write_load(self) -> None:
        with TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "concurrent.db"
            init_db = IntelligenceDB(db_path)
            sources = [_make_source(f"w{i}") for i in range(4)]
            init_db.sync_sources(sources)

            # Verify busy_timeout is 30000ms (not downgraded to 5000ms)
            bt = int(init_db.conn.execute("PRAGMA busy_timeout;").fetchone()[0])
            self.assertGreaterEqual(bt, 30000)

            # Reopen must recognize schema is already current (no write needed)
            reopened = IntelligenceDB(db_path)
            self.assertTrue(reopened._is_schema_current())
            reopened.close()
            init_db.close()

            now = datetime(2026, 12, 29, 7, 0, 0, tzinfo=timezone.utc)
            errors: list[tuple[str, str]] = []
            lock = threading.Lock()
            barrier = threading.Barrier(4)

            def _worker(worker_id: int) -> None:
                c = IntelligenceDB(db_path)
                src = sources[worker_id]
                try:
                    barrier.wait()
                    for batch in range(6):
                        entries = [
                            _make_entry(
                                title=f"Concurrent worker {worker_id} batch {batch} item {j} AI release",
                                url=f"https://w{worker_id}.example.com/{batch}/{j}",
                                published_at=format_iso_utc(now - timedelta(minutes=batch * 10 + j)),
                            )
                            for j in range(10)
                        ]
                        c.ingest_entries(src, entries, fetched_at=format_iso_utc(now))
                        c.record_source_success(
                            src["id"],
                            status=200,
                            fetched_at=format_iso_utc(now),
                            items_added=len(entries),
                        )
                        c.list_latest(limit=10)
                except Exception as exc:  # noqa: BLE001
                    with lock:
                        errors.append((type(exc).__name__, str(exc)))
                finally:
                    c.close()

            threads = [threading.Thread(target=_worker, args=(i,)) for i in range(4)]
            for t in threads:
                t.start()
            for t in threads:
                t.join()

            self.assertEqual(errors, [])
            check = IntelligenceDB(db_path, read_only=True)
            try:
                bt_ro = int(check.conn.execute("PRAGMA busy_timeout;").fetchone()[0])
                self.assertGreaterEqual(bt_ro, 30000)
                stats = check.get_stats()
                self.assertEqual(stats["total_items"], 240)
                cnt, dseq, min_s, max_s = check.conn.execute(
                    "SELECT COUNT(*), COUNT(DISTINCT seq), MIN(seq), MAX(seq) FROM items"
                ).fetchone()
                meta_row = check.conn.execute(
                    "SELECT value FROM meta WHERE key = 'seq'"
                ).fetchone()
                self.assertEqual(cnt, 240)
                self.assertEqual(dseq, 240)
                self.assertEqual(min_s, 1)
                self.assertEqual(max_s, 240)
                self.assertEqual(int(meta_row["value"]), 240)
                self.assertEqual(check.get_max_seq(), 240)
            finally:
                check.close()

    def test_legacy_regressed_meta_seq_watermark_recovery(self) -> None:
        with TemporaryDirectory() as tmp:
            db = IntelligenceDB(Path(tmp) / "legacy.db")
            try:
                src = _make_source("s1")
                db.sync_sources([src])
                t1 = "2026-12-28T08:00:00Z"
                db.ingest_entries(
                    src,
                    [
                        _make_entry(
                            title=f"Legacy item {i}",
                            url=f"https://s1.example.com/legacy-{i}",
                            published_at=t1,
                        )
                        for i in range(5)
                    ],
                    fetched_at=t1,
                )
                # Simulate a legacy DB where meta.seq regressed below existing items/groups seq
                with db.conn:
                    db.conn.execute(
                        "UPDATE meta SET value = '2' WHERE key = 'seq'"
                    )
                self.assertEqual(db.get_max_seq(), 5)
                db.advance_cursor("default")
                self.assertEqual(db.get_cursor("default")["cursor_seq"], 5)

                db.ingest_entries(
                    src,
                    [
                        _make_entry(
                            title="Post-recovery item",
                            url="https://s1.example.com/post-recovery",
                            published_at="2026-12-28T09:00:00Z",
                        )
                    ],
                    fetched_at="2026-12-28T09:00:00Z",
                )
                meta_seq = int(
                    db.conn.execute("SELECT value FROM meta WHERE key = 'seq'").fetchone()["value"]
                )
                self.assertEqual(meta_seq, 6)
                unread = db.list_unread(cursor_name="default")
                self.assertEqual(unread["total"], 1)
                self.assertEqual(unread["groups"][0]["latest_seq"], 6)
            finally:
                db.close()

    def test_list_latest_dated_undated_ordering_and_pagination_parity(self) -> None:
        with TemporaryDirectory() as tmp:
            db = IntelligenceDB(Path(tmp) / "latest.db")
            try:
                src = _make_source("s1", category="tech")
                db.sync_sources([src])
                db.ingest_entries(
                    src,
                    [
                        _make_entry(
                            title="Dated oldest",
                            url="https://s1.example.com/d1",
                            published_at="2026-12-20T00:00:00Z",
                        ),
                        _make_entry(
                            title="Dated newest",
                            url="https://s1.example.com/d2",
                            published_at="2026-12-28T00:00:00Z",
                        ),
                        _make_entry(
                            title="Dated future",
                            url="https://s1.example.com/d3",
                            published_at="2099-01-01T00:00:00Z",
                        ),
                        _make_entry(
                            title="Undated earlier",
                            url="https://s1.example.com/u1",
                            published_at="",
                        ),
                    ],
                    fetched_at="2026-12-27T00:00:00Z",
                )
                db.ingest_entries(
                    src,
                    [
                        _make_entry(
                            title="Undated later",
                            url="https://s1.example.com/u2",
                            published_at="",
                        )
                    ],
                    fetched_at="2026-12-28T12:00:00Z",
                )

                # Default (exclude future): Dated newest, Dated oldest, Undated later, Undated earlier
                full = db.list_latest(limit=10, offset=0)
                self.assertEqual(full["total"], 4)
                expected_titles = [
                    "Dated newest",
                    "Dated oldest",
                    "Undated later",
                    "Undated earlier",
                ]
                self.assertEqual([g["title"] for g in full["groups"]], expected_titles)

                # Paginate across the dated -> undated boundary
                p1 = db.list_latest(limit=3, offset=0)
                p2 = db.list_latest(limit=3, offset=3)
                self.assertEqual(p1["total"], 4)
                self.assertEqual(p2["total"], 4)
                self.assertEqual(
                    [g["title"] for g in p1["groups"]] + [g["title"] for g in p2["groups"]],
                    expected_titles,
                )

                # Offset entirely inside undated range
                p_undated = db.list_latest(limit=2, offset=2)
                self.assertEqual(
                    [g["title"] for g in p_undated["groups"]],
                    ["Undated later", "Undated earlier"],
                )

                # Explicit until filters both dated (by published_at) and undated (by first_seen_at)
                bounded = db.list_latest(until="2026-12-27T23:59:59Z", limit=10)
                self.assertEqual(bounded["total"], 2)
                self.assertEqual(
                    [g["title"] for g in bounded["groups"]],
                    ["Dated oldest", "Undated earlier"],
                )
            finally:
                db.close()


if __name__ == "__main__":
    unittest.main()
