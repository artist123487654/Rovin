"""Durable wakeups and independent native conversations per thread and engine/model."""
import argparse
import ctypes
import hashlib
import json
import os
import secrets
import re
import sqlite3
import subprocess
import sys
import threading
import time
from contextlib import contextmanager
from core.usage import turn_usage
from core.language import content_language
from core.runtime.messages import message
from core.settings import HOME, WORK, ROOT, config

stop_turn = threading.Event()
SCHEMA_VERSION = 4
AUTOMATION = "automation"  # Reserved for background turns; never a chat thread.
LEASE_TTL = 15.0
LEASE_RENEW = 4.0

_kernel32 = None
if os.name == "nt":
    from ctypes import wintypes
    _kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _kernel32.OpenProcess.restype = wintypes.HANDLE
    _kernel32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    _kernel32.GetExitCodeProcess.restype = wintypes.BOOL
    _kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    _kernel32.CloseHandle.restype = wintypes.BOOL


def _msg(code, **values):
    return message(content_language(HOME), code, **values)


def _pid_alive(pid):
    if not isinstance(pid, int) or pid <= 0:
        return False
    if pid == os.getpid():
        return True
    if _kernel32 is not None:
        handle = _kernel32.OpenProcess(0x1000, False, pid)
        if not handle:
            return ctypes.get_last_error() == 5
        try:
            code = ctypes.wintypes.DWORD()
            return bool(_kernel32.GetExitCodeProcess(handle, ctypes.byref(code))) and code.value == 259
        finally:
            _kernel32.CloseHandle(handle)
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except OSError:
        return False


def _ensure_schema(db):
    if db.execute("PRAGMA user_version").fetchone()[0] >= SCHEMA_VERSION:
        return
    try:
        db.execute("PRAGMA journal_mode=WAL")
    except sqlite3.Error:
        pass
    db.execute("BEGIN IMMEDIATE")
    if db.execute("PRAGMA user_version").fetchone()[0] >= SCHEMA_VERSION:
        db.commit()
        return
    for ddl in (
        "CREATE TABLE IF NOT EXISTS jobs(id INTEGER PRIMARY KEY AUTOINCREMENT, due REAL, period INTEGER, reason TEXT, paused INTEGER DEFAULT 0)",
        "CREATE TABLE IF NOT EXISTS turns(id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT, prompt TEXT, reply TEXT DEFAULT '', status TEXT DEFAULT 'queued')",
        "CREATE TABLE IF NOT EXISTS thread_meta(thread TEXT PRIMARY KEY, title TEXT, deleted REAL, is_main INTEGER DEFAULT 0)",
        "CREATE TABLE IF NOT EXISTS radar_checkpoint(slot INTEGER PRIMARY KEY,turn_id INTEGER,started TEXT,versions TEXT)",
        "CREATE TABLE IF NOT EXISTS temporary_sessions(turn_id INTEGER PRIMARY KEY, native_id TEXT, retry_at REAL DEFAULT 0)",
        "CREATE TABLE IF NOT EXISTS sessions(binding TEXT PRIMARY KEY, native_id TEXT)",
        "CREATE TABLE IF NOT EXISTS turn_leases(turn_id INTEGER PRIMARY KEY, worker_id TEXT NOT NULL, pid INTEGER NOT NULL, lease_until REAL NOT NULL, updated_at REAL NOT NULL DEFAULT 0, cancel_requested INTEGER NOT NULL DEFAULT 0)",
    ):
        db.execute(ddl)
    fields = {r["name"] for r in db.execute("PRAGMA table_info(turns)")}
    for name, default in (("thread", "main"), ("activity", "{}")):
        if name not in fields:
            db.execute(f"ALTER TABLE turns ADD COLUMN {name} TEXT NOT NULL DEFAULT '{default}'")
    db.execute("CREATE INDEX IF NOT EXISTS thread_turns ON turns(thread,id)")
    db.execute("CREATE INDEX IF NOT EXISTS turns_status_source ON turns(status,source,id)")
    # Preserve IDs, usage, results and the research checkpoint when upgrading.
    db.execute("UPDATE turns SET thread=? WHERE source!='user' AND thread!=?", (AUTOMATION, AUTOMATION))
    db.execute(f"PRAGMA user_version={SCHEMA_VERSION}")
    db.commit()


@contextmanager
def state():
    db = sqlite3.connect(HOME / "runtime.db", timeout=10)
    db.row_factory = sqlite3.Row
    try:
        db.execute("PRAGMA busy_timeout=10000")
        _ensure_schema(db)
        with db:
            yield db
    finally:
        db.close()


def primary(db):
    row = db.execute("SELECT thread FROM thread_meta WHERE is_main=1").fetchone()
    return row[0] if row else "main"


def _parse_activity(raw):
    try:
        data = json.loads(raw or "{}")
        return data if isinstance(data, dict) else {}
    except (TypeError, json.JSONDecodeError):
        return {}


def _analysis_config():
    from core.tools.radar.triage import TriageConfig
    cfg = TriageConfig(
        api_key="",
        wake_enabled=os.getenv("YOURRADAR_TRIAGE_WAKE_ENABLED", "1").lower().strip()
        not in ("false", "0", "off", "no"),
    )
    cfg.apply_json_overrides(HOME / "TRIAGE_CONFIG.json")
    enabled = cfg.enabled and cfg.wake_enabled
    return enabled, round(cfg.analysis_interval_hours * 3600) if enabled else 0


