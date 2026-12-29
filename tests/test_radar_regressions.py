"""Regression tests for source dedup, JSON mapping validation, interests, triage excerpts, and _validate_keep."""

from __future__ import annotations

import io
import json
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

from core.tools.radar import cli, db, sources, triage
from core.tools.radar.fetcher import HttpResult

RSS_BODY = (
    b'<rss version="2.0"><channel><title>Feed</title>'
    b"<item><title>Test Item</title><link>https://example.org/a</link></item>"
    b"</channel></rss>"
)
JSON_BODY = json.dumps(
    {
        "hits": [
            {
                "objectID": "42",
                "title": "Public JSON Item",
                "url": "https://example.org/posts/42",
                "story_text": "Short summary",
                "created_at": "2026-12-29T00:00:00Z",
            }
        ]
    }
).encode("utf-8")
JSON_MAP = {
    "items": "hits",
    "title": "title",
    "url": "url",
    "id": "objectID",
    "summary": "story_text",
    "date": "created_at",
}


class RadarRegressionTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / "sources.json").write_text("[]", encoding="utf-8")
        for mod in (sources,):
            p = patch.object(mod, "HOME", self.home)
            p.start()
            self.addCleanup(p.stop)
        p_me = patch.object(cli, "DEFAULT_ME_PATH", self.home / "screening-profile.md")
        p_me.start()
        self.addCleanup(p_me.stop)

    def test_redirect_alias_cannot_duplicate_disabled_source(self) -> None:
        canonical = "https://example.org/feed"
        alias = "https://example.org/alias"
        (self.home / "sources.json").write_text(
            json.dumps([{"id": "orig", "name": "orig", "url": canonical, "enabled": False}]),
            encoding="utf-8",
        )
        res = HttpResult(200, RSS_BODY, final_url=canonical)
        err = io.StringIO()
        with patch.object(sources, "http_get", return_value=res), redirect_stdout(io.StringIO()), redirect_stderr(err):
            with self.assertRaises(SystemExit) as ctx:
                sources.source_cli(["add", alias])
        self.assertNotEqual(ctx.exception.code, 0)
        self.assertIn("已有该来源", err.getvalue())
        self.assertIn("orig", err.getvalue())
        rows = db.load_sources_config(self.home / "sources.json")
        self.assertEqual([(r["url"], r["enabled"]) for r in rows], [(canonical, False)])

    def test_json_mapping_requires_explicit_kind(self) -> None:
        cfg_path = self.home / "sources.json"
        for extra in ({}, {"kind": "rss"}):
            cfg_path.write_text(
                json.dumps(
                    [
                        {
                            "id": "missing-kind",
                            "name": "API",
                            "url": "https://example.org/api",
                            "enabled": True,
                            "json": {"title": "title", "url": "url"},
                            **extra,
                        }
                    ]
                ),
                encoding="utf-8",
            )
            with self.assertRaises(ValueError):
                db.load_sources_config(cfg_path)

    def test_json_map_cli_preview_add_and_dedup(self) -> None:
        map_file = self.home / "map.json"
        map_file.write_text(json.dumps(JSON_MAP), encoding="utf-8")
        url = "https://api.example.org/v1/items"
        alias = "https://api.example.org/latest"
        res = HttpResult(200, JSON_BODY, final_url=url)

        out = io.StringIO()
        with patch.object(sources, "http_get", return_value=res), redirect_stdout(out):
            sources.source_cli(["test", url, "--json-map", str(map_file)])
        self.assertIn("1 entries", out.getvalue())
        self.assertEqual(json.loads((self.home / "sources.json").read_text("utf-8")), [])

        out = io.StringIO()
        with patch.object(sources, "http_get", return_value=res), redirect_stdout(out):
            sources.source_cli(
                ["add", alias, "--json-map", str(map_file), "--name", "HN JSON", "--category", "tech"]
            )
        rows = db.load_sources_config(self.home / "sources.json")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["kind"], "json")
        self.assertEqual(rows[0]["url"], url)
        self.assertTrue(rows[0]["id"].startswith("json-"))

        err = io.StringIO()
        with patch.object(sources, "http_get", return_value=res), redirect_stdout(io.StringIO()), redirect_stderr(err):
            with self.assertRaises(SystemExit) as ctx:
                sources.source_cli(["add", url, "--json-map", str(map_file)])
        self.assertNotEqual(ctx.exception.code, 0)
        self.assertIn("已有该来源", err.getvalue())
        self.assertEqual(len(db.load_sources_config(self.home / "sources.json")), 1)

    def test_summary_prefix_stripping_keeps_key_facts(self) -> None:
        prompt = triage.build_batch_user_prompt(
            [
                {"group_id": 1, "title": "Update", "lead_summary": "Update: chip launch cancelled"},
                {"group_id": 2, "title": "Update", "lead_summary": "Updates on chip launch timeline"},
                {"group_id": 3, "title": "Exact Match", "lead_summary": "Exact Match"},
                {"group_id": 4, "title": "新芯片发布", "lead_summary": "新芯片发布：官方随后撤回公告"},
            ]
        )
        items = json.loads(prompt.splitlines()[1])
        self.assertEqual(items[0]["excerpt"], "chip launch cancelled")
        self.assertEqual(items[1]["excerpt"], "Updates on chip launch timeline")
        self.assertNotIn("excerpt", items[2])
        self.assertEqual(items[3]["excerpt"], "官方随后撤回公告")

    def test_interests_cli_set_read_clear_and_prompt_consistency(self) -> None:
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(cli.run_cli(["interests", "--set", "只看芯片，排除体育"]), 0)
        self.assertEqual(out.getvalue().strip(), "只看芯片，排除体育")
        self.assertEqual((self.home / "screening-profile.md").read_text("utf-8"), "只看芯片，排除体育")

        prompt = triage.build_system_prompt(triage.load_profile_excerpt(cli.DEFAULT_ME_PATH), [])
        self.assertIn("只看芯片，排除体育", prompt)
        self.assertIn("明确限定", prompt)
        self.assertNotIn("同样必须保留", prompt)

        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(cli.run_cli(["interests", "--json"]), 0)
        self.assertEqual(json.loads(out.getvalue()), {"interests": "只看芯片，排除体育"})

        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(cli.run_cli(["interests", "--clear"]), 0)
        self.assertIn("未设置", out.getvalue())
        self.assertEqual((self.home / "screening-profile.md").read_text("utf-8"), "")

        with redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                cli.run_cli(["interests", "--set", "   "])

    def test_validate_keep_rejects_missing_wrong_and_duplicate_ids(self) -> None:
        batch = {10: {}, 20: {}}
        triage._validate_keep([], batch)
        triage._validate_keep([{"group_id": 10}, {"group_id": "20"}], batch)

        bad_inputs = [
            None,
            {},
            "not-a-list",
            [{"reason": "missing id"}],
            [{"group_id": ""}],
            [{"group_id": "abc"}],
            [{"group_id": -1}],
            [{"group_id": 999}],
            [{"group_id": 10}, {"group_id": 10}],
            ["10"],
        ]
        for bad in bad_inputs:
            with self.subTest(bad=bad):
                with self.assertRaises(ValueError):
                    triage._validate_keep(bad, batch)

    def test_powershell_json_publication_with_utf8_bom(self):
        path = self.home / "payload.json"
        path.write_text('{"brief":"今日简报"}', encoding="utf-8-sig")
        self.assertEqual(cli._read_json_input(str(path)), {"brief": "今日简报"})

    def test_match_sources_by_name_or_url_includes_disabled(self):
        cfg = self.home / "feeds.json"
        cfg.write_text(json.dumps([
            {"id": "a", "name": "Example", "url": "https://first.example/feed", "enabled": False},
            {"id": "b", "name": "News", "url": "https://second.example/feed"},
            {"id": "c", "name": "Else", "url": "https://third.example/feed"}
        ]), encoding="utf8")
        out = io.StringIO()
        with redirect_stdout(out):
            code = cli.run_cli(["sources", "--db", str(self.home / "match.db"), "--sources", str(cfg),
                                "--match", "EXAMPLE", "SECOND", "--json"])
        self.assertEqual(code, 0)
        payload = json.loads(out.getvalue())
        self.assertEqual({row["id"] for row in payload["sources"]}, {"a","b","c"})
        out = io.StringIO()
        with redirect_stdout(out):
            cli.run_cli(["sources", "--db", str(self.home / "match.db"), "--sources", str(cfg),
                         "--match", "FIRST.", "newS", "--json"])
        self.assertEqual({row["id"] for row in json.loads(out.getvalue())["sources"]}, {"a", "b"})

    def test_targeted_acknowledgement_preserves_unseen_candidates(self):
        path = self.home / "test.db"
        with db.IntelligenceDB(path) as store:
            with store.conn:
                for gid in (2, 14, 15, 16):
                    store.conn.execute(
                        """INSERT INTO story_groups(id,canonical_title,norm_title,first_seen_at,last_updated_at)
                           VALUES(?, 'news','news','2026-01-01','2026-01-01')""", (gid,))
                    store.conn.execute(
                        """INSERT INTO triage_results(group_id,last_triaged_seq,decision,triaged_at)
                           VALUES(?,1,?,'2026-01-01')""", (gid, "drop" if gid == 16 else "keep"))
            self.assertEqual(store.consume_triaged_candidates([]), 0)

        with redirect_stdout(io.StringIO()):
            for _ in range(2):
                self.assertEqual(cli.run_cli(["triage-list", "--db", str(path),
                                              "--consume-ids", "2", "14", "16"]), 0)
        with db.IntelligenceDB(path) as store:
            ids = store.conn.execute("SELECT group_id FROM triage_results WHERE consumed_at != ''")
            self.assertEqual(sorted(r[0] for r in ids), [2, 14])

    def test_initialize_upgrades_bundled_skill_and_preserves_custom(self) -> None:
        import hashlib
        import yourradar

        work = self.home / "workspace"
        skill = work / "skills" / "yourradar" / "SKILL.md"
        latest = (yourradar.ROOT / "core" / "skills" / "yourradar" / "SKILL.md").read_text("utf-8")

        # Source archives have no Git metadata or parent monorepo.
        head_text = "A previously shipped guide with a known checksum.\n"
        previous = hashlib.sha256(head_text.encode()).hexdigest()
        with (patch.object(yourradar, "HOME", self.home),
              patch.object(yourradar, "WORK", work),
              patch.object(yourradar, "_BUNDLED_SKILL_HASHES", {previous})):
            skill.parent.mkdir(parents=True, exist_ok=True)
            skill.write_text(head_text, encoding="utf-8")
            yourradar.initialize()
            self.assertEqual(skill.read_text("utf-8"), latest)

            custom = "---\nname: yourradar\n---\nmy custom instructions\n"
            skill.write_text(custom, encoding="utf-8")
            yourradar.initialize()
            self.assertEqual(skill.read_text("utf-8"), custom)


if __name__ == "__main__":
    unittest.main()
