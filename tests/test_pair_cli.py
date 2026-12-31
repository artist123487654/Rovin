import contextlib
import io
import json
import subprocess
import unittest
from unittest.mock import patch

import rovin


class PairCliTest(unittest.TestCase):
    online = {"Self": {"DNSName": "host.example.ts.net.", "Online": True}}
    ready = {
        "TCP": {"8743": {"HTTPS": True}},
        "Web": {"host.example.ts.net:8743": {
            "Handlers": {"/": {"Proxy": "http://127.0.0.1:8787/"}}}},
    }

    def invoke(self, states, error=None, args=()):
        out = io.StringIO()
        with (
            patch.object(rovin, "_read_env_token", return_value="fixture"),
            patch.object(rovin.shutil, "which", side_effect=lambda cmd: rovin.__file__ if cmd == "tailscale" else None),
            patch.object(rovin.subprocess, "check_output", side_effect=list(map(json.dumps, states))) as status,
            patch.object(rovin.subprocess, "run", side_effect=error) as serve,
            patch("urllib.request.urlopen") as post,
            contextlib.redirect_stderr(out), contextlib.redirect_stdout(out),
        ):
            post.return_value.__enter__.return_value.read.return_value = b'{"code":"fixture"}'
            result = rovin.pair_cli(list(args))
        self.assertEqual(post.call_count, int(result == 0))
        self.assertEqual("yourradar://pair" in out.getvalue(), result == 0 and not args)
        if serve.called:
            self.assertTrue(serve.call_args.kwargs["check"])
        return result, status, serve

    def test_serve_exit_timeout_and_missing_binary(self):
        for exc in (subprocess.CalledProcessError(1, "serve"),
                    subprocess.TimeoutExpired("serve", 12), FileNotFoundError()):
            with self.subTest(error=type(exc)):
                self.assertEqual(self.invoke([self.online, {}], error=exc)[0], 1)

    def test_require_correct_proxy_and_private_port(self):
        for incorrect in ({}, {"TCP": self.ready["TCP"]},
                          {**self.ready, "AllowFunnel": {"host.example.ts.net:8743": True}},
                          {**self.ready, "Web": {}},
                          {**self.ready, "TCP": {"8743": {"HTTPS": False}}}):
            self.assertEqual(self.invoke([self.online, {}, incorrect])[0], 1)
        result, _, serve = self.invoke([self.online, {"TCP": self.ready["TCP"]}])
        self.assertEqual(result, 1)
        serve.assert_not_called()

    def test_verify_after_serve_and_reuse(self):
        result, _, serve = self.invoke([self.online, {}, self.ready])
        self.assertEqual(result, 0)
        serve.assert_called_once()
        result, _, serve = self.invoke([self.online, self.ready])
        self.assertEqual(result, 0)
        serve.assert_not_called()

    def test_revoke_needs_no_tailscale(self):
        result, status, serve = self.invoke([], args=["--revoke"])
        self.assertEqual(result, 0)
        status.assert_not_called()
        serve.assert_not_called()
