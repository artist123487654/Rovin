import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

from core.tools.radar import discovery, sources
from core.tools.radar.fetcher import HttpResult


PAGE = "https://example.org/"
RSS = b"<rss><channel><item><title>A</title><link>https://example.org/a</link></item></channel></rss>"
ATOM = b'<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>A</title><link href="https://example.org/a"/></entry></feed>'


def link(href):
    return f'<LINK REL="other Alternate" TYPE="application/Atom+xml; charset=utf-8" href="{href}">'.encode()


class DiscoveryTests(unittest.TestCase):
    def setUp(self):
        mock = patch.object(discovery, "http_get")
        self.get = mock.start()
        self.addCleanup(mock.stop)

    def test_direct_cli_read_only(self):
        self.get.return_value = HttpResult(200, RSS)
        output = io.StringIO()
        temp = self.enterContext(tempfile.TemporaryDirectory())
        home = sources.Path(temp)
        (home / "sources.json").write_text("[]", encoding="utf-8")
        with patch.object(sources, "HOME", home), patch.object(
            sources, "atomic"
        ) as write, redirect_stdout(output):
            self.assertEqual(sources.source_cli(["discover", PAGE]), 0)
        self.assertFalse(json.loads(output.getvalue())["feeds"][0]["subscribed"])
        write.assert_not_called()
        self.get.assert_called_once_with(PAGE, timeout=8, allow_private_hosts=False)

    def test_base_redirect_duplicates_disabled(self):
        html = b'<base href="../blog/">' + link("feed#1") + link("feed#2") + link("/other")
        target = "https://blog.example.org/blog/feed"
        self.get.side_effect = [
            HttpResult(200, html, final_url="https://blog.example.org/en/"),
            HttpResult(200, ATOM),
            HttpResult(200, ATOM, final_url=target),
        ]
        known = [{"url": target + "/", "id": "old", "enabled": False}]
        result = discovery.discover(PAGE, known)
        self.assertEqual(self.get.call_args_list[1].args, (target,))
        self.assertEqual(result["feeds"], [{"url": target, "entries": 1, "subscribed": True,
                                            "source_id": "old", "enabled": False}])

    def test_limit_and_failure_isolation(self):
        html = (link("javascript:bad") + link("file:///tmp") + link("http://user:pass@host/")
                + b'<link rel="stylesheet" href="/style">' + b"".join(link(str(i)) for i in range(6)))
        self.get.side_effect = [HttpResult(200, html), HttpResult(404),
                                HttpResult(200, link("/recursive")), HttpResult(200, RSS)]
        result = discovery.discover(PAGE, [])
        self.assertEqual(self.get.call_count, 4)
        self.assertTrue(result["truncated"])
        self.assertEqual(len(result["failures"]), 2)
        self.assertEqual(result["feeds"][0]["url"], PAGE + "2")

    def test_private_and_bad_input(self):
        self.get.return_value = HttpResult(0, error="blocked")
        self.assertIn("error", discovery.discover("http://127.0.0.1/", []))
        self.assertIn("error", discovery.discover("file:///x", []))
        self.get.assert_called_once_with("http://127.0.0.1/", timeout=8, allow_private_hosts=False)

    def test_no_guessing(self):
        self.get.return_value = HttpResult(200, b'<a href="/feed">rss</a>')
        self.assertEqual(discovery.discover(PAGE, [])["feeds"], [])
        self.assertEqual(self.get.call_count, 1)
