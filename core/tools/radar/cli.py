"""CLI entry point for Rovin lightweight intelligence library."""

from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import timedelta
from pathlib import Path
from typing import Any

from .db import IntelligenceDB, load_sources_config
from .fetcher import fetch_article_body, fetch_sources
from .mobile import (
    DEFAULT_MOBILE_HOST,
    DEFAULT_MOBILE_PORT,
    TOKEN_ENV_VAR,
    build_mobile_snapshot,
    create_mobile_http_server,
    get_daily_brief,
    list_opportunities,
    list_story_reviews,
    list_unreviewed_kept,
    publish_mobile_bundle,
)
from .text_utils import format_iso_utc, parse_flexible_date, utc_now
from .triage import (
    TriageConfig,
    run_triage,
    save_triage_config_overrides,
)

from core.language import content_language
from .cli_messages import CLI_MESSAGES
from core.settings import HOME, atomic
SERVER_DIR = HOME
PROJECT_DIR = HOME
DEFAULT_DB_PATH = HOME / "radar.db"
DEFAULT_SOURCES_PATH = HOME / "sources.json"
DEFAULT_RADAR_PATH = HOME / "RADAR.json"
DEFAULT_ME_PATH = HOME / "screening-profile.md"
DEFAULT_TRIAGE_PROMPT_PATH = HOME / "TRIAGE_PROMPT.md"
DEFAULT_TRIAGE_CONFIG_PATH = HOME / "TRIAGE_CONFIG.json"

def cli_text(key, *args):
    return CLI_MESSAGES[key][content_language(HOME)].format(*args)


def _resolve_since(args: argparse.Namespace) -> str | None:
    since_raw = getattr(args, "since", None)
    hours = getattr(args, "hours", None)
    days = getattr(args, "days", None)
    if since_raw:
        dt = parse_flexible_date(since_raw)
        if dt is None:
            raise ValueError(f"Invalid --since date/time: {since_raw}")
        return format_iso_utc(dt)
    if hours is not None:
        return format_iso_utc(utc_now() - timedelta(hours=float(hours)))
    if days is not None:
        return format_iso_utc(utc_now() - timedelta(days=float(days)))
    return None


def _resolve_until(args: argparse.Namespace) -> str | None:
    until_raw = getattr(args, "until", None)
    if not until_raw:
        return None
    dt = parse_flexible_date(until_raw)
    if dt is None:
        raise ValueError(f"Invalid --until date/time: {until_raw}")
    return format_iso_utc(dt)


def _print_json(data: Any) -> None:
    print(json.dumps(data, ensure_ascii=False, indent=2))


def _format_time_label(published_at: str, fallback_fetched_at: str) -> str:
    if published_at:
        return cli_text('published', published_at[:16].replace('T', ' '))
    if fallback_fetched_at:
        return cli_text('fetched', fallback_fetched_at[:16].replace('T', ' '))
    return cli_text('unknown_time')


def _to_brief_group(g: dict[str, Any]) -> dict[str, Any]:
    src_names = list(dict.fromkeys(s["source_name"] for s in g.get("sources", [])))
    out: dict[str, Any] = {
        "group_id": g["group_id"],
        "title": g["title"],
        "published_at": g.get("latest_published_at") or "",
        "sources": src_names,
        "source_count": g.get("source_count", len(src_names)),
        "item_count": g.get("item_count", 1),
    }
    if not out["published_at"]:
        out["fetched_at"] = g.get("first_seen_at") or ""
    if "relevance" in g:
        out["relevance"] = g["relevance"]
    return out


def _format_brief_line(g: dict[str, Any]) -> str:
    gid = g["group_id"]
    pub = g.get("latest_published_at") or g.get("published_at") or ""
    t_str = (
        f"{pub[:16].replace('T', ' ')}Z"
        if pub
        else cli_text('collected', (g.get('first_seen_at') or g.get('fetched_at') or '')[:16].replace('T', ' '))
    )
    if g.get("sources") and isinstance(g["sources"][0], dict):
        src_names = list(dict.fromkeys(s["source_name"] for s in g["sources"]))
    else:
        src_names = list(g.get("sources") or [])
    src_cnt = g.get("source_count", len(src_names))
    src_label = cli_text('extra_sources', src_names[0], src_cnt - 1) if src_cnt > 1 and src_names else (src_names[0] if src_names else "-")
    return f"#{gid} {t_str} [{src_label}] {g['title']}"


def _format_group_line(g: dict[str, Any], extra_tag: str = "") -> str:
    gid = g["group_id"]
    cat = g.get("category") or "-"
    time_label = _format_time_label(
        g.get("latest_published_at") or "", g.get("first_seen_at") or ""
    )
    src_cnt = g.get("source_count", 1)
    itm_cnt = g.get("item_count", 1)
    src_names = ", ".join(
        dict.fromkeys(s["source_name"] for s in g.get("sources", []))
    )
    badge = cli_text('source_counts', src_cnt, itm_cnt) if itm_cnt > 1 else f"[{src_names}]"
    tag = f" {extra_tag}" if extra_tag else ""
    lines = [
        f"#{gid} [{cat}] {g['title']} {badge}{tag}",
        f"    {time_label} | seq={g.get('latest_seq', 0)} | {g.get('url', '')}",
    ]
    if g.get("summary"):
        snip = g["summary"].replace("\n", " ")
        if len(snip) > 160:
            snip = snip[:160] + "..."
        lines.append(cli_text('excerpt', snip))
    if itm_cnt > 1:
        for s in g.get("sources", [])[:5]:
            upd = cli_text('updated') if s.get("is_update") else ""
            lines.append(f"    - {s['source_name']}{upd}: {s['url']}")
    return "\n".join(lines)


def _add_time_args(p: argparse.ArgumentParser, default_hours: float | None = None) -> None:
    p.add_argument("--since", help="Start time (ISO-8601 or YYYY-MM-DD)")
    p.add_argument("--until", help="End time (ISO-8601 or YYYY-MM-DD)")
    p.add_argument("--hours", type=float, default=default_hours, help="Lookback window in hours")
    p.add_argument("--days", type=float, help="Lookback window in days")


