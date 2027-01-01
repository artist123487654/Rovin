"""Isolated local JSON array importer for Agent-written custom fetchers.

Imports a local JSON array (or stdin via '--file -') of items with declarative
fields (title, url, id, summary, date) by reusing json_parser.parse_json_feed
and IntelligenceDB.ingest_entries.

Isolation guarantees:
- Never executes external scripts or performs network requests.
- Never writes to sources.json or the managed 'sources' table, so 'radar fetch'
  never auto-fetches imported sources.
- Rejects any --source ID that collides with a managed source in sources.json
  or the database 'sources' table.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path
from typing import Any

from core.language import content_language
from core.settings import HOME

from .db import IntelligenceDB
from .feed_parser import ParsedEntry
from .fetcher import MAX_FEED_BYTES
from .json_parser import parse_json_feed

IMPORT_JSON_MAPPING: dict[str, str] = {
    "items": "",
    "title": "title",
    "url": "url",
    "id": "id",
    "summary": "summary",
    "date": "date",
}

_SOURCE_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:-]{0,63}$")


def validate_source_id(raw: str) -> str:
    sid = (raw or "").strip()
    if not sid or not _SOURCE_ID_RE.match(sid):
        raise ValueError(
            "Invalid --source ID: expected 1-64 chars matching [A-Za-z0-9][A-Za-z0-9._:-]*"
        )
    return sid


def validate_source_name(raw: str) -> str:
    name = (raw or "").strip()
    if not name or len(name) > 120 or any(ord(ch) < 32 for ch in name):
        raise ValueError("Invalid --name: must be 1-120 printable characters")
    return name


def validate_category(raw: str | None) -> str:
    cat = (raw if raw is not None else "import").strip()
    if len(cat) > 64 or any(ord(ch) < 32 for ch in cat):
        raise ValueError("Invalid --category: must be <= 64 printable characters")
    return cat


def _read_bounded_bytes(path_or_dash: str, *, max_bytes: int = MAX_FEED_BYTES) -> bytes:
    if path_or_dash == "-":
        raw = sys.stdin.buffer.read(max_bytes + 1)
        if len(raw) > max_bytes:
            raise ValueError(f"JSON input exceeds size limit ({max_bytes} bytes)")
        return raw

    path = Path(path_or_dash)
    if not path.exists():
        raise FileNotFoundError(f"Input file not found: {path}")
    if not path.is_file():
        raise ValueError(f"Input path is not a regular file: {path}")
    size = path.stat().st_size
    if size > max_bytes:
        raise ValueError(f"Input file exceeds size limit ({max_bytes} bytes)")
    with path.open("rb") as fh:
        raw = fh.read(max_bytes + 1)
    if len(raw) > max_bytes:
        raise ValueError(f"Input file exceeds size limit ({max_bytes} bytes)")
    return raw


def parse_import_bytes(raw_bytes: bytes) -> tuple[list[ParsedEntry], int]:
    """Validate top-level JSON array of objects and parse via json_parser."""
    if not raw_bytes:
        raise ValueError("Empty JSON input")
    try:
        payload = json.loads(raw_bytes.decode("utf-8-sig"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValueError(f"Invalid JSON input: {exc}") from exc

    if not isinstance(payload, list):
        raise ValueError("Import JSON must be a top-level JSON array of objects")
    if any(not isinstance(item, dict) for item in payload):
        raise ValueError("Each item in the import JSON array must be a JSON object")

    entries = parse_json_feed(raw_bytes, IMPORT_JSON_MAPPING)
    if not entries:
        raise ValueError(
            "No valid entries found (each item requires non-empty 'title' and http(s) 'url')"
        )
    return entries, len(payload)


def _managed_ids_from_sources_file(sources_path: Path | None) -> set[str]:
    if sources_path is None or not sources_path.is_file():
        return set()
    try:
        data = json.loads(sources_path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return set()
    if not isinstance(data, list):
        return set()
    ids: set[str] = set()
    for row in data:
        if isinstance(row, dict):
            sid = str(row.get("id", "")).strip()
            if sid:
                ids.add(sid.casefold())
    return ids


def _managed_id_in_db(db: IntelligenceDB, source_id: str) -> bool:
    tables = db._existing_tables()
    if "sources" not in tables:
        return False
    row = db.conn.execute(
        "SELECT 1 FROM sources WHERE LOWER(id) = LOWER(?) LIMIT 1",
        (source_id,),
    ).fetchone()
    return row is not None


def _ensure_source_isolated(
    source_id: str,
    *,
    sources_path: Path | None = None,
    db: IntelligenceDB | None = None,
    db_path: Path | None = None,
) -> None:
    if source_id.casefold() in _managed_ids_from_sources_file(sources_path):
        raise ValueError(
            f"Source ID '{source_id}' conflicts with a managed source in sources.json; "
            "choose an isolated source ID"
        )
    if db is not None:
        if _managed_id_in_db(db, source_id):
            raise ValueError(
                f"Source ID '{source_id}' conflicts with a managed source in database; "
                "choose an isolated source ID"
            )
        return
    if db_path is not None and str(db_path) != ":memory:" and db_path.is_file():
        with IntelligenceDB(db_path, read_only=True) as ro_db:
            if _managed_id_in_db(ro_db, source_id):
                raise ValueError(
                    f"Source ID '{source_id}' conflicts with a managed source in database; "
                    "choose an isolated source ID"
                )


def import_entries_from_bytes(
    raw_bytes: bytes,
    *,
    source_id: str,
    source_name: str,
    category: str = "import",
    dry_run: bool = False,
    db: IntelligenceDB | None = None,
    db_path: str | Path | None = None,
    sources_path: str | Path | None = None,
    fetched_at: str | None = None,
) -> dict[str, Any]:
    """Validate, check isolation, and ingest local JSON entries into IntelligenceDB."""
    sid = validate_source_id(source_id)
    sname = validate_source_name(source_name)
    cat = validate_category(category)

    resolved_sources = Path(sources_path) if sources_path is not None else None
    resolved_db = Path(db_path) if db_path is not None and str(db_path) != ":memory:" else None

    entries, total_records = parse_import_bytes(raw_bytes)
    skipped = total_records - len(entries)

    if dry_run:
        _ensure_source_isolated(
            sid,
            sources_path=resolved_sources,
            db=db,
            db_path=resolved_db,
        )
        return {
            "dry_run": True,
            "source_id": sid,
            "source_name": sname,
            "category": cat,
            "total_records": total_records,
            "valid_entries": len(entries),
            "skipped": skipped,
            "sample_titles": [e.title for e in entries[:5]],
        }

    source_meta = {"id": sid, "name": sname, "category": cat}
    if db is not None:
        _ensure_source_isolated(sid, sources_path=resolved_sources, db=db)
        ing = db.ingest_entries(source_meta, entries, fetched_at=fetched_at)
    else:
        if db_path is None:
            raise ValueError("Either db or db_path must be provided")
        with IntelligenceDB(db_path) as owned_db:
            _ensure_source_isolated(sid, sources_path=resolved_sources, db=owned_db)
            ing = owned_db.ingest_entries(source_meta, entries, fetched_at=fetched_at)

    return {
        "dry_run": False,
        "source_id": sid,
        "source_name": sname,
        "category": cat,
        "total_records": total_records,
        "valid_entries": len(entries),
        "skipped": skipped,
        "inserted": ing["inserted"],
        "updated": ing["updated"],
        "duplicates": ing["duplicates"],
        "new_groups": ing["new_groups"],
    }


def build_parser() -> argparse.ArgumentParser:
    en = content_language(HOME) == "en"
    parser = argparse.ArgumentParser(
        prog="radar import",
        description=("Import a local JSON array independently of scheduled feeds. No scripts are run." if en else "从本地 JSON 数组导入条目到情报库（与 RSS 源隔离，不执行脚本，不被 fetch 自动拉取）"),
    )
    parser.add_argument("--name", required=True, help=("Display name for the imported source" if en else "导入来源显示名称"))
    parser.add_argument("--source", required=True, help=("Unique source ID, distinct from configured feeds" if en else "隔离的来源 ID（不得与现有 RSS/JSON 订阅源冲突）"))
    parser.add_argument("--file", "-f", required=True, help=("JSON file or - for standard input" if en else "本地 JSON 数组文件路径，或 '-' 从标准输入读取"))
    parser.add_argument("--category", "-c", default="import", help=("Item category (default: import)" if en else "条目分类（默认: import）"))
    parser.add_argument("--dry-run", action="store_true", help=("Validate and preview without writing" if en else "仅校验并预览，不写入数据库"))
    parser.add_argument("--db", default=None, help=("SQLite path (default: YOURRADAR_DB or YOURRADAR_HOME/radar.db)" if en else "SQLite 数据库路径（默认: YOURRADAR_DB 或 YOURRADAR_HOME/radar.db）"))
    parser.add_argument("--sources", default=None, help=("Path to sources.json for checking ID conflicts" if en else "sources.json 路径（仅用于冲突隔离校验）"))
    parser.add_argument("--json", action="store_true", help=("Output structured JSON" if en else "输出 JSON 格式结果"))
    return parser


def import_cli(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    db_path = args.db or os.environ.get("YOURRADAR_DB", str(HOME / "radar.db"))
    sources_path = args.sources or os.environ.get("YOURRADAR_SOURCES", str(HOME / "sources.json"))
    as_json = bool(args.json)

    try:
        raw_bytes = _read_bounded_bytes(args.file)
        res = import_entries_from_bytes(
            raw_bytes,
            source_id=args.source,
            source_name=args.name,
            category=args.category,
            dry_run=args.dry_run,
            db_path=db_path,
            sources_path=sources_path,
        )
    except (FileNotFoundError, OSError, ValueError) as exc:
        if as_json:
            print(json.dumps({"error": str(exc)}, ensure_ascii=False, indent=2))
        else:
            print(f"Error: {exc}", file=sys.stderr)
        return 2

    if as_json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    elif content_language(HOME) == "en":
        label = "[DRY-RUN]" if res["dry_run"] else "Imported"
        print(f"{label} {res['source_id']} ({res['source_name']}) "
              f"{res['valid_entries']}/{res['total_records']} valid, {res['skipped']} skipped")
        if res["dry_run"]:
            if res["sample_titles"]:
                print("First entry", res["sample_titles"][0][:80])
        else:
            print(f"{res['inserted']} new, {res['updated']} updated, "
                  f"{res['new_groups']} new groups, {res['duplicates']} duplicates skipped")
    elif res["dry_run"]:
        sample = res["sample_titles"][0][:80] if res["sample_titles"] else ""
        print(
            f"[DRY-RUN] 来源 {res['source_id']} ({res['source_name']}): "
            f"有效 {res['valid_entries']}/{res['total_records']} 条 (跳过 {res['skipped']} 条)"
            + (f" | 首条: {sample}" if sample else "")
        )
    else:
        print(
            f"导入完成 [{res['source_id']}] ({res['source_name']}): "
            f"有效 {res['valid_entries']}/{res['total_records']} 条 (跳过 {res['skipped']} 条) | "
            f"+{res['inserted']} 新条目, {res['updated']} 更新, "
            f"{res['new_groups']} 新主题组, {res['duplicates']} 重复跳过"
        )
    return 0
