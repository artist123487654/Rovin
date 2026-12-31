"""Isolated Linux credential management tests over real HTTP host + local mock providers.

Covers:
- Authenticated client add / replace / clear API key and change endpoint on Linux without SSH/restart
- Dual-model sharing (triage + API agent) & independent model selection
- Persistence across host restarts
- Endpoint binding & anti-mis-send on endpoint change / models probe / tampered connection.json
- Environment variable priority & read-only enforcement (preserving disk credentials)
- Legacy migration (old Linux connection.json, Windows DPAPI backup on Linux, unreadable DPAPI)
- Atomic replacement, least-privilege POSIX permissions (0700/0600), symlink rejection
- Non-leakage to client responses, logs, workspace/, and SQLite databases
- Desktop & Mobile client payload compatibility
- Windows DPAPI non-regression (when executed on Windows)
"""
from __future__ import annotations

import base64
import io
import json
import os
import sqlite3
import stat
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from contextlib import redirect_stderr, redirect_stdout
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import rovin
from core import settings
from core.runtime import jobs
from core.tools.radar import cli, mobile, sources
from core.tools.radar.db import IntelligenceDB
from server import host, tailnet


class _MockProviderHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, code: int, payload):
        body = payload if isinstance(payload, bytes) else json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        auth = self.headers.get("Authorization", "")
        self.server.calls.append(("GET", self.path, None, auth))
        if self.path == "/feed":
            rss = (
                b'<rss version="2.0"><channel><title>Local</title>'
                b"<item><title>Linux credential update</title>"
                b"<link>https://example.org/linux-cred</link>"
                b"<description>Verify isolated local triage</description></item>"
                b"</channel></rss>"
            )
            self.send_response(200)
            self.send_header("Content-Type", "application/xml")
            self.send_header("Content-Length", str(len(rss)))
            self.end_headers()
            self.wfile.write(rss)
            return
        if self.server.expected_key and auth != f"Bearer {self.server.expected_key}":
            self._send(401, {"error": "unauthorized"})
            return
        self._send(200, {"data": [{"id": m} for m in self.server.models]})

    def do_POST(self):
        auth = self.headers.get("Authorization", "")
        size = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(size).decode("utf-8"))
        self.server.calls.append(("POST", self.path, body.get("model"), auth))
        if self.server.expected_key and auth != f"Bearer {self.server.expected_key}":
            self._send(401, {"error": "unauthorized"})
            return
        content = {
            "batch_summary": "local ok",
            "keep": [
                {
                    "group_id": 1,
                    "priority": "normal",
                    "bucket": "match",
                    "urgent": False,
                    "reason": "本地隔离验证",
                    "title_zh": "Linux 凭据更新",
                }
            ],
        }
        self._send(
            200,
            {
                "choices": [{"message": {"content": json.dumps(content, ensure_ascii=False)}}],
                "usage": {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15},
            },
        )


def _start_provider(models: list[str], expected_key: str) -> tuple[ThreadingHTTPServer, str]:
    srv = ThreadingHTTPServer(("127.0.0.1", 0), _MockProviderHandler)
    srv.models = list(models)
    srv.expected_key = expected_key
    srv.calls = []
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, f"http://127.0.0.1:{srv.server_port}"