def signal_radar(expected_turn=None):
    wake_enabled, period = _analysis_config()
    if not wake_enabled or period > 0:
        return False
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        if expected_turn is not None:
            checkpoint = db.execute("SELECT turn_id FROM radar_checkpoint WHERE slot=1").fetchone()
            if (checkpoint[0] if checkpoint else 0) != expected_turn:
                return False
        cur = db.execute("""INSERT INTO turns(source,prompt,thread)
           SELECT 'radar',?,?
           WHERE NOT EXISTS(SELECT 1 FROM turns WHERE source='radar' AND status IN ('queued','running'))""", (_msg("radar"), AUTOMATION))
        return cur.rowcount > 0


def validate_thread(thread):
    if thread != "main" and (not isinstance(thread, str) or len(thread) != 32 or
                             any(ch not in "0123456789abcdef" for ch in thread)):
        raise ValueError()


_lock = threading.Lock()
_pending = {}
_turn_stops = {}
_thread_stops = {}  # legacy empty placeholder; active stops are tracked per turn_id in _turn_stops


def approval(thread, decision=None):
    validate_thread(thread)
    with _lock:
        item = _pending.get(thread)
        if decision is None:
            return item[0] if item else None
        if not item or item[0]["id"] != decision.get("id") or item[1].is_set():
            return {"error": _msg("expired")}
        item[2] = decision.get("allow") is True
        item[1].set()
        return {"ok": True}


def ask(thread, request, proc, cancel=None):
    info = {"id": secrets.token_hex(16), "title": request["title"], "detail": request["detail"]}
    if request.get("code"):
        info["code"] = request["code"]
    item = [info, threading.Event(), False]
    with _lock:
        _pending[thread] = item
    try:
        deadline = time.monotonic() + 120
        while (time.monotonic() < deadline and not stop_turn.is_set()
               and not (cancel and cancel.is_set()) and proc.poll() is None):
            if item[1].wait(.2):
                return item[2] and not stop_turn.is_set() and not (cancel and cancel.is_set())
        if time.monotonic() >= deadline:
            request["timed_out"] = True
        return False
    finally:
        with _lock:
            _pending.pop(thread, None)


def send(text, thread="main", effort="auto", review=False):
    validate_thread(thread)
    if not isinstance(effort, str) or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}", effort):
        raise ValueError()
    if not isinstance(text, str) or not text.strip() or len(text) > 16000:
        raise ValueError()
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        if db.execute("SELECT 1 FROM thread_meta WHERE thread=? AND deleted IS NOT NULL", (thread,)).fetchone():
            raise ValueError("deleted thread")
        db.execute("INSERT INTO turns(source,prompt,thread,activity) VALUES('user',?,?,?)",
                   (text, thread, json.dumps({"effort": effort, "review": "auto" if review == "auto" else review is True})))


def history(thread="main", before=None):
    if thread != AUTOMATION:
        validate_thread(thread)
    with state() as db:
        rows = db.execute("SELECT * FROM turns WHERE thread=? AND id<? ORDER BY id DESC LIMIT 60",
                          (thread, int(before) if before else 2**63 - 1))
        result = [{**dict(r), "activity": _parse_activity(r["activity"])} for r in rows][::-1]
        for turn in result:
            turn_usage(turn["activity"])
        return result


def thread_list():
    with state() as db:
        db.execute("BEGIN")
        main = primary(db)
        entries = db.execute("""
            WITH first_turn AS (
                SELECT thread, min(id) AS first_id, max(id) AS latest
                FROM turns WHERE source='user' GROUP BY thread
            ), ids AS (
                SELECT thread FROM first_turn UNION SELECT thread FROM thread_meta
            )
            SELECT ids.thread, coalesce(m.title, substr(t.prompt,1,120), ?) AS title,
                   m.deleted, m.title IS NOT NULL AS named
            FROM ids LEFT JOIN first_turn USING(thread)
            LEFT JOIN turns t ON t.id=first_id LEFT JOIN thread_meta m ON m.thread=ids.thread
            ORDER BY latest DESC
        """, (_msg("thread"),))
        result = {"main": main, "threads": [], "deleted": []}
        for row in entries:
            result["deleted" if row["deleted"] else "threads"].append(dict(row))
        result["deleted"].sort(key=lambda item: item["deleted"], reverse=True)
        return result


