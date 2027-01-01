"""Isolated tests for Linux one-command installer (install.sh), deploy/install-server.sh, and GitHub ref fetch."""
from __future__ import annotations

import io
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "deploy"))

import rovin_deploy as deploy  # noqa: E402


class _FakeHTTPResponse:
    def __init__(self, payload: bytes):
        self._buf = io.BytesIO(payload)

    def read(self, n: int = -1) -> bytes:
        return self._buf.read(n)

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def _find_git_bash() -> str | None:
    if os.name != "nt":
        return shutil.which("bash")
    candidates = [
        r"C:\Program Files\Git\usr\bin\bash.exe",
        r"C:\Program Files\Git\bin\bash.exe",
    ]
    for cand in candidates:
        if os.path.isfile(cand):
            return cand
    found = shutil.which("bash")
    if found and "system32" not in found.lower():
        return found
    return None


def _posix_path(bash_exe: str, path: Path) -> str:
    if os.name != "nt":
        return str(path)
    cygpath = Path(bash_exe).with_name("cygpath.exe")
    if not cygpath.is_file():
        cygpath = Path(bash_exe).parents[1] / "usr/bin/cygpath.exe"
    out = subprocess.check_output(
        [str(cygpath), "-u", str(path)],
        text=True,
        timeout=10,
    ).strip()
    return out


