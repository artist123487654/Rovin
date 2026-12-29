"""Tests for declarative JSON API sources registered via sources.json."""

from __future__ import annotations

import json
import threading
import unittest
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory

from core.tools.radar.db import IntelligenceDB, load_sources_config
from core.tools.radar.fetcher import fetch_sources
from core.tools.radar.json_parser import parse_json_feed, validate_json_mapping

SAMPLE_SOURCES_CONFIG = [
    {
        "id": "hn-frontpage",
        "name": "HN Frontpage JSON",
        "category": "tech",
        "url": "https://hn.algolia.com/api/v1/search?tags=front_page",
        "enabled": True,
        "kind": "json",
        "json": {
            "items": "hits",
            "title": "title",
            "url": "url",
            "id": "objectID",
            "summary": "story_text",
            "date": "created_at",
        },
    }
]


class _FixtureHandler(BaseHTTPRequestHandler):
    payloads: dict[str, tuple[int, str, bytes, str]] = {}

    def do_GET(self) -> None:  # noqa: N802
        entry = self.payloads.get(self.path)
        if not entry:
            self.send_response(404)
            self.end_headers()
            return
        status, ctype, body, etag = entry
        if etag and self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.end_headers()
            return
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        if etag:
            self.send_header("ETag", etag)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        return