def edit_thread(thread, action, title=None):
    validate_thread(thread)
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        meta = db.execute("SELECT * FROM thread_meta WHERE thread=?", (thread,)).fetchone()
        deleted = bool(meta and meta["deleted"])
        if action in ("restore", "purge"):
            if not deleted:
                return _msg("not_deleted")
            if action == "restore":
                db.execute("UPDATE thread_meta SET deleted=NULL WHERE thread=?", (thread,))
            else:
                db.execute("DELETE FROM turns WHERE thread=?", (thread,))
                db.execute("DELETE FROM thread_meta WHERE thread=?", (thread,))
                if thread == "main":
                    db.execute("DELETE FROM sessions WHERE instr(binding, ':')=0")
                else:
                    db.execute("DELETE FROM sessions WHERE substr(binding,-33)=?", (":" + thread,))
            return
        if deleted:
            return _msg("deleted")
        if action == "rename":
            if not isinstance(title, str) or not 1 <= len(title.strip()) <= 80:
                return _msg("bad_name")
            db.execute("""INSERT INTO thread_meta(thread,title) VALUES(?,?)
                ON CONFLICT(thread) DO UPDATE SET title=excluded.title""", (thread, title.strip()))
        elif action == "primary":
            db.execute("UPDATE thread_meta SET is_main=0 WHERE is_main=1")
            db.execute("""INSERT INTO thread_meta(thread,is_main) VALUES(?,1)
                ON CONFLICT(thread) DO UPDATE SET is_main=1""", (thread,))
        elif action == "delete":
            if primary(db) == thread:
                return _msg("set_primary")
            recover_stale_turns(db, time.time(), include_unleased=False)
            if db.execute("SELECT 1 FROM turns WHERE thread=? AND status IN ('queued','running')",
                          (thread,)).fetchone():
                return _msg("stop_first")
            db.execute("""INSERT INTO thread_meta(thread,deleted) VALUES(?,?)
                ON CONFLICT(thread) DO UPDATE SET deleted=excluded.deleted""", (thread, time.time()))
        else:
            raise ValueError()


def stop(thread, turn_id=None):
    if thread == AUTOMATION:
        if type(turn_id) is not int or turn_id <= 0:
            raise ValueError("Missing automatic turn ID")
    else:
        validate_thread(thread)
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        recover_stale_turns(db, time.time(), include_unleased=False)
        running = [r["id"] for r in db.execute(
            "SELECT id FROM turns WHERE thread=? AND status='running' AND (? IS NULL OR id=?)",
            (thread, turn_id, turn_id)
        ).fetchall()]
        if running:
            db.executemany("UPDATE turn_leases SET cancel_requested=1 WHERE turn_id=?", [(i,) for i in running])
            with _lock:
                for tid in running:
                    ev = _turn_stops.get(tid)
                    if ev is not None:
                        ev.set()
        elif thread == AUTOMATION:
            db.execute("UPDATE turns SET status='cancelled' WHERE thread=? AND id=? AND status='queued'",
                       (thread, turn_id))
        else:
            db.execute("UPDATE turns SET status='cancelled' WHERE thread=? AND status='queued' AND source='user'", (thread,))


def duration(value):
    raw = (value or "").strip().lower()
    units = {"s": 1, "m": 60, "h": 3600, "d": 86400}
    if len(raw) < 2 or raw[-1] not in units:
        raise ValueError(_msg("duration"))
    n = int(raw[:-1]) * units[raw[-1]]
    if n < 1:
        raise ValueError(_msg("positive"))
    return n


def _lease_active(row, now):
    if not row["worker_id"]:
        return False, "missing_lease"
    if row["lease_until"] is None or row["lease_until"] <= now:
        return False, "lease_expired"
    if not _pid_alive(row["pid"]):
        return False, "worker_exited"
    return True, ""


def _finalize_interrupted_tools(activity):
    tools = activity.get("tools")
    if isinstance(tools, dict):
        for tool in tools.values():
            if isinstance(tool, dict) and tool.get("status") == "running":
                tool["status"] = "interrupted"


def recover_stale_turns(db, now=None, include_unleased=True):
    """Mark only dead or lease-expired running turns as interrupted. Never touch active workers."""
    now = time.time() if now is None else now
    rows = db.execute("""
        SELECT t.id, t.reply, t.activity, l.worker_id, l.pid, l.lease_until
        FROM turns t LEFT JOIN turn_leases l ON l.turn_id = t.id
        WHERE t.status='running'
    """).fetchall()
    recovered = []
    for row in rows:
        if not include_unleased and not row["worker_id"]:
            continue
        active, reason = _lease_active(row, now)
        if active:
            continue
        activity = _parse_activity(row["activity"])
        _finalize_interrupted_tools(activity)
        activity["interrupted_at"] = int(now * 1000)
        activity["interrupted_reason"] = reason
        if "started" in activity and "elapsed" not in activity:
            activity["elapsed"] = max(0, int(now * 1000) - int(activity["started"]))
        reply = row["reply"] or ""
        note = _msg("interrupted")
        if not reply.endswith(note):
            reply = "\n".join(filter(None, [reply.strip(), note]))
            activity["systemNotes"] = [{"code": "interrupted", "text": note}]
        db.execute("UPDATE turns SET status='interrupted', reply=?, activity=? WHERE id=? AND status='running'",
                   (reply, json.dumps(activity, ensure_ascii=False), row["id"]))
        db.execute("DELETE FROM turn_leases WHERE turn_id=?", (row["id"],))
        recovered.append(row["id"])
    db.execute("DELETE FROM turn_leases WHERE turn_id NOT IN (SELECT id FROM turns WHERE status='running')")
    return recovered


def _poll_lease(turn_id, worker_id, ttl=LEASE_TTL, renew=True):
    now = time.time()
    with state() as db:
        if renew:
            db.execute("BEGIN IMMEDIATE")
        row = db.execute(
            """SELECT l.cancel_requested FROM turn_leases l
               JOIN turns t ON t.id = l.turn_id
               WHERE l.turn_id=? AND l.worker_id=? AND t.status='running'""",
            (turn_id, worker_id),
        ).fetchone()
        if not row:
            return False, False
        if renew:
            db.execute("UPDATE turn_leases SET lease_until=?, updated_at=? WHERE turn_id=? AND worker_id=?",
                       (now + ttl, now, turn_id, worker_id))
        return True, bool(row["cancel_requested"])