class TestLinuxCredentials(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="rovin-linux-cred-")
        self.addCleanup(self._tmp.cleanup)
        self.home = Path(self._tmp.name)
        for module in (settings, host, jobs, sources, rovin, tailnet):
            p = patch.object(module, "HOME", self.home)
            p.start()
            self.addCleanup(p.stop)
        for module in (settings, host, jobs, rovin):
            p = patch.object(module, "WORK", self.home / "workspace")
            p.start()
            self.addCleanup(p.stop)
        for name in (
            "DEFAULT_SOURCES_PATH",
            "DEFAULT_DB_PATH",
            "DEFAULT_RADAR_PATH",
            "DEFAULT_ME_PATH",
            "DEFAULT_TRIAGE_PROMPT_PATH",
            "DEFAULT_TRIAGE_CONFIG_PATH",
        ):
            p = patch.object(cli, name, self.home / getattr(cli, name).name)
            p.start()
            self.addCleanup(p.stop)

        # Simulate Linux runtime (even when running on Windows host)
        self._linux_patch = patch.object(settings, "_is_windows", return_value=False)
        self._linux_patch.start()
        self.addCleanup(self._linux_patch.stop)

        self.token = "linux-test-host-token-1234567890-ABCDEF"
        self._env_patch = patch.dict(
            os.environ,
            {
                "YOURRADAR_ALLOW_PRIVATE_HOSTS": "1",
                "YOURRADAR_API_KEY": "",
                "YOURRADAR_API_URL": "",
                "YOURRADAR_TOKEN": self.token,
                "YOURRADAR_DB": str(self.home / "radar.db"),
                "YOURRADAR_SOURCES": str(self.home / "sources.json"),
            },
        )
        self._env_patch.start()
        self.addCleanup(self._env_patch.stop)

        rovin.initialize()
        with IntelligenceDB(self.home / "radar.db"):
            pass
        (self.home / "sources.json").write_text("[]", encoding="utf-8")

        self.provider_a, self.url_a = _start_provider(["screen-a", "agent-a", "alt-a"], "fake-key-alpha-111")
        self.addCleanup(self.provider_a.server_close)
        self.addCleanup(self.provider_a.shutdown)

        self.provider_b, self.url_b = _start_provider(["screen-b", "agent-b"], "fake-key-beta-222")
        self.addCleanup(self.provider_b.server_close)
        self.addCleanup(self.provider_b.shutdown)

        self.http = self._start_host()

    def _start_host(self):
        srv = host.server(SimpleNamespace(host="127.0.0.1", port=0, cert=None, key=None))
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        return srv

    def _stop_host(self, srv):
        srv.shutdown()
        srv.server_close()

    def _api(self, path: str, data=None, *, token: str | None = None, srv=None, extra_headers=None):
        target = srv or self.http
        headers = {"Content-Type": "application/json"}
        if token != "":
            headers["Authorization"] = "Bearer " + (token or self.token)
        if extra_headers:
            headers.update(extra_headers)
        req = urllib.request.Request(
            f"http://127.0.0.1:{target.server_port}/v1/{path}",
            data=json.dumps(data).encode("utf-8") if data is not None else None,
            headers=headers,
        )
        with urllib.request.urlopen(req, timeout=5) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _assert_secret_never_leaked(self, secret: str, *payloads):
        for payload in payloads:
            self.assertNotIn(secret, json.dumps(payload, ensure_ascii=False))
        # Never in workspace/
        for p in (self.home / "workspace").rglob("*"):
            if p.is_file():
                self.assertNotIn(secret.encode("utf-8"), p.read_bytes())
        # Never in SQLite databases
        for db_name in ("radar.db", "runtime.db"):
            db_path = self.home / db_name
            if db_path.is_file():
                self.assertNotIn(secret.encode("utf-8"), db_path.read_bytes())

    def test_authentication_and_origin_enforcement(self):
        for bad_token in ("", "wrong-token"):
            for route in ("control/config", "control/save", "control/models"):
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    self._api(route, {}, token=bad_token)
                self.assertEqual(ctx.exception.code, 401)
        # Browser Origin header must be rejected on control endpoints
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self._api("control/config", {}, extra_headers={"Origin": "https://evil.example"})
        self.assertEqual(ctx.exception.code, 401)

        # Paired device token is authorized for config/save
        code = self._api("control/invite", {})["code"]
        device_token = self._api("pair", {"code": code}, token="")["token"]
        cfg = self._api("control/config", {}, token=device_token)
        self.assertTrue(cfg["canStore"])
        self.assertFalse(cfg["hasKey"])
        self.assertFalse(cfg["managed"])
        self.assertNotIn("key", cfg)

    def test_persistence_restart_dual_models_and_hot_replace(self):
        # 1. Add fake key via authenticated HTTP save (desktop/mobile payload)
        stdout_buf, stderr_buf = io.StringIO(), io.StringIO()
        with redirect_stdout(stdout_buf), redirect_stderr(stderr_buf):
            saved = self._api(
                "control/save",
                {
                    "engine": "api",
                    "agent": "agent-a",
                    "triage": "screen-a",
                    "endpoint": self.url_a + "/",  # trailing slash normalized
                    "key": "fake-key-alpha-111",
                    "clearKey": False,
                },
            )
        self.assertTrue(saved["hasKey"])
        self.assertTrue(saved["canStore"])
        self.assertFalse(saved["managed"])
        self.assertEqual(saved["endpoint"], self.url_a)
        self.assertEqual(saved["triage"], "screen-a")
        self.assertEqual(saved["agent"], "agent-a")
        self.assertNotIn("key", saved)
        self.assertNotIn("fake-key-alpha-111", stdout_buf.getvalue() + stderr_buf.getvalue())

        # Disk check: bound credential in connection.json, no Windows DPAPI field
        raw = json.loads((self.home / "connection.json").read_text(encoding="utf-8"))
        self.assertNotIn("protected", raw)
        self.assertEqual(
            raw["credential"],
            {"version": 1, "endpoint": self.url_a, "key": "fake-key-alpha-111"},
        )
        self._assert_secret_never_leaked("fake-key-alpha-111", saved)

        # 2. Immediate effect without restart: models + triage + translate + API agent config
        listed = self._api("control/models", {})
        self.assertEqual(listed["models"], ["agent-a", "alt-a", "screen-a"])
        sources.source_cli(["add", self.url_a + "/feed", "--name", "LocalFixture"])
        self.assertEqual(cli.run_cli(["fetch"]), 0)
        self.assertEqual(cli.run_cli(["triage", "--force"]), 0)
        self.assertIn(
            ("POST", "/chat/completions", "screen-a", "Bearer fake-key-alpha-111"),
            self.provider_a.calls,
        )
        # API agent runtime consumes the shared key + distinct agent model without leaking YOURRADAR_* env
        captured_req = []
        captured_env = []

        class _FakeProc:
            def __init__(self, env):
                captured_env.append(dict(env))
                self.stdin = io.StringIO()
                self.stdout = ['{"text":"agent reply ok"}\n', '{"done":true}\n']

            def poll(self):
                return 0

            def wait(self, timeout=None):
                captured_req.append(json.loads(self.stdin.getvalue().splitlines()[0]))
                return 0

        jobs.send("check api agent", thread="main")
        turn_row = jobs.take(True)
        with patch.object(jobs.subprocess, "Popen", side_effect=lambda *a, **kw: _FakeProc(kw["env"])):
            st, reply = jobs.execute(turn_row, settings.config(True))
        self.assertEqual(st, "done")
        self.assertEqual(reply, "agent reply ok")
        self.assertEqual(captured_req[0]["engine"], "api")
        self.assertEqual(captured_req[0]["agent"], "agent-a")
        self.assertEqual(captured_req[0]["endpoint"], self.url_a)
        self.assertEqual(captured_req[0]["key"], "fake-key-alpha-111")
        self.assertFalse(any(k.startswith("YOURRADAR_API_") or k == "YOURRADAR_TOKEN" for k in captured_env[0]))
        self._assert_secret_never_leaked("fake-key-alpha-111", saved, listed)

        # 3. Independent model selection without re-entering key
        updated = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "alt-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "",
                "clearKey": False,
            },
        )
        self.assertTrue(updated["hasKey"])
        self.assertEqual(updated["agent"], "alt-a")
        self.assertEqual(updated["triage"], "screen-a")
        # The same model is valid in either role.
        dup = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "provider/screen-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "",
                "clearKey": False,
            },
        )
        self.assertEqual(dup["agent"], "provider/screen-a")

        # 4. Restart HTTP host (new server instance on same YOURRADAR_HOME) -> persists!
        self._stop_host(self.http)
        restarted = self._start_host()
        self.http = restarted
        after_restart = self._api("control/config", {}, srv=restarted)
        self.assertTrue(after_restart["hasKey"])
        self.assertEqual(after_restart["endpoint"], self.url_a)
        self.assertEqual(after_restart["agent"], "provider/screen-a")
        self.assertEqual(after_restart["triage"], "screen-a")
        self.assertEqual(
            self._api("control/models", {}, srv=restarted)["models"],
            ["agent-a", "alt-a", "screen-a"],
        )

        # 5. Hot key rotation without restart
        self.provider_a.expected_key = "fake-key-alpha-rotated-999"
        self.provider_a.calls.clear()
        rotated = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "alt-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-rotated-999",
                "clearKey": False,
            },
        )
        self.assertTrue(rotated["hasKey"])
        self.assertEqual(self._api("control/models", {})["models"], ["agent-a", "alt-a", "screen-a"])
        self.assertEqual(
            self.provider_a.calls,
            [("GET", "/models", None, "Bearer fake-key-alpha-rotated-999")],
        )
        self._assert_secret_never_leaked("fake-key-alpha-rotated-999", rotated)
        self.assertNotIn("fake-key-alpha-111", (self.home / "connection.json").read_text(encoding="utf-8"))

    def test_endpoint_change_binding_and_anti_missend(self):
        # Save key for provider A
        self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-111",
                "clearKey": False,
            },
        )
        self.provider_a.calls.clear()
        self.provider_b.calls.clear()

        # 1. Probing models on provider B without providing B's key MUST NOT send A's key to B!
        err = self._api("control/models", {"endpoint": self.url_b, "key": ""})
        self.assertIn("error", err)
        self.assertEqual(self.provider_b.calls, [])

        # 2. Saving endpoint change to B without new key MUST drop A's key (never carry over)
        switched_no_key = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-b",
                "triage": "screen-b",
                "endpoint": self.url_b,
                "key": "",
                "clearKey": False,
            },
        )
        self.assertFalse(switched_no_key["hasKey"])
        self.assertEqual(switched_no_key["endpoint"], self.url_b)
        self.assertEqual(settings.config(True)["key"], "")
        self.assertNotIn("fake-key-alpha-111", (self.home / "connection.json").read_text(encoding="utf-8"))
        self.assertIn("error", self._api("control/models", {}))
        self.assertEqual(self.provider_b.calls, [])

        # 3. Switching to B WITH B's key works and only contacts B with B's key
        switched_with_key = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-b",
                "triage": "screen-b",
                "endpoint": self.url_b,
                "key": "fake-key-beta-222",
                "clearKey": False,
            },
        )
        self.assertTrue(switched_with_key["hasKey"])
        self.assertEqual(self._api("control/models", {})["models"], ["agent-b", "screen-b"])
        self.assertEqual(
            self.provider_b.calls,
            [("GET", "/models", None, "Bearer fake-key-beta-222")],
        )
        self.assertEqual(self.provider_a.calls, [])

        # 4. Tampered connection.json (endpoint modified on disk while credential stays bound to B)
        tampered = json.loads((self.home / "connection.json").read_text(encoding="utf-8"))
        tampered["endpoint"] = self.url_a
        (self.home / "connection.json").write_text(json.dumps(tampered), encoding="utf-8")
        cfg_pub = self._api("control/config", {})
        self.assertFalse(cfg_pub["hasKey"])
        self.assertEqual(settings.config(True)["key"], "")
        self.assertIn("error", self._api("control/models", {}))
        self.assertEqual(self.provider_a.calls, [])

    def test_clear_key_removes_credential_and_blocks_api_use(self):
        self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-111",
                "clearKey": False,
            },
        )
        # Reject conflicting clearKey=True + non-empty key
        conflict = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-111",
                "clearKey": True,
            },
        )
        self.assertIn("error", conflict)

        # Clear key cleanly
        cleared = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "",
                "clearKey": True,
            },
        )
        self.assertFalse(cleared["hasKey"])
        self.assertEqual(settings.config(True)["key"], "")
        disk_text = (self.home / "connection.json").read_text(encoding="utf-8")
        self.assertNotIn("fake-key-alpha-111", disk_text)
        self.assertNotIn("credential", json.loads(disk_text))

        # API send and models probe are now blocked
        self.assertIn("error", self._api("control/send", {"text": "hello"}))
        self.assertIn("error", self._api("control/models", {}))

    def test_env_priority_readonly_and_preserves_disk_credential(self):
        # Save a disk credential for provider A first
        self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-111",
                "clearKey": False,
            },
        )

        # Now set host environment variables pointing to provider B
        with patch.dict(
            os.environ,
            {"YOURRADAR_API_KEY": "fake-key-beta-222", "YOURRADAR_API_URL": self.url_b},
        ):
            cfg = self._api("control/config", {})
            self.assertTrue(cfg["managed"])
            self.assertTrue(cfg["hasKey"])
            self.assertEqual(cfg["endpoint"], self.url_b)
            self.assertNotIn("key", cfg)

            # Live models call uses env key against env endpoint (provider B)
            self.provider_b.calls.clear()
            self.assertEqual(self._api("control/models", {})["models"], ["agent-b", "screen-b"])
            self.assertEqual(
                self.provider_b.calls,
                [("GET", "/models", None, "Bearer fake-key-beta-222")],
            )

            # Client cannot override key, cannot clearKey, cannot change endpoint
            for bad_patch in (
                {"key": "attempt-override", "clearKey": False, "endpoint": self.url_b},
                {"key": "", "clearKey": True, "endpoint": self.url_b},
                {"key": "", "clearKey": False, "endpoint": self.url_a},
            ):
                res = self._api(
                    "control/save",
                    {"engine": "api", "agent": "agent-b", "triage": "screen-b", **bad_patch},
                )
                self.assertEqual(res.get("error"), "共享连接已由主机环境变量管理。")

            # Client CAN still switch models while env manages the shared connection
            ok = self._api(
                "control/save",
                {
                    "engine": "opencode",
                    "agent": "agent-b",
                    "triage": "screen-b",
                    "endpoint": self.url_b,
                    "key": "",
                    "clearKey": False,
                },
            )
            self.assertTrue(ok["managed"])
            self.assertEqual(ok["engine"], "opencode")
            self.assertEqual(ok["agent"], "agent-b")
            self.assertEqual(ok["triage"], "screen-b")

        # After env vars are removed, prior disk credential for provider A is still intact!
        restored = self._api("control/config", {})
        self.assertFalse(restored["managed"])
        self.assertTrue(restored["hasKey"])
        self.assertEqual(restored["endpoint"], self.url_a)
        self.assertEqual(restored["triage"], "screen-b")
        self.assertEqual(settings.config(True)["key"], "fake-key-alpha-111")

    def test_legacy_migration_and_security_hardening(self):
        # 1. Legacy Linux connection.json (no credential field)
        conn_path = self.home / "connection.json"
        conn_path.write_text(
            json.dumps({"engine": "opencode", "agent": "agent-a", "triage": "screen-a", "endpoint": self.url_a}),
            encoding="utf-8",
        )
        cfg = self._api("control/config", {})
        self.assertFalse(cfg["hasKey"])
        self.assertEqual(cfg["triage"], "screen-a")

        # 2. Windows DPAPI backup restored onto Linux MUST NOT crash and migrates cleanly on save
        conn_path.write_text(
            json.dumps(
                {
                    "engine": "api",
                    "agent": "agent-a",
                    "triage": "screen-a",
                    "endpoint": self.url_a,
                    "protected": base64.b64encode(b"windows-dpapi-blob").decode("ascii"),
                }
            ),
            encoding="utf-8",
        )
        cfg_win = self._api("control/config", {})
        self.assertFalse(cfg_win["hasKey"])
        self.assertEqual(settings.config(True)["key"], "")
        migrated = self._api(
            "control/save",
            {
                "engine": "api",
                "agent": "agent-a",
                "triage": "screen-a",
                "endpoint": self.url_a,
                "key": "fake-key-alpha-111",
                "clearKey": False,
            },
        )
        self.assertTrue(migrated["hasKey"])
        disk_after = json.loads(conn_path.read_text(encoding="utf-8"))
        self.assertNotIn("protected", disk_after)
        self.assertEqual(disk_after["credential"]["key"], "fake-key-alpha-111")

        # 3. Reject non-HTTPS non-loopback endpoint and control characters in key
        for bad in (
            {"endpoint": "http://example.com/v1", "key": "fake-key"},
            {"endpoint": self.url_a, "key": "bad\r\nX-Inject: 1"},
        ):
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                self._api(
                    "control/save",
                    {"engine": "api", "agent": "agent-a", "triage": "screen-a", "clearKey": False, **bad},
                )
            self.assertEqual(ctx.exception.code, 400)

        # 4. Symlink connection.json is rejected on read/write
        with patch.object(Path, "is_symlink", return_value=True):
            with self.assertRaises(ValueError):
                settings.config()

    def test_posix_least_privilege_and_atomic_write_mechanics(self):
        # Verify atomic write uses O_CREAT|O_EXCL|mode=0o600, fsync, os.replace, and cleans tmp on failure
        open_calls = []
        real_open = os.open

        def spy_open(path, flags, mode=0o777, *args, **kwargs):
            open_calls.append((Path(path), flags, mode))
            return real_open(path, flags, mode, *args, **kwargs)

        with patch.object(settings.os, "open", side_effect=spy_open):
            self._api(
                "control/save",
                {
                    "engine": "api",
                    "agent": "agent-a",
                    "triage": "screen-a",
                    "endpoint": self.url_a,
                    "key": "fake-key-alpha-111",
                    "clearKey": False,
                },
            )
        conn_opens = [c for c in open_calls if c[0].name.startswith("connection.json.")]
        self.assertTrue(conn_opens, "Expected atomic temp file creation via os.open")
        for tmp_path, flags, mode in conn_opens:
            self.assertEqual(tmp_path.parent.resolve(), self.home.resolve())
            self.assertTrue(flags & os.O_CREAT)
            self.assertTrue(flags & os.O_EXCL)
            self.assertEqual(mode, 0o600)
        # No leftover temp files
        self.assertEqual(list(self.home.glob("connection.json.*")), [])

        # Existing parent directory (e.g. a shared dir like /tmp) must NEVER be chmodded
        with patch.object(settings, "_fchmod_dir_no_follow") as dir_chmod, \
                patch.object(settings.os, "chmod", side_effect=AssertionError("must not call os.chmod")):
            settings._write_connection_file(
                self.home / "connection.json",
                {"engine": "api", "agent": "agent-a", "triage": "screen-a", "endpoint": self.url_a},
            )
            dir_chmod.assert_not_called()

        # Newly created parent directory IS tightened to 0o700 via fd (never following symlinks)
        fresh_dir = self.home / "new_exclusive_home"
        with patch.object(settings, "_fchmod_dir_no_follow") as dir_chmod, \
                patch.object(settings.os, "chmod", side_effect=AssertionError("must not call os.chmod")):
            settings._write_connection_file(
                fresh_dir / "connection.json",
                {"engine": "api", "agent": "agent-a", "triage": "screen-a", "endpoint": self.url_a},
            )
            dir_chmod.assert_called_once_with(fresh_dir, 0o700)

        # On real POSIX systems, verify actual file mode bits directly
        if os.name != "nt":
            self.assertEqual(stat.S_IMODE((self.home / "connection.json").stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(fresh_dir.stat().st_mode), 0o700)

        # Simulate failure during os.replace -> original connection.json stays intact, temp cleaned up
        before_bytes = (self.home / "connection.json").read_bytes()
        with patch.object(settings.os, "replace", side_effect=OSError("simulated disk error")):
            with self.assertRaises(OSError):
                settings.save_config(
                    {
                        "engine": "api",
                        "agent": "agent-b",
                        "triage": "screen-b",
                        "endpoint": self.url_b,
                        "key": "fake-key-beta-222",
                        "clearKey": False,
                    }
                )
        self.assertEqual((self.home / "connection.json").read_bytes(), before_bytes)
        self.assertEqual(list(self.home.glob("connection.json.*")), [])

    @unittest.skipUnless(os.name == "nt", "Windows DPAPI non-regression check")
    def test_windows_dpapi_intact_and_unreadable_blob_recoverable(self):
        # Stop the Linux simulation patch to run real Windows DPAPI
        self._linux_patch.stop()
        try:
            saved = self._api(
                "control/save",
                {
                    "engine": "api",
                    "agent": "agent-a",
                    "triage": "screen-a",
                    "endpoint": self.url_a,
                    "key": "fake-win-dpapi-key-777",
                    "clearKey": False,
                },
            )
            self.assertTrue(saved["hasKey"])
            self.assertTrue(saved["canStore"])
            disk = json.loads((self.home / "connection.json").read_text(encoding="utf-8"))
            self.assertIn("protected", disk)
            self.assertNotIn("credential", disk)
            self.assertNotIn("fake-win-dpapi-key-777", json.dumps(disk))
            self.assertEqual(settings.config(True)["key"], "fake-win-dpapi-key-777")

            # Corrupt/cross-machine DPAPI blob should degrade gracefully instead of crashing save
            disk["protected"] = base64.b64encode(b"not-valid-dpapi").decode("ascii")
            (self.home / "connection.json").write_text(json.dumps(disk), encoding="utf-8")
            self.assertFalse(self._api("control/config", {})["hasKey"])
            self.assertEqual(settings.config(True)["key"], "")
            recovered = self._api(
                "control/save",
                {
                    "engine": "api",
                    "agent": "agent-a",
                    "triage": "screen-a",
                    "endpoint": self.url_a,
                    "key": "fake-win-recovered-888",
                    "clearKey": False,
                },
            )
            self.assertTrue(recovered["hasKey"])
            self.assertEqual(settings.config(True)["key"], "fake-win-recovered-888")
        finally:
            self._linux_patch.start()


if __name__ == "__main__":
    unittest.main()