def _add_filter_page_args(p: argparse.ArgumentParser, default_limit: int = 20) -> None:
    p.add_argument("--category", "-c", help="Filter by category")
    p.add_argument("--source", "-s", help="Filter by source ID")
    p.add_argument("--limit", "-n", type=int, default=default_limit, help="Page size")
    p.add_argument("--offset", type=int, default=0, help="Pagination offset")


def build_parser() -> argparse.ArgumentParser:
    env_db = os.environ.get("YOURRADAR_DB", str(DEFAULT_DB_PATH))
    env_sources = os.environ.get("YOURRADAR_SOURCES", str(DEFAULT_SOURCES_PATH))

    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--db", default=argparse.SUPPRESS, help=f"SQLite DB path (default: {env_db})")
    common.add_argument("--sources", default=argparse.SUPPRESS, help=f"sources.json path (default: {env_sources})")
    common.add_argument("--json", action="store_true", default=argparse.SUPPRESS, help="Output JSON")

    parser = argparse.ArgumentParser(
        prog="radar",
        description="Rovin lightweight intelligence CLI",
        parents=[common],
    )

    sub = parser.add_subparsers(dest="command", required=True)

    prompt = sub.add_parser("triage-prompt", parents=[common], help=cli_text('help_prompt'))
    update = prompt.add_mutually_exclusive_group()
    update.add_argument("--set", dest="text", help=cli_text('help_text'))
    update.add_argument("--file", help=cli_text('help_file'))
    update.add_argument("--restore", action="store_true", help=cli_text('help_restore'))
    update.add_argument("--reset", action="store_true", help=cli_text('help_reset'))
    interests = sub.add_parser("interests", parents=[common], help=cli_text('help_profile'))
    action = interests.add_mutually_exclusive_group()
    action.add_argument("--set", metavar="TEXT", help=cli_text('help_set'))
    action.add_argument("--clear", action="store_true", help=cli_text('help_clear'))

    # fetch
    p_fetch = sub.add_parser("fetch", parents=[common], help="Fetch due RSS/Atom sources")
    p_fetch.add_argument("--source", "-s", action="append", help="Only fetch specific source ID (repeatable)")
    p_fetch.add_argument("--category", "-c", help="Only fetch sources in category")
    p_fetch.add_argument("--force", "-f", action="store_true", help="Ignore interval and cache, respecting HTTP 429 cooldowns")
    p_fetch.add_argument("--concurrency", type=int, default=6, help="Max concurrent workers (default: 6)")
    p_fetch.add_argument("--per-host-delay", type=float, default=1.0, help="Min seconds between requests per host")
    p_fetch.add_argument("--timeout", type=float, default=15.0, help="HTTP timeout in seconds")

    # latest
    p_latest = sub.add_parser("latest", parents=[common], help="Show latest story groups")
    p_latest.add_argument("--brief", action="store_true", help="Compact output (id, title, time, sources)")
    p_latest.add_argument("--include-future", action="store_true", help="Include items with future published_at")
    _add_time_args(p_latest)
    _add_filter_page_args(p_latest)

    # unread
    p_unread = sub.add_parser("unread", parents=[common], help="Show unread story groups since read cursor")
    p_unread.add_argument("--cursor", default="default", help="Read cursor name (default: default)")
    p_unread.add_argument("--order", choices=("asc", "desc"), default="asc", help="Sort order by seq (default: asc)")
    p_unread.add_argument("--advance", action="store_true", help="Mark returned groups read and safely advance cursor")
    p_unread.add_argument("--brief", action="store_true", help="Compact output (id, title, time, sources)")
    _add_time_args(p_unread)
    _add_filter_page_args(p_unread)

    # search
    p_search = sub.add_parser("search", parents=[common], help="Full-text search (multilingual + Chinese FTS5)")
    p_search.add_argument("query", nargs="+", help="Search query (supports Chinese short words, OR, -exclude)")
    p_search.add_argument("--brief", action="store_true", help="Compact output (id, title, time, sources)")
    _add_time_args(p_search)
    _add_filter_page_args(p_search)

    batch = sub.add_parser("batch-read", parents=[common], help="Read several stories without moving the read cursor")
    batch.add_argument("ids", nargs="+", type=int, metavar="ID")
    batch.add_argument("--full", action="store_true", help="Include all available source texts")

    # read
    p_read = sub.add_parser("read", parents=[common], help="Read a story group/item or manage read cursor")
    p_read.add_argument("id", nargs="?", type=int, help="Story group ID (or item ID with --item)")
    p_read.add_argument("--item", action="store_true", help="Interpret ID as item ID instead of group ID")
    p_read.add_argument("--fetch-body", action="store_true", help="Fetch and cache full article body on demand")
    p_read.add_argument("--timeout", type=float, default=15.0, help="HTTP timeout for --fetch-body")
    p_read.add_argument("--cursor", default="default", help="Read cursor name (default: default)")
    p_read.add_argument("--no-mark", action="store_true", help="Do not mark story as read")
    p_read.add_argument("--mark-all", action="store_true", help="Advance read cursor to current max seq")
    p_read.add_argument("--set-cursor", type=int, metavar="SEQ", help="Explicitly set read cursor to SEQ")
    p_read.add_argument("--reset-cursor", action="store_true", help="Reset read cursor and read marks to 0")

    # related
    p_rel = sub.add_parser("related", parents=[common], help="Find related stories for a group/item")
    p_rel.add_argument("id", type=int, help="Target story group ID (or item ID with --item)")
    p_rel.add_argument("--item", action="store_true", help="Interpret ID as item ID")
    p_rel.add_argument("--days", type=int, default=14, help="Search window in days around target (default: 14)")
    p_rel.add_argument("--limit", "-n", type=int, default=10, help="Max related groups")

    # trending
    p_trend = sub.add_parser("trending", parents=[common], help="Show trending multi-source/recent stories")
    _add_time_args(p_trend, default_hours=None)
    p_trend.add_argument("--category", "-c", help="Filter by category")
    p_trend.add_argument("--limit", "-n", type=int, default=20, help="Page size")
    p_trend.add_argument("--offset", type=int, default=0, help="Pagination offset")

    # sources
    p_src = sub.add_parser("sources", parents=[common], help="List sources and runtime fetch status")
    p_src.add_argument("--category", "-c", help="Filter by category")
    p_src.add_argument("--enabled-only", action="store_true", help="Show only enabled sources")
    p_src.add_argument("--match", nargs="+", metavar="TERM",
                       help="Match any term against source ID, name or URL, including disabled feeds")
    p_src.add_argument("--failing-only", action="store_true", help="Show only failing sources")

    # stats
    p_stats = sub.add_parser("stats", parents=[common], help="Show database and intelligence statistics")
    p_stats.add_argument("--cursor", default="default", help="Read cursor name (default: default)")

    # prune
    p_prune = sub.add_parser("prune", parents=[common], help="Prune old items/groups beyond retention window")
    p_prune.add_argument("--keep-days", type=int, default=90, help="Keep items fetched/updated within N days (default: 90)")
    p_prune.add_argument("--dry-run", action="store_true", help="Report what would be deleted without modifying DB")
    p_prune.add_argument("--vacuum", action="store_true", help="Run WAL checkpoint and VACUUM after deleting rows")

    # triage
    p_triage = sub.add_parser("triage", parents=[common], help=cli_text('help_screen'))
    p_triage.add_argument("--config", default=str(DEFAULT_TRIAGE_CONFIG_PATH), help="Path to workspace/TRIAGE_CONFIG.json")
    p_triage.add_argument("--prompt", default=str(DEFAULT_TRIAGE_PROMPT_PATH), help="Path to YOURRADAR_HOME/TRIAGE_PROMPT.md")
    p_triage.add_argument("--radar", default=str(DEFAULT_RADAR_PATH), help="Path to workspace/RADAR.json")
    p_triage.add_argument("--me", default=str(DEFAULT_ME_PATH), help="Path to workspace/ME.md")
    p_triage.add_argument("--batch-size", type=int, help="Override groups per LLM batch")
    p_triage.add_argument("--max-groups", type=int, help="Override max untriaged groups per run")
    p_triage.add_argument("--lookback-hours", type=float, help="Manual override: triage groups updated within N hours (default: Beijing today by first_seen_at)")
    p_triage.add_argument("--force", action="store_true", help="Ignore failure cooldown and paused state")
    p_triage.add_argument("--dry-run", action="store_true", help="Run without saving DB changes or triggering wake")
    p_triage.add_argument("--no-wake", action="store_true", help="Skip activation wake checks")
    p_triage.add_argument("--skip-if-unconfigured", action="store_true", help="Exit 0 silently when API key is not yet set (for cron)")

    # triage-config
    p_tcfg = sub.add_parser("triage-config", parents=[common], help="Inspect or dynamically tune junior triage parameters")
    p_tcfg.add_argument("--config", default=str(DEFAULT_TRIAGE_CONFIG_PATH), help="Path to workspace/TRIAGE_CONFIG.json")
    p_tcfg.add_argument("--set-fetch-interval", type=int, metavar="MIN", help="Minutes between collection and screening cycles")
    p_tcfg.add_argument("--set-analysis-hours", type=float, metavar="H", help="Periodic analysis wake, 0 uses candidate events")
    p_tcfg.add_argument("--set-keep-days", type=int, metavar="DAYS", help="News retention, 0 disables automatic pruning")
    p_tcfg.add_argument("--set-wake-threshold", type=int, metavar="N", help="Pending kept items required to wake senior agent")
    p_tcfg.add_argument("--set-max-hours", type=float, metavar="H", help="Max hours before timeout wake")
    p_tcfg.add_argument("--set-cooldown", type=float, metavar="MIN", help="Regular wake cooldown in minutes")
    p_tcfg.add_argument("--set-urgent-dedup", type=float, metavar="H", help="Urgent event deduplication window in hours")
    p_tcfg.add_argument("--set-batch-size", type=int, metavar="N", help="Groups per LLM batch")
    p_tcfg.add_argument("--pause", action="store_true", help="Pause automatic RSS collection, screening and news analysis")
    p_tcfg.add_argument("--resume", action="store_true", help="Resume automatic RSS collection, screening and news analysis")
    p_tcfg.add_argument("--disable-wake", action="store_true", help="Disable automatic senior agent wakes")
    p_tcfg.add_argument("--enable-wake", action="store_true", help="Enable automatic senior agent wakes")

    # triage-list
    p_tlist = sub.add_parser("triage-list", parents=[common], help="List triaged candidate stories for the senior agent")
    p_tlist.add_argument("--brief", action="store_true", help="One line per story: id, priority, title")
    p_tlist.add_argument("--all", action="store_true", help="Include already-consumed candidates")
    p_tlist.add_argument("--dropped", action="store_true", help="Inspect dropped items instead of kept candidates")
    p_tlist.add_argument("--hours", type=float, help="Only show items triaged within last N hours")
    p_tlist.add_argument("--bucket", choices=["radar", "match", "serendipity"], help="Filter by triage bucket")
    p_tlist.add_argument("--priority", choices=["urgent", "high", "normal", "low"], help="Filter by priority")
    p_tlist.add_argument("--limit", "-n", type=int, default=50, help="Page size (default: 50)")
    p_tlist.add_argument("--offset", type=int, default=0, help="Pagination offset")
    consume = p_tlist.add_mutually_exclusive_group()
    consume.add_argument("--consume-ids", type=int, nargs="+", metavar="ID",
                         help="Mark only these reviewed group IDs as consumed, e.g. --consume-ids 2 14")
    consume.add_argument("--consume", action="store_true", help="Mark the entire returned page as consumed")
    consume.add_argument("--consume-all", action="store_true", help="Mark all pending kept candidates as consumed")

    # triage-stats
    p_tstats = sub.add_parser("triage-stats", parents=[common], help="Show triage token usage, cost, keep ratio, and runs")
    p_tstats.add_argument("--days", type=int, default=30, help="Stats window in days (default: 30)")

    # publish (atomic JSON transaction for brief, reviews, opportunities)
    p_pub = sub.add_parser(
        "publish",
        parents=[common],
        help="Publish from JSON in the workspace or stdin. For plain text use radar brief --set TEXT.",
    )
    p_pub.add_argument(
        "--file",
        "-f",
        default="-",
        help="Path to JSON payload file, or '-' to read from stdin (default: -)",
    )
    p_pub.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate payload and group_id references without writing to DB",
    )

    # brief
    p_brief = sub.add_parser(
        "brief",
        parents=[common],
        help="Inspect or update the senior agent's daily brief (Beijing date)",
    )
    p_brief.add_argument("--date", help="Beijing date YYYY-MM-DD (default: today)")
    p_brief.add_argument("--set", dest="set_content", help="Append a new daily entry (identical entries ignored)")
    p_brief.add_argument(
        "--file",
        "-f",
        help="Read brief text from file path, or '-' for stdin",
    )

    # review (explicit curation decoupled from triage-list --consume)
    p_rev = sub.add_parser(
        "review",
        parents=[common],
        help="Explicitly review/select/reject stories (decoupled from triage consume) or list unreviewed kept stories",
    )
    p_rev.add_argument("--select", type=int, metavar="GROUP_ID", help="Mark story group as selected")
    p_rev.add_argument("--reject", type=int, metavar="GROUP_ID", help="Mark story group as rejected")
    p_rev.add_argument("--title", help="Optional curated title override")
    p_rev.add_argument("--summary", help="Optional curated summary override")
    p_rev.add_argument("--why", help="Why this story matters (required with --select)")
    p_rev.add_argument("--category", help="Optional category override")
    p_rev.add_argument("--list", action="store_true", help="List explicitly reviewed stories")
    p_rev.add_argument(
        "--pending",
        action="store_true",
        help="List triage-kept stories not yet explicitly reviewed",
    )
    p_rev.add_argument("--decision", choices=["selected", "rejected"], help="Filter --list by decision")
    p_rev.add_argument("--hours", type=float, help="Filter --pending by triaged hours")
    p_rev.add_argument("--limit", "-n", type=int, default=50, help="Page size (default: 50)")
    p_rev.add_argument("--offset", type=int, default=0, help="Pagination offset")

    # opportunity
    p_opp = sub.add_parser(
        "opportunity",
        parents=[common],
        help="List, upsert (JSON), or delete cross-day tracked opportunities",
    )
    p_opp.add_argument("--list", action="store_true", help="List opportunities")
    p_opp.add_argument("--status", help="Filter --list by status")
    p_opp.add_argument(
        "--file",
        "-f",
        help="Upsert opportunity JSON object/array from file path, or '-' for stdin",
    )
    p_opp.add_argument(
        "--delete",
        action="append",
        metavar="OPP_ID",
        help="Delete opportunity by ID (repeatable)",
    )
    p_opp.add_argument("--limit", "-n", type=int, default=100, help="Page size (default: 100)")
    p_opp.add_argument("--offset", type=int, default=0, help="Pagination offset")

    # mobile-snapshot (strictly read-only JSON output matching /v1/mobile)
    p_msnap = sub.add_parser(
        "mobile-snapshot",
        parents=[common],
        help="Emit read-only /v1/mobile JSON snapshot for a Beijing date",
    )
    p_msnap.add_argument("--date", help="Beijing date YYYY-MM-DD (default: today)")

    # mobile-serve (loopback-only, read-only HTTP API with Bearer token from env)
    p_mserve = sub.add_parser(
        "mobile-serve",
        parents=[common],
        help=f"Run loopback-only read-only HTTP server for GET /v1/mobile (requires {TOKEN_ENV_VAR})",
    )
    p_mserve.add_argument(
        "--host",
        default=DEFAULT_MOBILE_HOST,
        help=f"Loopback bind host (default: {DEFAULT_MOBILE_HOST})",
    )
    p_mserve.add_argument(
        "--port",
        type=int,
        default=int(os.environ.get("YOURRADAR_MOBILE_PORT", str(DEFAULT_MOBILE_PORT))),
        help=f"Listen port (default: {DEFAULT_MOBILE_PORT})",
    )
    p_mserve.add_argument("--quiet", action="store_true", help="Suppress HTTP access logs")

    return parser