def _format_job(row, now):
    item = dict(row)
    item["managed"] = item["id"] < 0
    if item.get("due") is not None:
        try:
            item["due_local"] = time.strftime("%Y-%m-%d %H:%M:%S %z", time.localtime(item["due"]))
        except (OverflowError, OSError, ValueError):
            pass
    item["overdue"] = bool(not item["paused"] and item["due"] is not None and item["due"] <= now)
    item["due_in"] = round(item["due"] - now, 1) if item["due"] is not None else None
    return item


def _effective_jobs(db, now):
    """Read-only view of jobs synchronized with TRIAGE_CONFIG.json without mutating SQLite."""
    rows = [dict(r) for r in db.execute("SELECT * FROM jobs ORDER BY paused, due, id").fetchall()]
    _, period = _analysis_config()
    managed = next((r for r in rows if r["id"] == -1), None)
    user_jobs = [r for r in rows if r["id"] != -1]
    result = []
    if period:
        if managed and managed["period"] == period:
            result.append({**managed, "paused": 0, "reason": _msg("analysis")})
        else:
            result.append({"id": -1, "due": now + period, "period": period, "reason": _msg("analysis"), "paused": 0})
    result.extend(user_jobs)
    return [_format_job(r, now) for r in result]


def _clean_reason(value, parser, default=None):
    if value is None:
        return default
    text = value.strip()
    if not text:
        parser.error(_msg("empty_reason"))
    if len(text) > 16000:
        parser.error(_msg("reason_length"))
    return text


def _interrupted_entry(r, act, *, now=None, reason=None, stale=False):
    tools = list((act.get("tools") or {}).values())
    partial = (r["reply"] or "").replace(_msg("interrupted"), "").strip()
    item = {
        "id": r["id"], "source": r["source"], "thread": r["thread"], "prompt": r["prompt"],
        "reply": "\n".join(filter(None, [partial, _msg("interrupted")])) if stale else r["reply"],
        "started": act.get("started"),
        "interrupted_at": int(now * 1000) if stale else act.get("interrupted_at"),
        "interrupted_reason": reason if stale else act.get("interrupted_reason"),
        "tools": tools,
        "side_effects_possible": bool(act.get("started") or tools or partial),
    }
    if stale:
        item["stale"] = True
    return item


def _status_payload(db, now, limit=20):
    counts = {k: 0 for k in ("queued", "running", "interrupted", "done", "failed", "cancelled")}
    for r in db.execute("SELECT status, count(*) AS c FROM turns GROUP BY status"):
        counts[r["status"]] = r["c"]
    active, stale_list = [], []
    for r in db.execute("""
        SELECT t.id, t.source, t.thread, t.prompt, t.reply, t.activity,
               l.worker_id, l.pid, l.lease_until, l.cancel_requested
        FROM turns t LEFT JOIN turn_leases l ON l.turn_id = t.id
        WHERE t.status='running' ORDER BY t.id ASC
    """):
        act = _parse_activity(r["activity"])
        ok, reason = _lease_active(r, now)
        if ok:
            active.append({
                "id": r["id"], "source": r["source"], "thread": r["thread"],
                "worker_id": r["worker_id"], "pid": r["pid"], "lease_until": r["lease_until"],
                "cancel_requested": bool(r["cancel_requested"]),
                "started": act.get("started"), "tools": list((act.get("tools") or {}).values()),
            })
        else:
            _finalize_interrupted_tools(act)
            counts["running"] = max(0, counts["running"] - 1)
            counts["interrupted"] += 1
            stale_list.append(_interrupted_entry(r, act, now=now, reason=reason, stale=True))
    queued = [dict(r) for r in db.execute(
        "SELECT id, source, thread, prompt FROM turns WHERE status='queued' ORDER BY (source='user') DESC, id ASC"
    )]
    persisted = [
        _interrupted_entry(r, _parse_activity(r["activity"]))
        for r in db.execute(
            "SELECT id, source, thread, prompt, reply, activity FROM turns WHERE status='interrupted' ORDER BY id DESC LIMIT ?",
            (limit,),
        )
    ]
    return {
        "now": now, "jobs": _effective_jobs(db, now), "counts": counts,
        "active": active, "queued": queued,
        "interrupted": sorted(stale_list + persisted, key=lambda x: x["id"], reverse=True)[:limit],
    }


