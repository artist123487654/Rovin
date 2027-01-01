"""SQLite + FTS5 storage, deduplication, story grouping, revisions, and query engine."""

from __future__ import annotations

import hashlib
import json
import math
import os
import sqlite3
import urllib.parse
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from .feed_parser import ParsedEntry
from .json_parser import validate_json_mapping
from .text_utils import (
    build_fts_query,
    content_hash,
    extract_title_tokens,
    format_iso_utc,
    normalize_title,
    parse_iso_utc,
    title_similarity,
    titles_conflict,
    tokenize_for_fts,
    utc_now,
)

BEIJING_TZ = timezone(timedelta(hours=8))


def beijing_day_bounds(now: datetime | None = None) -> tuple[str, str]:
    """Return [start_utc_iso, end_utc_iso) covering Beijing calendar today."""
    dt = now or utc_now()
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    bj_dt = dt.astimezone(BEIJING_TZ)
    start_bj = datetime(bj_dt.year, bj_dt.month, bj_dt.day, 0, 0, 0, tzinfo=BEIJING_TZ)
    end_bj = start_bj + timedelta(days=1)
    return format_iso_utc(start_bj), format_iso_utc(end_bj)

SCHEMA_VERSION = "7"
FIRST_FETCH_WINDOW = timedelta(hours=24)
FIRST_FETCH_UNDATED_LIMIT = 60

SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sources (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    url TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT '',
    interval_minutes INTEGER NOT NULL DEFAULT 60,
    enabled INTEGER NOT NULL DEFAULT 1,
    etag TEXT NOT NULL DEFAULT '',
    last_modified TEXT NOT NULL DEFAULT '',
    last_fetch_at TEXT NOT NULL DEFAULT '',
    last_ok_at TEXT NOT NULL DEFAULT '',
    retry_at TEXT NOT NULL DEFAULT '',
    last_status INTEGER NOT NULL DEFAULT 0,
    consecutive_errors INTEGER NOT NULL DEFAULT 0,
    last_error TEXT NOT NULL DEFAULT '',
    total_fetched INTEGER NOT NULL DEFAULT 0
);

-- Remember only the identities excluded from the first feed snapshot.
CREATE TABLE IF NOT EXISTS initial_feed_skips (
    source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
    guid_hash BLOB NOT NULL,
    PRIMARY KEY (source_id, guid_hash)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS story_groups (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    canonical_title TEXT NOT NULL,
    norm_title TEXT NOT NULL,
    title_tokens TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT '',
    first_seen_at TEXT NOT NULL,
    last_updated_at TEXT NOT NULL,
    latest_published_at TEXT NOT NULL DEFAULT '',
    latest_seq INTEGER NOT NULL DEFAULT 0,
    source_count INTEGER NOT NULL DEFAULT 1,
    item_count INTEGER NOT NULL DEFAULT 1,
    lead_item_id INTEGER
);

CREATE INDEX IF NOT EXISTS idx_groups_latest_pub ON story_groups(latest_published_at DESC);
CREATE INDEX IF NOT EXISTS idx_groups_last_upd ON story_groups(last_updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_groups_latest_seq ON story_groups(latest_seq DESC);
CREATE INDEX IF NOT EXISTS idx_groups_norm_title ON story_groups(norm_title);
CREATE INDEX IF NOT EXISTS idx_groups_category ON story_groups(category);

CREATE TABLE IF NOT EXISTS group_title_tokens (
    token TEXT NOT NULL,
    group_id INTEGER NOT NULL REFERENCES story_groups(id) ON DELETE CASCADE,
    PRIMARY KEY (token, group_id)
);

CREATE INDEX IF NOT EXISTS idx_gtt_group ON group_title_tokens(group_id);

CREATE TABLE IF NOT EXISTS items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    group_id INTEGER NOT NULL REFERENCES story_groups(id) ON DELETE CASCADE,
    source_id TEXT NOT NULL,
    source_name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT '',
    guid TEXT NOT NULL,
    url TEXT NOT NULL,
    norm_url TEXT NOT NULL,
    title TEXT NOT NULL,
    norm_title TEXT NOT NULL,
    summary TEXT NOT NULL DEFAULT '',
    content TEXT NOT NULL DEFAULT '',
    content_hash TEXT NOT NULL,
    author TEXT NOT NULL DEFAULT '',
    published_at TEXT NOT NULL DEFAULT '',
    fetched_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    seq INTEGER NOT NULL,
    is_update INTEGER NOT NULL DEFAULT 0,
    content_zh TEXT NOT NULL DEFAULT '',
    UNIQUE(source_id, guid)
);

CREATE INDEX IF NOT EXISTS idx_items_group_source ON items(group_id, source_id);
CREATE INDEX IF NOT EXISTS idx_items_source_norm_url ON items(source_id, norm_url);
CREATE INDEX IF NOT EXISTS idx_items_norm_url ON items(norm_url);
CREATE INDEX IF NOT EXISTS idx_items_published ON items(published_at DESC);
CREATE INDEX IF NOT EXISTS idx_items_seq ON items(seq DESC);

CREATE TABLE IF NOT EXISTS article_translations (
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    target TEXT NOT NULL,
    source_kind TEXT NOT NULL,
    source_hash TEXT NOT NULL,
    body TEXT NOT NULL,
    PRIMARY KEY (item_id, target, source_kind)
);

CREATE TABLE IF NOT EXISTS item_revisions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
    url TEXT NOT NULL,
    title TEXT NOT NULL,
    summary TEXT NOT NULL DEFAULT '',
    content TEXT NOT NULL DEFAULT '',
    content_hash TEXT NOT NULL,
    captured_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_revisions_item ON item_revisions(item_id, id DESC);

CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
    title_fts,
    summary_fts,
    content_fts,
    source_fts,
    tokenize='unicode61'
);