class TestLinuxDeploy(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="rovin-linux-deploy-test-")
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

    def test_fetch_github_ref_without_release_and_cache_reuse(self):
        pkg = self.tmp / "rovin-main.tar.gz"
        deploy.package_clean_source(ROOT, pkg, version="1.7.0")
        tar_bytes = pkg.read_bytes()
        commit_sha = "67bd64c" + "0" * 33
        calls: list[str] = []

        def fake_open(req, timeout=30):
            deploy._validate_github_url(req.full_url)
            calls.append(req.full_url)
            if req.full_url == "https://api.github.com/repos/artist123487654/Rovin/commits/main":
                return _FakeHTTPResponse(json.dumps({"sha": commit_sha}).encode("utf-8"))
            if req.full_url == f"https://api.github.com/repos/artist123487654/Rovin/tarball/{commit_sha}":
                return _FakeHTTPResponse(tar_bytes)
            raise AssertionError(f"Unexpected URL: {req.full_url}")

        cache_dir = self.tmp / "cache"
        install_dir = self.tmp / "app"
        data_dir = self.tmp / "data"

        with patch.object(deploy, "_urlopen", side_effect=fake_open):
            r1 = deploy.install_or_upgrade(
                action="install",
                install_dir=install_dir,
                data_dir=data_dir,
                mode="server",
                ref="main",
                cache_dir=cache_dir,
                python_exe=sys.executable,
            )
            self.assertTrue(r1["ok"])
            self.assertEqual(r1["origin"]["type"], "github_ref")
            self.assertEqual(r1["origin"]["commit"], commit_sha)
            self.assertFalse(r1["origin"]["reused_cache"])
            self.assertTrue((install_dir / "install.sh").is_file())

            # Second run with same commit reuses verified cached tarball
            r2 = deploy.install_or_upgrade(
                action="upgrade",
                install_dir=install_dir,
                data_dir=data_dir,
                mode="server",
                ref="main",
                cache_dir=cache_dir,
                python_exe=sys.executable,
            )
            self.assertTrue(r2["ok"])
            self.assertTrue(r2["origin"]["reused_cache"])
            self.assertEqual(
                calls.count(f"https://api.github.com/repos/artist123487654/Rovin/tarball/{commit_sha}"),
                1,
            )

        # Fallback to codeload when GitHub API returns 403 rate limit
        fallback_calls: list[str] = []

        def fake_ratelimit(req, timeout=30):
            fallback_calls.append(req.full_url)
            if req.full_url.startswith("https://api.github.com/"):
                raise urllib.error.HTTPError(req.full_url, 403, "rate limit", {}, None)
            if req.full_url == "https://codeload.github.com/artist123487654/Rovin/tar.gz/main":
                return _FakeHTTPResponse(tar_bytes)
            raise AssertionError(f"Unexpected URL: {req.full_url}")

        with patch.object(deploy, "_urlopen", side_effect=fake_ratelimit):
            res = deploy.fetch_github_ref(ref="main", cache_dir=self.tmp / "cache2")
            self.assertIsNone(res["commit"])
            self.assertFalse(res["reused_cache"])
            self.assertIn("https://codeload.github.com/artist123487654/Rovin/tar.gz/main", fallback_calls)

        # Reject invalid refs
        for bad_ref in ("../evil", "/main", "main/", "main;id", ""):
            with self.assertRaises(deploy.DeployError):
                deploy.fetch_github_ref(ref=bad_ref, cache_dir=cache_dir)

    def test_check_opencode_reports_acp_compatibility(self):
        fake_v1 = self.tmp / "opencode_v1"
        fake_v1.write_text("stub", encoding="utf-8")

        def fake_check_output(cmd, **kwargs):
            return "1.19.6\n"

        class _Done:
            returncode = 0

        with patch.object(deploy.subprocess, "check_output", side_effect=fake_check_output), \
             patch.object(deploy.subprocess, "run", return_value=_Done()):
            ok_v1 = deploy._check_opencode(str(fake_v1))
            self.assertTrue(ok_v1["ok"])
            self.assertTrue(ok_v1["acp_ok"])
            self.assertEqual(ok_v1["version"], "1.19.6")

        with patch.object(deploy.subprocess, "check_output", return_value="2.7.0\n"), \
             patch.object(deploy.subprocess, "run", return_value=_Done()):
            bad_v2 = deploy._check_opencode(str(fake_v1))
            self.assertFalse(bad_v2["ok"])
            self.assertTrue(bad_v2["acp_ok"])

    def test_linux_scripts_syntax_lf_security_and_pinned_sources(self):
        install_sh = ROOT / "install.sh"
        server_sh = ROOT / "deploy" / "install-server.sh"
        self.assertTrue(install_sh.is_file())
        self.assertTrue(server_sh.is_file())

        for p in (install_sh, server_sh):
            raw = p.read_bytes()
            self.assertNotIn(b"\r\n", raw, f"{p.name} must use LF line endings")

        install_text = install_sh.read_text(encoding="utf-8")
        server_text = server_sh.read_text(encoding="utf-8")

        # Never execute piped remote shell commands in executable lines
        for name, text in (("install.sh", install_text), ("install-server.sh", server_text)):
            in_heredoc = False
            for line in text.splitlines():
                stripped = line.strip()
                if stripped.startswith("cat <<"):
                    in_heredoc = True
                    continue
                if in_heredoc:
                    if stripped == "EOF":
                        in_heredoc = False
                    continue
                if stripped.startswith("#"):
                    continue
                self.assertNotIn("| bash", stripped, f"{name} must not pipe to bash: {stripped}")
                self.assertNotIn("| sh", stripped, f"{name} must not pipe to sh: {stripped}")
                self.assertNotIn("npm install -g", stripped, f"{name} must not run global npm install")

        # Verify pinned official versions and 64-char SHA-256 digests
        self.assertIn('PINNED_PYTHON_VERSION="3.12.16"', server_text)
        self.assertIn('PINNED_NODE_VERSION="v24.24.0"', server_text)
        self.assertIn('PINNED_OPENCODE_VERSION="v1.19.6"', server_text)
        self.assertIn("anomalyco/opencode/releases/download/", server_text)
        self.assertIn("nodejs.org/dist/", server_text)
        self.assertIn("astral-sh/python-build-standalone/releases/download/", server_text)
        sha_matches = re.findall(r'expected_sha="([0-9a-f]{64})"', server_text)
        self.assertGreaterEqual(len(sha_matches), 12, "Expected pinned SHA-256 for all Python/Node/OpenCode Linux targets")

        # Verify systemd service isolation, writable HOME/XDG, PATH, and no forced Tailscale/API key
        self.assertIn('Environment="HOME=$DATA_DIR"', server_text)
        self.assertIn('Environment="XDG_CONFIG_HOME=$DATA_DIR/.config"', server_text)
        self.assertIn('Environment="PATH=$SERVICE_PATH"', server_text)
        self.assertIn("run_as_service_user", server_text)
        self.assertIn("models.ts", server_text)
        self.assertNotIn("tailscale.com/install.sh", server_text)
        self.assertNotIn("read -p", server_text)

        bash_exe = _find_git_bash()
        if bash_exe:
            for p in (install_sh, server_sh):
                proc = subprocess.run(
                    [bash_exe, "-n", _posix_path(bash_exe, p)],
                    capture_output=True, text=True, timeout=15,
                )
                self.assertEqual(proc.returncode, 0, f"bash -n failed for {p.name}: {proc.stderr}")

    def test_isolated_bash_one_command_install_upgrade_rollback_and_live_health(self):
        bash_exe = _find_git_bash()
        node_exe = shutil.which("node")
        if not bash_exe or not node_exe:
            self.skipTest("Requires bash and node 24+ for isolated shell execution test")

        # Build clean source tarball simulating GitHub repo tarball (no Release needed)
        tarball = self.tmp / "github-main.tar.gz"
        deploy.package_clean_source(ROOT, tarball, version="1.7.0")
        tarball_posix = _posix_path(bash_exe, tarball)

        # Standalone copy of ONLY install.sh outside repo
        standalone_dir = self.tmp / "standalone"
        standalone_dir.mkdir()
        standalone_install = standalone_dir / "install.sh"
        shutil.copy2(ROOT / "install.sh", standalone_install)

        # Mock bin directory with fake curl (serving local tarball) + mock opencode 1.19.6 (ACP-compatible)
        mock_bin = self.tmp / "mock_bin"
        mock_bin.mkdir()
        mock_curl = mock_bin / "curl"
        mock_curl.write_text(
            "#!/usr/bin/env bash\n"
            "set -euo pipefail\n"
            "out=\"\"\n"
            "url=\"\"\n"
            "while [[ $# -gt 0 ]]; do\n"
            "  case \"$1\" in\n"
            "    -o) out=\"$2\"; shift 2 ;;\n"
            "    -H|--proto|--tlsv1.2|--retry|--connect-timeout|--max-time)\n"
            "      if [[ \"$1\" == \"--tlsv1.2\" ]]; then shift; else shift 2; fi ;;\n"
            "    -*) shift ;;\n"
            "    *) url=\"$1\"; shift ;;\n"
            "  esac\n"
            "done\n"
            "case \"$url\" in\n"
            "  https://api.github.com/repos/artist123487654/Rovin/tarball/main|https://codeload.github.com/artist123487654/Rovin/tar.gz/main)\n"
            f"    cp \"{tarball_posix}\" \"$out\"\n"
            "    exit 0 ;;\n"
            "  https://github.com/anomalyco/opencode/releases/download/*)\n"
            "    printf 'tampered-bytes' > \"$out\"\n"
            "    exit 0 ;;\n"
            "  *)\n"
            "    echo \"unexpected mock curl url: $url\" >&2; exit 22 ;;\n"
            "esac\n",
            encoding="utf-8",
            newline="\n",
        )
        mock_curl.chmod(0o755)

        mock_opencode = mock_bin / "opencode"
        mock_opencode.write_text(
            "#!/usr/bin/env bash\n"
            "if [[ \"${1:-}\" == \"--version\" ]]; then echo '1.19.6'; exit 0; fi\n"
            "if [[ \"${1:-}\" == \"acp\" && \"${2:-}\" == \"--help\" ]]; then echo 'opencode acp'; exit 0; fi\n"
            "exit 0\n",
            encoding="utf-8",
            newline="\n",
        )
        mock_opencode.chmod(0o755)
        if os.name == "nt":
            # On Windows, Node's resolveLocalAgent looks for .exe/.cmd/.ps1 or extensionless file
            (mock_bin / "opencode.cmd").write_text(
                "@echo off\r\n"
                "if \"%~1\"==\"--version\" (echo 1.19.6& exit /b 0)\r\n"
                "if \"%~1\"==\"acp\" (echo opencode acp& exit /b 0)\r\n"
                "exit /b 0\r\n",
                encoding="utf-8",
            )

        install_dir = self.tmp / "srv" / "app"
        data_dir = self.tmp / "srv" / "data"
        runtime_dir = self.tmp / "srv" / "runtime"
        backup_dir = self.tmp / "srv" / "backups"
        cache_dir = self.tmp / "srv" / "cache"
        bin_dir = self.tmp / "srv" / "bin"

        env = dict(os.environ)
        env["LC_MESSAGES"] = "zh_CN.UTF-8"
        env.pop("ROVIN_CONTENT_LANGUAGE", None)
        env.pop("LC_ALL", None)
        bash_dir = str(Path(bash_exe).parent)
        env["PATH"] = os.pathsep.join([str(mock_bin), bash_dir, env.get("PATH", "")])
        env["HOME"] = str(self.tmp / "fake_home")
        (self.tmp / "fake_home").mkdir(exist_ok=True)

        common_args = [
            "--user",
            "--install-dir", _posix_path(bash_exe, install_dir),
            "--data-dir", _posix_path(bash_exe, data_dir),
            "--runtime-dir", _posix_path(bash_exe, runtime_dir),
            "--backup-dir", _posix_path(bash_exe, backup_dir),
            "--cache-dir", _posix_path(bash_exe, cache_dir),
            "--bin-dir", _posix_path(bash_exe, bin_dir),
            "--python", _posix_path(bash_exe, Path(sys.executable)),
            "--node", _posix_path(bash_exe, Path(node_exe)),
            "--opencode", _posix_path(bash_exe, mock_opencode),
        ]

        # 1. Clean one-command install via standalone install.sh (piped via stdin, simulating curl | bash!)
        script_bytes = standalone_install.read_bytes()
        proc1 = subprocess.run(
            [bash_exe, "-s", "--", *common_args],
            input=script_bytes,
            env=env,
            capture_output=True,
            timeout=90,
        )
        out1 = (proc1.stdout + proc1.stderr).decode("utf-8", errors="replace")
        self.assertEqual(proc1.returncode, 0, f"First install failed:\n{out1}")
        self.assertTrue((install_dir / "yourradar.py").is_file())
        self.assertTrue((data_dir / "radar.db").is_file())
        self.assertTrue((data_dir / ".env").is_file())
        self.assertTrue((bin_dir / "yourradar-pair").is_file())
        self.assertTrue((bin_dir / "rovin-host").is_file())
        self.assertIn("服务账号运行环境验证通过", out1)

        env_before = (data_dir / ".env").read_text(encoding="utf-8")
        tok_match = re.search(r"^YOURRADAR_TOKEN=(.+)$", env_before, re.M)
        self.assertIsNotNone(tok_match)
        token = tok_match.group(1).strip()

        # Wrapper must load token via YOURRADAR_TOKEN_FILE (.env), never embed raw secret, and omit --tailscale by default
        rovin_host_text = (bin_dir / "rovin-host").read_text(encoding="utf-8")
        pair_text = (bin_dir / "yourradar-pair").read_text(encoding="utf-8")
        self.assertIn("YOURRADAR_TOKEN_FILE=", rovin_host_text)
        self.assertIn("YOURRADAR_TOKEN_FILE=", pair_text)
        self.assertNotIn(token, rovin_host_text)
        self.assertNotIn(token, pair_text)
        self.assertNotIn("--tailscale", rovin_host_text)

        # Write user data to confirm idempotent re-run preserves it
        me_path = data_dir / "workspace" / "docs" / "ME.md"
        me_path.write_text("# User Custom Profile\n", encoding="utf-8")

        # 2. Idempotent re-run of install.sh preserves token & user data, creates backup & .previous
        env["LC_MESSAGES"] = "en_US.UTF-8"
        proc2 = subprocess.run(
            [bash_exe, _posix_path(bash_exe, standalone_install), *common_args],
            env=env,
            capture_output=True,
            timeout=90,
        )
        out2 = (proc2.stdout + proc2.stderr).decode("utf-8", errors="replace")
        self.assertEqual(proc2.returncode, 0, f"Second (idempotent) install failed:\n{out2}")
        self.assertIn("Service account checks passed", out2)
        self.assertNotIn("服务账号运行环境验证通过", out2)
        self.assertEqual(json.loads((data_dir / "LANGUAGE.json").read_text("utf-8"))["contentLanguage"], "zh")
        self.assertTrue((install_dir / "core/templates/en/docs/ME.md").is_file())
        self.assertEqual((data_dir / ".env").read_text(encoding="utf-8"), env_before)
        self.assertEqual(me_path.read_text(encoding="utf-8"), "# User Custom Profile\n")
        self.assertTrue((install_dir.parent / f"{install_dir.name}.previous").is_dir())
        self.assertTrue(list(backup_dir.glob("rovin-pre-upgrade-*.tar.gz")))

        # 3. Rollback succeeds and preserves user data (invoke script outside install_dir so Windows does not lock it)
        proc_rb = subprocess.run(
            [bash_exe, _posix_path(bash_exe, ROOT / "deploy" / "install-server.sh"), "rollback", *common_args],
            env=env,
            capture_output=True,
            timeout=60,
        )
        out_rb = (proc_rb.stdout + proc_rb.stderr).decode("utf-8", errors="replace")
        self.assertEqual(proc_rb.returncode, 0, f"Rollback failed:\n{out_rb}")
        self.assertEqual(me_path.read_text(encoding="utf-8"), "# User Custom Profile\n")

        # 4. Tampered runtime tarball must be rejected by SHA-256 verification before extraction
        tamper_env = dict(env)
        tamper_env["LC_MESSAGES"] = "zh_CN.UTF-8"
        tamper_env["ROVIN_FORCE_OS"] = "Linux"
        tamper_env["ROVIN_FORCE_ARCH"] = "x64"
        tamper_env["ROVIN_FORCE_LIBC"] = "gnu"
        tamper_env["ROVIN_FORCE_AVX2"] = "1"
        tamper_rt = self.tmp / "tamper_rt"
        # Force isolated OpenCode download even when host PATH already provides a valid opencode
        clean_path_parts = [
            p for p in env["PATH"].split(os.pathsep)
            if p
            and Path(p).resolve() != mock_bin.resolve()
            and "opencode" not in p.lower()
            and not (Path(p) / "opencode").is_file()
            and not (Path(p) / "opencode.cmd").is_file()
        ]
        curl_only_bin = self.tmp / "curl_only_bin"
        curl_only_bin.mkdir()
        shutil.copy2(mock_curl, curl_only_bin / "curl")
        tamper_env["PATH"] = str(curl_only_bin) + os.pathsep + os.pathsep.join(clean_path_parts)
        proc_tamper = subprocess.run(
            [
                bash_exe,
                _posix_path(bash_exe, ROOT / "deploy" / "install-server.sh"),
                "install",
                "--user",
                "--source", _posix_path(bash_exe, ROOT),
                "--install-dir", _posix_path(bash_exe, self.tmp / "t_app"),
                "--data-dir", _posix_path(bash_exe, self.tmp / "t_data"),
                "--runtime-dir", _posix_path(bash_exe, tamper_rt),
                "--cache-dir", _posix_path(bash_exe, self.tmp / "t_cache"),
                "--python", _posix_path(bash_exe, Path(sys.executable)),
                "--node", _posix_path(bash_exe, Path(node_exe)),
                "--opencode", _posix_path(bash_exe, self.tmp / "nonexistent-opencode"),
            ],
            env=tamper_env,
            capture_output=True,
            timeout=60,
        )
        out_tamper = (proc_tamper.stdout + proc_tamper.stderr).decode("utf-8", errors="replace")
        self.assertNotEqual(proc_tamper.returncode, 0, f"Tampered runtime must fail:\n{out_tamper}")
        self.assertIn("SHA-256 校验失败", out_tamper)
        self.assertFalse((tamper_rt / "opencode").exists())

        # 5. Live startup & restart via rovin-host wrapper WITHOUT manually exporting YOURRADAR_TOKEN
        def _free_port() -> int:
            with socket.socket() as s:
                s.bind(("127.0.0.1", 0))
                return s.getsockname()[1]

        def _stop_proc(proc: subprocess.Popen) -> None:
            try:
                if os.name == "nt":
                    subprocess.run(
                        ["taskkill", "/F", "/T", "/PID", str(proc.pid)],
                        capture_output=True, timeout=10,
                    )
                else:
                    os.killpg(proc.pid, signal.SIGTERM)
                proc.wait(timeout=5)
            except Exception:
                try:
                    proc.kill()
                    proc.wait(timeout=5)
                except Exception:
                    pass
            finally:
                for stream in (proc.stdout, proc.stderr):
                    if stream:
                        stream.close()

        wrapper_env = dict(env)
        for key in ("YOURRADAR_TOKEN", "YOURRADAR_TOKEN_FILE", "YOURRADAR_HOME"):
            wrapper_env.pop(key, None)

        def _launch_wrapper_and_verify(check_agents: bool) -> None:
            port = _free_port()
            popen_kwargs: dict[str, object] = {
                "env": wrapper_env,
                "stdout": subprocess.PIPE,
                "stderr": subprocess.PIPE,
            }
            if os.name != "nt":
                popen_kwargs["start_new_session"] = True
            proc = subprocess.Popen(
                [
                    bash_exe,
                    _posix_path(bash_exe, bin_dir / "rovin-host"),
                    "--port", str(port),
                    "--no-collect",
                ],
                **popen_kwargs,
            )
            try:
                mobile_ok = False
                for _ in range(35):
                    try:
                        req = urllib.request.Request(
                            f"http://127.0.0.1:{port}/v1/mobile",
                            headers={"Authorization": f"Bearer {token}"},
                        )
                        with urllib.request.urlopen(req, timeout=2) as r:
                            if r.status == 200:
                                payload = json.loads(r.read().decode("utf-8"))
                                self.assertIsInstance(payload, dict)
                                mobile_ok = True
                                break
                    except Exception:
                        time.sleep(0.3)
                self.assertTrue(mobile_ok, "rovin-host wrapper failed /v1/mobile auth with .env token")

                # Wrong token must be rejected
                bad_req = urllib.request.Request(
                    f"http://127.0.0.1:{port}/v1/mobile",
                    headers={"Authorization": "Bearer wrong-token"},
                )
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(bad_req, timeout=2)
                self.assertIn(ctx.exception.code, (401, 403))

                if check_agents:
                    # Verify /v1/control/agents runs Node 24+ models.ts detect and finds opencode
                    ctrl_req = urllib.request.Request(
                        f"http://127.0.0.1:{port}/v1/control/agents",
                        data=b"{}",
                        method="POST",
                        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
                    )
                    with urllib.request.urlopen(ctrl_req, timeout=12) as r:
                        self.assertEqual(r.status, 200)
                        agents_data = json.loads(r.read().decode("utf-8"))
                        self.assertTrue(agents_data.get("installed", {}).get("opencode"), agents_data)
            finally:
                _stop_proc(proc)

        # First run and restart both inherit the exact same token from .env automatically
        _launch_wrapper_and_verify(check_agents=True)
        _launch_wrapper_and_verify(check_agents=False)

        # 6. Verify --tailscale writes --tailscale into rovin-host wrapper without bringing Tailscale online
        proc_ts = subprocess.run(
            [
                bash_exe,
                _posix_path(bash_exe, ROOT / "deploy" / "install-server.sh"),
                "install",
                "--tailscale",
                "--source", _posix_path(bash_exe, ROOT),
                *common_args,
            ],
            env=env,
            capture_output=True,
            timeout=90,
        )
        out_ts = (proc_ts.stdout + proc_ts.stderr).decode("utf-8", errors="replace")
        self.assertEqual(proc_ts.returncode, 0, f"Install with --tailscale failed:\n{out_ts}")
        ts_wrapper = (bin_dir / "rovin-host").read_text(encoding="utf-8")
        self.assertIn(" --tailscale", ts_wrapper)
        self.assertIn("YOURRADAR_TOKEN_FILE=", ts_wrapper)
        self.assertNotIn(token, ts_wrapper)


if __name__ == "__main__":
    unittest.main()