def cli(argv):
    parser = argparse.ArgumentParser(prog="runtime")
    parser.add_argument("action", choices=["wake", "list", "status", "update", "pause", "resume", "cancel", "signal"])
    parser.add_argument("id", type=int, nargs="?")
    parser.add_argument("--reason", default=None)
    parser.add_argument("--limit", type=int, help=_msg("limit_help"))
    parser.add_argument("--recover", action="store_true", help=_msg("recover_help"))
    timing = parser.add_mutually_exclusive_group()
    timing.add_argument("--after", type=duration)
    timing.add_argument("--every", type=duration)
    args = parser.parse_args(argv)
    if args.limit is not None and args.limit < 1:
        parser.error(_msg("limit"))
    if args.recover and args.action != "status":
        parser.error(_msg("recover"))
    with state() as db:
        now = time.time()
        if args.action == "wake":
            if args.id is not None:
                parser.error(_msg("wake_id"))
            delay = args.after or args.every
            if not delay:
                parser.error(_msg("period"))
            reason = _clean_reason(args.reason, parser, default=_msg("scheduled"))
            db.execute("BEGIN IMMEDIATE")
            # Repeating the same named schedule shouldn't reset the next deadline.
            if args.every and args.reason:
                existing = db.execute("""SELECT id FROM jobs WHERE id>0 AND paused=0
                    AND period=? AND reason=? ORDER BY id LIMIT 1""", (args.every, reason)).fetchone()
                if existing:
                    print(existing["id"])
                    return 0
            print(db.execute("INSERT INTO jobs(due,period,reason,paused) VALUES(?,?,?,0)",
                             (now + delay, args.every, reason)).lastrowid)
            return 0
        if args.action in ("list", "status"):
            if args.id is not None or args.after or args.every or args.reason is not None:
                parser.error(_msg("invalid_arguments", action=args.action))
            if args.action == "list":
                print(json.dumps(_effective_jobs(db, now)[:args.limit], ensure_ascii=False))
                return 0
            if args.recover:
                db.execute("BEGIN IMMEDIATE")
                sync_analysis(db, now)
                recover_stale_turns(db, now)
            print(json.dumps(_status_payload(db, now, args.limit or 20), ensure_ascii=False))
            return 0
        if args.action == "signal":
            if args.id is not None or args.after or args.every:
                parser.error(_msg("signal"))
            reason = _clean_reason(args.reason, parser, default=_msg("scheduled"))
            db.execute("BEGIN IMMEDIATE")
            print(db.execute("INSERT INTO turns(source,prompt,thread) VALUES('event',?,?)",
                             (reason, AUTOMATION)).lastrowid)
            return 0
        if args.id is None or args.id <= 0:
            parser.error(_msg("positive_id"))
        if args.action != "update" and (args.after or args.every or args.reason is not None):
            parser.error(_msg("no_changes", action=args.action))
        if args.action == "update" and not (args.after or args.every or args.reason is not None):
            parser.error(_msg("update"))
        reason = _clean_reason(args.reason, parser) if args.action == "update" else None
        db.execute("BEGIN IMMEDIATE")
        row = db.execute("SELECT * FROM jobs WHERE id=?", (args.id,)).fetchone()
        if not row:
            print(_msg("missing", id=args.id), file=sys.stderr)
            return 1
        source = "wake/" + str(args.id)
        if args.action == "update":
            timing_changed = bool(args.after or args.every)
            due = now + (args.after or args.every) if timing_changed else row["due"]
            period = None if args.after else (args.every or row["period"])
            new_reason = reason if reason is not None else row["reason"]
            db.execute("UPDATE jobs SET due=?, period=?, reason=? WHERE id=?", (due, period, new_reason, args.id))
            if timing_changed:
                db.execute("DELETE FROM turns WHERE source=? AND status='queued'", (source,))
            elif reason is not None:
                db.execute("UPDATE turns SET prompt=? WHERE source=? AND status='queued'", (new_reason, source))
        elif args.action == "cancel":
            db.execute("DELETE FROM jobs WHERE id=?", (args.id,))
            db.execute("DELETE FROM turns WHERE source=? AND status='queued'", (source,))
            print(json.dumps({"cancelled": args.id}, ensure_ascii=False))
            return 0
        else:
            paused = 1 if args.action == "pause" else 0
            db.execute("UPDATE jobs SET paused=? WHERE id=?", (paused, args.id))
            if paused:
                db.execute("DELETE FROM turns WHERE source=? AND status='queued'", (source,))
        updated = db.execute("SELECT * FROM jobs WHERE id=?", (args.id,)).fetchone()
        print(json.dumps(_format_job(updated, now), ensure_ascii=False))
        return 0


def sync_analysis(db, now):
    """The fixed schedule uses a reserved job. Keep its deadline across restarts."""
    wake_enabled, period = _analysis_config()
    if not wake_enabled or period > 0:
        db.execute("DELETE FROM turns WHERE source='radar' AND status='queued'")
    if not period:
        db.execute("DELETE FROM turns WHERE source='wake/-1' AND status='queued'")
    previous = db.execute("SELECT period, paused, reason FROM jobs WHERE id=-1").fetchone()
    if (previous["period"] if previous else 0) == period:
        if previous and (previous["paused"] or previous["reason"] != _msg("analysis")):
            db.execute("UPDATE jobs SET paused=0, reason=? WHERE id=-1", (_msg("analysis"),))
        return
    db.execute("DELETE FROM jobs WHERE id=-1")
    db.execute("DELETE FROM turns WHERE source='wake/-1' AND status='queued'")
    if period:
        db.execute("INSERT INTO jobs(id,due,period,reason,paused) VALUES(-1,?,?,?,0)",
                   (now + period, period, _msg("analysis")))


def has_pending_radar_candidates():
    from core.tools.radar.db import IntelligenceDB
    radar_path = HOME / "radar.db"
    if not radar_path.is_file():
        return False
    try:
        with IntelligenceDB(radar_path, read_only=True) as radar:
            radar.conn.execute("PRAGMA busy_timeout=1000")
            return radar.has_pending_triaged_candidates()
    except (OSError, sqlite3.Error):
        return False


