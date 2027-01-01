"""Exercise the scheduled and forced feed paths without live feeds or models."""
import json
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from email.utils import format_datetime
from pathlib import Path
from unittest.mock import patch

from core.tools.radar import fetcher
from core.tools.radar.db import IntelligenceDB, beijing_day_bounds
from core.tools.radar.fetcher import HttpResult, fetch_sources
from core.tools.radar.text_utils import format_iso_utc


NOW = datetime(2027, 1, 1, 15, 58, tzinfo=timezone.utc)
SOURCE = dict(id="one", url="https://one.example/feed", name="One",
              category="test", enabled=True, interval_minutes=60)


def rss(*rows):
    items = []
    for key, stamp in rows:
        pub = f"<pubDate>{stamp}</pubDate>" if stamp else ""
        items.append(f"<item><title>{key}</title><link>https://example.org/{key}</link>"
                     f"<guid>{key}</guid>{pub}</item>")
    return HttpResult(200, ("<rss><channel>" + "".join(items) + "</channel></rss>").encode())


class FeedPolicyTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "radar.db"
        self.reopen()

    def reopen(self):
        self.db = IntelligenceDB(self.path)
        self.addCleanup(self.db.close)

    def fetch(self, result, minutes=0, **options):
        with patch.object(fetcher, "http_get", return_value=result):
            return fetch_sources(self.db, [SOURCE], now=NOW + timedelta(minutes=minutes), **options)

    def ids(self):
        return {row[0] for row in self.db.conn.execute("SELECT guid FROM items")}

    def test_first_success_not_first_attempt_and_no_midnight_leak(self):
        self.assertEqual(self.fetch(HttpResult(500))["failed"], 1)
        self.assertEqual(self.fetch(HttpResult(200, b"<rss/>"), force=True)["failed"], 1)
        rows = [("cutoff", "2026-12-31T23:58:00+08:00"),
                ("old", "2026-12-31T15:57:59Z"),
                ("fresh", "2027-01-01T15:57:59Z")]
        result = self.fetch(rss(*rows), force=True)
        self.assertEqual(self.ids(), {"cutoff", "fresh"})
        self.assertEqual(result["filtered"], 1)
        start, end = beijing_day_bounds(NOW)
        self.assertEqual(len(self.db.untriaged_ids(first_seen_since=start, first_seen_until=end)), 2)
        self.db.close()
        self.reopen()
        # An outage must not turn the first-fetch window into a rolling filter.
        result = self.fetch(rss(*rows, ("late", "2027-01-01T16:01:00Z")), 48 * 60)
        self.assertEqual(result["inserted"], 1)
        self.assertEqual(self.ids(), {"cutoff", "fresh", "late"})

    def test_mixed_undated_distinct_first_sixty_then_normal_increments(self):
        rows = [("0", "")] + [(str(i), "bad date") for i in range(65)]
        rows += [("dated", format_iso_utc(NOW)), ("old", "2010-06-01T00:00:00Z")]
        self.fetch(rss(*rows))
        wanted = {str(i) for i in range(60)} | {"dated"}
        self.assertEqual(self.ids(), wanted)
        self.db.close()
        self.reopen()
        extra = [("new" + str(i), "") for i in range(63)]
        self.fetch(rss(*reversed(rows), *extra), 1, force=True)
        self.assertEqual(self.ids(), wanted | {key for key, _ in extra})

    def test_archive_only_is_success_and_does_not_backfill(self):
        old = ("old", "2010-02-01T00:00:00Z")
        r = self.fetch(rss(old))
        self.assertEqual((r["ok"], r["inserted"]), (1, 0))
        self.assertTrue(self.db.get_source_state("one")["last_ok_at"])
        self.assertEqual(self.fetch(rss(old), 60)["inserted"], 0)
        self.assertEqual(self.db.get_max_seq(), 0)

    def test_json_uses_same_filter_and_dated_items_have_no_sixty_cap(self):
        src = dict(SOURCE, kind="json", json={"items":"hits", "title":"title",
                    "url":"url", "date":"date"})
        hits = [{"title":str(i), "url":f"https://example.org/{i}",
                 "date":format_iso_utc(NOW) if i else "2001-01-01T00:00:00Z"} for i in range(71)]
        response = HttpResult(200, json.dumps({"hits":hits}).encode())
        with patch.object(fetcher, "http_get", return_value=response):
            result = fetch_sources(self.db, [src], now=NOW)
        self.assertEqual((result["inserted"],result["filtered"]), (70,1))

    def test_retry_after_persists_and_only_retries_throttled_source(self):
        other = dict(SOURCE, id="two", url="https://two.example/feed")
        def run(minutes, limited):
            def respond(url, **kwargs):
                return limited if url == SOURCE["url"] else rss(("two", ""))
            with patch.object(fetcher, "http_get", side_effect=respond):
                return fetch_sources(self.db, [SOURCE, other], together=True,
                                     now=NOW + timedelta(minutes=minutes))
        r = run(0, HttpResult(429, retry_after="7200"))
        self.assertEqual((r["failed"], r["ok"]), (1,1))
        self.db.close()
        self.reopen()
        self.assertEqual(self.fetch(HttpResult(500), 4, force=True)["attempted"], 0)
        self.assertEqual([x["source_id"] for x in run(60, HttpResult(500))["results"]], ["two"])
        self.assertFalse(self.db.list_sources(now=NOW+timedelta(minutes=61))[0]["due_now"])
        self.assertEqual(run(119, HttpResult(500))["attempted"], 0)
        self.assertEqual(run(120, HttpResult(429, retry_after=format_datetime(
            NOW + timedelta(minutes=127), usegmt=True)))["failed"], 1)
        self.assertEqual(run(126, HttpResult(500))["attempted"], 0)
        r = run(127, rss(("archive","2018-01-01T00:00:00Z"), ("current","")))
        self.assertEqual((r["attempted"],r["inserted"]), (1,1))
        self.assertEqual(self.ids(), {"current","two"})
        state = self.db.get_source_state("one")
        self.assertEqual((state["enabled"],state["retry_at"],state["consecutive_errors"]), (1,"",0))

    def test_fallback_backoff_and_conditional_recovery(self):
        self.fetch(HttpResult(200, rss(("a","")).body, etag="tag"))
        self.fetch(HttpResult(429, retry_after="not a date"), 60)
        self.assertEqual(self.fetch(HttpResult(500), 64)["attempted"], 0)
        self.assertEqual(self.fetch(HttpResult(429), 65)["failed"], 1)
        self.assertEqual(self.fetch(HttpResult(500), 74)["attempted"], 0)
        with patch.object(fetcher, "http_get", return_value=HttpResult(304)) as get:
            r = fetch_sources(self.db,[SOURCE],now=NOW+timedelta(minutes=75),together=True)
            self.assertEqual(get.call_args.kwargs["etag"], "tag")
        self.assertEqual(r["not_modified"],1)
        self.assertEqual(self.db.get_source_state("one")["retry_at"], "")
        self.assertEqual(self.fetch(HttpResult(500), 76)["attempted"], 0)

    def test_initial_snapshot_rolls_back_if_saving_validators_fails(self):
        rows = rss(("recent", ""), ("old", "2000-01-01T00:00:00Z"))
        with patch.object(self.db, "record_source_success", side_effect=RuntimeError("write failed")):
            self.assertEqual(self.fetch(rows)["failed"], 1)
        self.assertEqual(self.ids(), set())
        self.assertEqual(self.db.conn.execute("SELECT count(*) FROM initial_feed_skips").fetchone()[0], 0)
        self.assertFalse(self.db.get_source_state("one")["last_ok_at"])
        self.assertEqual(self.fetch(rows, 60)["inserted"], 1)
        self.assertEqual(self.ids(), {"recent"})

    def test_already_collected_source_and_local_import_skip_first_fetch_policy(self):
        self.db.sync_sources([SOURCE])
        self.db.record_source_success("one", status=200, fetched_at="2026-01-01T00:00:00Z")
        self.assertEqual(self.fetch(rss(("late", "2026-12-30T01:00:00Z")))["inserted"], 1)
        imported = fetcher.parse_source(SOURCE, rss(("import", "2000-01-01T00:00:00Z")), format_iso_utc(NOW))
        self.db.ingest_entries(SOURCE, imported)
        self.assertEqual(self.ids(), {"late", "import"})

    def test_unexpected_304_and_atom_published_before_updated(self):
        self.assertEqual(self.fetch(HttpResult(304))["failed"], 1)
        payload = b"""<feed xmlns="http://www.w3.org/2005/Atom">
        <entry><id>old</id><link href="https://example.org/old"/><title>Old</title>
        <updated>2027-01-01T12:00:00Z</updated><published>2020-01-01T00:00:00Z</published></entry>
        <entry><id>next</id><link href="https://example.org/next"/><title>Next</title>
        <published>2027-01-01T16:00:00Z</published></entry></feed>"""
        self.assertEqual(self.fetch(HttpResult(200, payload), force=True)["inserted"], 0)
        self.assertEqual(self.fetch(HttpResult(200, payload), 60)["inserted"], 1)
        self.assertEqual(self.ids(), {"next"})

    def test_real_http_header_and_recovery_without_sleeping(self):
        hits = []
        class Endpoint(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                hits.append(self.path)
                if len(hits) == 1:
                    self.send_response(429)
                    self.send_header("Retry-After", "90")
                    self.end_headers()
                    return
                self.send_response(200)
                self.end_headers()
                self.wfile.write(rss(("fresh", ""), ("old", "2012-01-01T00:00:00Z")).body)

        server = HTTPServer(("127.0.0.1", 0), Endpoint)
        self.addCleanup(server.server_close)
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        self.addCleanup(server.shutdown)
        src = dict(SOURCE, url=f"http://127.0.0.1:{server.server_port}/feed")
        def run(seconds):
            return fetch_sources(self.db, [src], allow_private_hosts=True, together=True,
                                 now=NOW + timedelta(seconds=seconds))
        self.assertEqual(run(0)["rate_limited_until"]["one"], format_iso_utc(NOW+timedelta(seconds=90)))
        self.assertEqual(run(89)["attempted"], 0)
        self.assertEqual(run(90)["inserted"], 1)
        self.assertEqual(self.ids(), {"fresh"})
        self.assertEqual(hits, ["/feed", "/feed"])

    def test_backoff_is_capped_and_disabled_feeds_stay_disabled(self):
        for value in ["", "negative", "-3", "9"*200, "Sat, 01 Jan 2000 00:00:00 GMT"]:
            retry = fetcher._retry_at(value, {"last_status":429, "consecutive_errors":200}, NOW)
            self.assertEqual(retry, format_iso_utc(NOW + timedelta(hours=6)))
        self.fetch(HttpResult(429))
        with patch.object(fetcher, "http_get") as network:
            fetch_sources(self.db, [dict(SOURCE, enabled=False)], now=NOW+timedelta(hours=8), together=True)
            network.assert_not_called()
