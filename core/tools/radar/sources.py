"""Feed management using exactly the same fetcher and parser as scheduled runs."""
import argparse
import hashlib
import json
import os
import tempfile
from pathlib import Path
from .db import load_sources_config
from .fetcher import DEFAULT_JSON_ACCEPT, http_get, parse_source
from .json_parser import validate_json_mapping
from .text_utils import format_iso_utc, normalize_url, utc_now
from core.language import content_language
from .cli_messages import CLI_MESSAGES
from core.settings import HOME, atomic


def cli_text(key, *args):
    return CLI_MESSAGES[key][content_language(HOME)].format(*args)


def source_cli(argv):
    parser=argparse.ArgumentParser(prog="radar source")
    parser.add_argument("action",choices=["discover","test","add","update","disable","enable","restore"])
    parser.add_argument("target",nargs="?")
    parser.add_argument("--name")
    parser.add_argument("--category")
    parser.add_argument("--json-map", type=Path, metavar="FILE",
                        help=cli_text('map_help'))
    args=parser.parse_args(argv)
    if args.json_map and args.action not in ("test", "add"):
        parser.error(cli_text('map_usage'))
    path=HOME/"sources.json"
    backup=HOME/"sources.previous.json"
    if args.action=="restore":
        load_sources_config(backup)
        atomic(path,backup.read_text("utf-8"))
        return
    if not args.target:
        parser.error(cli_text('source_required'))
    before=path.read_text("utf-8")
    sources=json.loads(before)
    if args.action=="discover":
        from .discovery import discover
        result=discover(args.target,sources)
        print(json.dumps(result,ensure_ascii=False))
        return int("error" in result)
    if args.action in ("add","test"):
        url=args.target
        row = {"name": url, "category": "custom", "url": url, "enabled": True}
        if args.json_map:
            try:
                mapping = json.loads(args.json_map.read_text("utf-8-sig"))
                validate_json_mapping(mapping)
            except (OSError, ValueError) as exc:
                parser.error(str(exc))
            row.update(kind="json", json=mapping)
        res = http_get(url, accept=DEFAULT_JSON_ACCEPT) if args.json_map else http_get(url)
        if res.error or res.status!=200:
            parser.error(res.error or f"HTTP {res.status}")
        try:
            entries = parse_source(row, res, format_iso_utc(utc_now()))
        except ValueError as exc:
            parser.error(str(exc))
        if not entries:
            parser.error(cli_text('no_items'))
        print(f"{len(entries)} entries",entries[0].title[:100])
        if args.action=="test":
            return
        final_url = res.final_url or url
        candidates = {normalize_url(u) for u in (url, final_url) if u}
        existing = next((s for s in sources if normalize_url(s["url"]) in candidates), None)
        if existing:
            hint = cli_text('disabled') if not existing.get("enabled", True) else ""
            parser.error(cli_text('duplicate', existing['id'], hint))
        row["url"] = final_url
        if not args.name:
            row["name"] = final_url
        prefix = "json-" if args.json_map else "rss-"
        row["id"] = prefix + hashlib.sha256(final_url.encode()).hexdigest()[:12]
        sources.append(row)
    else:
        row=next((s for s in sources if s["id"]==args.target),None)
        if not row:
            parser.error(cli_text('unknown_source'))
        if args.action!="update":
            row["enabled"]=args.action=="enable"
    if args.name:
        row["name"]=args.name
    if args.category:
        row["category"]=args.category
    with tempfile.NamedTemporaryFile("w",encoding="utf-8",dir=HOME,delete=False) as f:
        json.dump(sources,f,ensure_ascii=False,indent=2)
    try:
        load_sources_config(f.name)
        if before!=path.read_text("utf-8"):
            parser.error(cli_text('conflict'))
        atomic(backup,before)
        os.replace(f.name,path)
    finally:
        Path(f.name).unlink(missing_ok=True)
    print(json.dumps(row,ensure_ascii=False))
