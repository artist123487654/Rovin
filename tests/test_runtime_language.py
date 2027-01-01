"""Language changes must affect new work and leave user-owned data intact."""
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import rovin
from core.language import content_language, language_explicit, set_content_language
from core.runtime import jobs
from core.runtime.messages import _MESSAGES


class RuntimeLanguageTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.work = self.home / "workspace"
        for module in (rovin, jobs):
            swap = patch.multiple(module, HOME=self.home, WORK=self.work)
            swap.start()
            self.addCleanup(swap.stop)
        env = patch.dict(os.environ, ROVIN_CONTENT_LANGUAGE="", LC_ALL="fr_FR.UTF-8")
        env.start()
        self.addCleanup(env.stop)

    def test_initial_locale_and_restarts(self):
        rovin.initialize()
        self.assertEqual(content_language(self.home), "en")
        self.assertFalse(language_explicit(self.home))
        for path in [self.home / "TRIAGE_PROMPT.md", *self.work.rglob("*.md")]:
            self.assertNotRegex(path.read_text("utf8"), r"[\u4e00-\u9fff]", str(path))
        os.environ["ROVIN_CONTENT_LANGUAGE"] = "zh"
        rovin.initialize()
        self.assertEqual(content_language(self.home), "en")
        with self.assertRaises(ValueError):
            set_content_language(self.home, "unsupported")
        self.assertEqual(content_language(self.home), "en")

    def test_legacy_upgrade_and_customizations(self):
        (self.home / "runtime.db").touch()
        rovin.initialize()
        self.assertEqual(content_language(self.home), "zh")
        self.assertIn("关于我", (self.work / "docs/ME.md").read_text("utf8"))
        files = [self.work / "docs/ME.md", self.work / "AGENTS.md", self.home / "TRIAGE_PROMPT.md"]
        for path in files:
            path.write_bytes("User content 资料\r\n".encode())
        set_content_language(self.home, "en")
        self.assertTrue(language_explicit(self.home))
        rovin.initialize()
        for path in files:
            self.assertEqual(path.read_bytes(), "User content 资料\r\n".encode())
        self.assertIn("Leave a useful trail", (self.work / "docs/GUIDE.md").read_text("utf8"))
        set_content_language(self.home, "zh")
        self.assertIn("研究", (self.work / "docs/GUIDE.md").read_text("utf8"))

    def run_turn(self, row, *events):
        with patch.object(jobs.subprocess, "Popen") as spawn:
            proc = spawn.return_value
            proc.stdin = io.StringIO()
            proc.stdout = [json.dumps(event) for event in events]
            proc.poll.side_effect = lambda: 0 if proc.wait.called else None
            proc.wait.return_value = 0
            status, reply = jobs.execute(row, dict(engine="api", agent="fixture", key="", endpoint=""))
            request = json.loads(proc.stdin.getvalue().splitlines()[0])
        return status, reply, request

    def test_queued_automation_and_conversation(self):
        os.environ["ROVIN_CONTENT_LANGUAGE"] = "zh"
        rovin.initialize()
        with jobs.state() as db:
            db.execute("INSERT INTO turns(source,prompt,thread) VALUES('wake/-1','旧提示','automation')")
        row = jobs.history(jobs.AUTOMATION)[0]
        set_content_language(self.home, "en")
        status, reply, request = self.run_turn(row, {"blocked": True}, {"done": True})
        self.assertEqual(status, "failed")
        self.assertNotRegex(request["text"] + reply, r"[\u4e00-\u9fff]")
        self.assertIn("in English", request["text"])
        self.assertFalse(request["review"])
        history = jobs.history(jobs.AUTOMATION)[0]
        self.assertEqual(history["prompt"], "旧提示")
        codes = [note["code"] for note in history["activity"]["systemNotes"]]
        self.assertEqual(codes, ["blocked", "no_reply"])
        row.update(source="wake/2", prompt="Research 用户指定的课题")
        _, _, request = self.run_turn(row, {"text": "Complete."}, {"done": True})
        self.assertTrue(request["text"].endswith("Schedule #2\nResearch 用户指定的课题"))
        jobs.send("Please explain in Japanese.")
        row = jobs.take(True, automatic=False)
        _, _, first = self.run_turn(row, {"session": "test"}, {"done": True})
        self.assertIn("language requested by the user", first["text"])
        set_content_language(self.home, "zh")
        _, _, resumed = self.run_turn(row, {"done": True})
        self.assertEqual(resumed["sessionId"], "test")
        self.assertEqual(resumed["contentLanguage"], "zh")
        self.assertIn("用户指定的语言", resumed["text"])
        self.assertTrue(resumed["text"].endswith("Please explain in Japanese."))

    def test_catalog_and_deploy_help(self):
        for code, translations in _MESSAGES.items():
            self.assertEqual(set(translations), {"zh", "en"}, code)
            self.assertNotRegex(translations["en"], r"[\u4e00-\u9fff]", code)
        for lang, token in (("zh_CN", "恢复"), ("en_US", "restore")):
            output = subprocess.check_output(
                [sys.executable, "-X", "utf8", str(rovin.ROOT / "deploy/rovin_deploy.py"), "--help"],
                env={**os.environ, "LC_ALL": lang + ".UTF-8"}, encoding="utf-8",
            )
            self.assertIn(token, output)
            if lang == "en_US":
                self.assertNotRegex(output, r"[\u4e00-\u9fff]")