class TestJsonSource(unittest.TestCase):
    def test_parse_nested_lists_and_field_mapping(self) -> None:
        raw = json.dumps(
            {
                "data": {
                    "sections": [
                        {
                            "items": [
                                {
                                    "id": 101,
                                    "meta": {"title": "<b>Alpha</b> Release"},
                                    "links": [{"href": "/posts/alpha?utm_source=api"}],
                                    "summary": "<p>Nested item summary</p>",
                                    "published_ts": 1766995200,
                                }
                            ]
                        },
                        {
                            "items": [
                                {
                                    "id": "beta-2",
                                    "meta": {"title": "Beta Release"},
                                    "links": [{"href": "https://api.example.com/posts/beta"}],
                                    "summary": "Second section item",
                                    "published_ts": "2026-12-29T01:00:00Z",
                                },
                                {
                                    "id": "bad-url",
                                    "meta": {"title": "Bad scheme"},
                                    "links": [{"href": "javascript:alert(1)"}],
                                },
                            ]
                        },
                    ]
                }
            }
        ).encode("utf-8")

        mapping = validate_json_mapping(
            {
                "items": "data.sections.items",
                "title": "meta.title",
                "url": "links.0.href",
                "id": "id",
                "summary": "summary",
                "date": "published_ts",
            },
            source_id="nested-demo",
        )
        entries = parse_json_feed(raw, mapping, base_url="https://api.example.com/v1/feed")
        self.assertEqual(len(entries), 2)
        self.assertEqual(entries[0].guid, "101")
        self.assertTrue(entries[0].has_explicit_guid)
        self.assertEqual(entries[0].title, "Alpha Release")
        self.assertEqual(entries[0].url, "https://api.example.com/posts/alpha?utm_source=api")
        self.assertEqual(entries[0].norm_url, "https://api.example.com/posts/alpha")
        self.assertEqual(entries[0].summary, "Nested item summary")
        self.assertEqual(entries[0].published_at, "2025-12-29T08:00:00Z")

        self.assertEqual(entries[1].guid, "beta-2")
        self.assertEqual(entries[1].published_at, "2026-12-29T01:00:00Z")

    def test_load_sources_config_validation(self) -> None:
        with TemporaryDirectory() as tmp:
            cfg_path = Path(tmp) / "sources.json"
            cfg_path.write_text(json.dumps(SAMPLE_SOURCES_CONFIG), encoding="utf-8")
            loaded = load_sources_config(cfg_path, interval_minutes=45)
            self.assertEqual(len(loaded), 1)
            self.assertEqual(loaded[0]["kind"], "json")
            self.assertEqual(loaded[0]["interval_minutes"], 45)
            self.assertEqual(loaded[0]["json"]["items"], "hits")

            # Unknown mapping key or unsupported kind must fail fast
            bad_path = Path(tmp) / "bad.json"
            bad_path.write_text(
                json.dumps(
                    [
                        {
                            "id": "bad",
                            "name": "Bad",
                            "url": "https://example.com/api",
                            "enabled": True,
                            "kind": "json",
                            "json": {"title": "t", "url": "u", "script": "rm -rf /"},
                        }
                    ]
                ),
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                load_sources_config(bad_path)

            bad_kind = Path(tmp) / "bad_kind.json"
            bad_kind.write_text(
                json.dumps(
                    [
                        {
                            "id": "badk",
                            "name": "BadKind",
                            "url": "https://example.com/api",
                            "enabled": True,
                            "kind": "python",
                        }
                    ]
                ),
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                load_sources_config(bad_kind)

    def test_fetch_sources_json_and_rss_end_to_end(self) -> None:
        rss_body = (
            b'<?xml version="1.0" encoding="UTF-8"?>'
            b"<rss version=\"2.0\"><channel><title>RSS</title>"
            b"<item><title>RSS Story</title><link>https://rss.example.com/1</link>"
            b"<guid>rss-1</guid><description>RSS desc</description>"
            b"<pubDate>Mon, 28 Dec 2026 08:00:00 GMT</pubDate></item>"
            b"</channel></rss>"
        )
        json_body = json.dumps(
            {
                "hits": [
                    {
                        "objectID": "hn-1",
                        "title": "JSON API Story",
                        "url": "https://json.example.com/post/1?utm_medium=test",
                        "story_text": "JSON summary",
                        "created_at": "2026-12-28T09:00:00Z",
                    }
                ]
            }
        ).encode("utf-8")

        class Handler(_FixtureHandler):
            payloads = {
                "/rss": (200, "application/rss+xml", rss_body, '"etag-rss"'),
                "/api": (200, "application/json", json_body, '"etag-json"'),
            }

        server = HTTPServer(("127.0.0.1", 0), Handler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with TemporaryDirectory() as tmp:
                cfg_path = Path(tmp) / "sources.json"
                cfg_path.write_text(
                    json.dumps(
                        [
                            {
                                "id": "rss-demo",
                                "name": "RSS Demo",
                                "category": "tech",
                                "url": f"http://127.0.0.1:{port}/rss",
                                "enabled": True,
                            },
                            {
                                "id": "json-demo",
                                "name": "JSON Demo",
                                "category": "tech",
                                "url": f"http://127.0.0.1:{port}/api",
                                "enabled": True,
                                "kind": "json",
                                "json": {
                                    "items": "hits",
                                    "title": "title",
                                    "url": "url",
                                    "id": "objectID",
                                    "summary": "story_text",
                                    "date": "created_at",
                                },
                            },
                            {
                                "id": "json-disabled",
                                "name": "Disabled JSON",
                                "category": "tech",
                                "url": f"http://127.0.0.1:{port}/api",
                                "enabled": False,
                                "kind": "json",
                                "json": {"items": "hits", "title": "title", "url": "url"},
                            },
                        ]
                    ),
                    encoding="utf-8",
                )
                sources = load_sources_config(cfg_path, interval_minutes=60)
                db = IntelligenceDB(Path(tmp) / "radar.db")
                try:
                    t0 = datetime(2026, 12, 29, 8, 0, 0, tzinfo=timezone.utc)
                    r1 = fetch_sources(
                        db,
                        sources,
                        per_host_delay=0.0,
                        now=t0,
                        allow_private_hosts=True,
                    )
                    self.assertEqual(r1["ok"], 2)
                    self.assertEqual(r1["skipped_disabled"], 1)
                    self.assertEqual(r1["inserted"], 2)

                    # Not due 10 minutes later
                    r2 = fetch_sources(
                        db,
                        sources,
                        per_host_delay=0.0,
                        now=t0 + timedelta(minutes=10),
                        allow_private_hosts=True,
                    )
                    self.assertEqual(r2["attempted"], 0)
                    self.assertEqual(r2["skipped_not_due"], 2)

                    # Due 61 minutes later -> 304 Not Modified via ETag
                    r3 = fetch_sources(
                        db,
                        sources,
                        per_host_delay=0.0,
                        now=t0 + timedelta(minutes=61),
                        allow_private_hosts=True,
                    )
                    self.assertEqual(r3["not_modified"], 2)
                    self.assertEqual(r3["inserted"], 0)

                    # Force refetch -> dedup produces 0 inserts and 2 duplicates
                    r4 = fetch_sources(
                        db,
                        sources,
                        force=True,
                        per_host_delay=0.0,
                        now=t0 + timedelta(minutes=62),
                        allow_private_hosts=True,
                    )
                    self.assertEqual(r4["ok"], 2)
                    self.assertEqual(r4["inserted"], 0)
                    self.assertEqual(r4["duplicates"], 2)

                    latest = db.list_latest(limit=10)
                    self.assertEqual(
                        [g["title"] for g in latest["groups"]],
                        ["JSON API Story", "RSS Story"],
                    )
                finally:
                    db.close()
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
