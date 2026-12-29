"""Offline fault-recovery, anti-duplicate-billing, empty-result, and incremental triage tests."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import threading
import unittest
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from core.tools.radar.db import IntelligenceDB
from core.tools.radar.feed_parser import ParsedEntry
from core.tools.radar.text_utils import format_iso_utc, normalize_url
from core.tools.radar.triage import TriageConfig, call_triage_llm, run_triage


def _make_source(sid: str = "s1") -> dict:
    return {
        "id": sid,
        "name": f"Source {sid}",
        "url": f"https://{sid}.example.com/rss",
        "category": "tech",
        "interval_minutes": 60,
        "enabled": True,
    }


def _seed_groups(
    db: IntelligenceDB,
    count: int,
    *,
    source_id: str = "s1",
    now: datetime,
    prefix: str = "Story",
) -> list[int]:
    src = _make_source(source_id)
    db.sync_sources([src])
    entries = []
    for idx in range(count):
        ts = format_iso_utc(now - timedelta(minutes=idx + 1))
        url = f"https://{source_id}.example.com/{prefix.lower()}-{idx}"
        entries.append(
            ParsedEntry(
                guid=f"guid:{source_id}:{prefix}:{idx}",
                url=url,
                norm_url=normalize_url(url),
                title=f"{prefix} headline {idx} unique token {idx * 17}",
                summary=f"Summary text for {prefix} {idx}",
                content="",
                author="Reporter",
                published_at=ts,
                has_explicit_guid=True,
            )
        )
    db.ingest_entries(src, entries, fetched_at=format_iso_utc(now))
    rows = db.conn.execute("SELECT id FROM story_groups ORDER BY id ASC").fetchall()
    return [int(r["id"]) for r in rows]


class TriageRecoveryTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.db_path = self.home / "radar.db"
        self.radar_path = self.home / "RADAR.json"
        self.me_path = self.home / "screening-profile.md"
        self.radar_path.write_text("[]", encoding="utf-8")
        self.me_path.write_text("关注芯片与开源工具", encoding="utf-8")
        self.db = IntelligenceDB(self.db_path)
        self.addCleanup(self.db.close)

    def _cfg(self, **overrides) -> TriageConfig:
        base = dict(
            api_key="test-key",
            base_url="http://127.0.0.1:1",
            model="test-flash",
            triage_interval_minutes=30.0,
            failure_cooldown_minutes=5.0,
            batch_size=2,
            max_groups=100,
            lookback_hours=48.0,
            retries=1,
            wake_enabled=True,
            wake_threshold=5,
            max_interval_hours=12.0,
            cooldown_minutes=60.0,
        )
        base.update(overrides)
        return TriageConfig(**base)

    def test_failure_cooldown_exponential_backoff_and_force_bypass(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 2, now=t0)
        cfg = self._cfg(batch_size=2, triage_interval_minutes=30.0, failure_cooldown_minutes=5.0)

        calls = 0

        def fail_then_ok(_cfg, _sys, _usr):
            nonlocal calls
            calls += 1
            if calls <= 2:
                raise RuntimeError("transient upstream timeout")
            return {
                "parsed": {"batch_summary": "ok", "keep": []},
                "usage": {"prompt_tokens": 100, "completion_tokens": 20, "total_tokens": 120},
            }

        # First run fails (1 consecutive failure -> 5m cooldown)
        r1 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, now=t0,
        )
        self.assertEqual(r1["batches_ok"], 0)
        self.assertEqual(r1["batches_failed"], 1)
        self.assertEqual(calls, 1)

        # 1 minute later (60s daemon tick): skipped by failure_cooldown, no duplicate API call
        r_skip1 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, now=t0 + timedelta(minutes=1),
        )
        self.assertTrue(r_skip1.get("skipped"))
        self.assertEqual(r_skip1.get("skip_reason"), "failure_cooldown")
        self.assertEqual(calls, 1)

        # 5.5 minutes later: retries and fails again (2 consecutive failures -> 10m cooldown)
        r2 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, now=t0 + timedelta(minutes=5, seconds=30),
        )
        self.assertEqual(r2["batches_failed"], 1)
        self.assertEqual(calls, 2)

        # 9 minutes after 2nd failure: still within 10m backoff window
        r_skip2 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, now=t0 + timedelta(minutes=14, seconds=30),
        )
        self.assertTrue(r_skip2.get("skipped"))
        self.assertEqual(r_skip2.get("skip_reason"), "failure_cooldown")
        self.assertEqual(calls, 2)

        # force=True bypasses failure_cooldown and succeeds
        r3 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, force=True,
            now=t0 + timedelta(minutes=15),
        )
        self.assertEqual(r3["batches_ok"], 1)
        self.assertEqual(r3["batches_failed"], 0)
        self.assertEqual(calls, 3)

        # After success, regular not_due interval applies
        r_not_due = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=fail_then_ok, no_wake=True, now=t0 + timedelta(minutes=25),
        )
        self.assertTrue(r_not_due.get("skipped"))
        self.assertEqual(r_not_due.get("skip_reason"), "not_due")

    def test_fatal_http_aborts_run_and_applies_full_cooldown(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 6, now=t0)  # 3 batches of 2

        hits: list[int] = []
        status_box = {"code": 402}

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                _ = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                hits.append(status_box["code"])
                self.send_response(status_box["code"])
                self.end_headers()
                self.wfile.write(b'{"error":"insufficient balance"}')

        srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)

        cfg = self._cfg(
            base_url=f"http://127.0.0.1:{srv.server_port}",
            batch_size=2,
            retries=2,
            triage_interval_minutes=30.0,
            failure_cooldown_minutes=5.0,
        )
        with patch.dict(os.environ, {"YOURRADAR_ALLOW_PRIVATE_HOSTS": "1"}):
            res = run_triage(
                self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
                no_wake=True, now=t0,
            )
            # Only 1 HTTP attempt total (no inner retries, no cascade to batches 2 & 3)
            self.assertEqual(hits, [402])
            self.assertEqual(res["batches_ok"], 0)
            self.assertEqual(res["batches_failed"], 1)
            self.assertIn("HTTP 402", res["error"])

            # Fatal HTTP error jumps immediately to full 30m cooldown (still skipped at +10m)
            res2 = run_triage(
                self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
                no_wake=True, now=t0 + timedelta(minutes=10),
            )
            self.assertTrue(res2.get("skipped"))
            self.assertEqual(res2.get("skip_reason"), "failure_cooldown")
            self.assertEqual(hits, [402])

    def test_transport_error_and_null_content_usage_accounting(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        gids = _seed_groups(self.db, 6, now=t0)

        # Case A: HTTP 503 transport failure aborts remaining batches after inner retries
        attempts = {"n": 0}

        class RateLimitHandler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                _ = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                attempts["n"] += 1
                self.send_response(503)
                self.end_headers()
                self.wfile.write(b"unavailable")

        srv = ThreadingHTTPServer(("127.0.0.1", 0), RateLimitHandler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)

        cfg = self._cfg(base_url=f"http://127.0.0.1:{srv.server_port}", batch_size=2, retries=1)
        with patch.dict(os.environ, {"YOURRADAR_ALLOW_PRIVATE_HOSTS": "1"}), patch(
            "core.tools.radar.triage.time.sleep"
        ):
            res = run_triage(
                self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
                no_wake=True, now=t0,
            )
        # 2 attempts for batch 0 (1 + retries=1), batches 1 & 2 aborted
        self.assertEqual(attempts["n"], 2)
        self.assertEqual(res["batches_failed"], 1)

        # Case B: null content on attempt 1 + valid JSON on attempt 2 sums billed tokens
        req_count = {"n": 0}

        class NullThenValidHandler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                _ = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                req_count["n"] += 1
                self.send_response(200)
                self.end_headers()
                if req_count["n"] == 1:
                    payload = {
                        "choices": [{"message": {"content": None}}],
                        "usage": {"prompt_tokens": 300, "completion_tokens": 10, "total_tokens": 310},
                    }
                else:
                    payload = {
                        "choices": [
                            {
                                "message": {
                                    "content": json.dumps(
                                        {"batch_summary": "ok", "keep": [{"group_id": gids[0], "reason": "ok"}]}
                                    )
                                }
                            }
                        ],
                        "usage": {"prompt_tokens": 300, "completion_tokens": 40, "total_tokens": 340},
                    }
                self.wfile.write(json.dumps(payload).encode("utf-8"))

        srv2 = ThreadingHTTPServer(("127.0.0.1", 0), NullThenValidHandler)
        threading.Thread(target=srv2.serve_forever, daemon=True).start()
        self.addCleanup(srv2.server_close)
        self.addCleanup(srv2.shutdown)

        cfg2 = self._cfg(base_url=f"http://127.0.0.1:{srv2.server_port}", retries=1)
        with patch.dict(os.environ, {"YOURRADAR_ALLOW_PRIVATE_HOSTS": "1"}), patch(
            "core.tools.radar.triage.time.sleep"
        ):
            out = call_triage_llm(cfg2, "sys", "usr")
        self.assertEqual(req_count["n"], 2)
        self.assertEqual(out["usage"]["prompt_tokens"], 600)
        self.assertEqual(out["usage"]["completion_tokens"], 50)
        self.assertEqual(out["usage"]["total_tokens"], 650)

    def test_validation_failure_records_billed_tokens_and_aborts_after_two_failures(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 6, now=t0)  # 3 batches of 2
        cfg = self._cfg(batch_size=2)
        calls = 0

        def bad_id_caller(_cfg, _sys, _usr):
            nonlocal calls
            calls += 1
            return {
                "parsed": {"keep": [{"group_id": 999999, "reason": "hallucinated"}]},
                "usage": {"prompt_tokens": 400, "completion_tokens": 50, "total_tokens": 450},
            }

        res = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=bad_id_caller, no_wake=True, now=t0,
        )
        # Aborts after 2 consecutive batch failures (3rd batch skipped)
        self.assertEqual(calls, 2)
        self.assertEqual(res["batches_ok"], 0)
        self.assertEqual(res["batches_failed"], 2)
        # Billed tokens from failed-validation LLM responses are still recorded
        self.assertEqual(res["prompt_tokens"], 800)
        self.assertEqual(res["completion_tokens"], 100)
        self.assertEqual(res["total_tokens"], 900)
        # No groups wrongly marked as triaged
        untriaged = self.db.get_untriaged_groups(limit=100, since_hours=None)
        self.assertEqual(len(untriaged), 6)

    def test_concurrent_run_triage_skips_overlap_without_double_billing(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 2, now=t0)
        cfg = self._cfg(batch_size=2)

        entered = threading.Event()
        release = threading.Event()
        llm_calls = 0
        lock = threading.Lock()

        def blocking_llm(_cfg, _sys, _usr):
            nonlocal llm_calls
            with lock:
                llm_calls += 1
            entered.set()
            release.wait(timeout=5.0)
            return {
                "parsed": {"batch_summary": "done", "keep": []},
                "usage": {"prompt_tokens": 120, "completion_tokens": 15, "total_tokens": 135},
            }

        first_result: dict = {}

        def run_first():
            with IntelligenceDB(self.db_path) as db1:
                first_result.update(
                    run_triage(
                        db1, cfg, radar_path=self.radar_path, me_path=self.me_path,
                        llm_caller=blocking_llm, no_wake=True, force=True, now=t0,
                    )
                )

        t1 = threading.Thread(target=run_first)
        t1.start()
        self.assertTrue(entered.wait(timeout=5.0))

        # Second concurrent caller on the main thread against the same DB file
        second_result = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=blocking_llm, no_wake=True, force=True, now=t0,
        )
        release.set()
        t1.join(timeout=5.0)

        self.assertTrue(second_result.get("skipped"))
        self.assertEqual(second_result.get("skip_reason"), "in_progress")
        self.assertEqual(first_result.get("batches_ok"), 1)
        self.assertEqual(llm_calls, 1)

        # Lock is cleanly released after completion; a follow-up call runs normally
        followup = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=blocking_llm, no_wake=True, force=True, now=t0 + timedelta(minutes=1),
        )
        self.assertFalse(followup.get("skipped"))
        self.assertEqual(followup["scanned_groups"], 0)

    def test_empty_keep_result_marks_dropped_and_suppresses_empty_timeout_wake(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 3, now=t0)
        cfg = self._cfg(batch_size=10, wake_enabled=True, max_interval_hours=12.0)

        wakes: list[tuple[str, str]] = []
        llm_calls = 0

        def all_drop_llm(_cfg, _sys, _usr):
            nonlocal llm_calls
            llm_calls += 1
            return {
                "parsed": {"batch_summary": "本批均为无关噪音", "keep": []},
                "usage": {"prompt_tokens": 200, "completion_tokens": 25, "total_tokens": 225},
            }

        def wake_spy(agent: str, report: str):
            wakes.append((agent, report))
            return True, "queued"

        res = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=all_drop_llm, wake_runner=wake_spy, now=t0,
        )
        self.assertEqual(res["batches_ok"], 1)
        self.assertEqual(res["scanned_groups"], 3)
        self.assertEqual(res["kept_groups"], 0)
        self.assertEqual(res["dropped_groups"], 3)
        # Must NOT wake senior agent with 0 pending kept candidates
        self.assertFalse(res["wake"]["triggered"])
        self.assertEqual(wakes, [])

        # Incremental follow-up run sees 0 untriaged groups and makes 0 LLM calls
        res2 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=all_drop_llm, wake_runner=wake_spy, now=t0 + timedelta(minutes=35),
        )
        self.assertEqual(res2["scanned_groups"], 0)
        self.assertEqual(llm_calls, 1)

    def test_partial_failure_incremental_resume_and_group_update_rescreen(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        gids = _seed_groups(self.db, 4, now=t0)
        cfg = self._cfg(batch_size=2, max_groups=4)

        seen_batches: list[list[int]] = []

        def flaky_second_batch(_cfg, _sys, user_prompt: str):
            items = json.loads(user_prompt.splitlines()[1])
            batch_ids = [int(x["group_id"]) for x in items]
            seen_batches.append(batch_ids)
            if len(seen_batches) == 2:
                raise ValueError("simulated malformed response on batch 2")
            return {
                "parsed": {
                    "batch_summary": "ok",
                    "keep": [{"group_id": batch_ids[0], "bucket": "match", "priority": "normal", "reason": "relevant"}],
                },
                "usage": {"prompt_tokens": 150, "completion_tokens": 30, "total_tokens": 180},
            }

        # Run 1: batch 0 succeeds (2 groups saved), batch 1 fails (2 groups remain untriaged)
        r1 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=flaky_second_batch, no_wake=True, now=t0,
        )
        self.assertEqual(r1["batches_ok"], 1)
        self.assertEqual(r1["batches_failed"], 1)
        self.assertEqual(r1["scanned_groups"], 2)
        first_batch_ids = set(seen_batches[0])
        second_batch_ids = set(seen_batches[1])
        self.assertEqual(first_batch_ids | second_batch_ids, set(gids))

        # Run 2 (after 30m): incrementally retries ONLY the failed 2 groups
        r2 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=flaky_second_batch, no_wake=True, now=t0 + timedelta(minutes=31),
        )
        self.assertEqual(r2["batches_ok"], 1)
        self.assertEqual(r2["batches_failed"], 0)
        self.assertEqual(set(seen_batches[2]), second_batch_ids)

        # Update one existing group via a 2nd source merge (bumps latest_seq > last_triaged_seq)
        target_gid = gids[0]
        target_story = self.db.get_story(target_gid)
        assert target_story is not None
        s2 = _make_source("s2")
        self.db.sync_sources([s2])
        self.db.ingest_entries(
            s2,
            [
                ParsedEntry(
                    guid="guid:s2:merge",
                    url=target_story["url"],
                    norm_url=normalize_url(target_story["url"]),
                    title=target_story["title"],
                    summary="Second source follow-up",
                    content="",
                    author="Reporter 2",
                    published_at=format_iso_utc(t0 + timedelta(minutes=60)),
                    has_explicit_guid=True,
                )
            ],
            fetched_at=format_iso_utc(t0 + timedelta(minutes=65)),
        )

        # Run 3: re-screens ONLY the updated group, not the other 3 unchanged groups
        r3 = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=flaky_second_batch, no_wake=True, now=t0 + timedelta(minutes=70),
        )
        self.assertEqual(r3["scanned_groups"], 1)
        self.assertEqual(seen_batches[3], [target_gid])

    def test_empty_untriaged_groups_skips_llm_and_preserves_pending_wake(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        gids = _seed_groups(self.db, 1, now=t0)
        self.db.save_triage_batch(
            [
                {
                    "group_id": gids[0],
                    "last_triaged_seq": 1,
                    "decision": "keep",
                    "bucket": "match",
                    "priority": "normal",
                    "urgent": False,
                    "event_key": "",
                    "matched_topic": "",
                    "reason": "kept earlier",
                    "title_zh": "",
                }
            ],
            model="test-flash",
        )
        cfg = self._cfg(wake_enabled=True, max_interval_hours=12.0)
        llm_calls = 0
        wakes: list[str] = []

        def never_called(_cfg, _sys, _usr):
            nonlocal llm_calls
            llm_calls += 1
            raise AssertionError("LLM should not be called when no untriaged groups exist")

        def wake_spy(_agent: str, report: str):
            wakes.append(report)
            return True, "queued"

        res = run_triage(
            self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
            llm_caller=never_called, wake_runner=wake_spy, now=t0 + timedelta(minutes=5),
        )
        self.assertEqual(llm_calls, 0)
        self.assertEqual(res["scanned_groups"], 0)
        self.assertTrue(res["wake"]["triggered"])
        self.assertEqual(res["wake"]["trigger_type"], "timeout")
        self.assertEqual(len(wakes), 1)
        run_cnt = int(self.db.conn.execute("SELECT COUNT(*) FROM triage_runs").fetchone()[0])
        self.assertEqual(run_cnt, 0)

    def test_backlog_exceeding_max_groups_drains_incrementally(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        gids = _seed_groups(self.db, 5, now=t0)
        cfg = self._cfg(batch_size=2, max_groups=2)
        seen: list[int] = []

        def record_llm(_cfg, _sys, user_prompt: str):
            items = json.loads(user_prompt.splitlines()[1])
            seen.extend(int(x["group_id"]) for x in items)
            return {"parsed": {"batch_summary": "ok", "keep": []}, "usage": {}}

        for step in range(3):
            run_triage(
                self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
                llm_caller=record_llm, no_wake=True,
                now=t0 + timedelta(minutes=35 * step),
            )
        self.assertEqual(len(seen), 5)
        self.assertEqual(set(seen), set(gids))

    def test_cross_process_lock_skips_overlap(self) -> None:
        t0 = datetime(2026, 12, 29, 10, 0, 0, tzinfo=timezone.utc)
        _seed_groups(self.db, 2, now=t0)
        cfg = self._cfg(batch_size=2)
        lock_path = Path(f"{self.db_path}.triage.lock")

        holder_code = (
            "import os, sys\n"
            "p = sys.argv[1]\n"
            "f = open(p, 'a+b')\n"
            "f.seek(0, os.SEEK_END)\n"
            "if f.tell() == 0: f.write(b'0'); f.flush()\n"
            "f.seek(0)\n"
            "if os.name == 'nt':\n"
            "    import msvcrt; msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)\n"
            "else:\n"
            "    import fcntl; fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)\n"
            "print('LOCKED', flush=True)\n"
            "sys.stdin.readline()\n"
        )
        proc = subprocess.Popen(
            [sys.executable, "-c", holder_code, str(lock_path)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        )
        try:
            line = proc.stdout.readline().strip() if proc.stdout else ""
            self.assertEqual(line, "LOCKED")
            calls = 0

            def should_not_call(_cfg, _sys, _usr):
                nonlocal calls
                calls += 1
                return {"parsed": {"keep": []}, "usage": {}}

            res = run_triage(
                self.db, cfg, radar_path=self.radar_path, me_path=self.me_path,
                llm_caller=should_not_call, no_wake=True, force=True, now=t0,
            )
            self.assertTrue(res.get("skipped"))
            self.assertEqual(res.get("skip_reason"), "in_progress")
            self.assertEqual(calls, 0)
        finally:
            if proc.stdin:
                proc.stdin.write("done\n")
                proc.stdin.flush()
                proc.stdin.close()
            if proc.stdout:
                proc.stdout.close()
            proc.wait(timeout=5)


if __name__ == "__main__":
    unittest.main()