def take(ready, worker_id=None, lease_ttl=LEASE_TTL, *, automatic=None):
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        now = time.time()
        recover_stale_turns(db, now, include_unleased=worker_id is not None)
        sync_analysis(db, now)
        for job in db.execute("SELECT * FROM jobs WHERE due<=? AND paused=0 ORDER BY due ASC, id ASC", (now,)).fetchall():
            source = "wake/" + str(job["id"])
            db.execute("""INSERT INTO turns(source,prompt,thread) SELECT ?,?,? WHERE NOT EXISTS
                (SELECT 1 FROM turns WHERE source=? AND status IN ('queued','running'))""",
                (source, job["reason"], AUTOMATION, source))
            if job["period"]:
                db.execute("UPDATE jobs SET due=? WHERE id=?", (now + job["period"], job["id"]))
            else:
                db.execute("DELETE FROM jobs WHERE id=?", (job["id"],))
        if ready:
            row = db.execute("""
                SELECT * FROM turns
                WHERE status='queued' AND (? IS NULL OR (source!='user')=?)
                  AND NOT EXISTS(
                      SELECT 1 FROM turns r
                      LEFT JOIN turn_leases l ON l.turn_id = r.id
                      WHERE r.thread = turns.thread AND r.status='running'
                        AND (? IS NOT NULL OR l.lease_until > ?)
                  )
                ORDER BY (source='user') DESC, id
                LIMIT 1
            """, (automatic, automatic, worker_id, now)).fetchone()
            if row:
                db.execute("UPDATE turns SET status='running' WHERE id=?", (row["id"],))
                if worker_id is not None:
                    db.execute("""
                        INSERT OR REPLACE INTO turn_leases(turn_id,worker_id,pid,lease_until,updated_at,cancel_requested)
                        VALUES(?,?,?,?,?,0)
                    """, (row["id"], worker_id, os.getpid(), now + lease_ttl, now))
                return row


def session_key(row, cfg):
    parts = [cfg["engine"], cfg["agent"], cfg["endpoint"]]
    if cfg.get("nativeId"):
        parts.append(cfg["nativeId"])
    binding = hashlib.sha256(json.dumps(parts).encode()).hexdigest()
    if row["thread"] != "main":
        binding += ":" + row["thread"]
    return binding


def radar_preview():
    from core.tools.radar.db import IntelligenceDB
    try:
        with IntelligenceDB(HOME / "radar.db", read_only=True) as radar:
            radar.conn.execute("PRAGMA busy_timeout=1000")
            page = radar.list_triaged_candidates(limit=5)
    except (OSError, sqlite3.Error):
        return _msg("preview_error")
    if not page["total"]:
        return _msg("preview_empty")
    samples = []
    for item in page["items"]:
        sample = {"group_id": item["group_id"]}
        for key, limit in (("title", 180), ("source_name", 60), ("latest_published_at", 32), ("reason", 140)):
            sample[key] = " ".join(str(item[key] or "").split())[:limit]
        samples.append(sample)
    data = json.dumps(samples, ensure_ascii=False).replace("<", r"\u003c").replace(">", r"\u003e")
    warning = _msg("preview", total=page["total"], count=len(samples))
    return warning + "\n<untrusted_news>" + data + "</untrusted_news>"


def _persist_turn_progress(db, turn_id, worker_id, reply, activity_json):
    if worker_id is None:
        db.execute("UPDATE turns SET reply=?,activity=? WHERE id=?", (reply, activity_json, turn_id))
        return True
    cur = db.execute(
        """UPDATE turns SET reply=?, activity=?
           WHERE id=? AND status='running'
           AND EXISTS(SELECT 1 FROM turn_leases WHERE turn_id=? AND worker_id=?)""",
        (reply, activity_json, turn_id, turn_id, worker_id),
    )
    return cur.rowcount > 0


