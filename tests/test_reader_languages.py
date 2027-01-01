"""From screening and authenticated requests to the article displayed on a device."""
import io
import json
import secrets
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch

from core.language import set_content_language
from core.tools.radar import mobile, triage
from core.tools.radar.db import IntelligenceDB
from core.tools.radar.feed_parser import ParsedEntry
from core.tools.radar.text_utils import format_iso_utc, utc_now
from server import host


class ReaderLanguages(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        for name in ("HOME", "WORK"):
            self.enterContext(patch.object(host, name, self.home if name == "HOME" else self.home / "workspace"))
        self.enterContext(patch.object(host, "config", return_value={}))
        self.db = self.home / "radar.db"
        self.source = dict(id="test", url="https://example.org/feed", name="Example",
                           category="tech", enabled=True, interval_minutes=60)
        with IntelligenceDB(self.db) as db:
            db.sync_sources([self.source])
            for n, (title, summary, content) in enumerate([
                ("新型电池上市", "Brief note", ""),
                ("Vintage instruments", "", "First.\n\nSecond."),
            ], 1):
                url = f"https://example.org/{n}"
                db.ingest_entries(self.source, [ParsedEntry(str(n), url, url, title, summary,
                                                            content, "", format_iso_utc(utc_now()))])
        self.token = secrets.token_hex(32)
        self.server = mobile.create_mobile_http_server(
            self.db, host="127.0.0.1", port=0, token=self.token, quiet=True, control=host.control)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.enterContext(patch.object(mobile, "_translator", return_value=("key","https://example.invalid","screen")))
        self.calls = []
        self.result = ["An English summary."]
        def provider(req, timeout):
            self.calls.append(json.loads(req.data)["messages"])
            answer = json.dumps({"translations": self.result})
            return io.BytesIO(json.dumps({"choices":[{"message":{"content":answer}}]}).encode())
        self.enterContext(patch.object(mobile, "safe_open", side_effect=provider))

    def api(self, route, data=None, *, status=200, ui="en-US"):
        url = f"http://127.0.0.1:{self.server.server_port}/v1/{route}"
        req = urllib.request.Request(url, data=json.dumps(data).encode() if data is not None else None,
                                     headers={"Authorization":"Bearer " + self.token, "Accept-Language":ui})
        try:
            response = urllib.request.urlopen(req, timeout=5)
        except urllib.error.HTTPError as exc:
            response = exc
        with response:
            body = json.load(response)
            self.assertEqual(response.status, status, body)
            return body

    def test_host_language_is_shared_and_does_not_follow_device_headers(self):
        self.assertEqual(self.api("control/config", {})["contentLanguage"], "zh")
        result = self.api("control/language", {"contentLanguage":"en"})
        self.assertTrue(result["contentLanguageExplicit"])
        self.assertEqual(self.api("control/config", {}, ui="zh-CN")["contentLanguage"], "en")
        self.assertEqual(self.api("control/language", {"contentLanguage":"xx"}, status=400)["errorCode"],
                         "invalid_request")
        prompts = []
        def screen(cfg, system, user):
            prompts.extend([system, user.splitlines()[0]])
            return {"parsed":{"batch_summary":"A new battery is available.", "keep":[{
                "group_id":1, "translated_title":"New battery launch", "reason":"New production capacity."}]}}
        with IntelligenceDB(self.db) as db:
            cfg = triage.TriageConfig(api_key="test", model="screen")
            triage.run_triage(db, cfg, radar_path=self.home/"RADAR.json", me_path=self.home/"screening-profile.md",
                              prompt_path=self.home/"TRIAGE_PROMPT.md", force=True, no_wake=True, llm_caller=screen)
        self.assertTrue(prompts)
        self.assertNotRegex("".join(prompts), "[一-龥]")
        feed = self.api("news?scope=keep")
        self.assertEqual(feed["items"][0]["title_en"], "New battery launch")
        self.assertEqual(self.api("news/1")["title_en"], "New battery launch")
        self.assertEqual(self.api("news?scope=all&q=battery")["total"], 1)
        self.assertEqual(self.api("news/1")["title_zh"], "")
        self.assertEqual(self.api("news/1")["content_language"], "en")
        self.assertEqual(self.calls, [])

    def test_selected_headline_and_screening_preview_respect_language(self):
        set_content_language(self.home, "en")
        with IntelligenceDB(self.db) as db:
            db.save_triage_batch([{
                "group_id": 1, "decision": "keep", "last_triaged_seq": 1,
                "translated_title": "New battery launch", "title_language": "en",
                "title_source": "新型电池上市", "reason": "Production begins.",
            }], model="screen")
            mobile.publish_mobile_bundle(db, {"reviews": [
                {"group_id": 1, "decision": "selected", "why": "Worth reading."}
            ]})
            self.assertEqual(mobile.build_mobile_snapshot(db)["stories"][0]["title"], "New battery launch")
            self.assertEqual(mobile.build_news_list(db, source_id="test")["items"][0]["summary"], "Worth reading.")
            with db.conn:
                db.conn.execute("UPDATE story_reviews SET why=''")
            self.assertEqual(mobile.build_news_list(db, source_id="test")["items"][0]["summary"], "Production begins.")
            originals = mobile.build_news_list(db, scope="all", source_id="test")["items"]
            self.assertEqual(next(item["summary"] for item in originals if item["id"] == 1), "Brief note")
            set_content_language(self.home, "zh")
            self.assertEqual(mobile.build_mobile_snapshot(db)["stories"][0]["title"], "新型电池上市")
            self.assertEqual(mobile.build_news_list(db)["items"][0]["summary"], "Brief note")
            set_content_language(self.home, "en")
            with db.conn:
                db.conn.execute("UPDATE story_groups SET canonical_title='Revised headline' WHERE id=1")
            self.assertEqual(mobile.build_mobile_snapshot(db)["stories"][0]["title"], "Revised headline")
            with db.conn:
                db.conn.execute("UPDATE story_reviews SET title='Editor headline'")
            self.assertEqual(mobile.build_mobile_snapshot(db)["stories"][0]["title"], "Editor headline")

    def test_summary_full_body_revision_and_target_never_share_a_cache_entry(self):
        set_content_language(self.home, "en")
        request = "news/1/translate"
        self.assertEqual(self.api(request, {})["content_en"], self.result[0])
        self.assertIn("English", self.calls[0][0]["content"])
        with patch.object(mobile, "fetch_article_body", return_value="Full story.\n\nDetail."):
            self.assertEqual(self.api("news/1/fetch-body", {})["content_en"], "")
        self.result = ["Full story.", "Detail."]
        self.assertEqual(self.api(request, {})["content_en"], "Full story.\n\nDetail.")
        self.result = ["全文。", "详情。"]
        self.assertEqual(self.api(request+"?target=zh", {})["content_zh"], "全文。\n\n详情。")
        self.assertIn("Simplified Chinese", self.calls[-1][0]["content"])
        self.assertEqual(self.api(request, {})["content_en"], "Full story.\n\nDetail.")
        self.assertEqual(len(self.calls), 3)
        with IntelligenceDB(self.db) as db, db.conn:
            db.conn.execute("UPDATE items SET content='Revised' WHERE id=1")
        self.assertEqual(self.api("news/1")["content_en"], "")
        self.assertEqual(self.api("news/1")["content_zh"], "")

    def test_incomplete_results_are_retriable(self):
        url = "news/2/translate?target=en"
        for bad in [["Only one"], ["a", "  "], ["a", "b", "c"], [None, "b"]]:
            self.result = bad
            error = self.api(url, {}, status=502)
            self.assertIn("incomplete", error["message"])
            self.assertEqual(self.api("news/2")["content_en"], "")
        self.result = ["Part A", "Part B"]
        self.assertEqual(self.api(url, {})["content_en"], "Part A\n\nPart B")
        self.api(url + "&target=zh", {}, status=400)
        self.api("news/2/translate?target=xx", {}, status=400)
        self.assertEqual(len(self.calls), 5)

    def test_group_never_mixes_sibling_translations(self):
        with IntelligenceDB(self.db) as db, db.conn:
            db.conn.execute("UPDATE items SET content='Report A',published_at='2025-01-01' WHERE id=1")
            db.conn.execute("UPDATE items SET group_id=1,content='Report B',content_zh='旧译文' WHERE id=2")
            db.conn.execute("UPDATE story_groups SET lead_item_id=2 WHERE id=1")
        self.result = ["报道乙"]
        self.api("news/1/translate", {})
        with IntelligenceDB(self.db) as db, db.conn:
            db.conn.execute("UPDATE story_groups SET lead_item_id=1 WHERE id=1")
        self.assertEqual(self.api("news/1")["content_zh"], "")
        self.result = ["报道甲"]
        response = self.api("news/1/translate", {})
        self.assertEqual((response["content"], response["content_zh"]), ("Report A", "报道甲"))
        with IntelligenceDB(self.db) as db:
            self.assertEqual(dict(db.conn.execute("SELECT item_id,body FROM article_translations")),
                             {1:"报道甲", 2:"报道乙"})
