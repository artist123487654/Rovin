"""Pure data-declarative JSON feed parser (no code execution)."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any
from urllib.parse import urljoin

from .feed_parser import ParsedEntry
from .text_utils import (
    clean_text,
    format_iso_utc,
    is_valid_http_url,
    normalize_url,
    parse_flexible_date,
    strip_html,
)

_ALLOWED_MAPPING_KEYS = frozenset({"items", "title", "url", "id", "summary", "date"})
_MAX_PATH_SEGMENTS = 12


def _validate_path(value: Any, *, field: str, source_id: str, required: bool = False) -> str:
    if value is None:
        if required:
            raise ValueError(f"Source '{source_id}' json.{field} is required")
        return ""
    if not isinstance(value, str):
        raise ValueError(f"Source '{source_id}' json.{field} must be a string path")
    path = value.strip()
    if not path:
        if required:
            raise ValueError(f"Source '{source_id}' json.{field} must not be empty")
        return ""
    parts = path.split(".")
    if len(parts) > _MAX_PATH_SEGMENTS or any(not p for p in parts):
        raise ValueError(f"Source '{source_id}' json.{field} has invalid path: {path}")
    return path


def validate_json_mapping(raw: Any, *, source_id: str = "") -> dict[str, str]:
    """Validate and normalize a declarative JSON field mapping."""
    if not isinstance(raw, dict):
        raise ValueError(f"Source '{source_id}' requires a 'json' mapping object")
    unknown = sorted(set(raw.keys()) - _ALLOWED_MAPPING_KEYS)
    if unknown:
        raise ValueError(
            f"Source '{source_id}' has unsupported json mapping keys: {', '.join(unknown)}"
        )
    return {
        "items": _validate_path(raw.get("items"), field="items", source_id=source_id),
        "title": _validate_path(raw.get("title"), field="title", source_id=source_id, required=True),
        "url": _validate_path(raw.get("url"), field="url", source_id=source_id, required=True),
        "id": _validate_path(raw.get("id"), field="id", source_id=source_id),
        "summary": _validate_path(raw.get("summary"), field="summary", source_id=source_id),
        "date": _validate_path(raw.get("date"), field="date", source_id=source_id),
    }


def _flatten_lists(node: Any) -> list[Any]:
    if not isinstance(node, list):
        return [node]
    out: list[Any] = []
    for item in node:
        if isinstance(item, list):
            out.extend(_flatten_lists(item))
        else:
            out.append(item)
    return out


def _traverse_path(root: Any, path: str) -> list[Any]:
    """Traverse a dot-separated field/index path, flattening nested lists."""
    if not path:
        return _flatten_lists(root)
    nodes: list[Any] = [root]
    for seg in path.split("."):
        nxt: list[Any] = []
        is_idx = seg.isdigit()
        idx = int(seg) if is_idx else -1
        for node in nodes:
            if isinstance(node, dict):
                if seg in node and node[seg] is not None:
                    nxt.append(node[seg])
            elif isinstance(node, list):
                if is_idx:
                    if 0 <= idx < len(node) and node[idx] is not None:
                        nxt.append(node[idx])
                else:
                    for elem in _flatten_lists(node):
                        if isinstance(elem, dict) and seg in elem and elem[seg] is not None:
                            nxt.append(elem[seg])
        nodes = nxt
        if not nodes:
            break
    out: list[Any] = []
    for node in nodes:
        out.extend(_flatten_lists(node))
    return out


def _extract_scalar(record: dict[str, Any], path: str) -> Any:
    if not path:
        return None
    for val in _traverse_path(record, path):
        if isinstance(val, bool) or val is None:
            continue
        if isinstance(val, (str, int, float)):
            if isinstance(val, str) and not val.strip():
                continue
            return val
    return None


def _parse_json_date(raw: Any) -> str:
    if raw is None or isinstance(raw, bool):
        return ""
    if isinstance(raw, (int, float)):
        ts = float(raw)
        if abs(ts) > 1e11:
            ts /= 1000.0
        try:
            dt = datetime.fromtimestamp(ts, tz=timezone.utc)
        except (OSError, OverflowError, ValueError):
            return ""
        return format_iso_utc(dt)
    dt = parse_flexible_date(str(raw))
    return format_iso_utc(dt) if dt else ""


def parse_json_feed(
    raw_bytes: bytes,
    mapping: dict[str, Any],
    *,
    base_url: str = "",
) -> list[ParsedEntry]:
    """Parse bounded JSON bytes into ParsedEntry items using a declarative mapping."""
    if not raw_bytes:
        raise ValueError("Empty JSON feed body")
    cfg = validate_json_mapping(mapping)
    try:
        payload = json.loads(raw_bytes.decode("utf-8-sig"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValueError(f"Invalid JSON feed: {exc}") from exc

    records = [r for r in _traverse_path(payload, cfg["items"]) if isinstance(r, dict)]
    entries: list[ParsedEntry] = []
    for rec in records:
        raw_title = _extract_scalar(rec, cfg["title"])
        raw_url = _extract_scalar(rec, cfg["url"])
        if raw_title is None or raw_url is None:
            continue
        title = clean_text(strip_html(str(raw_title)))
        url = str(raw_url).strip()
        if base_url and url and not url.lower().startswith(("http://", "https://")):
            url = urljoin(base_url, url)
        if not title or not is_valid_http_url(url):
            continue
        norm_url = normalize_url(url)

        raw_id = _extract_scalar(rec, cfg["id"])
        explicit_id = clean_text(str(raw_id)) if raw_id is not None else ""
        has_explicit_guid = bool(explicit_id)
        guid = explicit_id if has_explicit_guid else norm_url

        raw_summary = _extract_scalar(rec, cfg["summary"])
        summary = strip_html(str(raw_summary)) if raw_summary is not None else ""
        if len(summary) > 1200:
            summary = summary[:1200] + "..."

        published_at = _parse_json_date(_extract_scalar(rec, cfg["date"]))
        entries.append(
            ParsedEntry(
                guid=guid,
                url=url,
                norm_url=norm_url,
                title=title,
                summary=summary,
                content="",
                author="",
                published_at=published_at,
                has_explicit_guid=has_explicit_guid,
            )
        )
    return entries