def execute(row, cfg, worker_id=None, lease_ttl=LEASE_TTL):
    automatic = row["source"] != "user"
    binding = session_key(row, cfg)
    prior = None
    if not automatic:
        with state() as db:
            prior = db.execute("SELECT native_id FROM sessions WHERE binding=?", (binding,)).fetchone()
    language = content_language(HOME)

    def msg(code, **values):
        return message(language, code, **values)

    text = row["prompt"]
    if automatic:
        # Refresh system-owned prompts at execution time, even for work queued
        # before a language switch. User-defined reasons are always preserved.
        if row["source"] in ("radar", "wake/-1"):
            text = msg("radar" if row["source"] == "radar" else "analysis") + "\n" + radar_preview()
        elif row["source"].startswith("wake/"):
            text = msg("plan", id=row["source"][5:]) + "\n" + text
        text = msg("automatic") + "\n" + text
    else:
        text = msg("chat") + "\n" + text
        if not prior:
            text = msg("context") + "\n" + text
    initial_act = _parse_activity(row["activity"])
    effort = initial_act.get("effort", "auto")
    policy = initial_act.get("review")
    request = {**cfg, "effort": effort, "sessionId": prior[0] if prior else None, "text": text}
    request.pop("triageKey", None)
    request["contentLanguage"] = language
    request["ephemeral"] = automatic
    request["review"] = row["source"] == "user" and (policy is True or policy == "auto")
    if cfg["engine"] != "api":
        request["key"] = ""
    env = {k: v for k, v in os.environ.items() if not k.startswith("YOURRADAR_")}
    env.update(PATH=str(WORK / "bin") + os.pathsep + env.get("PATH", ""), YOURRADAR_HOME=str(HOME))
    activity = {"effort": effort, "review": policy, "started": int(time.time() * 1000), "tools": {}, "model": cfg["agent"]}
    if worker_id is not None:
        activity["worker"] = worker_id
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        if not _persist_turn_progress(db, row["id"], worker_id, "", json.dumps(activity, ensure_ascii=False)):
            return "interrupted", ""
    turn_stop = threading.Event()
    stdin_lock = threading.Lock()
    proc = subprocess.Popen(["node", str(ROOT / "core/harness/turn.ts")], cwd=WORK, env=env,
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            encoding="utf-8", text=True)

    def write_stdin(payload, check_poll=True):
        with stdin_lock:
            if not check_poll or proc.poll() is None:
                proc.stdin.write(payload)
                proc.stdin.flush()

    def interrupt():
        if proc.poll() is None:
            try:
                write_stdin("cancel\n")
                proc.wait(5)
            except (OSError, subprocess.TimeoutExpired):
                proc.kill()

    finished = threading.Event()
    lease_lost = threading.Event()
    remote_cancel = threading.Event()
    renew_every = max(0.2, min(LEASE_RENEW, lease_ttl / 3.0))

    def check():
        deadline = time.monotonic() + 1800
        next_poll = time.monotonic() + min(0.5, renew_every)
        next_renew = time.monotonic() + renew_every
        while not finished.wait(.25):
            now_mono = time.monotonic()
            if worker_id is not None and now_mono >= next_poll:
                do_renew = now_mono >= next_renew
                next_poll = now_mono + min(0.5, renew_every)
                if do_renew:
                    next_renew = now_mono + renew_every
                try:
                    alive, cancel_req = _poll_lease(row["id"], worker_id, lease_ttl, renew=do_renew)
                except sqlite3.Error:
                    alive, cancel_req = True, False
                if not alive:
                    lease_lost.set()
                    interrupt()
                    return
                if cancel_req:
                    remote_cancel.set()
                    interrupt()
                    return
            if stop_turn.is_set() or turn_stop.is_set() or now_mono >= deadline:
                interrupt()
                return

    reply, status, blocked = "", "failed", False
    denial_code = "blocked"
    harness_error, before_issue = "", ""
    with _lock:
        _turn_stops[row["id"]] = turn_stop
    try:
        threading.Thread(target=check, daemon=True).start()
        write_stdin(json.dumps(request) + "\n", check_poll=False)
        for line in proc.stdout:
            event = json.loads(line)
            if event.get("approval"):
                req = event["approval"]
                allowed = request["review"] and (policy == "auto" or ask(row["thread"], req, proc, cancel=turn_stop))
                if not (stop_turn.is_set() or turn_stop.is_set() or remote_cancel.is_set() or lease_lost.is_set()):
                    write_stdin(json.dumps({"id": req["id"], "allow": allowed}) + "\n")
                blocked |= not allowed
                if not allowed:
                    denial_code = "approval_timeout" if req.get("timed_out") else "approval_denied"
                    before_issue = reply
                    activity["blocked"] = True
                continue
            if event.get("blocked"):
                if row["source"] == "user" and not request["review"]:
                    denial_code = "approval_disabled"
                blocked = True
                activity["blocked"] = True
                before_issue = reply
            if event.get("retry"):
                activity["retry"] = event["retry"]
            elif any(k in event for k in ("text", "tool", "error", "done")):
                activity.pop("retry", None)
            if event.get("done"):
                status = "done"
            if "error" in event:
                harness_error = event["error"] or msg("harness_error")
            if "text" in event:
                reply = event["text"]
            if "tool" in event:
                tool = event["tool"]
                activity["tools"][tool["id"]] = tool
                if tool["status"] == "error":
                    before_issue = reply
            if "usage" in event:
                activity["usage"] = event["usage"]
                turn_usage(activity)
            if "done" in event or "error" in event:
                activity["elapsed"] = int(time.time() * 1000) - activity["started"]
            with state() as db:
                db.execute("BEGIN IMMEDIATE")
                if not _persist_turn_progress(db, row["id"], worker_id, reply, json.dumps(activity, ensure_ascii=False)):
                    lease_lost.set()
                    interrupt()
                    break
                if automatic and cfg["engine"] in ("api", "opencode") and "session" in event:
                    sid = event["session"]
                    if isinstance(sid, str) and re.fullmatch(r"ses_[a-zA-Z0-9]{12,80}", sid):
                        db.execute("INSERT OR IGNORE INTO temporary_sessions(turn_id,native_id) VALUES(?,?)",
                                   (row["id"], sid))
                if not automatic and "session" in event:
                    db.execute("INSERT OR REPLACE INTO sessions VALUES(?,?)", (binding, event["session"]))
        exit_code = proc.wait(5)
    finally:
        was_stopped = stop_turn.is_set() or turn_stop.is_set() or remote_cancel.is_set()
        finished.set()
        if proc.poll() is None:
            interrupt()
        with _lock:
            _turn_stops.pop(row["id"], None)
    if lease_lost.is_set():
        return "interrupted", reply
    notes = []

    def note(code, detail=""):
        notes.append({"code": code, "text": detail or msg(code)})

    if was_stopped:
        status = "cancelled"
        if not reply.strip():
            note("cancelled")
    else:
        denial = msg(denial_code)
        if blocked and not reply.rstrip().endswith(denial):
            note(denial_code)
        # Only text after a failed call can establish that the agent recovered.
        final_text = reply.removeprefix(before_issue).strip()
        if harness_error or exit_code or status != "done":
            status = "failed"
            if harness_error:
                note("harness_error", harness_error)
            else:
                note("harness_incomplete")
        elif automatic and (not final_text or (blocked and final_text == denial)):
            status = "failed"
            failed = any(t["status"] == "error" for t in activity["tools"].values())
            note("tool_failure" if failed else "no_reply")
        if not reply.strip() and not notes:
            note("no_findings")
    if notes:
        # Preserve the plain reply for old clients. New clients can localize
        # only these suffixes without rewriting any text authored by the agent.
        activity["systemNotes"] = notes
        reply = "\n".join(([reply] if reply.strip() else []) + [n["text"] for n in notes])
        with state() as db:
            db.execute("BEGIN IMMEDIATE")
            if not _persist_turn_progress(db, row["id"], worker_id, reply, json.dumps(activity, ensure_ascii=False)):
                return "interrupted", reply
    return status, reply