def _read_text_input(path_or_dash: str) -> str:
    if path_or_dash == "-":
        return sys.stdin.read()
    p = Path(path_or_dash)
    if not p.exists():
        raise FileNotFoundError(f"Input file not found: {p}")
    return p.read_text(encoding="utf-8")


def _read_json_input(path_or_dash: str) -> Any:
    raw = _read_text_input(path_or_dash).removeprefix("\ufeff")
    try:
        return json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"Invalid JSON input: {exc}") from exc


def configured_sources(path):
    cadence = TriageConfig(api_key="")
    cadence.apply_json_overrides(DEFAULT_TRIAGE_CONFIG_PATH)
    return load_sources_config(path, cadence.fetch_interval_minutes)


def _maybe_load_sources(sources_path: str) -> list[dict[str, Any]] | None:
    p = Path(sources_path)
    if not p.exists():
        return None
    return configured_sources(p)


def run_cli(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    db_path = getattr(args, "db", os.environ.get("YOURRADAR_DB", str(DEFAULT_DB_PATH)))
    sources_path = getattr(
        args, "sources", os.environ.get("YOURRADAR_SOURCES", str(DEFAULT_SOURCES_PATH))
    )
    as_json = bool(getattr(args, "json", False))
    cmd = args.command

    try:
        if cmd == "triage-prompt":
            from .triage import load_triage_prompt
            default_prompt = load_triage_prompt(None, language=content_language(HOME))
            path = Path(DEFAULT_TRIAGE_PROMPT_PATH)
            backup = path.with_suffix(".previous.md")
            current = path.read_text("utf-8-sig") if path.exists() else default_prompt
            value = args.text
            if args.restore:
                if not backup.exists():
                    parser.error(cli_text('no_previous'))
                value = backup.read_text("utf-8-sig")
            elif args.reset:
                value = default_prompt
            elif args.file:
                value = sys.stdin.read() if args.file == "-" else Path(args.file).read_text("utf-8-sig")
            if value is not None and value.strip() != current.strip():
                if not value.strip():
                    parser.error(cli_text('empty_prompt'))
                atomic(backup, current)
                atomic(path, value)
                current = value
            if as_json:
                _print_json({"prompt": current.strip(), "can_restore": backup.exists()})
            else:
                print(current.strip())
            return 0
        if cmd == "interests":
            path = Path(DEFAULT_ME_PATH)
            if args.set is not None or args.clear:
                value = "" if args.clear else args.set.strip()
                if not args.clear and not 1 <= len(value) <= 1200:
                    parser.error(cli_text('profile_length'))
                atomic(path, value)
            value = path.read_text("utf-8").strip()[:1200] if path.exists() else ""
            if as_json:
                _print_json({"interests": value})
            else:
                print(value or cli_text('empty_profile'))
            return 0

        # Strictly read-only mobile endpoints: never open DB read-write
        if cmd == "mobile-snapshot":
            with IntelligenceDB(db_path, read_only=True) as db:
                snap = build_mobile_snapshot(db, date_str=args.date)
            _print_json(snap)
            return 0

        if cmd == "mobile-serve":
            httpd = create_mobile_http_server(
                db_path,
                host=args.host,
                port=args.port,
                quiet=args.quiet,
            )
            bound_host, bound_port = httpd.server_address[:2]
            if not args.quiet:
                print(
                    f"Rovin Mobile API listening (read-only, loopback) on "
                    f"http://{bound_host}:{bound_port}/v1/mobile",
                    file=sys.stderr,
                )
            try:
                httpd.serve_forever()
            except KeyboardInterrupt:
                pass
            finally:
                httpd.server_close()
            return 0

        with IntelligenceDB(db_path) as db:

            if cmd == "fetch":
                cfg = configured_sources(sources_path)
                res = fetch_sources(
                    db,
                    cfg,
                    source_ids=args.source,
                    category=args.category,
                    force=args.force,
                    concurrency=args.concurrency,
                    per_host_delay=args.per_host_delay,
                    timeout=args.timeout,
                )
                if as_json:
                    _print_json(res)
                else:
                    print(
                        cli_text('fetch', res['attempted'], res['ok'], res['not_modified'], res['failed'], res['skipped_not_due'], res['skipped_disabled'])
                    )
                    print(
                        cli_text('import_stats', res['inserted'], res['updated'], res['new_groups'], res['duplicates'], res['filtered'])
                    )
                    attempted = {r["source_id"] for r in res["results"]}
                    for sid, retry_at in res["rate_limited_until"].items():
                        if sid in attempted:
                            continue
                        print(cli_text('retry', sid, retry_at))
                    for r in res["results"]:
                        if r["outcome"] == "error":
                            print(f"  [ERR] {r['source_id']}: {r['error']}")
                return 0

            if cmd == "latest":
                data = db.list_latest(
                    since=_resolve_since(args),
                    until=_resolve_until(args),
                    include_future=args.include_future,
                    category=args.category,
                    source_id=args.source,
                    limit=args.limit,
                    offset=args.offset,
                )
                if args.brief:
                    data["groups"] = [_to_brief_group(g) for g in data["groups"]]
                if as_json:
                    _print_json(data)
                else:
                    print(cli_text('latest', len(data['groups']), data['total']))
                    for g in data["groups"]:
                        print(_format_brief_line(g) if args.brief else _format_group_line(g))
                return 0

            if cmd == "unread":
                data = db.list_unread(
                    cursor_name=args.cursor,
                    since=_resolve_since(args),
                    until=_resolve_until(args),
                    category=args.category,
                    source_id=args.source,
                    limit=args.limit,
                    offset=args.offset,
                    order=args.order,
                )
                if args.advance and data["groups"]:
                    adv = db.mark_groups_read_and_compact(
                        data["groups"], cursor_name=args.cursor
                    )
                    data["marked_count"] = adv["marked_count"]
                    data["advanced_to"] = adv["cursor_seq"]
                if args.brief:
                    data["groups"] = [_to_brief_group(g) for g in data["groups"]]
                if as_json:
                    _print_json(data)
                else:
                    print(
                        cli_text('unread', data['cursor_name'], data['cursor_seq'], data['max_seq'], data['order'], len(data['groups']), data['total'])
                    )
                    for g in data["groups"]:
                        print(_format_brief_line(g) if args.brief else _format_group_line(g))
                    if data.get("marked_count"):
                        print(
                            cli_text('marked', data['marked_count'], data['advanced_to'])
                        )
                return 0

            if cmd == "search":
                q = " ".join(args.query).strip()
                data = db.search(
                    q,
                    since=_resolve_since(args),
                    until=_resolve_until(args),
                    category=args.category,
                    source_id=args.source,
                    limit=args.limit,
                    offset=args.offset,
                )
                if args.brief:
                    data["groups"] = [_to_brief_group(g) for g in data["groups"]]
                if as_json:
                    _print_json(data)
                else:
                    print(cli_text('search', q, len(data['groups']), data['total']))
                    for g in data["groups"]:
                        print(
                            _format_brief_line(g)
                            if args.brief
                            else _format_group_line(g, f"(score={g.get('relevance', 0):.2f})")
                        )
                return 0

            if cmd == "batch-read":
                items = []
                for gid in dict.fromkeys(args.ids):
                    story = db.get_story(gid)
                    if not story:
                        items.append({"group_id": gid, "error": "not found"})
                    elif args.full:
                        items.append(story)
                    else:
                        item = _to_brief_group(story)
                        sources = story.get("sources", [])
                        snippet = next((x["summary"] for x in sources if x.get("summary")), "")
                        snippet = snippet or next((x["content"] for x in sources if x.get("content")), "")
                        item["summary"] = " ".join(snippet.split())[:280]
                        items.append(item)
                if as_json or args.full:
                    print(json.dumps({"items":items}, ensure_ascii=False, separators=(",",":")))
                else:
                    for item in items:
                        if "error" in item:
                            print(f"#{item['group_id']} not found")
                        else:
                            print(_format_brief_line(item), item["summary"])
                return 0

            if cmd == "read":
                if args.reset_cursor:
                    cur = db.reset_cursor(args.cursor)
                    if as_json:
                        _print_json({"action": "reset_cursor", "cursor": cur})
                    else:
                        print(cli_text('reset_cursor', cur['name']))
                    return 0
                if args.mark_all:
                    cur = db.advance_cursor(args.cursor)
                    if as_json:
                        _print_json({"action": "mark_all", "cursor": cur})
                    else:
                        print(cli_text('advance_cursor', cur['name'], cur['cursor_seq']))
                    return 0
                if args.set_cursor is not None:
                    cur = db.advance_cursor(args.cursor, to_seq=args.set_cursor)
                    if as_json:
                        _print_json({"action": "set_cursor", "cursor": cur})
                    else:
                        print(cli_text('set_cursor', cur['name'], cur['cursor_seq']))
                    return 0

                if args.id is None:
                    parser.error("read requires an ID or one of --mark-all / --set-cursor / --reset-cursor")

                story = db.get_story(args.id, by_item=args.item)
                if not story:
                    msg = {"error": f"Story not found: {args.id}"}
                    if as_json:
                        _print_json(msg)
                    else:
                        print(msg["error"], file=sys.stderr)
                    return 1

                if args.fetch_body:
                    fetched_any = False
                    for src_item in story["sources"]:
                        if not src_item.get("content"):
                            body_text = fetch_article_body(
                                src_item["url"], timeout=args.timeout
                            )
                            if body_text:
                                db.update_item_content(src_item["item_id"], body_text)
                                fetched_any = True
                    if fetched_any:
                        story = db.get_story(story["group_id"]) or story

                mark_info = None
                if not args.no_mark:
                    mark_info = db.mark_group_read(
                        story["group_id"], cursor_name=args.cursor
                    )

                if as_json:
                    _print_json({"story": story, "marked_read": mark_info})
                else:
                    time_label = _format_time_label(
                        story["latest_published_at"], story["first_seen_at"]
                    )
                    print(f"#{story['group_id']} [{story['category'] or '-'}] {story['title']}")
                    print(
                        cli_text('group_info', time_label, story['last_updated_at'], story['source_count'], story['item_count'])
                    )
                    for idx, s in enumerate(story["sources"], 1):
                        upd = cli_text('updated_tag') if s.get("is_update") else ""
                        st_lbl = _format_time_label(s["published_at"], s["fetched_at"])
                        print(f"\n--- [{idx}] {s['source_name']}{upd} ({st_lbl}) ---")
                        print(cli_text('title', s['title']))
                        print(cli_text('link', s['url']))
                        if s.get("summary"):
                            print(cli_text('summary', s['summary']))
                        if s.get("content"):
                            print(cli_text('body', s['content']))
                        if s.get("revisions"):
                            print(cli_text('revisions', len(s['revisions'])))
                            for rev in s["revisions"][:3]:
                                print(f"  - [{rev['captured_at']}] {rev['title']} | {rev['url']}")
                return 0

            if cmd == "related":
                res = db.get_related(
                    args.id, by_item=args.item, days=args.days, limit=args.limit
                )
                if not res:
                    msg = {"error": f"Story not found: {args.id}"}
                    if as_json:
                        _print_json(msg)
                    else:
                        print(msg["error"], file=sys.stderr)
                    return 1
                if as_json:
                    _print_json(res)
                else:
                    t = res["target"]
                    print(cli_text('related', t['group_id'], t['title'], len(res['related'])))
                    for g in res["related"]:
                        print(
                            _format_group_line(
                                g, f"(rel={g.get('relation_score', 0):.2f})"
                            )
                        )
                return 0

            if cmd == "trending":
                since = _resolve_since(args)
                if since is None and args.until is None:
                    since = format_iso_utc(utc_now() - timedelta(hours=72))
                data = db.get_trending(
                    since=since,
                    until=_resolve_until(args),
                    category=args.category,
                    limit=args.limit,
                    offset=args.offset,
                )
                if as_json:
                    _print_json(data)
                else:
                    print(cli_text('trending', len(data['groups']), data['total']))
                    for g in data["groups"]:
                        print(
                            _format_group_line(
                                g, f"(trend={g.get('trend_score', 0):.2f})"
                            )
                        )
                return 0

            if cmd == "sources":
                cfg = _maybe_load_sources(sources_path)
                rows = db.list_sources(
                    cfg,
                    category=args.category,
                    enabled_only=args.enabled_only,
                    failing_only=args.failing_only,
                )
                if args.match:
                    terms = [term.casefold() for term in args.match]
                    rows = [row for row in rows if any(
                        term in row[field].casefold()
                        for field in ("id", "name", "url") for term in terms
                    )]
                if as_json:
                    _print_json({"total": len(rows), "sources": rows})
                else:
                    print(cli_text('sources', len(rows)))
                    for s in rows:
                        en = "ON " if s["enabled"] else "OFF"
                        due = "DUE" if s["due_now"] else "OK "
                        if s.get("retry_at") and s["enabled"] and not s["due_now"]:
                            due = cli_text('retry_after', s['retry_at'])
                        err = f" err={s['consecutive_errors']}({s['last_error'][:40]})" if s["consecutive_errors"] else ""
                        print(
                            f"  [{en}|{due}] {s['id']} ({s['category'] or '-'}) "
                            f"every {s['interval_minutes']}m | items={s['stored_items']} "
                            f"status={s['last_status']}{err} | {s['name']}"
                            + (f" {s['url']}" if args.match else "")
                        )
                return 0

            if cmd == "stats":
                cfg = _maybe_load_sources(sources_path)
                data = db.get_stats(cfg, cursor_name=args.cursor)
                if as_json:
                    _print_json(data)
                else:
                    c = data["cursor"]
                    s = data["sources"]
                    print(cli_text('library', data['db_path'], data['db_size_bytes']))
                    print(
                        cli_text('counts', data['total_items'], data['total_groups'], data['multi_source_groups'])
                    )
                    print(
                        cli_text('activity', data['items_last_24h'], data['items_last_7d'])
                    )
                    print(
                        cli_text('unread_count', c['name'], c['unread_groups'], c['cursor_seq'], c['max_seq'])
                    )
                    print(
                        cli_text('health', s['enabled'], s['total'], s['healthy_enabled'], s['failing'])
                    )
                    if data["categories"]:
                        cats = ", ".join(
                            f"{x['category']}:{x['groups']}" for x in data["categories"]
                        )
                        print(cli_text('categories', cats))
                return 0

            if cmd == "prune":
                res = db.prune_old_items(
                    keep_days=args.keep_days,
                    dry_run=args.dry_run,
                    vacuum=args.vacuum,
                )
                if as_json:
                    _print_json(res)
                else:
                    mode = "[DRY-RUN] " if res["dry_run"] else ""
                    print(
                        cli_text('cleanup', mode, res['keep_days'], res['cutoff'], res['deleted_items'], res['deleted_groups'], res['deleted_revisions'], res['deleted_read_marks'], res['updated_groups'])
                    )
                    if res["vacuumed"]:
                        print(
                            cli_text('vacuum', res['size_before_bytes'], res['size_after_bytes'])
                        )
                return 0

            if cmd == "triage":
                cfg = TriageConfig.from_env(config_path=args.config)
                if args.batch_size is not None:
                    cfg.batch_size = max(1, int(args.batch_size))
                if args.max_groups is not None:
                    cfg.max_groups = max(0, int(args.max_groups))
                if args.lookback_hours is not None:
                    cfg.lookback_hours = max(0.0, float(args.lookback_hours))
                if not cfg.api_key and args.skip_if_unconfigured:
                    msg = cli_text('no_model')
                    if as_json:
                        _print_json({"skipped": True, "reason": msg})
                    else:
                        print(msg)
                    return 0
                res = run_triage(
                    db,
                    cfg,
                    radar_path=args.radar,
                    me_path=args.me,
                    prompt_path=args.prompt,
                    dry_run=args.dry_run,
                    no_wake=args.no_wake,
                    force=args.force,
                )
                if as_json:
                    _print_json(res)
                else:
                    if res.get("skipped"):
                        print(res["summary"])
                        return 0
                    mode = "[DRY-RUN] " if res["dry_run"] else ""
                    rate = (
                        f"{res['kept_groups'] / res['scanned_groups'] * 100:.1f}%"
                        if res["scanned_groups"] > 0
                        else "0.0%"
                    )
                    print(
                        cli_text('screened', mode, res['model'], res['scanned_groups'], res['kept_groups'], rate, res['dropped_groups'], res['urgent_groups'], res['batches_failed'])
                    )
                    print(
                        cli_text('tokens', res['total_tokens'], res['prompt_tokens'], res['cached_tokens'], res['completion_tokens'])
                    )
                    if res["summary"]:
                        print(cli_text('brief', res['summary']))
                    w = res.get("wake") or {}
                    if w.get("triggered"):
                        print(cli_text('wake', w.get('trigger_type'), w.get('pending_count')))
                    elif w.get("would_trigger"):
                        print(cli_text('dry_wake', w.get('trigger_type'), w.get('pending_count')))
                return 0

            if cmd == "triage-config":
                updates: dict[str, Any] = {}
                for key, value in (("fetch_interval_minutes", args.set_fetch_interval),
                                   ("analysis_interval_hours", args.set_analysis_hours),
                                   ("keep_days", args.set_keep_days)):
                    if value is not None:
                        updates[key] = value
                if args.set_wake_threshold is not None:
                    updates["wake_threshold"] = max(1, int(args.set_wake_threshold))
                if args.set_max_hours is not None:
                    updates["max_interval_hours"] = max(0.5, float(args.set_max_hours))
                if args.set_cooldown is not None:
                    updates["cooldown_minutes"] = max(0.0, float(args.set_cooldown))
                if args.set_urgent_dedup is not None:
                    updates["urgent_dedup_hours"] = max(0.5, float(args.set_urgent_dedup))
                if args.set_batch_size is not None:
                    updates["batch_size"] = max(1, int(args.set_batch_size))

                if args.pause:
                    updates["enabled"] = False
                elif args.resume:
                    updates["enabled"] = True
                if args.disable_wake:
                    updates["wake_enabled"] = False
                elif args.enable_wake:
                    updates["wake_enabled"] = True
                if updates:
                    save_triage_config_overrides(args.config, updates)
                cfg = TriageConfig.from_env(config_path=args.config)
                out = {
                    "config_path": str(args.config),
                    "updated": bool(updates),
                    "effective": cfg.to_public_dict(),
                }
                if as_json:
                    _print_json(out)
                else:
                    eff = out["effective"]
                    state = cli_text('running') if eff["enabled"] else cli_text('paused')
                    wstate = cli_text('on') if eff["wake_enabled"] else cli_text('off')
                    print(cli_text('intervals', cfg.fetch_interval_minutes, cfg.analysis_interval_hours or cli_text('event_based'), cfg.keep_days or cli_text('forever')))
                    print(cli_text('screening_settings', out['config_path'], state, wstate))
                    print(
                        cli_text('batch', eff['model'], eff['batch_size'])
                    )
                    print(
                        cli_text('threshold', eff['wake_threshold'], eff['max_interval_hours'], eff['cooldown_minutes'], eff['urgent_dedup_hours'])
                    )
                return 0

            if cmd == "triage-list":
                if args.consume_ids or args.consume_all:
                    if args.dropped or args.bucket or args.priority or args.hours is not None or args.offset:
                        parser.error(cli_text('invalid_filters'))
                    n = db.consume_triaged_candidates(args.consume_ids)
                    if as_json:
                        _print_json({"consumed": n})
                    else:
                        print(cli_text('consumed', n))
                    return 0
                data = db.list_triaged_candidates(
                    pending_only=not args.all and not args.dropped,
                    decision="drop" if args.dropped else "keep",
                    hours=args.hours,
                    bucket=args.bucket,
                    priority=args.priority,
                    limit=args.limit,
                    offset=args.offset,
                )
                language = content_language(HOME)
                def headline(it):
                    if it.get("title_source") and it["title_source"] != it["title"]:
                        return it["title"]
                    if it.get("title_language") == language and it.get("translated_title"):
                        return it["translated_title"]
                    return (it.get("title_zh") if language == "zh" else "") or it["title"]

                if args.brief:
                    data["items"] = [{"group_id": it["group_id"], "priority": it["priority"],
                                      "title": headline(it)} for it in data["items"]]
                if args.consume and data["items"] and not args.dropped:
                    gids = [int(x["group_id"]) for x in data["items"]]
                    data["consumed"] = db.consume_triaged_candidates(gids)
                if as_json:
                    _print_json(data)
                else:
                    label = cli_text('dropped') if args.dropped else (cli_text('all_candidates') if args.all else cli_text('pending'))
                    print(cli_text('list_count', label, len(data['items']), data['total']))
                    for it in data["items"]:
                        if args.brief:
                            print(f"#{it['group_id']} {it['priority']} {it['title']}")
                            continue
                        urg = "[URGENT] " if it["urgent"] else ""
                        bkt = f"[{it['bucket']}/{it['priority']}]" if it["bucket"] else f"[{it['decision']}]"
                        topic = cli_text('radar', it['matched_topic']) if it["matched_topic"] else ""
                        display_title = headline(it)
                        print(f"  #{it['group_id']} {urg}{bkt}{topic} [{it['source_name']}] {display_title}")
                        if display_title != it["title"]:
                            print(cli_text('original', it['title']))
                        if it["reason"]:
                            print(cli_text('reason', it['reason']))
                return 0

            if cmd == "triage-stats":
                data = db.get_triage_stats(days=args.days)
                if as_json:
                    _print_json(data)
                else:
                    t = data["tokens"]
                    print(cli_text('stats', data['window_days'], data['untriaged_groups']))
                    print(
                        cli_text('runs', data['runs'], data['batches_ok'], data['batches_failed'], data['wakes_triggered'])
                    )
                    print(
                        cli_text('overview', data['scanned_groups'], data['kept_groups'], data['keep_rate'] * 100, data['dropped_groups'], data['urgent_groups'])
                    )
                    print(
                        f"  Token: total={t['total']} (prompt={t['prompt']}, cached={t['cached']}, completion={t['completion']})"
                    )
                    print(
                        cli_text('queue', data['pending_candidates'], data['pending_urgent'], data['last_wake_at'] or cli_text('none'))
                    )
                return 0

            if cmd == "publish":
                payload = _read_json_input(args.file)
                res = publish_mobile_bundle(db, payload, dry_run=args.dry_run)
                if as_json:
                    _print_json(res)
                else:
                    mode = "[DRY-RUN] " if res["dry_run"] else ""
                    print(
                        cli_text('publish', mode, cli_text('updated_date', res['brief_date']) if res['brief_updated'] else cli_text('unchanged'), res['reviews_upserted'], res['selected_count'], res['rejected_count'], res['opportunities_upserted'], res['opportunities_deleted'])
                    )
                return 0

            if cmd == "brief":
                if args.set_content is not None and args.file is not None:
                    raise ValueError("Cannot specify both --set and --file")
                if args.set_content is not None or args.file is not None:
                    content = (
                        args.set_content
                        if args.set_content is not None
                        else _read_text_input(args.file)
                    )
                    brief_obj: dict[str, Any] = {"content": content}
                    if args.date:
                        brief_obj["date"] = args.date
                    res = publish_mobile_bundle(db, {"brief": brief_obj})
                    out = get_daily_brief(db, date_str=res["brief_date"])
                    if as_json:
                        _print_json(out)
                    else:
                        print(cli_text('brief_saved', out['date'], len(out['content'])))
                    return 0
                out = get_daily_brief(db, date_str=args.date)
                if as_json:
                    _print_json(out)
                else:
                    if out["content"]:
                        print(cli_text('brief_info', out['date'], out['updated_at'], out['content']))
                    else:
                        print(cli_text('brief_empty', out['date']))
                return 0

            if cmd == "review":
                if args.select is not None and args.reject is not None:
                    raise ValueError("Cannot specify both --select and --reject")
                if args.select is not None or args.reject is not None:
                    gid = args.select if args.select is not None else args.reject
                    decision = "selected" if args.select is not None else "rejected"
                    item: dict[str, Any] = {"group_id": gid, "decision": decision}
                    if args.title is not None:
                        item["title"] = args.title
                    if args.summary is not None:
                        item["summary"] = args.summary
                    if args.why is not None:
                        item["why"] = args.why
                    if args.category is not None:
                        item["category"] = args.category
                    res = publish_mobile_bundle(db, {"reviews": [item]})
                    if as_json:
                        _print_json(res)
                    else:
                        print(cli_text('marked_story', gid, decision))
                    return 0
                if args.pending:
                    data = list_unreviewed_kept(
                        db, hours=args.hours, limit=args.limit, offset=args.offset
                    )
                    if as_json:
                        _print_json(data)
                    else:
                        print(cli_text('unreviewed', len(data['items']), data['total']))
                        for it in data["items"]:
                            urg = "[URGENT] " if it["urgent"] else ""
                            cons = cli_text('consumed_tag') if it["consumed_at"] else ""
                            print(
                                f"  #{it['group_id']} {urg}[{it['bucket']}/{it['priority']}]{cons} "
                                f"[{it['source_name']}] {it['title']}"
                            )
                            if it["reason"]:
                                print(cli_text('screen_reason', it['reason']))
                    return 0
                data = list_story_reviews(
                    db, decision=args.decision, limit=args.limit, offset=args.offset
                )
                if as_json:
                    _print_json(data)
                else:
                    print(cli_text('reviewed', len(data['items']), data['total']))
                    for it in data["items"]:
                        print(
                            f"  #{it['group_id']} [{it['decision']}] [{it['category'] or '-'}] "
                            f"{it['title']} ({it['updated_at']})"
                        )
                        if it["why"]:
                            print(cli_text('selection_reason', it['why']))
                return 0

            if cmd == "opportunity":
                if args.file is not None or args.delete:
                    payload: dict[str, Any] = {}
                    if args.file is not None:
                        raw = _read_json_input(args.file)
                        if isinstance(raw, list):
                            payload["opportunities"] = raw
                        elif isinstance(raw, dict) and "opportunities" in raw:
                            payload["opportunities"] = raw["opportunities"]
                        elif isinstance(raw, dict):
                            payload["opportunities"] = [raw]
                        else:
                            raise ValueError(
                                "Opportunity JSON must be an object, an array of objects, or {opportunities: [...]}"
                            )
                    if args.delete:
                        payload["delete_opportunities"] = args.delete
                    res = publish_mobile_bundle(db, payload)
                    if as_json:
                        _print_json(res)
                    else:
                        print(
                            cli_text('opportunity_saved', res['opportunities_upserted'], res['opportunities_deleted'])
                        )
                    return 0
                data = list_opportunities(
                    db, status=args.status, limit=args.limit, offset=args.offset
                )
                if as_json:
                    _print_json(data)
                else:
                    print(cli_text('tracked', len(data['items']), data['total']))
                    for it in data["items"]:
                        sids = ",".join(str(x) for x in it["story_ids"])
                        print(
                            f"  [{it['id']}] ({it['kind']}/{it['status']}) {it['title']} "
                            f"[groups: {sids or '-'}]"
                        )
                        print(cli_text('thesis', it['thesis']))
                        print(cli_text('counter', it['counter']))
                        if it["verify"]:
                            print(cli_text('verify', it['verify']))
                return 0

    except (FileNotFoundError, ValueError) as exc:
        if as_json:
            _print_json({"error": str(exc)})
        else:
            print(f"Error: {exc}", file=sys.stderr)
        return 2
    return 0
