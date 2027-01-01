"""Offline acceptance tests for YourRadar runtime task lifecycle, recovery, and multi-worker safety."""
import io
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from core.runtime import jobs


class FakeProc:
    """Minimal harness subprocess stub for deterministic offline runtime tests."""

    def __init__(self, events, *, on_start=None, release=None, exit_code=0):
        self._events = list(events)
        self._on_start = on_start
        self._release = release
        self._exit_code = exit_code
        self.stdin = io.StringIO()
        self.killed = False
        self.cancelled = False
        self._done = threading.Event()
        self.stdout = self._iter_stdout()

    def _iter_stdout(self):
        if self._on_start:
            self._on_start(self)
        for ev in self._events:
            if isinstance(ev, str) and ev == "__WAIT__":
                if self._release:
                    self._release.wait(10)
                if self.cancelled or self.killed:
                    break
                continue
            yield json.dumps(ev, ensure_ascii=False) + "\n"
        self._done.set()

    def poll(self):
        if self.killed or self.cancelled or self._done.is_set():
            return self._exit_code
        return None

    def wait(self, timeout=None):
        if self.stdin.getvalue().endswith("cancel\n"):
            self.cancelled = True
            if self._release:
                self._release.set()
            self._done.set()
        self._done.wait(timeout)
        return self._exit_code

    def kill(self):
        self.killed = True
        if self._release:
            self._release.set()
        self._done.set()


class RuntimeLifecycleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.work = self.home / "workspace"
        self.work.mkdir(parents=True, exist_ok=True)
        patches = [
            patch.object(jobs, "HOME", self.home),
            patch.object(jobs, "WORK", self.work),
        ]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)
        jobs.stop_turn.clear()
        with jobs._lock:
            jobs._turn_stops.clear()
            jobs._thread_stops.clear()
        self.addCleanup(jobs.stop_turn.clear)

    def run_cli(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            try:
                code = jobs.cli(list(argv))
            except SystemExit as exc:
                code = exc.code if isinstance(exc.code, int) else 2
        return code, out.getvalue().strip(), err.getvalue().strip()

    def test_repeat_registration_reuses_deadline_and_one_shots_stay_independent(self):
        wake = ("wake", "--every", "1h", "--reason", "核对变化")
        first = self.run_cli(*wake)[1]
        original = json.loads(self.run_cli("list")[1])[0]
        with patch.object(time, "time", return_value=time.time()+120):
            self.assertEqual(first, self.run_cli(*wake)[1])
        current, = json.loads(self.run_cli("list")[1])
        # The relative countdown runs between calls. Compare the stored deadline.
        self.assertLessEqual(current.pop("due_in"), original.pop("due_in"))
        self.assertEqual(current, original)
        self.assertIn("due_local", original)
        for delay in ("1m", "2m"):
            self.run_cli("wake", "--after", delay, "--reason", "核对变化")
        self.assertEqual(len(json.loads(self.run_cli("list")[1])), 3)
        self.assertEqual(len(json.loads(self.run_cli("list","--limit","1")[1])), 1)

    def test_cli_full_lifecycle_pause_resume_update_cancel(self):
        code, out, _ = self.run_cli("wake", "--after", "10m", "--reason", "初检任务")
        self.assertEqual(code, 0)
        jid1 = int(out)

        code, out, _ = self.run_cli("wake", "--every", "2h", "--reason", "周期巡检")
        self.assertEqual(code, 0)
        jid2 = int(out)

        code, out, _ = self.run_cli("list")
        self.assertEqual(code, 0)
        listed = json.loads(out)
        self.assertEqual([j["id"] for j in listed], [jid1, jid2])
        self.assertFalse(listed[0]["managed"])
        self.assertEqual(listed[0]["period"], None)
        self.assertEqual(listed[1]["period"], 7200)

        # Pause job 1 and verify it does not fire even when due.
        code, out, _ = self.run_cli("pause", str(jid1))
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out)["paused"], 1)
        with patch.object(time, "time", return_value=time.time() + 1000):
            self.assertIsNone(jobs.take(True))

        # Update reason only: preserves due and period, updates queued turn if any.
        old_due = listed[1]["due"]
        code, out, _ = self.run_cli("update", str(jid2), "--reason", "巡检改名")
        self.assertEqual(code, 0)
        upd = json.loads(out)
        self.assertAlmostEqual(upd["due"], old_due, places=2)
        self.assertEqual(upd["period"], 7200)
        self.assertEqual(upd["reason"], "巡检改名")

        # Update timing: convert periodic -> one-shot and clear stale queued wake turn.
        with jobs.state() as db:
            db.execute("INSERT INTO turns(source,prompt,thread,status) VALUES(?,?,?,?)",
                       (f"wake/{jid2}", "巡检改名", "main", "queued"))
        code, out, _ = self.run_cli("update", str(jid2), "--after", "30m", "--reason", "改为一次性")
        self.assertEqual(code, 0)
        upd2 = json.loads(out)
        self.assertIsNone(upd2["period"])
        self.assertEqual(upd2["reason"], "改为一次性")
        self.assertGreater(upd2["due_in"], 1700)
        self.assertEqual(jobs.history(), [])

        # Convert one-shot -> periodic while keeping reason.
        code, out, _ = self.run_cli("update", str(jid2), "--every", "45m")
        self.assertEqual(code, 0)
        upd3 = json.loads(out)
        self.assertEqual(upd3["period"], 2700)
        self.assertEqual(upd3["reason"], "改为一次性")

        # Resume overdue job 1 -> fires once on next take().
        code, out, _ = self.run_cli("resume", str(jid1))
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out)["paused"], 0)
        with patch.object(time, "time", return_value=time.time() + 1000):
            row = jobs.take(True)
            self.assertEqual(row["source"], f"wake/{jid1}")
            self.assertEqual(row["prompt"], "初检任务")
            self.assertIsNone(jobs.take(True))

        # Cancel job 2 also clears any unstarted queued wake turn.
        with jobs.state() as db:
            db.execute("INSERT INTO turns(source,prompt,thread,status) VALUES(?,?,?,?)",
                       (f"wake/{jid2}", "改为一次性", "main", "queued"))
        code, out, _ = self.run_cli("cancel", str(jid2))
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out), {"cancelled": jid2})
        self.assertEqual([t for t in jobs.history(jobs.AUTOMATION) if t["source"] == f"wake/{jid2}"], [])

        # Missing IDs fail cleanly instead of silent exit 0.
        for act in ("pause", "resume", "cancel"):
            code, _, err = self.run_cli(act, "9999")
            self.assertEqual(code, 1)
            self.assertIn("不存在", err)
        code, _, err = self.run_cli("update", "9999", "--reason", "x")
        self.assertEqual(code, 1)
        self.assertIn("不存在", err)

        # Validation errors.
        for bad in (
            ("wake", "--after", "0s"),
            ("wake", "--after", ""),
            ("wake", "--after", "5m", "--reason", "   "),
            ("update", str(jid1)),
            ("pause", "1", "--after", "5m"),
            ("cancel", "-1"),
            ("update", "-1", "--reason", "x"),
            ("list", "1"),
        ):
            code, _, _ = self.run_cli(*bad)
            self.assertNotEqual(code, 0, f"expected failure for {bad}")

    def test_system_managed_analysis_task_consistency(self):
        cfg_path = self.home / "TRIAGE_CONFIG.json"
        cfg_path.write_text(json.dumps({"analysis_interval_hours": 2, "wake_enabled": True}), encoding="utf-8")

        # Read-only `runtime list` immediately reflects id=-1 WITHOUT mutating SQLite.
        code, out, _ = self.run_cli("list")
        self.assertEqual(code, 0)
        listed = json.loads(out)
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["id"], -1)
        self.assertTrue(listed[0]["managed"])
        self.assertEqual(listed[0]["period"], 7200)
        with jobs.state() as db:
            self.assertIsNone(db.execute("SELECT * FROM jobs WHERE id=-1").fetchone())

        # Worker tick persists id=-1 with a durable deadline.
        jobs.take(False)
        with jobs.state() as db:
            due_initial = db.execute("SELECT due FROM jobs WHERE id=-1").fetchone()["due"]

        # Candidate-triggered radar signal is suppressed while fixed analysis schedule is active.
        self.assertFalse(jobs.signal_radar())
        self.assertEqual(jobs.history(jobs.AUTOMATION), [])

        # Add an independent user job; corrupt id=-1 paused flag to verify self-healing without losing due.
        code, out, _ = self.run_cli("wake", "--every", "3h", "--reason", "独立任务")
        user_job = int(out)
        with jobs.state() as db:
            db.execute("UPDATE jobs SET paused=1 WHERE id=-1")

        # Read-only list preserves persisted deadline and reports paused=0; worker take() heals DB row.
        code, out, _ = self.run_cli("list")
        listed = {j["id"]: j for j in json.loads(out)}
        self.assertEqual(listed[-1]["paused"], 0)
        self.assertAlmostEqual(listed[-1]["due"], due_initial, places=2)
        self.assertIn(user_job, listed)

        # Overdue after restart fires once and advances deadline.
        with patch.object(time, "time", return_value=due_initial + 50):
            row = jobs.take(True)
            self.assertEqual(row["source"], "wake/-1")
            with jobs.state() as db:
                refreshed = db.execute("SELECT due, period, paused FROM jobs WHERE id=-1").fetchone()
                self.assertAlmostEqual(refreshed["due"], due_initial + 50 + 7200, places=2)
                self.assertEqual(refreshed["paused"], 0)

        # Disable wake: read-only list hides id=-1 immediately; `status --recover` / worker cleans queued turns.
        with jobs.state() as db:
            db.execute("INSERT INTO turns(source,prompt,thread,status) VALUES('wake/-1','x','automation','queued')")
            db.execute("INSERT INTO turns(source,prompt,thread,status) VALUES('radar','y','automation','queued')")
        cfg_path.write_text(json.dumps({"analysis_interval_hours": 2, "wake_enabled": False}), encoding="utf-8")
        code, out, _ = self.run_cli("list")
        self.assertEqual([j["id"] for j in json.loads(out)], [user_job])
        code, _, _ = self.run_cli("status", "--recover")
        self.assertEqual(code, 0)
        queued_sources = [t["source"] for t in jobs.history(jobs.AUTOMATION) if t["status"] == "queued"]
        self.assertNotIn("wake/-1", queued_sources)
        self.assertNotIn("radar", queued_sources)

        # Switch back to candidate-triggered (analysis_interval_hours=0, wake_enabled=True).
        cfg_path.write_text(json.dumps({"analysis_interval_hours": 0, "wake_enabled": True}), encoding="utf-8")
        self.assertTrue(jobs.signal_radar())
        self.assertFalse(jobs.signal_radar())  # still deduped while queued
        self.assertEqual([t["source"] for t in jobs.history(jobs.AUTOMATION) if t["status"] == "queued"], ["radar"])

    def test_restart_no_missed_and_no_duplicate_periodic_while_running(self):
        t0 = 1_700_000_000.0
        with patch.object(time, "time", return_value=t0):
            _, out1, _ = self.run_cli("wake", "--after", "60s", "--reason", "离线到期一次")
            _, out2, _ = self.run_cli("wake", "--every", "60s", "--reason", "离线到期周期")
            jid1, jid2 = int(out1), int(out2)

        # Host restarts 500s later (overdue by >8 periods).
        with patch.object(time, "time", return_value=t0 + 500):
            r1 = jobs.take(True, worker_id="w1")
            self.assertEqual(r1["source"], f"wake/{jid1}")
            # Mark r1 done, then take periodic job.
            with jobs.state() as db:
                db.execute("UPDATE turns SET status='done' WHERE id=?", (r1["id"],))
                db.execute("DELETE FROM turn_leases WHERE turn_id=?", (r1["id"],))
            r2 = jobs.take(True, worker_id="w1", lease_ttl=300.0)
            self.assertEqual(r2["source"], f"wake/{jid2}")

        # While r2 (wake/jid2) is STILL running (active lease), its next due arrives -> must NOT enqueue duplicate!
        with patch.object(time, "time", return_value=t0 + 620):
            jobs.take(False, worker_id="w2")
        turns_j2 = [t for t in jobs.history(jobs.AUTOMATION) if t["source"] == f"wake/{jid2}"]
        self.assertEqual(len(turns_j2), 1)
        self.assertEqual(turns_j2[0]["status"], "running")

        # After r2 finishes, next due triggers a fresh turn once.
        with jobs.state() as db:
            db.execute("UPDATE turns SET status='done' WHERE id=?", (r2["id"],))
            db.execute("DELETE FROM turn_leases WHERE turn_id=?", (r2["id"],))
        with patch.object(time, "time", return_value=t0 + 700):
            r3 = jobs.take(True, worker_id="w1")
            self.assertEqual(r3["source"], f"wake/{jid2}")
            self.assertNotEqual(r3["id"], r2["id"])

    def test_abnormal_interruption_recovery_and_no_blind_replay(self):
        jobs.send("执行发布任务")
        row = jobs.take(True, worker_id="crashed-worker", lease_ttl=10.0)
        self.assertEqual(row["status"], "queued")  # returned snapshot before update
        # Simulate tool side effect already ran before worker crashed.
        activity = {
            "started": int(time.time() * 1000) - 5000,
            "model": "offline",
            "tools": {"t1": {"id": "t1", "summary": "radar publish", "status": "done"}},
        }
        with jobs.state() as db:
            db.execute("UPDATE turns SET reply=?, activity=? WHERE id=?",
                       ("已完成部分写入", json.dumps(activity, ensure_ascii=False), row["id"]))
            # Expire lease to simulate crash/hang.
            db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?",
                       (time.time() - 5.0, row["id"]))

        # `runtime status` discovers and marks the crashed turn as interrupted with side-effect evidence.
        code, out, _ = self.run_cli("status")
        self.assertEqual(code, 0)
        st = json.loads(out)
        self.assertEqual(st["counts"]["interrupted"], 1)
        self.assertEqual(st["counts"]["running"], 0)
        self.assertEqual(len(st["interrupted"]), 1)
        item = st["interrupted"][0]
        self.assertEqual(item["id"], row["id"])
        self.assertEqual(item["interrupted_reason"], "lease_expired")
        self.assertTrue(item["side_effects_possible"])
        self.assertEqual(item["tools"][0]["summary"], "radar publish")
        self.assertIn("已完成部分写入", item["reply"])
        self.assertIn("未自动重放", item["reply"])

        # Restarted worker MUST NOT blindly replay the interrupted turn!
        self.assertIsNone(jobs.take(True, worker_id="new-worker"))

        # Legacy unleased running turn (e.g. upgraded from schema v1) is also recovered cleanly.
        with jobs.state() as db:
            legacy_id = db.execute(
                "INSERT INTO turns(source,prompt,thread,status) VALUES('wake/7','旧任务','main','running')"
            ).lastrowid
        code, out, _ = self.run_cli("status")
        st2 = json.loads(out)
        by_id = {x["id"]: x for x in st2["interrupted"]}
        self.assertEqual(by_id[legacy_id]["interrupted_reason"], "missing_lease")
        self.assertFalse(by_id[legacy_id]["side_effects_possible"])

    def test_multi_worker_no_preemption_no_false_interruption_and_thread_isolation(self):
        other_thread = "b" * 32
        jobs.send("主线第一条", thread="main")
        jobs.send("主线第二条", thread="main")
        jobs.send("支线独立任务", thread=other_thread)

        started_main = threading.Event()
        release_main = threading.Event()
        started_other = threading.Event()
        release_other = threading.Event()
        executed = []
        exec_lock = threading.Lock()

        def fake_popen(*args, **kwargs):
            # Determine which turn is launching via a lightweight probe on active running turns.
            with jobs.state() as db:
                rows = db.execute("SELECT id, thread, prompt FROM turns WHERE status='running' ORDER BY id").fetchall()
            with exec_lock:
                seen_ids = {x[0] for x in executed}
                target = next(r for r in rows if r["id"] not in seen_ids)
                executed.append((target["id"], target["thread"], target["prompt"]))
            if target["prompt"] == "主线第一条":
                return FakeProc(["__WAIT__", {"text": "主线1完成"}, {"done": True}],
                                on_start=lambda _: started_main.set(), release=release_main)
            if target["prompt"] == "支线独立任务":
                return FakeProc(["__WAIT__", {"text": "支线完成"}, {"done": True}],
                                on_start=lambda _: started_other.set(), release=release_other)
            return FakeProc([{"text": "主线2完成"}, {"done": True}])

        cfg = dict(engine="opencode", agent="offline", endpoint="")
        stop_a = threading.Event()
        stop_b = threading.Event()

        with patch.object(jobs, "config", return_value=cfg), \
             patch.object(jobs.subprocess, "Popen", side_effect=fake_popen):
            ta = threading.Thread(target=jobs.run, args=(stop_a,),
                                  kwargs={"worker_id": "worker-A", "lease_ttl": 3.0, "poll_interval": 0.05}, daemon=True)
            ta.start()
            self.assertTrue(started_main.wait(5), "worker-A did not start main turn 1")

            # Start worker-B while worker-A is actively running main turn 1!
            tb = threading.Thread(target=jobs.run, args=(stop_b,),
                                  kwargs={"worker_id": "worker-B", "lease_ttl": 3.0, "poll_interval": 0.05}, daemon=True)
            tb.start()
            self.assertTrue(started_other.wait(5), "worker-B should pick up independent thread")

            # Verify main turn 1 is STILL running (NOT marked interrupted by worker-B startup)
            # AND main turn 2 is STILL queued (NOT preempted/started concurrently on same thread!).
            main_turns = jobs.history("main")
            self.assertEqual([t["status"] for t in main_turns], ["running", "queued"])

            # Stop other_thread ONLY; main turn 1 on worker-A MUST stay running!
            jobs.stop(other_thread)
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                other_state = jobs.history(other_thread)[0]["status"]
                if other_state == "cancelled":
                    break
                time.sleep(0.05)
            self.assertEqual(jobs.history(other_thread)[0]["status"], "cancelled")
            self.assertEqual(jobs.history("main")[0]["status"], "running")

            # Release main turn 1 -> completes, then main turn 2 completes cleanly.
            release_main.set()
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                statuses = [t["status"] for t in jobs.history("main")]
                if statuses == ["done", "done"]:
                    break
                time.sleep(0.05)
            stop_a.set()
            stop_b.set()
            ta.join(3)
            tb.join(3)

        main_turns = jobs.history("main")
        self.assertEqual([t["status"] for t in main_turns], ["done", "done"])
        self.assertEqual([t["reply"] for t in main_turns], ["主线1完成", "主线2完成"])
        # Each turn executed at most once.
        ids = [x[0] for x in executed]
        self.assertEqual(len(ids), len(set(ids)))

    def test_stale_worker_cannot_overwrite_after_lease_loss(self):
        jobs.send("长任务")
        row = jobs.take(True, worker_id="worker-slow", lease_ttl=0.5)
        started = threading.Event()
        release = threading.Event()

        def fake_popen(*args, **kwargs):
            return FakeProc(["__WAIT__", {"text": "迟到结果"}, {"done": True}],
                            on_start=lambda _: started.set(), release=release)

        result = []

        def run_exec():
            result.append(jobs.execute(row, dict(engine="opencode", agent="offline", endpoint=""),
                                       worker_id="worker-slow", lease_ttl=0.5))

        with patch.object(jobs.subprocess, "Popen", side_effect=fake_popen):
            t = threading.Thread(target=run_exec, daemon=True)
            t.start()
            self.assertTrue(started.wait(3))
            # Force lease expiry and recovery by another worker.
            with jobs.state() as db:
                db.execute("BEGIN IMMEDIATE")
                db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?",
                           (time.time() - 10, row["id"]))
                recovered = jobs.recover_stale_turns(db, time.time())
                self.assertEqual(recovered, [row["id"]])
            release.set()
            t.join(3)

        self.assertEqual(result[0][0], "interrupted")
        turn = jobs.history()[0]
        self.assertEqual(turn["status"], "interrupted")
        self.assertNotIn("迟到结果", turn["reply"])

    def test_real_multiprocess_live_protection_and_kill_recovery(self):
        env = {**os.environ, "YOURRADAR_HOME": str(self.home), "PYTHONUTF8": "1"}
        root = str(jobs.ROOT)
        holder_code = (
            "import sys, time; sys.path.insert(0, %r); "
            "from core.runtime import jobs; "
            "jobs.send('子进程长任务'); "
            "row = jobs.take(True, worker_id='proc-worker-1', lease_ttl=30.0); "
            "print(row['id'], flush=True); "
            "time.sleep(30)" % root
        )
        proc = subprocess.Popen(
            [sys.executable, "-c", holder_code],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            turn_id = int(proc.stdout.readline().strip())
            # While proc is alive, real CLI `runtime status` MUST NOT mark turn_id interrupted!
            res_alive = subprocess.run(
                [sys.executable, "-X", "utf8", str(jobs.ROOT / "rovin.py"), "runtime", "status"],
                env=env, capture_output=True, encoding="utf-8", timeout=15, check=True,
            )
            st_alive = json.loads(res_alive.stdout)
            self.assertEqual(st_alive["counts"]["running"], 1)
            self.assertEqual(st_alive["counts"]["interrupted"], 0)
            self.assertEqual(st_alive["active"][0]["id"], turn_id)
            self.assertEqual(st_alive["active"][0]["pid"], proc.pid)

            # Hard-kill the worker process -> real CLI `runtime status` immediately recovers it!
            proc.kill()
            proc.wait(5)
            res_dead = subprocess.run(
                [sys.executable, "-X", "utf8", str(jobs.ROOT / "rovin.py"), "runtime", "status"],
                env=env, capture_output=True, encoding="utf-8", timeout=15, check=True,
            )
            st_dead = json.loads(res_dead.stdout)
            self.assertEqual(st_dead["counts"]["running"], 0)
            self.assertEqual(st_dead["counts"]["interrupted"], 1)
            self.assertEqual(st_dead["interrupted"][0]["id"], turn_id)
            self.assertEqual(st_dead["interrupted"][0]["interrupted_reason"], "worker_exited")
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(5)
            if proc.stdout:
                proc.stdout.close()
            if proc.stderr:
                proc.stderr.close()

    def test_v1_schema_migration_and_invalid_config_durability(self):
        # Build a realistic legacy v1 runtime.db before jobs.state() touches it.
        db_path = self.home / "runtime.db"
        conn = sqlite3.connect(db_path)
        try:
            with conn:
                conn.executescript("""
                    CREATE TABLE jobs(id INTEGER PRIMARY KEY AUTOINCREMENT, due REAL, period INTEGER, reason TEXT, paused INTEGER DEFAULT 0);
                    CREATE TABLE turns(id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT, prompt TEXT, reply TEXT DEFAULT '', status TEXT DEFAULT 'queued', thread TEXT NOT NULL DEFAULT 'main', activity TEXT NOT NULL DEFAULT '{}');
                    CREATE TABLE thread_meta(thread TEXT PRIMARY KEY, title TEXT, deleted REAL, is_main INTEGER DEFAULT 0);
                    CREATE TABLE sessions(binding TEXT PRIMARY KEY, native_id TEXT);
                    INSERT INTO jobs(due, period, reason, paused) VALUES(1.0, NULL, '旧版到期任务', 0);
                    INSERT INTO turns(source, prompt, reply, status, thread, activity) VALUES('user', '崩溃旧任务', '部分输出', 'running', 'main', '{"started":1000}');
                    PRAGMA user_version=1;
                """)
        finally:
            conn.close()

        # Even if config(True) fails temporarily, run() still recovers stale turn and enqueues due job durably!
        stop = threading.Event()
        calls = {"n": 0}

        def bad_config(_secret=False):
            calls["n"] += 1
            if calls["n"] >= 2:
                stop.set()
            raise ValueError("初筛与 Agent 请选择不同的模型")

        with patch.object(jobs, "config", side_effect=bad_config):
            jobs.run(stop, worker_id="w-recover", poll_interval=0.01)

        turns = jobs.history() + jobs.history(jobs.AUTOMATION)
        self.assertEqual([(t["source"], t["status"]) for t in turns], [("user", "interrupted"), ("wake/1", "queued")])
        self.assertIn("部分输出", turns[0]["reply"])
        self.assertIn("未自动重放", turns[0]["reply"])

    def test_legacy_wakes_move_without_touching_chat_or_usage(self):
        with jobs.state() as db:
            db.execute("PRAGMA user_version=3")
            db.execute("INSERT INTO turns(source,prompt,thread,status,activity) VALUES('wake/-1','scheduled','main','failed',?)",
                       (json.dumps({"usage":{"totalTokens":123}}),))
            db.execute("INSERT INTO turns(source,prompt,thread,status) VALUES('user','question','main','done')")
        self.assertEqual([t["prompt"] for t in jobs.history()], ["question"])
        self.assertEqual(jobs.thread_list()["threads"][0]["title"], "question")
        old, = jobs.history(jobs.AUTOMATION)
        self.assertEqual(old["activity"]["usage"]["totalTokens"],123)
        self.assertEqual(old["status"],"failed")
        with self.assertRaises(ValueError):
            jobs.send("cannot chat here", jobs.AUTOMATION)

    def test_slow_automatic_turn_cannot_block_chat_or_be_stopped_by_it(self):
        entered, release, answered, stop = (threading.Event() for _ in range(4))
        def perform(row, *args, **kwargs):
            if row["source"] == "user":
                answered.set()
            else:
                entered.set()
                release.wait(6)
            return "done", "ok"
        with jobs.state() as db:
            db.execute("INSERT INTO jobs(due,reason) VALUES(1,'slow')")
        workers = [threading.Thread(target=jobs.run, args=(stop,),
                   kwargs={"automatic":a,"poll_interval":.02}) for a in (True,False)]
        with patch.object(jobs,"config",return_value=dict(engine="codex",agent="test")), patch.object(jobs,"execute",perform):
            try:
                for worker in workers:
                    worker.start()
                self.assertTrue(entered.wait(3))
                self.assertFalse(jobs.history())
                self.assertEqual(jobs.thread_list()["threads"],[])
                jobs.stop("main")
                jobs.send("hello")
                self.assertTrue(answered.wait(3))
                row, = jobs.history(jobs.AUTOMATION)
                self.assertEqual(row["status"],"running")
                jobs.stop(jobs.AUTOMATION,row["id"]+1)
                with jobs.state() as db:
                    self.assertEqual(db.execute("SELECT cancel_requested FROM turn_leases WHERE turn_id=?",(row["id"],)).fetchone()[0],0)
                jobs.stop(jobs.AUTOMATION,row["id"])
                with jobs.state() as db:
                    self.assertEqual(db.execute("SELECT cancel_requested FROM turn_leases WHERE turn_id=?",(row["id"],)).fetchone()[0],1)
            finally:
                release.set()
                stop.set()
                for worker in workers:
                    worker.join(5)

    def test_concurrent_workers_due_jobs_no_missed_or_duplicates(self):
        t0 = time.time() - 10
        with jobs.state() as db:
            db.execute("BEGIN IMMEDIATE")
            for i in range(5):
                db.execute("INSERT INTO jobs(due,period,reason,paused) VALUES(?,NULL,?,0)", (t0, f"并发任务-{i}"))

        barrier = threading.Barrier(4)
        claimed = []
        lock = threading.Lock()
        errors = []

        def worker(idx):
            try:
                barrier.wait(5)
                while True:
                    row = jobs.take(True, worker_id=f"race-w{idx}", lease_ttl=10.0)
                    if not row:
                        break
                    with lock:
                        claimed.append(row["id"])
                    time.sleep(0.01)
                    with jobs.state() as db:
                        db.execute("BEGIN IMMEDIATE")
                        db.execute("UPDATE turns SET status='done' WHERE id=?", (row["id"],))
                        db.execute("DELETE FROM turn_leases WHERE turn_id=?", (row["id"],))
            except Exception as exc:
                with lock:
                    errors.append(exc)

        threads = [threading.Thread(target=worker, args=(i,)) for i in range(4)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(10)

        self.assertEqual(errors, [])
        self.assertEqual(len(claimed), 5)
        self.assertEqual(len(set(claimed)), 5)
        self.assertEqual(len(jobs.history(jobs.AUTOMATION)), 5)
        self.assertTrue(all(t["status"] == "done" for t in jobs.history(jobs.AUTOMATION)))

    def test_review_regressions_stop_races_sessions_tools_signal_and_readonly_status(self):
        cfg = dict(engine="opencode", agent="offline", endpoint="")

        # 1A: stop() right between execute() finish and run() commit must NOT poison next turn or leak _turn_stops.
        jobs.send("turn-1")
        r1 = jobs.take(True, worker_id="w1")
        with patch.object(jobs.subprocess, "Popen", return_value=FakeProc([{"text": "ok1"}, {"done": True}])):
            st1, rep1 = jobs.execute(r1, cfg, worker_id="w1")
        jobs.stop("main")
        with jobs.state() as db:
            db.execute("UPDATE turns SET status=?, reply=? WHERE id=?", (st1, rep1, r1["id"]))
            db.execute("DELETE FROM turn_leases WHERE turn_id=?", (r1["id"],))
        jobs.send("turn-2")
        r2 = jobs.take(True, worker_id="w1")
        with patch.object(jobs.subprocess, "Popen", return_value=FakeProc([{"text": "ok2"}, {"done": True}])):
            st2, rep2 = jobs.execute(r2, cfg, worker_id="w1")
        self.assertEqual((st2, rep2), ("done", "ok2"))
        self.assertEqual(len(jobs._turn_stops), 0)
        with jobs.state() as db:
            db.execute("UPDATE turns SET status='done', reply='ok2' WHERE id=?", (r2["id"],))
            db.execute("DELETE FROM turn_leases WHERE turn_id=?", (r2["id"],))

        # 1B: stop() with stale running turn recovers it and cancels queued user turn without poisoning future turns.
        jobs.send("stale-run")
        rs = jobs.take(True, worker_id="dead-w", lease_ttl=1.0)
        with jobs.state() as db:
            db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?", (time.time() - 10, rs["id"]))
        jobs.send("queued-cancel-me")
        jobs.stop("main")
        tail = [(t["prompt"], t["status"]) for t in jobs.history("main")[-2:]]
        self.assertEqual(tail, [("stale-run", "interrupted"), ("queued-cancel-me", "cancelled")])
        self.assertIsNone(jobs.take(True, worker_id="w2"))

        # 2 & 5: Stale worker neither spawns Popen before start nor overwrites sessions.native_id after lease loss.
        jobs.send("pre-expired")
        r_pre = jobs.take(True, worker_id="w-pre", lease_ttl=1.0)
        with jobs.state() as db:
            db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?", (time.time() - 5, r_pre["id"]))
            jobs.recover_stale_turns(db, time.time())
        with patch.object(jobs.subprocess, "Popen", side_effect=AssertionError("must not spawn Popen")):
            self.assertEqual(jobs.execute(r_pre, cfg, worker_id="w-pre"), ("interrupted", ""))

        jobs.send("stale-session")
        r_sess = jobs.take(True, worker_id="w-old", lease_ttl=0.5)
        binding = jobs.session_key(r_sess, cfg)
        started, release = threading.Event(), threading.Event()
        out_box = []
        with patch.object(
            jobs.subprocess, "Popen",
            side_effect=lambda *a, **k: FakeProc(
                ["__WAIT__", {"session": "OLD-SID", "text": "late"}, {"done": True}],
                on_start=lambda _: started.set(), release=release,
            ),
        ):
            th = threading.Thread(target=lambda: out_box.append(jobs.execute(r_sess, cfg, worker_id="w-old", lease_ttl=0.5)))
            th.start()
            self.assertTrue(started.wait(3))
            with jobs.state() as db:
                db.execute("BEGIN IMMEDIATE")
                db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?", (time.time() - 10, r_sess["id"]))
                jobs.recover_stale_turns(db, time.time())
                db.execute("INSERT OR REPLACE INTO sessions VALUES(?,?)", (binding, "NEW-SID"))
            release.set()
            th.join(3)
        self.assertEqual(out_box[0][0], "interrupted")
        with jobs.state() as db:
            self.assertEqual(db.execute("SELECT native_id FROM sessions WHERE binding=?", (binding,)).fetchone()[0], "NEW-SID")

        # 3 & read-only status vs --recover: in-flight tool converges to 'interrupted'; default status does NOT mutate DB.
        jobs.send("tool-crash")
        r_tool = jobs.take(True, worker_id="w-tool", lease_ttl=1.0)
        act = {"started": int(time.time() * 1000) - 1000, "tools": {"c1": {"id": "c1", "status": "running", "summary": "cmd"}}}
        with jobs.state() as db:
            db.execute("UPDATE turns SET activity=? WHERE id=?", (json.dumps(act), r_tool["id"]))
            db.execute("UPDATE turn_leases SET lease_until=? WHERE turn_id=?", (time.time() - 5, r_tool["id"]))
        code, out, _ = self.run_cli("status")
        self.assertEqual(code, 0)
        st_ro = json.loads(out)
        stale_item = next(x for x in st_ro["interrupted"] if x["id"] == r_tool["id"])
        self.assertTrue(stale_item["stale"])
        self.assertEqual(stale_item["tools"][0]["status"], "interrupted")
        with jobs.state() as db:
            self.assertEqual(db.execute("SELECT status FROM turns WHERE id=?", (r_tool["id"],)).fetchone()[0], "running")
        code, _, _ = self.run_cli("status", "--recover")
        self.assertEqual(code, 0)
        persisted = next(t for t in jobs.history("main") if t["id"] == r_tool["id"])
        self.assertEqual(persisted["status"], "interrupted")
        self.assertEqual(persisted["activity"]["tools"]["c1"]["status"], "interrupted")

        # 4: signal --reason supports long watcher summaries (up to 16000 chars).
        code, out, _ = self.run_cli("signal", "--reason", "A" * 1200)
        self.assertEqual(code, 0)
        self.assertTrue(int(out) > 0)

        # 6: history() tolerates empty/malformed activity JSON.
        with jobs.state() as db:
            bad_id = db.execute("INSERT INTO turns(source,prompt,thread,status,activity) VALUES('user','hi','main','done','')").lastrowid
        bad_turn = next(t for t in jobs.history("main") if t["id"] == bad_id)
        self.assertEqual(bad_turn["activity"], {})

        # 7: Windows 64-bit ctypes OpenProcess/CloseHandle restype/argtypes explicitly typed.
        if os.name == "nt":
            from ctypes import wintypes
            self.assertIs(jobs._kernel32.OpenProcess.restype, wintypes.HANDLE)
            self.assertEqual(jobs._kernel32.OpenProcess.argtypes, [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD])
            self.assertEqual(jobs._kernel32.CloseHandle.argtypes, [wintypes.HANDLE])

    def test_authorization_scope_preserved(self):
        jobs.send("自动任务", review="auto")
        row = dict(jobs.take(True))
        row["source"] = "wake/1"
        fake = FakeProc([{"approval": {"id": 9, "title": "写文件", "detail": "x"}}, {"text": "已降级简报"}, {"done": True}])
        with patch.object(jobs.subprocess, "Popen", return_value=fake), \
             patch.object(jobs, "ask", side_effect=AssertionError("auto wake must not ask")):
            status, reply = jobs.execute(row, dict(engine="opencode", agent="offline", endpoint=""))
        self.assertEqual(status, "done")
        self.assertIn("已拒绝", reply)
        req, ans = map(json.loads, fake.stdin.getvalue().splitlines())
        self.assertFalse(req["review"])
        self.assertFalse(ans["allow"])


if __name__ == "__main__":
    unittest.main()