CREATE TABLE IF NOT EXISTS read_cursors (
    name TEXT PRIMARY KEY,
    cursor_seq INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS read_marks (
    cursor_name TEXT NOT NULL,
    group_id INTEGER NOT NULL,
    read_seq INTEGER NOT NULL,
    read_at TEXT NOT NULL,
    PRIMARY KEY (cursor_name, group_id)
);

CREATE TABLE IF NOT EXISTS triage_results (
    group_id INTEGER PRIMARY KEY REFERENCES story_groups(id) ON DELETE CASCADE,
    last_triaged_seq INTEGER NOT NULL,
    decision TEXT NOT NULL,
    bucket TEXT NOT NULL DEFAULT '',
    priority TEXT NOT NULL DEFAULT 'normal',
    urgent INTEGER NOT NULL DEFAULT 0,
    event_key TEXT NOT NULL DEFAULT '',
    matched_topic TEXT NOT NULL DEFAULT '',
    reason TEXT NOT NULL DEFAULT '',
    title_zh TEXT NOT NULL DEFAULT '',
    model TEXT NOT NULL DEFAULT '',
    triaged_at TEXT NOT NULL,
    consumed_at TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_triage_decision_consumed ON triage_results(decision, consumed_at, triaged_at DESC);
CREATE INDEX IF NOT EXISTS idx_triage_urgent ON triage_results(urgent, consumed_at, triaged_at DESC);

CREATE TABLE IF NOT EXISTS triage_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    started_at TEXT NOT NULL,
    finished_at TEXT NOT NULL,
    model TEXT NOT NULL DEFAULT '',
    batches_ok INTEGER NOT NULL DEFAULT 0,
    batches_failed INTEGER NOT NULL DEFAULT 0,
    scanned_groups INTEGER NOT NULL DEFAULT 0,
    kept_groups INTEGER NOT NULL DEFAULT 0,
    dropped_groups INTEGER NOT NULL DEFAULT 0,
    urgent_groups INTEGER NOT NULL DEFAULT 0,
    prompt_tokens INTEGER NOT NULL DEFAULT 0,
    cached_tokens INTEGER NOT NULL DEFAULT 0,
    completion_tokens INTEGER NOT NULL DEFAULT 0,
    total_tokens INTEGER NOT NULL DEFAULT 0,
    estimated_cost_cny REAL NOT NULL DEFAULT 0.0,
    summary TEXT NOT NULL DEFAULT '',
    wake_triggered INTEGER NOT NULL DEFAULT 0,
    wake_reason TEXT NOT NULL DEFAULT '',
    error TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_triage_runs_started ON triage_runs(started_at DESC);

CREATE TABLE IF NOT EXISTS triage_wakes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    triggered_at TEXT NOT NULL,
    trigger_type TEXT NOT NULL,
    pending_count INTEGER NOT NULL DEFAULT 0,
    urgent_keys TEXT NOT NULL DEFAULT '[]',
    report TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'ok',
    error TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_triage_wakes_triggered ON triage_wakes(triggered_at DESC);

CREATE TABLE IF NOT EXISTS brief_entries (
    date TEXT NOT NULL,
    created_at TEXT NOT NULL,
    content TEXT NOT NULL,
    PRIMARY KEY(date, content)
);

CREATE TABLE IF NOT EXISTS daily_briefs (
    date TEXT PRIMARY KEY,
    content TEXT NOT NULL DEFAULT '',
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS story_reviews (
    group_id INTEGER PRIMARY KEY REFERENCES story_groups(id) ON DELETE CASCADE,
    decision TEXT NOT NULL CHECK(decision IN ('selected', 'rejected')),
    title TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL DEFAULT '',
    why TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT '',
    reviewed_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_story_reviews_decision_updated
    ON story_reviews(decision, updated_at DESC);

CREATE TABLE IF NOT EXISTS opportunities (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'tracking',
    thesis TEXT NOT NULL DEFAULT '',
    counter TEXT NOT NULL DEFAULT '',
    verify TEXT NOT NULL DEFAULT '',
    url TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_opportunities_updated
    ON opportunities(updated_at DESC);

CREATE TABLE IF NOT EXISTS opportunity_stories (
    opportunity_id TEXT NOT NULL REFERENCES opportunities(id) ON DELETE CASCADE,
    group_id INTEGER NOT NULL REFERENCES story_groups(id) ON DELETE CASCADE,
    position INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (opportunity_id, group_id)
);

CREATE INDEX IF NOT EXISTS idx_opp_stories_group
    ON opportunity_stories(group_id);

CREATE TABLE IF NOT EXISTS digest_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    started_at TEXT NOT NULL,
    finished_at TEXT NOT NULL,
    model TEXT NOT NULL DEFAULT '',
    input_groups INTEGER NOT NULL DEFAULT 0,
    output_events INTEGER NOT NULL DEFAULT 0,
    prompt_tokens INTEGER NOT NULL DEFAULT 0,
    cached_tokens INTEGER NOT NULL DEFAULT 0,
    completion_tokens INTEGER NOT NULL DEFAULT 0,
    total_tokens INTEGER NOT NULL DEFAULT 0,
    estimated_cost_cny REAL NOT NULL DEFAULT 0.0,
    summary TEXT NOT NULL DEFAULT '',
    error TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_digest_runs_started
    ON digest_runs(started_at DESC);

CREATE TABLE IF NOT EXISTS digest_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    run_id INTEGER NOT NULL REFERENCES digest_runs(id) ON DELETE CASCADE,
    rank INTEGER NOT NULL DEFAULT 0,
    primary_group_id INTEGER NOT NULL REFERENCES story_groups(id) ON DELETE CASCADE,
    merged_group_ids TEXT NOT NULL DEFAULT '[]',
    title TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL DEFAULT '',
    why TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL,
    consumed_at TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_digest_events_run_rank
    ON digest_events(run_id DESC, rank ASC);
CREATE INDEX IF NOT EXISTS idx_digest_events_consumed
    ON digest_events(consumed_at, created_at DESC);
"""


def load_sources_config(sources_path: str | Path, interval_minutes: int = 60) -> list[dict[str, Any]]:
    """Use one interval for all sources, ignoring legacy per-feed values."""
    path = Path(sources_path)
    if not path.exists():
        raise FileNotFoundError(f"Sources config not found: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, list):
        raise ValueError(f"sources.json must be a JSON array: {path}")

    normalized: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    for idx, raw in enumerate(data):
        if not isinstance(raw, dict):
            raise ValueError(f"Source entry at index {idx} must be a JSON object")
        sid = str(raw.get("id", "")).strip()
        name = str(raw.get("name", "")).strip() or sid
        url = str(raw.get("url", "")).strip()
        if not sid or not url:
            raise ValueError(f"Source entry at index {idx} missing required 'id' or 'url'")
        if sid in seen_ids:
            raise ValueError(f"Duplicate source id in sources.json: {sid}")
        seen_ids.add(sid)

        category = str(raw.get("category", "")).strip()
        enabled_val = raw.get("enabled", True)
        if not isinstance(enabled_val, bool):
            raise ValueError(f"Source '{sid}' field 'enabled' must be boolean")
        kind = str(raw.get("kind", "rss") or "rss").strip().lower()
        if kind not in ("rss", "json"):
            raise ValueError(f"Source '{sid}' has unsupported kind: {kind}")
        if kind != "json" and raw.get("json") is not None:
            raise ValueError(f"Source '{sid}' defines 'json' mapping without kind='json'")

        item: dict[str, Any] = {
            "id": sid,
            "name": name,
            "url": url,
            "category": category,
            "interval_minutes": interval_minutes,
            "enabled": enabled_val,
        }
        if kind == "json":
            item["kind"] = "json"
            item["json"] = validate_json_mapping(raw.get("json"), source_id=sid)
        normalized.append(item)
    return normalized


class IntelligenceDB:
    """Lightweight SQLite + FTS5 intelligence store."""

    def __init__(self, db_path: str | Path, *, read_only: bool = False) -> None:
        self.db_path = Path(db_path)
        self.read_only = bool(read_only)
        if self.read_only:
            if str(db_path) == ":memory:":
                self.conn = sqlite3.connect(":memory:", timeout=30.0)
            else:
                if not self.db_path.exists():
                    raise FileNotFoundError(f"Database not found: {self.db_path}")
                resolved = str(self.db_path.resolve())
                uri = f"file:{urllib.parse.quote(resolved, safe='/')}?mode=ro"
                self.conn = sqlite3.connect(uri, uri=True, timeout=30.0)
            self.conn.row_factory = sqlite3.Row
            self.conn.execute("PRAGMA query_only = ON;")
            self.conn.execute("PRAGMA busy_timeout = 30000;")
            return

        if str(db_path) != ":memory:":
            self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(str(self.db_path), timeout=30.0)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA busy_timeout=30000;")
        self.conn.execute("PRAGMA foreign_keys=ON;")
        if not self._is_schema_current():
            self.conn.execute("PRAGMA journal_mode=WAL;")
            self.conn.executescript(SCHEMA_SQL)
            self._ensure_column("triage_results", "title_zh", "TEXT NOT NULL DEFAULT ''")
            for column in ("translated_title", "title_language", "title_source"):
                self._ensure_column("triage_results", column, "TEXT NOT NULL DEFAULT ''")
            self._ensure_column("triage_results", "digested_at", "TEXT NOT NULL DEFAULT ''")
            self._ensure_column("items", "content_zh", "TEXT NOT NULL DEFAULT ''")
            self._ensure_column("sources", "retry_at", "TEXT NOT NULL DEFAULT ''")
            self.conn.execute(
                "INSERT OR IGNORE INTO meta(key, value) VALUES ('seq', '0')"
            )
            self.conn.execute(
                "INSERT OR REPLACE INTO meta(key, value) VALUES ('schema_version', ?)",
                (SCHEMA_VERSION,),
            )
            self.conn.commit()

    def _is_schema_current(self) -> bool:
        if str(self.db_path) == ":memory:":
            return False
        tables = self._existing_tables()
        required_tables = {
            "meta",
            "sources",
            "initial_feed_skips",
            "story_groups",
            "group_title_tokens",
            "items",
            "item_revisions",
            "article_translations",
            "items_fts",
            "read_cursors",
            "read_marks",
            "triage_results",
            "triage_runs",
            "triage_wakes",
            "daily_briefs",
            "brief_entries",
            "story_reviews",
            "opportunities",
            "opportunity_stories",
            "digest_runs",
            "digest_events",
        }
        if not required_tables.issubset(tables):
            return False
        ver_row = self.conn.execute(
            "SELECT value FROM meta WHERE key = 'schema_version'"
        ).fetchone()
        if not ver_row or str(ver_row["value"]) != SCHEMA_VERSION:
            return False
        seq_row = self.conn.execute(
            "SELECT value FROM meta WHERE key = 'seq'"
        ).fetchone()
        if not seq_row:
            return False
        if "retry_at" not in self._table_columns("sources"):
            return False
        triage_cols = self._table_columns("triage_results")
        if not {"title_zh", "translated_title", "title_language", "title_source", "digested_at"} <= triage_cols:
            return False
        if "content_zh" not in self._table_columns("items"):
            return False
        jm_row = self.conn.execute("PRAGMA journal_mode;").fetchone()
        if not jm_row or str(jm_row[0]).lower() != "wal":
            return False
        return True

    def _existing_tables(self) -> set[str]:
        rows = self.conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'"
        ).fetchall()
        return {str(r[0]) for r in rows}

    def _table_columns(self, table_name: str) -> set[str]:
        if table_name not in self._existing_tables():
            return set()
        rows = self.conn.execute(f"PRAGMA table_info({table_name})").fetchall()
        return {str(r[1]) for r in rows}

    def _ensure_column(self, table_name: str, column_name: str, column_def: str) -> None:
        cols = self._table_columns(table_name)
        if cols and column_name not in cols:
            try:
                self.conn.execute(
                    f"ALTER TABLE {table_name} ADD COLUMN {column_name} {column_def}"
                )
            except sqlite3.OperationalError:
                # Tolerate concurrent first-open migration only if the column now exists.
                if column_name not in self._table_columns(table_name):
                    raise

    def existing_group_ids(self, group_ids: list[int]) -> set[int]:
        if not group_ids:
            return set()
        found: set[int] = set()
        unique_ids = sorted({int(gid) for gid in group_ids})
        for i in range(0, len(unique_ids), 500):
            chunk = unique_ids[i : i + 500]
            ph = ",".join("?" for _ in chunk)
            rows = self.conn.execute(
                f"SELECT id FROM story_groups WHERE id IN ({ph})", chunk
            ).fetchall()
            found.update(int(r["id"]) for r in rows)
        return found

    def close(self) -> None:
        self.conn.close()

    def __enter__(self) -> IntelligenceDB:
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    @contextmanager
    def _write_tx(self):
        if self.conn.in_transaction:
            yield
            return
        self.conn.execute("BEGIN IMMEDIATE")
        try:
            yield
        except BaseException:
            if self.conn.in_transaction:
                self.conn.rollback()
            raise
        else:
            if self.conn.in_transaction:
                self.conn.commit()

    def _next_seq(self) -> int:
        nxt = self.get_max_seq() + 1
        self.conn.execute(
            "INSERT OR REPLACE INTO meta(key, value) VALUES ('seq', ?)",
            (str(nxt),),
        )
        return nxt

    def get_max_seq(self) -> int:
        row = self.conn.execute("SELECT value FROM meta WHERE key = 'seq'").fetchone()
        meta_seq = int(row["value"]) if row else 0
        item_max = int(
            self.conn.execute("SELECT COALESCE(MAX(seq), 0) FROM items").fetchone()[0]
        )
        group_max = int(
            self.conn.execute(
                "SELECT COALESCE(MAX(latest_seq), 0) FROM story_groups"
            ).fetchone()[0]
        )
        return max(meta_seq, item_max, group_max)

    # ------------------------------------------------------------------
    # Source state management
    # ------------------------------------------------------------------
    def sync_sources(self, sources_cfg: list[dict[str, Any]]) -> None:
        with self.conn:
            for s in sources_cfg:
                self.conn.execute(
                    """
                    INSERT INTO sources(id, name, url, category, interval_minutes, enabled)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        url = excluded.url,
                        category = excluded.category,
                        interval_minutes = excluded.interval_minutes,
                        enabled = excluded.enabled
                    """,
                    (
                        s["id"],
                        s["name"],
                        s["url"],
                        s["category"],
                        s["interval_minutes"],
                        1 if s["enabled"] else 0,
                    ),
                )

    def get_source_state(self, source_id: str) -> dict[str, Any] | None:
        row = self.conn.execute(
            "SELECT * FROM sources WHERE id = ?", (source_id,)
        ).fetchone()
        return dict(row) if row else None

    def record_source_success(
        self,
        source_id: str,
        *,
        status: int,
        etag: str | None = None,
        last_modified: str | None = None,
        fetched_at: str | None = None,
        items_added: int = 0,
    ) -> None:
        now_iso = fetched_at or format_iso_utc(utc_now())
        with self._write_tx():
            self.conn.execute(
                """
                UPDATE sources
                SET last_fetch_at = ?,
                    last_ok_at = ?,
                    retry_at = '',
                    last_status = ?,
                    consecutive_errors = 0,
                    last_error = '',
                    etag = CASE WHEN ? IS NOT NULL THEN ? ELSE etag END,
                    last_modified = CASE WHEN ? IS NOT NULL THEN ? ELSE last_modified END,
                    total_fetched = total_fetched + ?
                WHERE id = ?
                """,
                (
                    now_iso,
                    now_iso,
                    status,
                    etag,
                    etag or "",
                    last_modified,
                    last_modified or "",
                    items_added,
                    source_id,
                ),
            )

    def record_source_error(
        self,
        source_id: str,
        *,
        status: int,
        error: str,
        fetched_at: str | None = None,
        retry_at: str = "",
    ) -> None:
        now_iso = fetched_at or format_iso_utc(utc_now())
        with self._write_tx():
            self.conn.execute(
                """
                UPDATE sources
                SET last_fetch_at = ?,
                    last_status = ?,
                    consecutive_errors = consecutive_errors + 1,
                    last_error = ?,
                    retry_at = ?
                WHERE id = ?
                """,
                (now_iso, status, error[:400], retry_at, source_id),
            )

    # ------------------------------------------------------------------
    # Ingestion, deduplication, revisions & indexed story grouping
    # ------------------------------------------------------------------
    def _upsert_fts(
        self,
        item_id: int,
        title: str,
        summary: str,
        content: str,
        source_name: str,
    ) -> None:
        # O(1) delete and insert by FTS5 rowid == items.id
        self.conn.execute("DELETE FROM items_fts WHERE rowid = ?", (item_id,))
        self.conn.execute(
            """
            INSERT INTO items_fts(rowid, title_fts, summary_fts, content_fts, source_fts)
            VALUES (?, ?, ?, ?, ?)
            """,
            (
                item_id,
                tokenize_for_fts(title),
                tokenize_for_fts(summary),
                tokenize_for_fts(content),
                tokenize_for_fts(source_name),
            ),
        )

    def _sync_group_tokens(self, group_id: int, tokens: list[str]) -> None:
        self.conn.execute(
            "DELETE FROM group_title_tokens WHERE group_id = ?", (group_id,)
        )
        if tokens:
            self.conn.executemany(
                "INSERT OR IGNORE INTO group_title_tokens(token, group_id) VALUES (?, ?)",
                [(t, group_id) for t in tokens[:24]],
            )

    def _build_batch_token_cache(
        self,
        source_id: str,
        anchor_dt: datetime,
        event_dts: list[datetime],
    ) -> dict[str, Any]:
        """Build a scoped in-memory inverted index of candidate groups for batch ingest."""
        # Cover all entries within +-15d of anchor_dt (at most a ~44d total window)
        # so an archival outlier cannot pull the entire history into memory.
        near_dts = [
            dt for dt in event_dts if abs((dt - anchor_dt).total_seconds()) <= 15 * 86400
        ]
        min_dt = min(near_dts) if near_dts else anchor_dt
        max_dt = max(near_dts) if near_dts else anchor_dt
        cache_start = format_iso_utc(min_dt - timedelta(days=7))
        cache_end = format_iso_utc(max_dt + timedelta(days=7))

        source_gids = {
            int(r[0])
            for r in self.conn.execute(
                "SELECT DISTINCT group_id FROM items WHERE source_id = ?",
                (source_id,),
            ).fetchall()
        }
        rows = self.conn.execute(
            """
            SELECT g.id, g.canonical_title, g.title_tokens,
                   g.latest_published_at AS ev_time
            FROM story_groups g
            WHERE g.latest_published_at BETWEEN ? AND ?
            UNION ALL
            SELECT g.id, g.canonical_title, g.title_tokens,
                   g.first_seen_at AS ev_time
            FROM story_groups g
            WHERE g.latest_published_at = '' AND g.first_seen_at BETWEEN ? AND ?
            """,
            (cache_start, cache_end, cache_start, cache_end),
        ).fetchall()

        inv: dict[str, list[int]] = {}
        meta: dict[int, tuple[str, set[str], str]] = {}
        for r in rows:
            gid = int(r["id"])
            if gid in source_gids:
                continue
            ctoks_list = r["title_tokens"].split() if r["title_tokens"] else []
            if not ctoks_list:
                continue
            meta[gid] = (r["canonical_title"], set(ctoks_list), r["ev_time"])
            for tk in dict.fromkeys(ctoks_list[:24]):
                inv.setdefault(tk, []).append(gid)

        return {
            "cache_start": cache_start,
            "cache_end": cache_end,
            "source_gids": source_gids,
            "inv": inv,
            "meta": meta,
        }

    def _find_matching_group(
        self,
        source_id: str,
        norm_url: str,
        raw_title: str,
        norm_title: str,
        title_tokens: list[str],
        event_time_iso: str,
        *,
        token_cache: dict[str, Any] | None = None,
    ) -> int | None:
        # Only group across DIFFERENT sources; never merge two distinct items
        # from the same source (prevents template/recurring-column false merges).

        # 1. Exact normalized URL match in a group from another source
        if norm_url:
            row = self.conn.execute(
                """
                SELECT i.group_id
                FROM items i
                WHERE i.norm_url = ?
                  AND i.source_id != ?
                  AND NOT EXISTS (
                      SELECT 1 FROM items i2
                      WHERE i2.group_id = i.group_id AND i2.source_id = ?
                  )
                ORDER BY i.id ASC LIMIT 1
                """,
                (norm_url, source_id, source_id),
            ).fetchone()
            if row:
                return int(row["group_id"])

        # 2. Consistent event-time window (+-7 days around entry publish/fetch time)
        ref_dt = parse_iso_utc(event_time_iso) or utc_now()
        win_start = format_iso_utc(ref_dt - timedelta(days=7))
        win_end = format_iso_utc(ref_dt + timedelta(days=7))

        # Exact normalized title match across different sources
        if len(norm_title) >= 6:
            row = self.conn.execute(
                """
                SELECT g.id, g.canonical_title FROM story_groups g
                WHERE g.norm_title = ?
                  AND COALESCE(NULLIF(g.latest_published_at, ''), g.first_seen_at) BETWEEN ? AND ?
                  AND NOT EXISTS (
                      SELECT 1 FROM items i WHERE i.group_id = g.id AND i.source_id = ?
                  )
                ORDER BY g.id ASC LIMIT 1
                """,
                (norm_title, win_start, win_end, source_id),
            ).fetchone()
            if row and not titles_conflict(raw_title, row["canonical_title"]):
                return int(row["id"])

        # 3. Indexed token recall via group_title_tokens across different sources
        if len(title_tokens) < 2:
            return None

        recall_tokens = title_tokens[:24]
        toks_set = set(title_tokens)

        if (
            token_cache is not None
            and token_cache["cache_start"] <= win_start
            and win_end <= token_cache["cache_end"]
        ):
            inv: dict[str, list[int]] = token_cache["inv"]
            meta: dict[int, tuple[str, set[str], str]] = token_cache["meta"]
            source_gids: set[int] = token_cache["source_gids"]
            hit_counts: dict[int, int] = {}
            for tk in recall_tokens:
                for gid in inv.get(tk, ()):
                    if gid not in source_gids:
                        hit_counts[gid] = hit_counts.get(gid, 0) + 1
            ranked_gids = sorted(
                (
                    (-cnt, gid)
                    for gid, cnt in hit_counts.items()
                    if cnt >= 2 and win_start <= meta[gid][2] <= win_end
                )
            )[:50]
            best_id: int | None = None
            best_sim = 0.0
            for _, gid in ranked_gids:
                ctitle, ctoks, _ = meta[gid]
                if titles_conflict(raw_title, ctitle):
                    continue
                sim = title_similarity(toks_set, ctoks)
                if sim >= 0.65 and sim > best_sim:
                    best_sim = sim
                    best_id = gid
            return best_id

        placeholders = ",".join("?" for _ in recall_tokens)
        candidates = self.conn.execute(
            f"""
            WITH matched AS (
                SELECT t.group_id, COUNT(*) AS hit_cnt
                FROM group_title_tokens t
                WHERE t.token IN ({placeholders})
                GROUP BY t.group_id
                HAVING COUNT(*) >= 2
            )
            SELECT g.id, g.canonical_title, g.title_tokens
            FROM matched m
            JOIN story_groups g ON g.id = m.group_id
            WHERE COALESCE(NULLIF(g.latest_published_at, ''), g.first_seen_at) BETWEEN ? AND ?
              AND NOT EXISTS (
                  SELECT 1 FROM items i WHERE i.group_id = g.id AND i.source_id = ?
              )
            ORDER BY m.hit_cnt DESC, g.id ASC
            LIMIT 50
            """,
            [*recall_tokens, win_start, win_end, source_id],
        ).fetchall()

        best_id = None
        best_sim = 0.0
        for cand in candidates:
            if titles_conflict(raw_title, cand["canonical_title"]):
                continue
            ctoks = set(cand["title_tokens"].split()) if cand["title_tokens"] else set()
            if not ctoks:
                continue
            sim = title_similarity(toks_set, ctoks)
            if sim >= 0.65 and sim > best_sim:
                best_sim = sim
                best_id = int(cand["id"])
        return best_id

    def _refresh_group(self, group_id: int, updated_at: str, latest_seq: int) -> None:
        stats = self.conn.execute(
            """
            SELECT COUNT(*) AS item_count,
                   COUNT(DISTINCT source_id) AS source_count,
                   MAX(CASE WHEN published_at != '' THEN published_at END) AS latest_pub
            FROM items
            WHERE group_id = ?
            """,
            (group_id,),
        ).fetchone()
        if not stats:
            return
        self.conn.execute(
            """
            UPDATE story_groups
            SET item_count = ?,
                source_count = ?,
                latest_published_at = COALESCE(?, ''),
                last_updated_at = ?,
                latest_seq = MAX(latest_seq, ?)
            WHERE id = ?
            """,
            (
                int(stats["item_count"]),
                int(stats["source_count"]),
                stats["latest_pub"],
                updated_at,
                latest_seq,
                group_id,
            ),
        )

    def ingest_feed(self, source: dict[str, Any], entries: list[ParsedEntry], *,
                    fetched_at: str, status: int, etag: str | None,
                    last_modified: str | None) -> dict[str, Any]:
        """Commit a feed snapshot, first-fetch exclusions and validators together.

        Use the same identity as ingest_entries (explicit GUID or normalized URL).
        Explicit local imports bypass this policy.
        """
        sid = source["id"]
        with self._write_tx():
            state = self.get_source_state(sid)
            if not state or state["url"] != source["url"]:
                raise ValueError("Source changed during fetch")
            if not state["last_ok_at"]:
                now = parse_iso_utc(fetched_at)
                if now is None:
                    raise ValueError("Missing fetch timestamp")
                cutoff = now - FIRST_FETCH_WINDOW
                undated = 0
                omitted: set[str] = set()
                seen: set[str] = set()
                future: set[str] = set()
                for entry in entries:
                    if entry.guid in seen:
                        continue
                    seen.add(entry.guid)
                    published = parse_iso_utc(entry.published_at)
                    if published is None:
                        undated += 1
                        if undated > FIRST_FETCH_UNDATED_LIMIT:
                            omitted.add(entry.guid)
                    elif published < cutoff:
                        omitted.add(entry.guid)
                    elif published > now:
                        future.add(entry.guid)
                self.conn.executemany(
                    "INSERT OR IGNORE INTO initial_feed_skips VALUES (?, ?)",
                    ((sid, hashlib.sha256(key.encode()).digest()) for key in omitted),
                )
                # Future-dated items may become current, so don't mark them as historical.
                accepted = [e for e in entries if e.guid not in omitted and e.guid not in future]
            else:
                skipped = {row[0] for row in self.conn.execute(
                    "SELECT guid_hash FROM initial_feed_skips WHERE source_id=?", (sid,))}
                accepted = ([e for e in entries if hashlib.sha256(e.guid.encode()).digest() not in skipped]
                            if skipped else entries)
            result = self.ingest_entries(source, accepted, fetched_at=fetched_at)
            self.record_source_success(sid, status=status, etag=etag, last_modified=last_modified,
                                       fetched_at=fetched_at, items_added=result["inserted"])
            return {**result, "filtered": len(entries) - len(accepted)}

    def ingest_entries(
        self,
        source: dict[str, Any],
        entries: list[ParsedEntry],
        *,
        fetched_at: str | None = None,
    ) -> dict[str, Any]:
        """Ingest parsed feed entries with URL/GUID/title dedup, revisions & grouping."""
        now_iso = fetched_at or format_iso_utc(utc_now())
        source_id = source["id"]
        source_name = source["name"]
        category = source.get("category", "")

        inserted = 0
        updated = 0
        duplicates = 0
        new_groups = 0

        seen_batch_guids: set[str] = set()
        token_cache: dict[str, Any] | None = None
        now_dt_parsed = parse_iso_utc(now_iso) or utc_now()
        with self._write_tx():
            for idx, entry in enumerate(entries):
                # Deduplicate repeated GUIDs within the same feed batch (prevents ping-pong updates)
                if entry.guid in seen_batch_guids:
                    duplicates += 1
                    continue
                seen_batch_guids.add(entry.guid)

                norm_t = normalize_title(entry.title)

                # Match by (source_id, guid). Only fall back to (source_id, norm_url)
                # when the feed did NOT provide an explicit guid/id.
                existing = self.conn.execute(
                    "SELECT * FROM items WHERE source_id = ? AND guid = ? LIMIT 1",
                    (source_id, entry.guid),
                ).fetchone()
                if existing is None and not entry.has_explicit_guid and entry.norm_url:
                    existing = self.conn.execute(
                        "SELECT * FROM items WHERE source_id = ? AND norm_url = ? ORDER BY id ASC LIMIT 1",
                        (source_id, entry.norm_url),
                    ).fetchone()

                if existing is not None:
                    url_changed = entry.norm_url != existing["norm_url"]
                    # Apply non-empty corrections even if shorter!
                    new_title = entry.title or existing["title"]
                    new_summary = entry.summary if entry.summary else existing["summary"]
                    # Keep cached body content if feed only sent summary and normalized URL didn't change
                    if entry.content:
                        new_content = entry.content
                    elif url_changed:
                        new_content = ""
                    else:
                        new_content = existing["content"]
                    new_pub = entry.published_at or existing["published_at"]
                    pub_backfilled = (not existing["published_at"]) and bool(entry.published_at)
                    new_hash = content_hash(
                        new_title, new_summary, new_content, entry.norm_url
                    )

                    if new_hash == existing["content_hash"] and not url_changed:
                        if pub_backfilled:
                            item_id = int(existing["id"])
                            group_id = int(existing["group_id"])
                            self.conn.execute(
                                "UPDATE items SET published_at = ? WHERE id = ?",
                                (new_pub, item_id),
                            )
                            self._refresh_group(
                                group_id,
                                existing["updated_at"],
                                int(existing["seq"]),
                            )
                            updated += 1
                        else:
                            duplicates += 1
                        continue

                    item_id = int(existing["id"])
                    group_id = int(existing["group_id"])

                    # Record previous version for traceability
                    self.conn.execute(
                        """
                        INSERT INTO item_revisions(
                            item_id, url, title, summary, content, content_hash, captured_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        """,
                        (
                            item_id,
                            existing["url"],
                            existing["title"],
                            existing["summary"],
                            existing["content"],
                            existing["content_hash"],
                            existing["updated_at"],
                        ),
                    )

                    seq = self._next_seq()
                    new_norm_t = normalize_title(new_title)
                    self.conn.execute(
                        """
                        UPDATE items
                        SET url = ?,
                            norm_url = ?,
                            title = ?,
                            norm_title = ?,
                            summary = ?,
                            content = ?,
                            content_hash = ?,
                            author = CASE WHEN ? != '' THEN ? ELSE author END,
                            published_at = ?,
                            updated_at = ?,
                            seq = ?,
                            is_update = 1
                        WHERE id = ?
                        """,
                        (
                            entry.url,
                            entry.norm_url,
                            new_title,
                            new_norm_t,
                            new_summary,
                            new_content,
                            new_hash,
                            entry.author,
                            entry.author,
                            new_pub,
                            now_iso,
                            seq,
                            item_id,
                        ),
                    )
                    self._upsert_fts(
                        item_id, new_title, new_summary, new_content, source_name
                    )

                    # Update lead group's canonical title & token index if this is lead item
                    lead_row = self.conn.execute(
                        "SELECT lead_item_id FROM story_groups WHERE id = ?",
                        (group_id,),
                    ).fetchone()
                    if lead_row and lead_row["lead_item_id"] == item_id:
                        new_toks = extract_title_tokens(new_title)
                        self.conn.execute(
                            """
                            UPDATE story_groups
                            SET canonical_title = ?, norm_title = ?, title_tokens = ?
                            WHERE id = ?
                            """,
                            (new_title, new_norm_t, " ".join(new_toks), group_id),
                        )
                        self._sync_group_tokens(group_id, new_toks)

                    self._refresh_group(group_id, now_iso, seq)
                    updated += 1
                    continue

                # New item for this source: find or create story group
                toks = extract_title_tokens(entry.title)
                event_time = entry.published_at or now_iso
                if token_cache is None and len(toks) >= 2:
                    remaining_dts = [
                        parse_iso_utc(e.published_at or now_iso) or now_dt_parsed
                        for e in entries[idx:]
                    ]
                    anchor_dt = parse_iso_utc(event_time) or now_dt_parsed
                    token_cache = self._build_batch_token_cache(
                        source_id, anchor_dt, remaining_dts
                    )
                group_id = self._find_matching_group(
                    source_id,
                    entry.norm_url,
                    entry.title,
                    norm_t,
                    toks,
                    event_time,
                    token_cache=token_cache,
                )
                seq = self._next_seq()
                is_update = 0

                if group_id is None:
                    cur = self.conn.execute(
                        """
                        INSERT INTO story_groups(
                            canonical_title, norm_title, title_tokens, category,
                            first_seen_at, last_updated_at, latest_published_at,
                            latest_seq, source_count, item_count
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, 1)
                        """,
                        (
                            entry.title,
                            norm_t,
                            " ".join(toks),
                            category,
                            now_iso,
                            now_iso,
                            entry.published_at,
                            seq,
                        ),
                    )
                    group_id = int(cur.lastrowid)
                    self._sync_group_tokens(group_id, toks)
                    new_groups += 1
                else:
                    is_update = 1
                if token_cache is not None:
                    token_cache["source_gids"].add(group_id)

                c_hash = content_hash(
                    entry.title, entry.summary, entry.content, entry.norm_url
                )
                cur = self.conn.execute(
                    """
                    INSERT INTO items(
                        group_id, source_id, source_name, category, guid, url, norm_url,
                        title, norm_title, summary, content, content_hash, author,
                        published_at, fetched_at, updated_at, seq, is_update
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        group_id,
                        source_id,
                        source_name,
                        category,
                        entry.guid,
                        entry.url,
                        entry.norm_url,
                        entry.title,
                        norm_t,
                        entry.summary,
                        entry.content,
                        c_hash,
                        entry.author,
                        entry.published_at,
                        now_iso,
                        now_iso,
                        seq,
                        is_update,
                    ),
                )
                item_id = int(cur.lastrowid)
                self._upsert_fts(
                    item_id, entry.title, entry.summary, entry.content, source_name
                )
                if is_update == 0:
                    self.conn.execute(
                        "UPDATE story_groups SET lead_item_id = ? WHERE id = ?",
                        (item_id, group_id),
                    )
                else:
                    self._refresh_group(group_id, now_iso, seq)

                inserted += 1

        return {
            "inserted": inserted,
            "updated": updated,
            "duplicates": duplicates,
            "new_groups": new_groups,
        }

    def update_item_content(self, item_id: int, content: str) -> bool:
        """Save on-demand fetched full-text content for an item and update FTS5."""
        row = self.conn.execute("SELECT * FROM items WHERE id = ?", (item_id,)).fetchone()
        if not row:
            return False
        capped = content[:50000]
        if not capped.strip():
            return False
        new_hash = content_hash(row["title"], row["summary"], capped, row["norm_url"])
        with self.conn:
            self.conn.execute(
                "UPDATE items SET content = ?, content_hash = ? WHERE id = ?",
                (capped, new_hash, item_id),
            )
            self._upsert_fts(
                item_id, row["title"], row["summary"], capped, row["source_name"]
            )
        return True

    # ------------------------------------------------------------------
    # Group hydration helpers
    # ------------------------------------------------------------------
    def _hydrate_groups(
        self,
        group_rows: list[sqlite3.Row],
        *,
        include_content: bool = False,
        include_revisions: bool = False,
        extra_by_group: dict[int, dict[str, Any]] | None = None,
    ) -> list[dict[str, Any]]:
        if not group_rows:
            return []
        group_ids = [int(r["id"]) for r in group_rows]
        placeholders = ",".join("?" for _ in group_ids)
        item_rows = self.conn.execute(
            f"""
            SELECT id, group_id, source_id, source_name, category, guid, url, title,
                   summary, {'content,' if include_content else ''} author,
                   published_at, fetched_at, updated_at, seq, is_update
            FROM items
            WHERE group_id IN ({placeholders})
            ORDER BY COALESCE(NULLIF(published_at, ''), fetched_at) DESC, id ASC
            """,
            group_ids,
        ).fetchall()

        revs_by_item: dict[int, list[dict[str, Any]]] = {}
        if include_revisions and item_rows:
            item_ids = [int(ir["id"]) for ir in item_rows]
            rph = ",".join("?" for _ in item_ids)
            for rr in self.conn.execute(
                f"""
                SELECT item_id, url, title, summary, captured_at
                FROM item_revisions
                WHERE item_id IN ({rph})
                ORDER BY id DESC
                """,
                item_ids,
            ).fetchall():
                revs_by_item.setdefault(int(rr["item_id"]), []).append(
                    {
                        "url": rr["url"],
                        "title": rr["title"],
                        "summary": rr["summary"],
                        "captured_at": rr["captured_at"],
                    }
                )

        by_group: dict[int, list[dict[str, Any]]] = {gid: [] for gid in group_ids}
        for ir in item_rows:
            d = dict(ir)
            d["is_update"] = bool(d["is_update"])
            by_group[int(ir["group_id"])].append(d)

        results: list[dict[str, Any]] = []
        for gr in group_rows:
            gid = int(gr["id"])
            members = by_group.get(gid, [])
            lead = next((m for m in members if m["id"] == gr["lead_item_id"]), None)
            if lead is None and members:
                lead = members[0]
            summary = lead["summary"] if lead else ""
            if not summary:
                for m in members:
                    if m["summary"]:
                        summary = m["summary"]
                        break

            sources_list = []
            for m in members:
                s_obj: dict[str, Any] = {
                    "item_id": m["id"],
                    "source_id": m["source_id"],
                    "source_name": m["source_name"],
                    "title": m["title"],
                    "url": m["url"],
                    "published_at": m["published_at"],
                    "fetched_at": m["fetched_at"],
                    "updated_at": m["updated_at"],
                    "is_update": m["is_update"],
                    "summary": m["summary"],
                }
                if include_content:
                    s_obj["content"] = m.get("content", "")
                if include_revisions and m["id"] in revs_by_item:
                    s_obj["revisions"] = revs_by_item[m["id"]]
                sources_list.append(s_obj)

            obj: dict[str, Any] = {
                "group_id": gid,
                "title": gr["canonical_title"],
                "category": gr["category"],
                "url": lead["url"] if lead else "",
                "summary": summary,
                "first_seen_at": gr["first_seen_at"],
                "latest_published_at": gr["latest_published_at"],
                "last_updated_at": gr["last_updated_at"],
                "latest_seq": int(gr["latest_seq"]),
                "source_count": int(gr["source_count"]),
                "item_count": int(gr["item_count"]),
                "sources": sources_list,
            }
            if extra_by_group and gid in extra_by_group:
                obj.update(extra_by_group[gid])
            results.append(obj)
        return results

    # ------------------------------------------------------------------
    # Queries: latest, unread, search, read, related, trending, sources, stats
    # ------------------------------------------------------------------
    def list_latest(
        self,
        *,
        since: str | None = None,
        until: str | None = None,
        include_future: bool = False,
        category: str | None = None,
        source_id: str | None = None,
        limit: int = 20,
        offset: int = 0,
    ) -> dict[str, Any]:
        eff_until = until if (until is not None or include_future) else format_iso_utc(utc_now())

        dated_where: list[str] = ["g.latest_published_at != ''"]
        dated_params: list[Any] = []
        undated_where: list[str] = ["g.latest_published_at = ''"]
        undated_params: list[Any] = []

        if since:
            dated_where.append("g.latest_published_at >= ?")
            dated_params.append(since)
            undated_where.append("g.first_seen_at >= ?")
            undated_params.append(since)
        if eff_until:
            dated_where.append("g.latest_published_at <= ?")
            dated_params.append(eff_until)
            if until is not None:
                undated_where.append("g.first_seen_at <= ?")
                undated_params.append(eff_until)
        if category:
            dated_where.append("LOWER(g.category) = LOWER(?)")
            dated_params.append(category)
            undated_where.append("LOWER(g.category) = LOWER(?)")
            undated_params.append(category)
        if source_id:
            src_clause = (
                "EXISTS (SELECT 1 FROM items i WHERE i.group_id = g.id AND i.source_id = ?)"
            )
            dated_where.append(src_clause)
            dated_params.append(source_id)
            undated_where.append(src_clause)
            undated_params.append(source_id)

        dated_where_sql = " AND ".join(dated_where)
        undated_where_sql = " AND ".join(undated_where)

        dated_total = int(
            self.conn.execute(
                f"SELECT COUNT(*) FROM story_groups g WHERE {dated_where_sql}",
                dated_params,
            ).fetchone()[0]
        )
        undated_total = int(
            self.conn.execute(
                f"SELECT COUNT(*) FROM story_groups g WHERE {undated_where_sql}",
                undated_params,
            ).fetchone()[0]
        )
        total = dated_total + undated_total

        rows: list[sqlite3.Row] = []
        if offset < dated_total and limit > 0:
            rows = self.conn.execute(
                f"""
                SELECT g.*
                FROM story_groups g
                WHERE {dated_where_sql}
                ORDER BY g.latest_published_at DESC, g.latest_seq DESC
                LIMIT ? OFFSET ?
                """,
                [*dated_params, limit, offset],
            ).fetchall()
            remaining = limit - len(rows)
            if remaining > 0 and undated_total > 0:
                rows.extend(
                    self.conn.execute(
                        f"""
                        SELECT g.*
                        FROM story_groups g
                        WHERE {undated_where_sql}
                        ORDER BY g.first_seen_at DESC, g.latest_seq DESC
                        LIMIT ? OFFSET 0
                        """,
                        [*undated_params, remaining],
                    ).fetchall()
                )
        elif limit > 0 and undated_total > 0:
            rows = self.conn.execute(
                f"""
                SELECT g.*
                FROM story_groups g
                WHERE {undated_where_sql}
                ORDER BY g.first_seen_at DESC, g.latest_seq DESC
                LIMIT ? OFFSET ?
                """,
                [*undated_params, limit, max(0, offset - dated_total)],
            ).fetchall()

        return {
            "total": total,
            "limit": limit,
            "offset": offset,
            "groups": self._hydrate_groups(rows),
        }

    def get_cursor(self, cursor_name: str = "default") -> dict[str, Any]:
        row = self.conn.execute(
            "SELECT name, cursor_seq, updated_at FROM read_cursors WHERE name = ?",
            (cursor_name,),
        ).fetchone()
        if row:
            return dict(row)
        return {"name": cursor_name, "cursor_seq": 0, "updated_at": ""}

    def advance_cursor(
        self, cursor_name: str = "default", to_seq: int | None = None
    ) -> dict[str, Any]:
        target_seq = self.get_max_seq() if to_seq is None else max(0, int(to_seq))
        now_iso = format_iso_utc(utc_now())
        with self.conn:
            self.conn.execute(
                """
                INSERT INTO read_cursors(name, cursor_seq, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(name) DO UPDATE SET
                    cursor_seq = excluded.cursor_seq,
                    updated_at = excluded.updated_at
                """,
                (cursor_name, target_seq, now_iso),
            )
            self.conn.execute(
                "DELETE FROM read_marks WHERE cursor_name = ? AND read_seq <= ?",
                (cursor_name, target_seq),
            )
        return {"name": cursor_name, "cursor_seq": target_seq, "updated_at": now_iso}

    def reset_cursor(self, cursor_name: str = "default") -> dict[str, Any]:
        now_iso = format_iso_utc(utc_now())
        with self.conn:
            self.conn.execute(
                """
                INSERT INTO read_cursors(name, cursor_seq, updated_at)
                VALUES (?, 0, ?)
                ON CONFLICT(name) DO UPDATE SET cursor_seq = 0, updated_at = excluded.updated_at
                """,
                (cursor_name, now_iso),
            )
            self.conn.execute(
                "DELETE FROM read_marks WHERE cursor_name = ?",
                (cursor_name,),
            )
        return {"name": cursor_name, "cursor_seq": 0, "updated_at": now_iso}

    def mark_group_read(
        self, group_id: int, cursor_name: str = "default"
    ) -> dict[str, Any] | None:
        row = self.conn.execute(
            "SELECT id, latest_seq FROM story_groups WHERE id = ?", (group_id,)
        ).fetchone()
        if not row:
            return None
        now_iso = format_iso_utc(utc_now())
        with self.conn:
            self.conn.execute(
                """
                INSERT INTO read_marks(cursor_name, group_id, read_seq, read_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(cursor_name, group_id) DO UPDATE SET
                    read_seq = MAX(read_marks.read_seq, excluded.read_seq),
                    read_at = excluded.read_at
                """,
                (cursor_name, group_id, int(row["latest_seq"]), now_iso),
            )
        return {
            "cursor_name": cursor_name,
            "group_id": group_id,
            "read_seq": int(row["latest_seq"]),
            "read_at": now_iso,
        }

    def mark_groups_read_and_compact(
        self, groups: list[dict[str, Any]], cursor_name: str = "default"
    ) -> dict[str, Any]:
        """Mark only the actually returned groups read, then safely compact the
        contiguous cursor watermark without ever swallowing unshown unread items."""
        now_iso = format_iso_utc(utc_now())
        cur_before = self.get_cursor(cursor_name)
        cursor_seq = int(cur_before["cursor_seq"])

        with self.conn:
            for g in groups:
                self.conn.execute(
                    """
                    INSERT INTO read_marks(cursor_name, group_id, read_seq, read_at)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(cursor_name, group_id) DO UPDATE SET
                        read_seq = MAX(read_marks.read_seq, excluded.read_seq),
                        read_at = excluded.read_at
                    """,
                    (cursor_name, int(g["group_id"]), int(g["latest_seq"]), now_iso),
                )

            # Find lowest seq among ALL remaining unread groups
            min_row = self.conn.execute(
                """
                SELECT MIN(g.latest_seq) AS min_unread
                FROM story_groups g
                LEFT JOIN read_marks rm
                  ON rm.group_id = g.id AND rm.cursor_name = ?
                WHERE g.latest_seq > ?
                  AND (rm.read_seq IS NULL OR g.latest_seq > rm.read_seq)
                """,
                (cursor_name, cursor_seq),
            ).fetchone()

            max_seq = self.get_max_seq()
            if min_row is None or min_row["min_unread"] is None:
                safe_seq = max(cursor_seq, max_seq)
            else:
                safe_seq = max(cursor_seq, int(min_row["min_unread"]) - 1)

            if safe_seq > cursor_seq:
                self.conn.execute(
                    """
                    INSERT INTO read_cursors(name, cursor_seq, updated_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(name) DO UPDATE SET
                        cursor_seq = excluded.cursor_seq,
                        updated_at = excluded.updated_at
                    """,
                    (cursor_name, safe_seq, now_iso),
                )
                self.conn.execute(
                    "DELETE FROM read_marks WHERE cursor_name = ? AND read_seq <= ?",
                    (cursor_name, safe_seq),
                )

        return {
            "cursor_name": cursor_name,
            "marked_count": len(groups),
            "cursor_seq": safe_seq,
        }

    def list_unread(
        self,
        *,
        cursor_name: str = "default",
        since: str | None = None,
        until: str | None = None,
        category: str | None = None,
        source_id: str | None = None,
        limit: int = 20,
        offset: int = 0,
        order: str = "asc",
    ) -> dict[str, Any]:
        cursor = self.get_cursor(cursor_name)
        cursor_seq = int(cursor["cursor_seq"])
        max_seq = self.get_max_seq()
        order_sql = "ASC" if order.lower() == "asc" else "DESC"

        where: list[str] = [
            "g.latest_seq > ?",
            "(rm.read_seq IS NULL OR g.latest_seq > rm.read_seq)",
        ]
        params: list[Any] = [cursor_name, cursor_seq]

        if since:
            where.append("g.last_updated_at >= ?")
            params.append(since)
        if until:
            where.append("g.last_updated_at <= ?")
            params.append(until)
        if category:
            where.append("LOWER(g.category) = LOWER(?)")
            params.append(category)
        if source_id:
            where.append(
                "EXISTS (SELECT 1 FROM items i WHERE i.group_id = g.id AND i.source_id = ?)"
            )
            params.append(source_id)

        where_sql = " AND ".join(where)
        total = int(
            self.conn.execute(
                f"""
                SELECT COUNT(*)
                FROM story_groups g
                LEFT JOIN read_marks rm
                  ON rm.group_id = g.id AND rm.cursor_name = ?
                WHERE {where_sql}
                """,
                params,
            ).fetchone()[0]
        )
        rows = self.conn.execute(
            f"""
            SELECT g.*
            FROM story_groups g
            LEFT JOIN read_marks rm
              ON rm.group_id = g.id AND rm.cursor_name = ?
            WHERE {where_sql}
            ORDER BY g.latest_seq {order_sql}
            LIMIT ? OFFSET ?
            """,
            [*params, limit, offset],
        ).fetchall()

        groups = self._hydrate_groups(rows)
        return {
            "cursor_name": cursor_name,
            "cursor_seq": cursor_seq,
            "max_seq": max_seq,
            "order": order_sql.lower(),
            "total": total,
            "limit": limit,
            "offset": offset,
            "groups": groups,
        }

    def search(
        self,
        query: str,
        *,
        since: str | None = None,
        until: str | None = None,
        category: str | None = None,
        source_id: str | None = None,
        limit: int = 20,
        offset: int = 0,
    ) -> dict[str, Any]:
        fts_expr = build_fts_query(query)
        if not fts_expr:
            return {
                "query": query,
                "fts_query": "",
                "total": 0,
                "limit": limit,
                "offset": offset,
                "groups": [],
            }

        item_time = "COALESCE(NULLIF(i.published_at, ''), i.fetched_at)"
        where: list[str] = ["items_fts MATCH ?"]
        params: list[Any] = [fts_expr]
        if since:
            where.append(f"{item_time} >= ?")
            params.append(since)
        if until:
            where.append(f"{item_time} <= ?")
            params.append(until)
        if category:
            where.append("LOWER(i.category) = LOWER(?)")
            params.append(category)
        if source_id:
            where.append("i.source_id = ?")
            params.append(source_id)

        where_sql = " AND ".join(where)

        # FTS5 rowid == items.id; 4-column bm25 weights (title, summary, content, source).
        total_row = self.conn.execute(
            f"""
            SELECT COUNT(DISTINCT i.group_id)
            FROM items_fts
            JOIN items i ON i.id = items_fts.rowid
            WHERE {where_sql}
            """,
            params,
        ).fetchone()
        total = int(total_row[0]) if total_row else 0

        ranked = self.conn.execute(
            f"""
            WITH hits AS MATERIALIZED (
                SELECT i.group_id,
                       {item_time} AS eff_time,
                       bm25(items_fts, 5.0, 2.0, 1.0, 1.5) AS rank
                FROM items_fts
                JOIN items i ON i.id = items_fts.rowid
                WHERE {where_sql}
            )
            SELECT group_id,
                   MIN(rank) AS best_rank
            FROM hits
            GROUP BY group_id
            ORDER BY best_rank ASC, MAX(eff_time) DESC
            LIMIT ? OFFSET ?
            """,
            [*params, limit, offset],
        ).fetchall()

        if not ranked:
            return {
                "query": query,
                "fts_query": fts_expr,
                "total": total,
                "limit": limit,
                "offset": offset,
                "groups": [],
            }

        gids = [int(r["group_id"]) for r in ranked]
        rank_map = {int(r["group_id"]): round(-float(r["best_rank"]), 4) for r in ranked}
        placeholders = ",".join("?" for _ in gids)
        group_rows = self.conn.execute(
            f"SELECT * FROM story_groups WHERE id IN ({placeholders})",
            gids,
        ).fetchall()
        row_by_id = {int(r["id"]): r for r in group_rows}
        ordered_rows = [row_by_id[gid] for gid in gids if gid in row_by_id]

        extra = {gid: {"relevance": rank_map[gid]} for gid in gids}
        return {
            "query": query,
            "fts_query": fts_expr,
            "total": total,
            "limit": limit,
            "offset": offset,
            "groups": self._hydrate_groups(ordered_rows, extra_by_group=extra),
        }

    def get_story(
        self, target_id: int, *, by_item: bool = False
    ) -> dict[str, Any] | None:
        if by_item:
            row = self.conn.execute(
                "SELECT group_id FROM items WHERE id = ?", (target_id,)
            ).fetchone()
            if not row:
                return None
            group_id = int(row["group_id"])
        else:
            group_id = target_id

        grow = self.conn.execute(
            "SELECT * FROM story_groups WHERE id = ?", (group_id,)
        ).fetchone()
        if not grow:
            return None
        hydrated = self._hydrate_groups(
            [grow], include_content=True, include_revisions=True
        )
        return hydrated[0] if hydrated else None

    def get_related(
        self,
        target_id: int,
        *,
        by_item: bool = False,
        days: int = 14,
        limit: int = 10,
    ) -> dict[str, Any] | None:
        target = self.get_story(target_id, by_item=by_item)
        if not target:
            return None

        gid = int(target["group_id"])
        tokens = extract_title_tokens(target["title"])
        ref_time = target["latest_published_at"] or target["first_seen_at"]
        pub_dt = parse_iso_utc(ref_time) or utc_now()
        win_start = format_iso_utc(pub_dt - timedelta(days=days))
        win_end = format_iso_utc(pub_dt + timedelta(days=days))

        if not tokens:
            return {"target": target, "related": []}

        fts_or = " OR ".join(f'"{t.replace(chr(34), "")}"' for t in tokens[:12] if t)
        if not fts_or:
            return {"target": target, "related": []}

        rows = self.conn.execute(
            """
            WITH hits AS MATERIALIZED (
                SELECT i.group_id,
                       bm25(items_fts, 5.0, 2.0, 1.0, 1.5) AS rank
                FROM items_fts
                JOIN items i ON i.id = items_fts.rowid
                WHERE items_fts MATCH ?
                  AND i.group_id != ?
                  AND COALESCE(NULLIF(i.published_at, ''), i.fetched_at) BETWEEN ? AND ?
            )
            SELECT group_id, MIN(rank) AS best_rank
            FROM hits
            GROUP BY group_id
            ORDER BY best_rank ASC
            LIMIT ?
            """,
            (fts_or, gid, win_start, win_end, max(limit * 3, 30)),
        ).fetchall()

        if not rows:
            return {"target": target, "related": []}

        cand_ids = [int(r["group_id"]) for r in rows]
        bm25_map = {int(r["group_id"]): -float(r["best_rank"]) for r in rows}
        placeholders = ",".join("?" for _ in cand_ids)
        grows = self.conn.execute(
            f"SELECT * FROM story_groups WHERE id IN ({placeholders})",
            cand_ids,
        ).fetchall()

        target_toks = set(tokens)
        scored: list[tuple[float, sqlite3.Row, float]] = []
        for gr in grows:
            ctoks = set(gr["title_tokens"].split()) if gr["title_tokens"] else set()
            sim = title_similarity(target_toks, ctoks)
            bm = bm25_map.get(int(gr["id"]), 0.0)
            combined = sim * 10.0 + math.log1p(max(0.0, bm))
            scored.append((combined, gr, sim))

        scored.sort(key=lambda x: x[0], reverse=True)
        top = scored[:limit]
        ordered_rows = [x[1] for x in top]
        extra = {
            int(x[1]["id"]): {
                "relation_score": round(x[0], 4),
                "title_similarity": round(x[2], 4),
            }
            for x in top
        }
        return {
            "target": {
                "group_id": gid,
                "title": target["title"],
                "category": target["category"],
                "latest_published_at": target["latest_published_at"],
                "first_seen_at": target["first_seen_at"],
            },
            "related": self._hydrate_groups(ordered_rows, extra_by_group=extra),
        }

    def get_trending(
        self,
        *,
        since: str | None = None,
        until: str | None = None,
        category: str | None = None,
        limit: int = 20,
        offset: int = 0,
        now: datetime | None = None,
    ) -> dict[str, Any]:
        now_dt = now or utc_now()
        eff_until = until if until is not None else format_iso_utc(now_dt)
        # Only rank groups with explicit published_at so undated items don't trend via fetched_at
        where: list[str] = ["g.latest_published_at != ''"]
        params: list[Any] = []
        if since:
            where.append("g.latest_published_at >= ?")
            params.append(since)
        if eff_until:
            where.append("g.latest_published_at <= ?")
            params.append(eff_until)
        if category:
            where.append("LOWER(g.category) = LOWER(?)")
            params.append(category)

        where_sql = " AND ".join(where)
        rows = self.conn.execute(
            f"SELECT g.* FROM story_groups g WHERE {where_sql}",
            params,
        ).fetchall()

        scored: list[tuple[float, sqlite3.Row]] = []
        for r in rows:
            eff_time = r["latest_published_at"] or r["first_seen_at"]
            pub_dt = parse_iso_utc(eff_time) or now_dt
            age_hours = max(0.0, (now_dt - pub_dt).total_seconds() / 3600.0)
            recency = 2.0 / (1.0 + age_hours / 12.0)
            src_cnt = int(r["source_count"])
            itm_cnt = int(r["item_count"])
            score = src_cnt * 3.0 + max(0, itm_cnt - 1) * 1.2 + recency
            scored.append((score, r))

        scored.sort(
            key=lambda x: (
                x[0],
                int(x[1]["source_count"]),
                int(x[1]["item_count"]),
                x[1]["latest_published_at"] or x[1]["first_seen_at"],
            ),
            reverse=True,
        )

        total = len(scored)
        page = scored[offset : offset + limit]
        ordered_rows = [x[1] for x in page]
        extra = {int(x[1]["id"]): {"trend_score": round(x[0], 3)} for x in page}
        return {
            "total": total,
            "limit": limit,
            "offset": offset,
            "groups": self._hydrate_groups(ordered_rows, extra_by_group=extra),
        }

    def list_sources(
        self,
        sources_cfg: list[dict[str, Any]] | None = None,
        *,
        category: str | None = None,
        enabled_only: bool = False,
        failing_only: bool = False,
        now: datetime | None = None,
    ) -> list[dict[str, Any]]:
        if sources_cfg is not None:
            self.sync_sources(sources_cfg)
        now_dt = now or utc_now()

        where: list[str] = ["1=1"]
        params: list[Any] = []
        if category:
            where.append("LOWER(s.category) = LOWER(?)")
            params.append(category)
        if enabled_only:
            where.append("s.enabled = 1")
        if failing_only:
            where.append("s.consecutive_errors > 0")

        rows = self.conn.execute(
            f"""
            SELECT s.*,
                   (SELECT COUNT(*) FROM items i WHERE i.source_id = s.id) AS stored_items
            FROM sources s
            WHERE {' AND '.join(where)}
            ORDER BY s.category ASC, s.id ASC
            """,
            params,
        ).fetchall()

        out: list[dict[str, Any]] = []
        for r in rows:
            d = dict(r)
            d["enabled"] = bool(d["enabled"])
            last_fetch_dt = parse_iso_utc(d["last_fetch_at"])
            interval_sec = int(d["interval_minutes"]) * 60
            due_now = bool(
                d["enabled"]
                and (
                    last_fetch_dt is None
                    or (now_dt - last_fetch_dt).total_seconds() >= interval_sec
                )
            )
            retry_at = parse_iso_utc(d.get("retry_at"))
            d["due_now"] = (d["enabled"] and now_dt >= retry_at) if retry_at else due_now
            out.append(d)
        return out

    def get_stats(
        self,
        sources_cfg: list[dict[str, Any]] | None = None,
        *,
        cursor_name: str = "default",
    ) -> dict[str, Any]:
        if sources_cfg is not None:
            self.sync_sources(sources_cfg)

        now_dt = utc_now()
        iso_now = format_iso_utc(now_dt)
        iso_24h = format_iso_utc(now_dt - timedelta(hours=24))
        iso_7d = format_iso_utc(now_dt - timedelta(days=7))

        total_items = int(self.conn.execute("SELECT COUNT(*) FROM items").fetchone()[0])
        total_groups = int(
            self.conn.execute("SELECT COUNT(*) FROM story_groups").fetchone()[0]
        )
        # Recent published counts only include items with explicit published_at <= now
        items_24h = int(
            self.conn.execute(
                "SELECT COUNT(*) FROM items WHERE published_at != '' AND published_at >= ? AND published_at <= ?",
                (iso_24h, iso_now),
            ).fetchone()[0]
        )
        items_7d = int(
            self.conn.execute(
                "SELECT COUNT(*) FROM items WHERE published_at != '' AND published_at >= ? AND published_at <= ?",
                (iso_7d, iso_now),
            ).fetchone()[0]
        )
        multi_source_groups = int(
            self.conn.execute(
                "SELECT COUNT(*) FROM story_groups WHERE source_count > 1"
            ).fetchone()[0]
        )

        cursor = self.get_cursor(cursor_name)
        unread_count = int(
            self.conn.execute(
                """
                SELECT COUNT(*)
                FROM story_groups g
                LEFT JOIN read_marks rm
                  ON rm.group_id = g.id AND rm.cursor_name = ?
                WHERE g.latest_seq > ?
                  AND (rm.read_seq IS NULL OR g.latest_seq > rm.read_seq)
                """,
                (cursor_name, int(cursor["cursor_seq"])),
            ).fetchone()[0]
        )

        src_total = int(self.conn.execute("SELECT COUNT(*) FROM sources").fetchone()[0])
        src_enabled = int(
            self.conn.execute("SELECT COUNT(*) FROM sources WHERE enabled = 1").fetchone()[
                0
            ]
        )
        src_failing = int(
            self.conn.execute(
                "SELECT COUNT(*) FROM sources WHERE consecutive_errors > 0"
            ).fetchone()[0]
        )

        cat_rows = self.conn.execute(
            """
            SELECT category, COUNT(*) AS groups,
                   SUM(item_count) AS items
            FROM story_groups
            GROUP BY category
            ORDER BY groups DESC, category ASC
            """
        ).fetchall()

        db_size = (
            os.path.getsize(self.db_path)
            if str(self.db_path) != ":memory:" and self.db_path.exists()
            else 0
        )

        return {
            "db_path": str(self.db_path),
            "db_size_bytes": db_size,
            "total_items": total_items,
            "total_groups": total_groups,
            "multi_source_groups": multi_source_groups,
            "items_last_24h": items_24h,
            "items_last_7d": items_7d,
            "recent_window_scope": "explicit published_at <= now (excludes undated and future-dated items)",
            "cursor": {
                "name": cursor_name,
                "cursor_seq": int(cursor["cursor_seq"]),
                "max_seq": self.get_max_seq(),
                "unread_groups": unread_count,
                "updated_at": cursor["updated_at"],
            },
            "sources": {
                "total": src_total,
                "enabled": src_enabled,
                "failing": src_failing,
                "healthy_enabled": max(0, src_enabled - src_failing),
            },
            "categories": [
                {
                    "category": r["category"] or "(uncategorized)",
                    "groups": int(r["groups"]),
                    "items": int(r["items"] or 0),
                }
                for r in cat_rows
            ],
        }

    def prune_old_items(
        self,
        *,
        keep_days: int = 90,
        dry_run: bool = False,
        vacuum: bool = False,
        protect_pending: bool = False,
        now: datetime | None = None,
    ) -> dict[str, Any]:
        """Delete items untouched (fetched_at & updated_at) for longer than keep_days,
        cleaning FTS5, revisions, orphaned story_groups/group_title_tokens/read_marks,
        and refreshing any partially pruned surviving groups."""
        if keep_days < 1:
            raise ValueError("keep_days must be >= 1")

        ref_dt = now or utc_now()
        cutoff = format_iso_utc(ref_dt - timedelta(days=int(keep_days)))
        size_before = (
            os.path.getsize(self.db_path)
            if str(self.db_path) != ":memory:" and self.db_path.exists()
            else 0
        )

        # Only protect untriaged groups still in Beijing today's auto-triage window;
        # expired historical untriaged items must not be retained forever.
        params: list[Any] = [cutoff, cutoff]
        screened = ""
        if protect_pending:
            bj_today_start, _ = beijing_day_bounds(ref_dt)
            screened = """AND NOT EXISTS (
                SELECT 1 FROM story_groups g
                LEFT JOIN triage_results t ON t.group_id = g.id
                WHERE g.id = items.group_id
                  AND g.first_seen_at >= ?
                  AND (t.group_id IS NULL OR t.last_triaged_seq < g.latest_seq)
            )"""
            params.append(bj_today_start)
        rows = self.conn.execute(
            f"""
            SELECT id, group_id
            FROM items
            WHERE fetched_at < ? AND updated_at < ? {screened}
            """,
            params,
        ).fetchall()
        item_ids = [int(r["id"]) for r in rows]
        affected_groups = sorted({int(r["group_id"]) for r in rows})

        revisions_count = 0
        if item_ids:
            for i in range(0, len(item_ids), 500):
                chunk = item_ids[i : i + 500]
                ph = ",".join("?" for _ in chunk)
                revisions_count += int(
                    self.conn.execute(
                        f"SELECT COUNT(*) FROM item_revisions WHERE item_id IN ({ph})",
                        chunk,
                    ).fetchone()[0]
                )

        if dry_run:
            deleted_groups = 0
            updated_groups = 0
            deleted_read_marks = 0
            if affected_groups:
                deleted_set = set(item_ids)
                empty_gids: list[int] = []
                for gid in affected_groups:
                    has_surviving = any(
                        int(r[0]) not in deleted_set
                        for r in self.conn.execute(
                            "SELECT id FROM items WHERE group_id = ?", (gid,)
                        ).fetchall()
                    )
                    if not has_surviving:
                        deleted_groups += 1
                        empty_gids.append(gid)
                    else:
                        updated_groups += 1
                if empty_gids:
                    for i in range(0, len(empty_gids), 500):
                        chunk = empty_gids[i : i + 500]
                        ph = ",".join("?" for _ in chunk)
                        deleted_read_marks += int(
                            self.conn.execute(
                                f"SELECT COUNT(*) FROM read_marks WHERE group_id IN ({ph})",
                                chunk,
                            ).fetchone()[0]
                        )
            return {
                "keep_days": int(keep_days),
                "cutoff": cutoff,
                "dry_run": True,
                "vacuum": bool(vacuum),
                "vacuumed": False,
                "deleted_items": len(item_ids),
                "deleted_groups": deleted_groups,
                "deleted_revisions": revisions_count,
                "deleted_read_marks": deleted_read_marks,
                "updated_groups": updated_groups,
                "size_before_bytes": size_before,
                "size_after_bytes": size_before,
            }

        deleted_groups = 0
        deleted_read_marks = 0
        updated_groups = 0

        with self.conn:
            for i in range(0, len(item_ids), 500):
                chunk = item_ids[i : i + 500]
                ph = ",".join("?" for _ in chunk)
                self.conn.execute(
                    f"DELETE FROM items_fts WHERE rowid IN ({ph})", chunk
                )
                self.conn.execute(
                    f"DELETE FROM items WHERE id IN ({ph})", chunk
                )

            cur_g = self.conn.execute(
                """
                DELETE FROM story_groups
                WHERE NOT EXISTS (
                    SELECT 1 FROM items WHERE items.group_id = story_groups.id
                )
                """
            )
            deleted_groups = max(0, cur_g.rowcount)

            cur_rm = self.conn.execute(
                """
                DELETE FROM read_marks
                WHERE NOT EXISTS (
                    SELECT 1 FROM story_groups WHERE story_groups.id = read_marks.group_id
                )
                """
            )
            deleted_read_marks = max(0, cur_rm.rowcount)

            for gid in affected_groups:
                stats = self.conn.execute(
                    """
                    SELECT COUNT(*) AS item_count,
                           COUNT(DISTINCT source_id) AS source_count,
                           MAX(CASE WHEN published_at != '' THEN published_at END) AS latest_pub,
                           MAX(updated_at) AS latest_upd,
                           MAX(seq) AS latest_seq,
                           MIN(id) AS min_item_id
                    FROM items
                    WHERE group_id = ?
                    """,
                    (gid,),
                ).fetchone()
                if not stats or int(stats["item_count"]) == 0:
                    continue
                grp = self.conn.execute(
                    "SELECT lead_item_id FROM story_groups WHERE id = ?", (gid,)
                ).fetchone()
                old_lead_id = grp["lead_item_id"] if grp else None
                lead_id = old_lead_id
                lead_changed = False
                if lead_id is not None:
                    still_exists = self.conn.execute(
                        "SELECT 1 FROM items WHERE id = ? AND group_id = ?",
                        (lead_id, gid),
                    ).fetchone()
                    if not still_exists:
                        lead_id = int(stats["min_item_id"])
                        lead_changed = True
                else:
                    lead_id = int(stats["min_item_id"])
                    lead_changed = True

                if lead_changed:
                    new_lead = self.conn.execute(
                        "SELECT title, norm_title FROM items WHERE id = ?",
                        (lead_id,),
                    ).fetchone()
                    if new_lead:
                        new_title = str(new_lead["title"])
                        new_norm_t = str(new_lead["norm_title"]) or normalize_title(new_title)
                        new_toks = extract_title_tokens(new_title)
                        self.conn.execute(
                            """
                            UPDATE story_groups
                            SET canonical_title = ?,
                                norm_title = ?,
                                title_tokens = ?,
                                item_count = ?,
                                source_count = ?,
                                latest_published_at = COALESCE(?, ''),
                                last_updated_at = COALESCE(?, last_updated_at),
                                latest_seq = COALESCE(?, latest_seq),
                                lead_item_id = ?
                            WHERE id = ?
                            """,
                            (
                                new_title,
                                new_norm_t,
                                " ".join(new_toks),
                                int(stats["item_count"]),
                                int(stats["source_count"]),
                                stats["latest_pub"],
                                stats["latest_upd"],
                                stats["latest_seq"],
                                lead_id,
                                gid,
                            ),
                        )
                        self._sync_group_tokens(gid, new_toks)
                        updated_groups += 1
                        continue

                self.conn.execute(
                    """
                    UPDATE story_groups
                    SET item_count = ?,
                        source_count = ?,
                        latest_published_at = COALESCE(?, ''),
                        last_updated_at = COALESCE(?, last_updated_at),
                        latest_seq = COALESCE(?, latest_seq),
                        lead_item_id = ?
                    WHERE id = ?
                    """,
                    (
                        int(stats["item_count"]),
                        int(stats["source_count"]),
                        stats["latest_pub"],
                        stats["latest_upd"],
                        stats["latest_seq"],
                        lead_id,
                        gid,
                    ),
                )
                updated_groups += 1

        vacuumed = False
        if vacuum and (len(item_ids) > 0 or deleted_groups > 0):
            self.conn.execute("PRAGMA wal_checkpoint(TRUNCATE);")
            self.conn.execute("VACUUM;")
            vacuumed = True

        size_after = (
            os.path.getsize(self.db_path)
            if str(self.db_path) != ":memory:" and self.db_path.exists()
            else 0
        )

        return {
            "keep_days": int(keep_days),
            "cutoff": cutoff,
            "dry_run": False,
            "vacuum": bool(vacuum),
            "vacuumed": vacuumed,
            "deleted_items": len(item_ids),
            "deleted_groups": deleted_groups,
            "deleted_revisions": revisions_count,
            "deleted_read_marks": deleted_read_marks,
            "updated_groups": updated_groups,
            "size_before_bytes": size_before,
            "size_after_bytes": size_after,
        }

    # ------------------------------------------------------------------
    # Triage candidate pool, metrics, and activation state
    # ------------------------------------------------------------------
    def untriaged_ids(
        self,
        *,
        limit: int = 0,
        since_hours: float | None = None,
        first_seen_since: str | None = None,
        first_seen_until: str | None = None,
        now: datetime | None = None,
    ) -> list[int]:
        """Snapshot IDs only. No cursor or read transaction spans model calls."""
        params: list[Any] = []
        windows: list[str] = []
        if since_hours and since_hours > 0:
            ref_dt = now or utc_now()
            windows.append("AND g.last_updated_at >= ?")
            params.append(format_iso_utc(ref_dt - timedelta(hours=since_hours)))
        else:
            if first_seen_since:
                windows.append("AND g.first_seen_at >= ?")
                params.append(first_seen_since)
            if first_seen_until:
                windows.append("AND g.first_seen_at < ?")
                params.append(first_seen_until)
        window = " ".join(windows)
        rows = self.conn.execute(f"""
            SELECT g.id FROM story_groups g
            LEFT JOIN triage_results tr ON tr.group_id=g.id
            WHERE (tr.group_id IS NULL OR g.latest_seq > tr.last_triaged_seq) {window}
            ORDER BY CASE WHEN g.latest_published_at != '' AND g.latest_published_at <= g.last_updated_at
                          THEN g.latest_published_at ELSE g.last_updated_at END DESC,
                     g.latest_seq DESC, g.id DESC
            LIMIT ?""", (*params, limit if limit > 0 else -1))
        return [row[0] for row in rows]

    def get_untriaged_groups(
        self,
        *,
        limit: int = 0,
        since_hours: float | None = None,
        first_seen_since: str | None = None,
        first_seen_until: str | None = None,
        now: datetime | None = None,
        ids: list[int] | None = None,
    ) -> list[dict[str, Any]]:
        if ids is None:
            ids = self.untriaged_ids(
                limit=limit,
                since_hours=since_hours,
                first_seen_since=first_seen_since,
                first_seen_until=first_seen_until,
                now=now,
            )
        if not ids:
            return []
        rows = self.conn.execute("""
            SELECT g.id AS group_id, g.canonical_title AS title, g.category,
                   g.latest_published_at, g.first_seen_at, g.last_updated_at,
                   g.latest_seq, g.source_count, g.item_count,
                   COALESCE(li.source_name, '') AS lead_source,
                   COALESCE(li.summary, '') AS lead_summary
            FROM json_each(?) batch JOIN story_groups g ON g.id=batch.value
            LEFT JOIN items li ON li.id=g.lead_item_id
            ORDER BY batch.key""", (json.dumps(ids),))
        return [dict(r) for r in rows]

    def save_triage_batch(
        self,
        results: list[dict[str, Any]],
        *,
        model: str,
        triaged_at: str | None = None,
    ) -> None:
        if not results:
            return
        now_iso = triaged_at or format_iso_utc(utc_now())
        with self.conn:
            for r in results:
                decision = str(r["decision"])
                title_zh = (
                    str(r.get("title_zh", "")).strip()[:300]
                    if decision == "keep"
                    else ""
                )
                self.conn.execute(
                    """
                    INSERT INTO triage_results(
                        group_id, last_triaged_seq, decision, bucket, priority,
                        urgent, event_key, matched_topic, reason, title_zh, translated_title, title_language, title_source, model,
                        triaged_at, consumed_at
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '')
                    ON CONFLICT(group_id) DO UPDATE SET
                        last_triaged_seq = excluded.last_triaged_seq,
                        decision = excluded.decision,
                        bucket = excluded.bucket,
                        priority = excluded.priority,
                        urgent = excluded.urgent,
                        event_key = excluded.event_key,
                        matched_topic = excluded.matched_topic,
                        reason = excluded.reason,
                        title_zh = excluded.title_zh,
                        translated_title = excluded.translated_title,
                        title_language = excluded.title_language,
                        title_source = excluded.title_source,
                        model = excluded.model,
                        triaged_at = excluded.triaged_at,
                        consumed_at = CASE
                            WHEN excluded.decision = 'keep' THEN ''
                            ELSE triage_results.consumed_at
                        END
                    """,
                    (
                        int(r["group_id"]),
                        int(r["last_triaged_seq"]),
                        decision,
                        str(r.get("bucket", "")),
                        str(r.get("priority", "normal")),
                        1 if r.get("urgent") else 0,
                        str(r.get("event_key", "")),
                        str(r.get("matched_topic", "")),
                        str(r.get("reason", "")),
                        title_zh,
                        r.get("translated_title", "") if decision == "keep" else "",
                        r.get("title_language", ""),
                        r.get("title_source", ""),
                        model,
                        now_iso,
                    ),
                )

    def wake_checkpoint(self):
        """One last successful batch. Legacy installs have turn timestamps only."""
        path = self.db_path.with_name("runtime.db")
        if self.db_path.name != "radar.db" or not path.is_file():
            return 0, "", "[]"
        runtime = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)
        try:
            tables = {r[0] for r in runtime.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if "radar_checkpoint" in tables:
                checkpoint = runtime.execute(
                    "SELECT turn_id,started,versions FROM radar_checkpoint WHERE slot=1").fetchone()
                if checkpoint:
                    return checkpoint
            if "turns" in tables and "activity" in {r[1] for r in runtime.execute("PRAGMA table_info(turns)")}:
                previous = runtime.execute("""SELECT activity FROM turns WHERE source IN ('radar','wake/-1')
                    AND status='done' ORDER BY id DESC LIMIT 1""").fetchone()
                if previous:
                    try:
                        started = int(json.loads(previous[0])["started"]) / 1000
                        return 0, datetime.fromtimestamp(started, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "[]"
                    except (ValueError, KeyError, TypeError, OverflowError, OSError):
                        pass
            return 0, "", "[]"
        finally:
            runtime.close()

    @staticmethod
    def _undelivered(checkpoint):
        turn, started, versions = checkpoint
        if not turn:
            return ("tr.triaged_at > ?", [started]) if started else ("1", [])
        # Row-value IN materializes the snapshot once, including for large queues.
        return ("""(tr.group_id,tr.last_triaged_seq) NOT IN
            (SELECT json_extract(value,'$[0]'),json_extract(value,'$[1]') FROM json_each(?))""", [versions])

    def has_pending_triaged_candidates(
        self, checkpoint: tuple[int, str, str] | None = None
    ) -> bool:
        cp = self.wake_checkpoint() if checkpoint is None else checkpoint
        extra, params = self._undelivered(cp)
        row = self.conn.execute(
            f"""
            SELECT 1 FROM triage_results tr
            JOIN story_groups g ON g.id = tr.group_id
            WHERE tr.decision = 'keep' AND tr.consumed_at = '' AND {extra}
            LIMIT 1
            """,
            params,
        ).fetchone()
        return row is not None

    def list_triaged_candidates(
        self,
        *,
        pending_only: bool = True,
        decision: str = "keep",
        hours: float | None = None,
        bucket: str | None = None,
        priority: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, Any]:
        where = ["tr.decision = ?"]
        params: list[Any] = [decision]
        if pending_only:
            where.append("tr.consumed_at = ''")
            extra, args = self._undelivered(self.wake_checkpoint())
            where.append(extra)
            params.extend(args)
        if hours is not None and hours > 0:
            cutoff = format_iso_utc(utc_now() - timedelta(hours=float(hours)))
            where.append("tr.triaged_at >= ?")
            params.append(cutoff)
        if bucket:
            where.append("tr.bucket = ?")
            params.append(bucket)
        if priority:
            where.append("tr.priority = ?")
            params.append(priority)

        where_sql = " AND ".join(where)
        has_title_zh = "title_zh" in self._table_columns("triage_results")
        translated_expr = ("tr.translated_title, tr.title_language, tr.title_source"
                           if "title_source" in self._table_columns("triage_results")
                           else "'' AS translated_title, '' AS title_language, '' AS title_source")
        title_zh_expr = "tr.title_zh" if has_title_zh else "'' AS title_zh"

        total = int(
            self.conn.execute(
                f"SELECT COUNT(*) FROM triage_results tr WHERE {where_sql}", params
            ).fetchone()[0]
        )

        rows = self.conn.execute(
            f"""
            SELECT tr.group_id,
                   tr.decision,
                   tr.bucket,
                   tr.priority,
                   tr.urgent,
                   tr.event_key,
                   tr.matched_topic,
                   tr.reason,
                   {title_zh_expr}, {translated_expr},
                   tr.triaged_at,
                   tr.consumed_at,
                   g.canonical_title AS title,
                   g.category,
                   g.latest_published_at,
                   g.first_seen_at,
                   g.source_count,
                   g.item_count,
                   COALESCE(li.source_name, '') AS source_name,
                   COALESCE(li.url, '') AS url
            FROM triage_results tr
            JOIN story_groups g ON g.id = tr.group_id
            LEFT JOIN items li ON li.id = g.lead_item_id
            WHERE {where_sql}
            ORDER BY tr.urgent DESC,
                     CASE tr.priority
                         WHEN 'urgent' THEN 4
                         WHEN 'high' THEN 3
                         WHEN 'normal' THEN 2
                         ELSE 1
                     END DESC,
                     tr.triaged_at DESC,
                     tr.group_id DESC
            LIMIT ? OFFSET ?
            """,
            [*params, max(1, int(limit)), max(0, int(offset))],
        ).fetchall()

        return {
            "total": total,
            "pending_only": pending_only,
            "items": [dict(r) for r in rows],
        }

    def consume_triaged_candidates(
        self,
        group_ids: list[int] | None = None,
        *,
        consumed_at: str | None = None,
    ) -> int:
        now_iso = consumed_at or format_iso_utc(utc_now())
        with self.conn:
            if group_ids is not None:
                cleaned = [int(x) for x in group_ids]
                total = 0
                for i in range(0, len(cleaned), 500):
                    chunk = cleaned[i : i + 500]
                    ph = ",".join("?" for _ in chunk)
                    cur = self.conn.execute(
                        f"UPDATE triage_results SET consumed_at = ? WHERE group_id IN ({ph}) AND decision = 'keep' AND consumed_at = ''",
                        [now_iso, *chunk],
                    )
                    total += max(0, cur.rowcount)
                return total
            cur = self.conn.execute(
                "UPDATE triage_results SET consumed_at = ? WHERE decision = 'keep' AND consumed_at = ''",
                (now_iso,),
            )
            return max(0, cur.rowcount)

    def get_pending_triage_summary(
        self,
        *,
        urgent_dedup_hours: float = 6.0,
        now: datetime | None = None,
    ) -> dict[str, Any]:
        checkpoint = self.wake_checkpoint()
        extra, params = self._undelivered(checkpoint)
        where = "tr.decision='keep' AND tr.consumed_at='' AND " + extra
        pending_count = self.conn.execute(
            "SELECT COUNT(*) FROM triage_results tr WHERE " + where, params).fetchone()[0]
        urgent_rows = self.conn.execute(
            f"""SELECT tr.group_id, tr.event_key, tr.matched_topic, tr.reason, tr.triaged_at,
                       g.canonical_title AS title
                FROM triage_results tr JOIN story_groups g ON g.id=tr.group_id
                WHERE {where} AND tr.urgent=1 ORDER BY tr.triaged_at DESC""", params).fetchall()
        last_wake = self.conn.execute(
            "SELECT triggered_at, trigger_type FROM triage_wakes WHERE status='ok' ORDER BY id DESC LIMIT 1"
        ).fetchone()
        dedup_cutoff = format_iso_utc(
            (now or utc_now()) - timedelta(hours=max(0.1, float(urgent_dedup_hours)))
        )
        recent_wake_rows = self.conn.execute(
            """SELECT urgent_keys FROM triage_wakes WHERE triggered_at >= ?
               AND (status='ok' OR (status='queued' AND triggered_at <= ?))""",
            (dedup_cutoff, checkpoint[1]),
        ).fetchall()
        recent_urgent_keys: set[str] = set()
        for r in recent_wake_rows:
            try:
                keys = json.loads(r["urgent_keys"] or "[]")
                if isinstance(keys, list):
                    for k in keys:
                        if isinstance(k, str) and k.strip():
                            recent_urgent_keys.add(k.strip())
            except json.JSONDecodeError:
                pass

        return {
            "pending_count": pending_count,
            "pending_urgent": [dict(r) for r in urgent_rows],
            "checkpoint_turn": checkpoint[0],
            "last_wake_at": checkpoint[1] or (last_wake["triggered_at"] if last_wake else ""),
            "last_wake_type": last_wake["trigger_type"] if last_wake else "",
            "recent_urgent_keys": sorted(recent_urgent_keys),
        }

    def record_triage_run(self, data: dict[str, Any]) -> int:
        with self.conn:
            cur = self.conn.execute(
                """
                INSERT INTO triage_runs(
                    started_at, finished_at, model, batches_ok, batches_failed,
                    scanned_groups, kept_groups, dropped_groups, urgent_groups,
                    prompt_tokens, cached_tokens, completion_tokens, total_tokens,
                    estimated_cost_cny, summary, wake_triggered, wake_reason, error
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    str(data.get("started_at", "")),
                    str(data.get("finished_at", "")),
                    str(data.get("model", "")),
                    int(data.get("batches_ok", 0)),
                    int(data.get("batches_failed", 0)),
                    int(data.get("scanned_groups", 0)),
                    int(data.get("kept_groups", 0)),
                    int(data.get("dropped_groups", 0)),
                    int(data.get("urgent_groups", 0)),
                    int(data.get("prompt_tokens", 0)),
                    int(data.get("cached_tokens", 0)),
                    int(data.get("completion_tokens", 0)),
                    int(data.get("total_tokens", 0)),
                    float(data.get("estimated_cost_cny", 0.0)),
                    str(data.get("summary", "")),
                    1 if data.get("wake_triggered") else 0,
                    str(data.get("wake_reason", "")),
                    str(data.get("error", "")),
                ),
            )
            return int(cur.lastrowid or 0)

    def record_triage_wake(
        self,
        *,
        trigger_type: str,
        pending_count: int,
        urgent_keys: list[str],
        report: str,
        status: str = "ok",
        error: str = "",
        triggered_at: str | None = None,
    ) -> int:
        now_iso = triggered_at or format_iso_utc(utc_now())
        with self.conn:
            cur = self.conn.execute(
                """
                INSERT INTO triage_wakes(
                    triggered_at, trigger_type, pending_count, urgent_keys,
                    report, status, error
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    now_iso,
                    trigger_type,
                    int(pending_count),
                    json.dumps(urgent_keys, ensure_ascii=False),
                    report,
                    status,
                    error[:500],
                ),
            )
            return int(cur.lastrowid or 0)

    def get_triage_stats(self, *, days: int = 30) -> dict[str, Any]:
        cutoff = format_iso_utc(utc_now() - timedelta(days=max(1, int(days))))
        agg = self.conn.execute(
            """
            SELECT COUNT(*) AS runs,
                   COALESCE(SUM(batches_ok), 0) AS batches_ok,
                   COALESCE(SUM(batches_failed), 0) AS batches_failed,
                   COALESCE(SUM(scanned_groups), 0) AS scanned_groups,
                   COALESCE(SUM(kept_groups), 0) AS kept_groups,
                   COALESCE(SUM(dropped_groups), 0) AS dropped_groups,
                   COALESCE(SUM(urgent_groups), 0) AS urgent_groups,
                   COALESCE(SUM(prompt_tokens), 0) AS prompt_tokens,
                   COALESCE(SUM(cached_tokens), 0) AS cached_tokens,
                   COALESCE(SUM(completion_tokens), 0) AS completion_tokens,
                   COALESCE(SUM(total_tokens), 0) AS total_tokens,
                   COALESCE(SUM(wake_triggered), 0) AS wakes_triggered
            FROM triage_runs
            WHERE started_at >= ?
            """,
            (cutoff,),
        ).fetchone()

        scanned = int(agg["scanned_groups"])
        kept = int(agg["kept_groups"])
        keep_rate = round(kept / scanned, 4) if scanned > 0 else 0.0

        pending = self.get_pending_triage_summary()
        recent_runs = [
            dict(r)
            for r in self.conn.execute(
                """
                SELECT id, started_at, model, scanned_groups, kept_groups,
                       dropped_groups, urgent_groups, total_tokens,
                       wake_triggered, wake_reason,
                       summary, error
                FROM triage_runs
                ORDER BY id DESC
                LIMIT 10
                """
            ).fetchall()
        ]
        return {
            "window_days": int(days),
            "runs": int(agg["runs"]),
            "batches_ok": int(agg["batches_ok"]),
            "batches_failed": int(agg["batches_failed"]),
            "scanned_groups": scanned,
            "kept_groups": kept,
            "dropped_groups": int(agg["dropped_groups"]),
            "keep_rate": keep_rate,
            "urgent_groups": int(agg["urgent_groups"]),
            "tokens": {
                "prompt": int(agg["prompt_tokens"]),
                "cached": int(agg["cached_tokens"]),
                "completion": int(agg["completion_tokens"]),
                "total": int(agg["total_tokens"]),
            },
            "wakes_triggered": int(agg["wakes_triggered"]),
            "untriaged_groups": self.conn.execute("""
                SELECT count(*) FROM story_groups g LEFT JOIN triage_results t ON t.group_id=g.id
                WHERE t.group_id IS NULL OR g.latest_seq>t.last_triaged_seq""").fetchone()[0],
            "pending_candidates": pending["pending_count"],
            "pending_urgent": len(pending["pending_urgent"]),
            "last_wake_at": pending["last_wake_at"],
            "recent_runs": recent_runs,
        }

    # ------------------------------------------------------------------
    # Second-stage Digest (semantic dedup & condensation)
    # ------------------------------------------------------------------

    def count_undigested_triage_kept(self) -> int:
        row = self.conn.execute(
            """
            SELECT COUNT(*) AS c
            FROM triage_results
            WHERE decision = 'keep' AND COALESCE(digested_at, '') = ''
            """
        ).fetchone()
        return int(row["c"]) if row else 0

    def get_undigested_triage_kept(self, *, limit: int = 250) -> list[dict[str, Any]]:
        """Fetch oldest undigested triage-kept groups in FIFO order for condensation."""
        rows = self.conn.execute(
            """
            SELECT t.group_id,
                   t.priority,
                   t.bucket,
                   t.urgent,
                   t.matched_topic,
                   t.reason,
                   t.title_zh,
                   t.triaged_at,
                   g.canonical_title,
                   g.category,
                   g.source_count,
                   g.latest_published_at,
                   COALESCE(
                       (SELECT i.source_name FROM items i WHERE i.group_id = g.id ORDER BY i.id ASC LIMIT 1),
                       ''
                   ) AS source_name,
                   COALESCE(
                       (SELECT i.url FROM items i WHERE i.group_id = g.id ORDER BY i.id ASC LIMIT 1),
                       ''
                   ) AS url
            FROM triage_results t
            JOIN story_groups g ON g.id = t.group_id
            WHERE t.decision = 'keep' AND COALESCE(t.digested_at, '') = ''
            ORDER BY t.triaged_at ASC, t.group_id ASC
            LIMIT ?
            """,
            (max(1, int(limit)),),
        ).fetchall()
        return [dict(r) for r in rows]

    def get_recent_digest_titles(self, *, limit: int = 80) -> list[str]:
        rows = self.conn.execute(
            """
            SELECT title
            FROM digest_events
            WHERE title != ''
            ORDER BY id DESC
            LIMIT ?
            """,
            (max(1, int(limit)),),
        ).fetchall()
        return [str(r["title"]) for r in rows]

    def save_digest_run_and_events(
        self,
        *,
        started_at: str,
        finished_at: str,
        model: str,
        input_groups: int,
        events: list[dict[str, Any]],
        digested_group_ids: list[int],
        prompt_tokens: int,
        cached_tokens: int,
        completion_tokens: int,
        total_tokens: int,
        estimated_cost_cny: float,
        summary: str = "",
        error: str = "",
    ) -> int:
        """Atomically record a digest run, its condensed events, and mark input groups digested."""
        cur = self.conn.execute(
            """
            INSERT INTO digest_runs (
                started_at, finished_at, model, input_groups, output_events,
                prompt_tokens, cached_tokens, completion_tokens, total_tokens,
                estimated_cost_cny, summary, error
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                started_at,
                finished_at,
                model,
                int(input_groups),
                len(events),
                int(prompt_tokens),
                int(cached_tokens),
                int(completion_tokens),
                int(total_tokens),
                float(estimated_cost_cny),
                summary,
                error,
            ),
        )
        run_id = int(cur.lastrowid)

        for idx, ev in enumerate(events, 1):
            merged = [int(g) for g in (ev.get("merged_group_ids") or [])]
            if not merged:
                continue
            primary_gid = int(ev.get("primary_group_id") or merged[0])
            self.conn.execute(
                """
                INSERT INTO digest_events (
                    run_id, rank, primary_group_id, merged_group_ids,
                    title, summary, why, category, created_at, consumed_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, '')
                """,
                (
                    run_id,
                    int(ev.get("rank") or idx),
                    primary_gid,
                    json.dumps(merged),
                    str(ev.get("title", "")).strip(),
                    str(ev.get("summary", "")).strip(),
                    str(ev.get("why", "")).strip(),
                    str(ev.get("category", "")).strip(),
                    finished_at,
                ),
            )

        if not error and digested_group_ids:
            unique_ids = sorted({int(gid) for gid in digested_group_ids})
            for i in range(0, len(unique_ids), 500):
                chunk = unique_ids[i : i + 500]
                ph = ",".join("?" for _ in chunk)
                self.conn.execute(
                    f"UPDATE triage_results SET digested_at = ? WHERE group_id IN ({ph})",
                    [finished_at, *chunk],
                )

        self.conn.commit()
        return run_id

    def list_digest_events(
        self,
        *,
        limit: int = 80,
        include_consumed: bool = False,
        run_id: int | None = None,
        consume: bool = False,
    ) -> dict[str, Any]:
        where = ["1=1"]
        params: list[Any] = []
        if run_id is not None:
            where.append("e.run_id = ?")
            params.append(int(run_id))
        if not include_consumed:
            where.append("COALESCE(e.consumed_at, '') = ''")
        where_sql = " AND ".join(where)

        total = int(
            self.conn.execute(
                f"SELECT COUNT(*) AS c FROM digest_events e WHERE {where_sql}",
                params,
            ).fetchone()["c"]
        )
        rows = self.conn.execute(
            f"""
            SELECT e.id, e.run_id, e.rank, e.primary_group_id, e.merged_group_ids,
                   e.title, e.summary, e.why, e.category, e.created_at, e.consumed_at
            FROM digest_events e
            WHERE {where_sql}
            ORDER BY e.run_id DESC, e.rank ASC, e.id ASC
            LIMIT ?
            """,
            [*params, max(1, int(limit))],
        ).fetchall()

        events: list[dict[str, Any]] = []
        event_ids: list[int] = []
        for r in rows:
            item = dict(r)
            try:
                item["merged_group_ids"] = [int(x) for x in json.loads(item["merged_group_ids"] or "[]")]
            except (TypeError, ValueError, json.JSONDecodeError):
                item["merged_group_ids"] = [int(item["primary_group_id"])]
            events.append(item)
            event_ids.append(int(item["id"]))

        consumed_now = 0
        if consume and event_ids and not self.read_only:
            now_iso = format_iso_utc(utc_now())
            ph = ",".join("?" for _ in event_ids)
            cur = self.conn.execute(
                f"""
                UPDATE digest_events
                SET consumed_at = ?
                WHERE id IN ({ph}) AND COALESCE(consumed_at, '') = ''
                """,
                [now_iso, *event_ids],
            )
            self.conn.commit()
            consumed_now = int(cur.rowcount or 0)

        return {
            "total": total,
            "returned": len(events),
            "consumed_now": consumed_now,
            "events": events,
        }

    def list_digest_runs(self, *, limit: int = 10) -> list[dict[str, Any]]:
        rows = self.conn.execute(
            """
            SELECT id, started_at, finished_at, model, input_groups, output_events,
                   prompt_tokens, cached_tokens, completion_tokens, total_tokens,
                   estimated_cost_cny, summary, error
            FROM digest_runs
            ORDER BY id DESC
            LIMIT ?
            """,
            (max(1, int(limit)),),
        ).fetchall()
        return [dict(r) for r in rows]

    def cache_translation(self, item_id: int, target: str, kind: str, digest: str, body: str) -> None:
        """Keep a single current translation per article, target and source type."""
        with self.conn:
            self.conn.execute(
                """INSERT INTO article_translations(item_id,target,source_kind,source_hash,body)
                   VALUES (?,?,?,?,?) ON CONFLICT(item_id,target,source_kind)
                   DO UPDATE SET source_hash=excluded.source_hash,body=excluded.body""",
                (item_id, target, kind, digest, body),
            )