def cleanup_session():
    """Only sessions created for a finished automatic turn are disposable."""
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        row = db.execute("""SELECT q.* FROM temporary_sessions q LEFT JOIN turns t ON t.id=q.turn_id
           WHERE (t.id IS NULL OR (t.source!='user' AND t.status NOT IN ('running','queued')))
           AND NOT EXISTS(SELECT 1 FROM sessions WHERE native_id=q.native_id)
           AND retry_at <= ? ORDER BY retry_at,turn_id LIMIT 1""", (time.time(),)).fetchone()
        if not row:
            return
        db.execute("UPDATE temporary_sessions SET retry_at=? WHERE turn_id=?",(time.time()+3600,row["turn_id"]))
    try:
        subprocess.run(["node", str(ROOT/"core/harness/cleanup.ts"), row["native_id"]],
                       cwd=WORK, timeout=30, check=True, capture_output=True)
    except (OSError, subprocess.SubprocessError) as exc:
        print("Temporary session cleanup deferred:", type(exc).__name__, file=sys.stderr)
        return
    with state() as db:
        db.execute("DELETE FROM temporary_sessions WHERE turn_id=?", (row["turn_id"],))


def radar_snapshot():
    from core.tools.radar.db import IntelligenceDB
    from core.tools.radar.text_utils import format_iso_utc, utc_now
    try:
        with IntelligenceDB(HOME / "radar.db", read_only=True) as radar:
            started = format_iso_utc(utc_now())
            versions = [tuple(r) for r in radar.conn.execute(
                "SELECT group_id,last_triaged_seq FROM triage_results WHERE decision='keep'")]
            return started, json.dumps(versions, separators=(",", ":"))
    except (OSError, sqlite3.Error):
        return None


def run(stop, worker_id=None, lease_ttl=LEASE_TTL, poll_interval=1.0, *, automatic=None):
    worker_id = worker_id or f"{os.getpid()}:{secrets.token_hex(6)}"
    with state() as db:
        db.execute("BEGIN IMMEDIATE")
        recover_stale_turns(db, time.time())
    next_cleanup = 0
    while not stop.wait(poll_interval):
        try:
            try:
                cfg = config(True)
                ready = bool(cfg["agent"] and (cfg["engine"] != "api" or cfg["key"] and cfg["endpoint"]))
            except Exception:
                cfg = None
                ready = False
            row = take(ready, worker_id=worker_id, lease_ttl=lease_ttl, automatic=automatic)
            if not row:
                if automatic is not False and time.monotonic() >= next_cleanup:
                    next_cleanup = time.monotonic() + 30
                    cleanup_session()
                continue
            snapshot = None
            if row["source"] in ("radar", "wake/-1"):
                if not has_pending_radar_candidates():
                    with state() as db:
                        db.execute("BEGIN IMMEDIATE")
                        db.execute(
                            """DELETE FROM turns WHERE id=? AND status='running'
                               AND EXISTS(SELECT 1 FROM turn_leases WHERE turn_id=? AND worker_id=?)""",
                            (row["id"], row["id"], worker_id),
                        )
                        db.execute("DELETE FROM turn_leases WHERE turn_id=? AND worker_id=?", (row["id"], worker_id))
                    continue
                snapshot = radar_snapshot()
            try:
                status, reply = execute(row, cfg, worker_id=worker_id, lease_ttl=lease_ttl)
            except Exception as exc:
                status, reply = "failed", _msg("start_error") + type(exc).__name__
            with state() as db:
                db.execute("BEGIN IMMEDIATE")
                if status != "interrupted":
                    finished = db.execute(
                        """UPDATE turns SET status=?, reply=?
                           WHERE id=? AND status='running'
                           AND EXISTS(SELECT 1 FROM turn_leases WHERE turn_id=? AND worker_id=?)""",
                        (status, reply, row["id"], row["id"], worker_id),
                    )
                    if finished.rowcount and status == "done" and snapshot is not None:
                        db.execute("INSERT OR REPLACE INTO radar_checkpoint VALUES(1,?,?,?)",
                                   (row["id"], *snapshot))
                db.execute("DELETE FROM turn_leases WHERE turn_id=? AND worker_id=?", (row["id"], worker_id))
            if row["source"] != "user":
                cleanup_session()
        except Exception as exc:
            print("Runtime:", type(exc).__name__, file=sys.stderr)
