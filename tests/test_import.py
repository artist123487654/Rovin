"""Tests for isolated local JSON array importer ('radar import')."""

from __future__ import annotations

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

from core.tools.radar.db import IntelligenceDB, load_sources_config
from core.tools.radar.fetcher import fetch_sources
from core.tools.radar.importer import import_cli, import_entries_from_bytes

ROOT = Path(__file__).resolve().parents[1]


class TestRadarImport(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.db_path = self.home / "radar.db"
        self.sources_path = self.home / "sources.json"
        self.sources_path.write_text(
            json.dumps(
                [
                    {
                        "id": "rss-existing",
                        "name": "Existing RSS",
                        "category": "tech",
                        "url": "https://example.com/feed.xml",
                        "enabled": True,
                    },
                    {
                        "id": "rss-disabled",
                        "name": "Disabled RSS",
                        "category": "tech",
                        "url": "https://example.com/disabled.xml",
                        "enabled": False,
                    },
                ]
            ),
            encoding="utf-8",
        )

    def test_dry_run_does_not_create_or_modify_db(self) -> None:
        payload = json.dumps(
            [
                {
                    "id": "ext-1",
                    "title": "<b>Agent Fetcher Story</b>",
                    "url": "https://example.org/posts/1?utm_source=agent",
                    "summary": "<p>Summary text</p>",
                    "date": "2026-12-29T08:00:00Z",
                },
                {
                    "id": "bad-scheme",
                    "title": "Ignored JS Link",
                    "url": "javascript:alert(1)",
                },
            ]
        ).encode("utf-8")

        res = import_entries_from_bytes(
            payload,
            source_id="agent-custom",
            source_name="Agent Custom Feed",
            dry_run=True,
            db_path=self.db_path,
            sources_path=self.sources_path,
        )
        self.assertTrue(res["dry_run"])
        self.assertEqual(res["total_records"], 2)
        self.assertEqual(res["valid_entries"], 1)
        self.assertEqual(res["skipped"], 1)
        self.assertEqual(res["sample_titles"], ["Agent Fetcher Story"])
        self.assertFalse(self.db_path.exists())

    def test_ingest_dedup_update_and_revision_tracking(self) -> None:
        batch1 = json.dumps(
            [
                {
                    "id": "item-1",
                    "title": "Release v1.0",
                    "url": "https://example.org/release/1?utm_medium=test",
                    "summary": "Initial release notes",
                    "date": "2026-12-28T10:00:00Z",
                },
                {
                    "title": "No Explicit ID Story",
                    "url": "https://example.org/no-id?utm_campaign=a",
                    "summary": "Deduped by normalized URL",
                    "date": 1766916000,
                },
            ]
        ).encode("utf-8")

        r1 = import_entries_from_bytes(
            batch1,
            source_id="custom-scraper",
            source_name="Custom Scraper",
            category="ai",
            db_path=self.db_path,
            sources_path=self.sources_path,
        )
        self.assertEqual(r1["inserted"], 2)
        self.assertEqual(r1["updated"], 0)
        self.assertEqual(r1["duplicates"], 0)
        self.assertEqual(r1["new_groups"], 2)

        # Duplicate import -> 0 inserted, 0 updated, 2 duplicates
        r2 = import_entries_from_bytes(
            batch1,
            source_id="custom-scraper",
            source_name="Custom Scraper",
            category="ai",
            db_path=self.db_path,
            sources_path=self.sources_path,
        )
        self.assertEqual(r2["inserted"], 0)
        self.assertEqual(r2["updated"], 0)
        self.assertEqual(r2["duplicates"], 2)

        # Update existing item (same explicit id) + duplicate URL with different tracking param + 1 new
        batch2 = json.dumps(
            [
                {
                    "id": "item-1",
                    "title": "Release v1.0 (Hotfix)",
                    "url": "https://example.org/release/1",
                    "summary": "Updated release notes with hotfix details",
                    "date": "2026-12-28T12:00:00Z",
                },
                {
                    "title": "No Explicit ID Story",
                    "url": "https://example.org/no-id?utm_campaign=b",
                    "summary": "Deduped by normalized URL",
                    "date": 1766916000,
                },
                {
                    "id": "item-3",
                    "title": "Brand New Entry",
                    "url": "https://example.org/new-entry",
                    "summary": "Freshly scraped",
                    "date": "2026-12-29T01:00:00Z",
                },
            ]
        ).encode("utf-8")

        r3 = import_entries_from_bytes(
            batch2,
            source_id="custom-scraper",
            source_name="Custom Scraper",
            category="ai",
            db_path=self.db_path,
            sources_path=self.sources_path,
        )
        self.assertEqual(r3["inserted"], 1)
        self.assertEqual(r3["updated"], 1)
        self.assertEqual(r3["duplicates"], 1)
        self.assertEqual(r3["new_groups"], 1)

        with IntelligenceDB(self.db_path) as db:
            # Verify updated item + revision + FTS search
            found = db.search("Hotfix", source_id="custom-scraper")
            self.assertEqual(found["total"], 1)
            gid = found["groups"][0]["group_id"]
            story = db.get_story(gid)
            self.assertIsNotNone(story)
            assert story is not None
            self.assertEqual(story["title"], "Release v1.0 (Hotfix)")
            revs = story["sources"][0].get("revisions", [])
            self.assertEqual(len(revs), 1)
            self.assertEqual(revs[0]["title"], "Release v1.0")

            # Verify NOT written to sources table or sources.json
            self.assertIsNone(db.get_source_state("custom-scraper"))
            cfg = load_sources_config(self.sources_path)
            self.assertEqual([s["id"] for s in cfg], ["rss-existing", "rss-disabled"])

    def test_isolation_from_managed_sources_and_fetch(self) -> None:
        valid_payload = json.dumps(
            [{"title": "Item", "url": "https://example.org/item"}]
        ).encode("utf-8")

        # Reject collision with enabled or disabled source in sources.json (case-insensitive)
        for bad_id in ("rss-existing", "RSS-EXISTING", "rss-disabled"):
            with self.subTest(bad_id=bad_id):
                with self.assertRaises(ValueError):
                    import_entries_from_bytes(
                        valid_payload,
                        source_id=bad_id,
                        source_name="Conflict",
                        db_path=self.db_path,
                        sources_path=self.sources_path,
                    )

        # Reject collision with a source present in DB 'sources' table even without sources.json
        with IntelligenceDB(self.db_path) as db:
            db.sync_sources(
                [
                    {
                        "id": "db-only-rss",
                        "name": "DB RSS",
                        "url": "https://example.com/db.xml",
                        "category": "tech",
                        "interval_minutes": 60,
                        "enabled": True,
                    }
                ]
            )
            with self.assertRaises(ValueError):
                import_entries_from_bytes(
                    valid_payload,
                    source_id="db-only-rss",
                    source_name="Conflict DB",
                    db=db,
                    sources_path=None,
                )

        # Successful import with isolated ID is never fetched by fetch_sources
        import_entries_from_bytes(
            valid_payload,
            source_id="isolated-local",
            source_name="Isolated Local",
            db_path=self.db_path,
            sources_path=self.sources_path,
        )
        cfg = load_sources_config(self.sources_path)
        with IntelligenceDB(self.db_path) as db:
            with patch("core.tools.radar.fetcher.http_get") as mock_http:
                res = fetch_sources(db, cfg, source_ids=["isolated-local"], force=True)
            self.assertEqual(res["attempted"], 0)
            mock_http.assert_not_called()

    def test_invalid_inputs_and_no_script_execution(self) -> None:
        marker = self.home / "should_not_exist.txt"
        script_file = self.home / "evil.py"
        script_file.write_text(
            f"from pathlib import Path\nPath({str(marker)!r}).write_text('pwned')\n",
            encoding="utf-8",
        )

        # Script file fails as invalid JSON and is never executed
        err = io.StringIO()
        with redirect_stderr(err):
            rc = import_cli(
                [
                    "--name",
                    "Evil",
                    "--source",
                    "evil-src",
                    "--file",
                    str(script_file),
                    "--db",
                    str(self.db_path),
                    "--sources",
                    str(self.sources_path),
                ]
            )
        self.assertNotEqual(rc, 0)
        self.assertFalse(marker.exists())
        self.assertIn("Invalid JSON", err.getvalue())

        bad_payloads = [
            b"",
            b"{not json",
            json.dumps({"title": "Object not array", "url": "https://example.org/1"}).encode(),
            json.dumps(["not-an-object"]).encode(),
            json.dumps([]).encode(),
            json.dumps([{"title": "Missing URL"}]).encode(),
            json.dumps([{"title": "Bad URL", "url": "file:///etc/passwd"}]).encode(),
        ]
        for raw in bad_payloads:
            with self.subTest(raw=raw[:40]):
                with self.assertRaises(ValueError):
                    import_entries_from_bytes(
                        raw,
                        source_id="local-test",
                        source_name="Local Test",
                        db_path=self.db_path,
                        sources_path=self.sources_path,
                    )

        # Invalid source ID or name
        good = json.dumps([{"title": "OK", "url": "https://example.org/ok"}]).encode()
        for bad_sid in ("", "bad id", "../escape", "-leading-dash"):
            with self.assertRaises(ValueError):
                import_entries_from_bytes(
                    good,
                    source_id=bad_sid,
                    source_name="OK",
                    db_path=self.db_path,
                    sources_path=self.sources_path,
                )
        with self.assertRaises(ValueError):
            import_entries_from_bytes(
                good,
                source_id="ok-id",
                source_name="   ",
                db_path=self.db_path,
                sources_path=self.sources_path,
            )

    def test_real_cli_end_to_end_isolated_home(self) -> None:
        env = os.environ.copy()
        env["YOURRADAR_HOME"] = str(self.home / "isolated_home")
        env["PYTHONUTF8"] = "1"
        env.pop("YOURRADAR_DB", None)
        env.pop("YOURRADAR_SOURCES", None)

        data_v1 = self.home / "batch1.json"
        data_v1.write_text(
            json.dumps(
                [
                    {
                        "id": "cli-1",
                        "title": "CLI First Story",
                        "url": "https://example.org/cli/1",
                        "summary": "Initial CLI summary",
                        "date": "2026-12-29T06:00:00Z",
                    }
                ],
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        data_v2 = self.home / "batch2.json"
        data_v2.write_text(
            json.dumps(
                [
                    {
                        "id": "cli-1",
                        "title": "CLI First Story Updated",
                        "url": "https://example.org/cli/1",
                        "summary": "Updated CLI summary",
                        "date": "2026-12-29T07:00:00Z",
                    }
                ],
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )

        def run_yr(*args: str, stdin_bytes: bytes | None = None) -> subprocess.CompletedProcess[bytes]:
            return subprocess.run(
                [sys.executable, "-X", "utf8", str(ROOT / "yourradar.py"), *args],
                cwd=str(ROOT),
                env=env,
                input=stdin_bytes,
                capture_output=True,
                timeout=20,
            )

        # 1. dry-run
        p_dry = run_yr(
            "radar", "import",
            "--name", "Agent CLI",
            "--source", "agent-cli-demo",
            "--file", str(data_v1),
            "--dry-run", "--json",
        )
        self.assertEqual(p_dry.returncode, 0, p_dry.stderr.decode("utf-8", "replace"))
        dry_out = json.loads(p_dry.stdout.decode("utf-8"))
        self.assertTrue(dry_out["dry_run"])
        self.assertEqual(dry_out["valid_entries"], 1)
        self.assertFalse((Path(env["YOURRADAR_HOME"]) / "radar.db").exists())

        # 2. real import
        p_imp1 = run_yr(
            "radar", "import",
            "--name", "Agent CLI",
            "--source", "agent-cli-demo",
            "--file", str(data_v1),
            "--json",
        )
        self.assertEqual(p_imp1.returncode, 0, p_imp1.stderr.decode("utf-8", "replace"))
        imp1 = json.loads(p_imp1.stdout.decode("utf-8"))
        self.assertEqual(imp1["inserted"], 1)

        # 3. duplicate import via stdin ('-')
        p_dup = run_yr(
            "radar", "import",
            "--name", "Agent CLI",
            "--source", "agent-cli-demo",
            "--file", "-",
            "--json",
            stdin_bytes=data_v1.read_bytes(),
        )
        self.assertEqual(p_dup.returncode, 0, p_dup.stderr.decode("utf-8", "replace"))
        dup = json.loads(p_dup.stdout.decode("utf-8"))
        self.assertEqual(dup["inserted"], 0)
        self.assertEqual(dup["duplicates"], 1)

        # 4. update existing item
        p_upd = run_yr(
            "radar", "import",
            "--name", "Agent CLI",
            "--source", "agent-cli-demo",
            "--file", str(data_v2),
            "--json",
        )
        self.assertEqual(p_upd.returncode, 0, p_upd.stderr.decode("utf-8", "replace"))
        upd = json.loads(p_upd.stdout.decode("utf-8"))
        self.assertEqual(upd["updated"], 1)

        # 5. latest query sees updated item
        p_latest = run_yr("radar", "latest", "--source", "agent-cli-demo", "--json")
        self.assertEqual(p_latest.returncode, 0, p_latest.stderr.decode("utf-8", "replace"))
        latest = json.loads(p_latest.stdout.decode("utf-8"))
        self.assertEqual(latest["total"], 1)
        self.assertEqual(latest["groups"][0]["title"], "CLI First Story Updated")

        # 6. normal fetch targeting imported source does nothing (isolated)
        p_fetch = run_yr("radar", "fetch", "--source", "agent-cli-demo", "--force", "--json")
        self.assertEqual(p_fetch.returncode, 0, p_fetch.stderr.decode("utf-8", "replace"))
        fetched = json.loads(p_fetch.stdout.decode("utf-8"))
        self.assertEqual(fetched["attempted"], 0)

        # 7. collision with a bundled source from initialized sources.json fails
        sources_list = json.loads((Path(env["YOURRADAR_HOME"]) / "sources.json").read_text("utf-8"))
        bundled_id = sources_list[0]["id"]
        p_fail = run_yr(
            "radar", "import",
            "--name", "Conflict",
            "--source", bundled_id,
            "--file", str(data_v1),
            "--json",
        )
        self.assertNotEqual(p_fail.returncode, 0)
        self.assertIn("conflicts", p_fail.stdout.decode("utf-8"))


if __name__ == "__main__":
    unittest.main()
