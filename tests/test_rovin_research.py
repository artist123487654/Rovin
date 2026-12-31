import io
import json
import tempfile
import unittest
from datetime import datetime, timezone, timedelta
from pathlib import Path
from unittest.mock import Mock, patch
from contextlib import redirect_stdout

from core.runtime import jobs
from core.tools.radar import cli, triage, mobile
from core.tools.radar.db import IntelligenceDB
from core.usage import turn_usage


class ResearchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.enterContext(patch.multiple(jobs, HOME=self.home, WORK=self.home))
        self.db = self.enterContext(IntelligenceDB(self.home / "radar.db"))
        self.cfg = dict(engine="api", endpoint="https://api.deepseek.com", agent="deepseek-chat", key="offline")

    def seed(self, first, last, seq=1, urgent=False):
        with self.db.conn as c:
            for n in range(first, last+1):
                c.execute("""INSERT OR IGNORE INTO story_groups
                    (id,canonical_title,norm_title,first_seen_at,last_updated_at)
                    VALUES (?,?,'','','')""", (n, str(n)))
        self.db.save_triage_batch([dict(group_id=n, last_triaged_seq=seq, decision="keep",
            urgent=urgent, event_key=str(n)) for n in range(first,last+1)], model="test")

    def wake(self, hours=0):
        return triage.evaluate_and_trigger_wake(self.db, triage.TriageConfig(api_key=""),
            batch_summaries=[], scanned_this_run=0, now=triage.utc_now()+timedelta(hours=hours))

    def finish(self, status, hook=lambda:None):
        stop = Mock()
        stop.wait.side_effect = [False, True]
        def execute(*a, **kw):
            hook()
            return status, "reply"
        with patch.object(jobs,"config",return_value=self.cfg),patch.object(jobs,"execute",execute):
            jobs.run(stop)
        self.assertEqual(jobs.history(jobs.AUTOMATION)[-1]["status"],status)

    def test_66_old_plus_two_new_and_midflight_changes(self):
        self.seed(1,66)
        self.assertTrue(self.wake()["triggered"])
        self.assertFalse(self.wake()["triggered"])
        def arriving():
            self.assertFalse(jobs.signal_radar())
            self.seed(67,68)
        self.finish("done", arriving)
        self.assertEqual(self.wake(2)["pending_count"],2)
        self.assertFalse(self.wake(2)["triggered"])
        self.assertEqual(self.db.list_triaged_candidates(pending_only=False)["total"],68)
        self.assertEqual(self.wake(13)["trigger_type"],"timeout")
        self.finish("done")
        self.assertFalse(self.wake(48)["triggered"])
        self.seed(1,1,seq=2,urgent=True)
        self.assertEqual(self.wake()["trigger_type"],"urgent")
        self.finish("done")
        self.assertFalse(self.wake(48)["triggered"])

    def test_no_checkpoint_on_failure(self):
        self.seed(1,15,urgent=True)
        for status in ("failed","cancelled","done"):
            self.assertTrue(self.wake()["triggered"])
            self.finish(status)
        self.assertFalse(self.wake(48)["triggered"])

    def test_session_cleanup_preserves_user_binding(self):
        self.seed(1, 1)
        jobs.signal_radar()
        row = jobs.history(jobs.AUTOMATION)[0]
        with jobs.state() as db:
            db.execute("INSERT INTO sessions VALUES(?,?)",(jobs.session_key({"thread":"main"},self.cfg),"ses_keep0123456789"))
        stop = Mock()
        stop.wait.side_effect = [False,True]
        with patch.object(jobs,"config",return_value=self.cfg),patch.object(jobs.subprocess,"Popen") as spawn, \
             patch.object(jobs.subprocess,"run") as cleanup:
            proc=spawn.return_value
            proc.stdin=io.StringIO()
            proc.stdout=['{"session":"ses_temp0123456789"}','{"text":"done"}','{"done":true}']
            proc.wait.return_value=0
            jobs.run(stop)
            self.assertIsNone(json.loads(proc.stdin.getvalue())["sessionId"])
            self.assertEqual(cleanup.call_args.args[0][-1],"ses_temp0123456789")
        with jobs.state() as db:
            self.assertEqual(db.execute("SELECT native_id FROM sessions").fetchone()[0],"ses_keep0123456789")
            self.assertFalse(db.execute("SELECT * FROM temporary_sessions").fetchall())
        self.assertEqual(jobs.history(jobs.AUTOMATION)[0]["reply"],"done")

    def test_legacy_brief_idempotent_append_and_midnight(self):
        with self.db.conn as c:
            c.execute("INSERT INTO daily_briefs VALUES('2026-12-29','morning','2026-12-29T01:00:00Z')")
        at=datetime(2026,12,29,15,59,tzinfo=timezone.utc)
        for value in ("evening","evening",""):
            mobile.publish_mobile_bundle(self.db,{"brief":value},now=at)
        tomorrow=at+timedelta(minutes=1)
        mobile.publish_mobile_bundle(self.db,{"brief":"next"},now=tomorrow)
        self.assertEqual(mobile.build_mobile_snapshot(self.db,now=at)["brief"],
                         "09:00\n\nmorning\n\n23:59\n\nevening")
        self.assertEqual(mobile.build_mobile_snapshot(self.db,now=tomorrow)["brief"],"next")

    def test_prompt_changes_apply_on_next_run(self):
        path=self.home/"TRIAGE_PROMPT.md"
        path.write_text("old",encoding="utf8")
        self.seed(1,1)
        with patch.object(cli,"DEFAULT_TRIAGE_PROMPT_PATH",path),redirect_stdout(io.StringIO()):
            text="example"*700+"END"
            self.assertEqual(cli.run_cli(["triage-prompt","--set",text]),0)
            system=triage.build_system_prompt("",[],prompt_body=triage.load_triage_prompt(path))
            self.assertIn(text,system)
            self.assertIn('"keep"',system)
            self.assertEqual(cli.run_cli(["triage-prompt","--restore"]),0)
            self.assertEqual(triage.load_triage_prompt(path),"old")
            self.assertEqual(cli.run_cli(["batch-read","1","2","--db",str(self.db.db_path)]),0)

    def test_usage_by_source_normalizes_cached_input(self):
        import sqlite3
        from core.usage import research_usage
        start = datetime(2026, 12, 1, tzinfo=timezone.utc)
        path = self.db.db_path.with_name("usage-test.db")
        db = sqlite3.connect(path)
        self.addCleanup(db.close)
        with db:
            db.execute("CREATE TABLE turns (source TEXT, activity TEXT)")
            for source, separate in (("user", False), ("wake/1", True)):
                usage = dict(promptTokens=20, cachedTokens=5, completionTokens=2,
                             separateCache=separate, costCny=42)
                activity = dict(started=start.timestamp() * 1000, usage=usage)
                db.execute("INSERT INTO turns VALUES (?, ?)", (source, json.dumps(activity)))
        groups = research_usage(path, start, start + timedelta(days=1))
        self.assertEqual(groups["chat"]["tokens"], 22)
        self.assertEqual(groups["automatic"]["tokens"], 27)
        self.assertEqual(groups["automatic"]["prompt_tokens"], 25)
        self.assertEqual(groups["automatic"]["cached_tokens"], 5)
        self.assertNotIn("cost_cny", groups["automatic"])

    def test_cache_tokens_ignore_legacy_estimate(self):
        u={"promptTokens":1195536,"completionTokens":4346,"cachedTokens":1122048}
        at=datetime(2026,12,30,7,38,tzinfo=timezone.utc)
        act=dict(usage=u,model="deepseek-chat",started=at.timestamp()*1000)
        self.assertEqual(turn_usage(act)["uncachedTokens"],73488)
        self.assertNotIn("costCny", u)
        u["costCny"] = 9.99
        self.assertNotIn("costCny", turn_usage(act))
        self.assertEqual(triage._extract_usage({"cached_tokens":78})["cached_tokens"],78)

    def test_anti_idle_skips_empty_radar_and_fixed_wake_without_affecting_user(self):
        def run_once(exec_mock):
            stop = Mock()
            stop.wait.side_effect = [False, True]
            with patch.object(jobs, "config", return_value=self.cfg), patch.object(jobs, "execute", exec_mock):
                jobs.run(stop)

        # 1) Queued radar turn with 0 keep candidates (only drop) -> does not launch model or leave empty turn.
        with self.db.conn as c:
            c.execute("INSERT INTO story_groups(id,canonical_title,norm_title,first_seen_at,last_updated_at) VALUES(1,'d','d','','')")
        self.db.save_triage_batch([dict(group_id=1, last_triaged_seq=1, decision="drop")], model="test")
        self.assertTrue(jobs.signal_radar())
        exec_spy = Mock(return_value=("done", "ok"))
        run_once(exec_spy)
        exec_spy.assert_not_called()
        self.assertEqual(jobs.history(jobs.AUTOMATION), [])

        # 2) Consumed keep candidate -> skipped by radar turn.
        self.seed(2, 2)
        self.db.consume_triaged_candidates([2])
        self.assertTrue(jobs.signal_radar())
        run_once(exec_spy)
        exec_spy.assert_not_called()
        self.assertEqual(jobs.history(jobs.AUTOMATION), [])

        # 3) Fixed periodic analysis wake/-1 with no unprocessed keep candidates -> skipped, no empty turn.
        (self.home / "TRIAGE_CONFIG.json").write_text(
            json.dumps({"analysis_interval_hours": 1, "wake_enabled": True}), encoding="utf-8"
        )
        jobs.take(False)
        with jobs.state() as db:
            due = db.execute("SELECT due FROM jobs WHERE id=-1").fetchone()["due"]
        with patch.object(jobs.time, "time", return_value=due + 10):
            run_once(exec_spy)
        exec_spy.assert_not_called()
        self.assertEqual(jobs.history(jobs.AUTOMATION), [])

        # 4) New keep candidate arrives -> wake/-1 runs once and records checkpoint; next cycle skips (already checkpointed).
        self.seed(3, 3)
        with jobs.state() as db:
            due2 = db.execute("SELECT due FROM jobs WHERE id=-1").fetchone()["due"]
        with patch.object(jobs.time, "time", return_value=due2 + 10):
            run_once(exec_spy)
        self.assertEqual(exec_spy.call_count, 1)
        self.assertEqual([t["source"] for t in jobs.history(jobs.AUTOMATION)], ["wake/-1"])

        with jobs.state() as db:
            due3 = db.execute("SELECT due FROM jobs WHERE id=-1").fetchone()["due"]
        with patch.object(jobs.time, "time", return_value=due3 + 10):
            run_once(exec_spy)
        self.assertEqual(exec_spy.call_count, 1)
        self.assertEqual(len(jobs.history(jobs.AUTOMATION)), 1)

        # 5) Updated version (seq=2) of existing keep candidate -> counts as new and runs wake/-1 again.
        self.seed(3, 3, seq=2)
        with jobs.state() as db:
            due4 = db.execute("SELECT due FROM jobs WHERE id=-1").fetchone()["due"]
        with patch.object(jobs.time, "time", return_value=due4 + 10):
            run_once(exec_spy)
        self.assertEqual(exec_spy.call_count, 2)

        # 6) User scheduled job (wake/1) and user chat ('user') still run even when 0 pending keep candidates exist.
        with jobs.state() as db:
            db.execute("INSERT INTO jobs(id,due,period,reason,paused) VALUES(1,1.0,NULL,'用户定时任务',0)")
        run_once(exec_spy)
        self.assertEqual(exec_spy.call_count, 3)
        self.assertEqual(jobs.history(jobs.AUTOMATION)[-1]["source"], "wake/1")

        jobs.send("用户主动提问")
        run_once(exec_spy)
        self.assertEqual(exec_spy.call_count, 4)
        self.assertEqual(jobs.history()[-1]["source"], "user")
