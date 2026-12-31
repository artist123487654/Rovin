"""Offline isolated tests for Rovin clean install, upgrade, backup/restore, and release security."""
from __future__ import annotations

import io
import json
import os
import shutil
import socket
import sqlite3
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
import urllib.error
import zipfile
from contextlib import closing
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


def _populate_user_data(data_dir: Path) -> None:
    """Write representative user files + WAL SQLite rows into an initialized .yourradar dir."""
    (data_dir / "workspace" / "docs" / "ME.md").write_text("# My Profile\nKeep me intact.\n", encoding="utf-8")
    workdesk = data_dir / "workspace" / "docs" / "workdesk"
    workdesk.mkdir(parents=True, exist_ok=True)
    (workdesk / "research.md").write_text("Important user notes", encoding="utf-8")
    (data_dir / "screening-profile.md").write_text("Focus on local-first tools", encoding="utf-8")
    (data_dir / "connection.json").write_text(
        json.dumps({"engine": "opencode", "endpoint": "https://api.example.com/v1", "triage": "m1", "agent": "m2"}),
        encoding="utf-8",
    )
    (data_dir / "TRIAGE_CONFIG.json").write_text(
        json.dumps({"fetch_interval_minutes": 45, "analysis_interval_hours": 6, "keep_days": 120}),
        encoding="utf-8",
    )
    with closing(sqlite3.connect(data_dir / "radar.db")) as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("CREATE TABLE IF NOT EXISTS user_marker(id INTEGER PRIMARY KEY, val TEXT)")
        db.execute("INSERT INTO user_marker(val) VALUES ('preserved-radar-row')")
        db.commit()
    with closing(sqlite3.connect(data_dir / "runtime.db")) as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("CREATE TABLE IF NOT EXISTS turns(id INTEGER PRIMARY KEY, prompt TEXT)")
        db.execute("INSERT INTO turns(prompt) VALUES ('preserved-runtime-turn')")
        db.commit()


def _assert_user_data_intact(tc: unittest.TestCase, data_dir: Path) -> None:
    tc.assertEqual(
        (data_dir / "workspace" / "docs" / "ME.md").read_text(encoding="utf-8"),
        "# My Profile\nKeep me intact.\n",
    )
    tc.assertEqual(
        (data_dir / "workspace" / "docs" / "workdesk" / "research.md").read_text(encoding="utf-8"),
        "Important user notes",
    )
    tc.assertEqual(
        (data_dir / "screening-profile.md").read_text(encoding="utf-8"),
        "Focus on local-first tools",
    )
    cfg = json.loads((data_dir / "TRIAGE_CONFIG.json").read_text(encoding="utf-8"))
    tc.assertEqual(cfg["fetch_interval_minutes"], 45)
    tc.assertEqual(cfg["keep_days"], 120)
    with closing(sqlite3.connect(data_dir / "radar.db")) as db:
        rows = db.execute("SELECT val FROM user_marker").fetchall()
        tc.assertEqual(rows, [("preserved-radar-row",)])
        tc.assertEqual(db.execute("PRAGMA integrity_check").fetchone()[0], "ok")
    with closing(sqlite3.connect(data_dir / "runtime.db")) as db:
        rows = db.execute("SELECT prompt FROM turns").fetchall()
        tc.assertEqual(rows, [("preserved-runtime-turn",)])
        tc.assertEqual(db.execute("PRAGMA integrity_check").fetchone()[0], "ok")


class TestDeploy(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="rovin-deploy-test-")
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

    def test_prereq_check_passes_in_server_mode(self):
        res = deploy.check_prereqs(mode="server", python_exe=sys.executable)
        self.assertTrue(res["ok"], res)
        self.assertTrue(res["python"]["fts5"])

    def test_path_isolation_rejects_overlap_and_nesting(self):
        a = self.tmp / "app"
        with self.assertRaises(deploy.DeployError):
            deploy.validate_path_isolation(a, a)
        with self.assertRaises(deploy.DeployError):
            deploy.validate_path_isolation(a, a / ".yourradar")
        with self.assertRaises(deploy.DeployError):
            deploy.validate_path_isolation(a / "nested", a)
        with self.assertRaises(deploy.DeployError):
            deploy.validate_path_isolation(a, self.tmp / "data", source_dir=a)
        # Disjoint paths succeed
        deploy.validate_path_isolation(a, self.tmp / "data", source_dir=self.tmp / "src")

    def test_download_redirect_does_not_forward_api_auth(self):
        req = deploy.urllib.request.Request(
            "https://api.github.com/repos/example/repo/tarball/main",
            headers={"Authorization": "Bearer test-fixture"},
        )
        redirected = deploy._StrictGitHubRedirect().redirect_request(
            req, None, 302, "", {}, "https://codeload.github.com/example/repo/tar.gz/main"
        )
        self.assertFalse(redirected.has_header("Authorization"))
        self.assertTrue(req.has_header("Authorization"))

    def test_package_clean_source_excludes_repo_junk_and_secrets(self):
        fake_src = self.tmp / "dirty-src"
        # Seed minimal clean copy from real repo, then inject dirty files.
        deploy._copy_clean_tree(ROOT, fake_src, mode="package")
        (fake_src / ".git").mkdir()
        (fake_src / ".git" / "config").write_text("secret", encoding="utf-8")
        (fake_src / ".yourradar").mkdir()
        (fake_src / ".yourradar" / "radar.db").write_text("db", encoding="utf-8")
        for name in ("signing.JKS", "release.keystore", "password.dpapi", "key.properties", "connection.json"):
            (fake_src / "core" / name).write_text("sensitive fixture", encoding="utf-8")
        (fake_src / ".env").write_text("YOURRADAR_TOKEN=leak", encoding="utf-8")
        (fake_src / "core" / "__pycache__").mkdir(parents=True)
        (fake_src / "core" / "__pycache__" / "x.pyc").write_bytes(b"pyc")
        (fake_src / "client" / "desktop" / "node_modules" / "pkg").mkdir(parents=True)
        (fake_src / "client" / "desktop" / "node_modules" / "pkg" / "index.js").write_text("x", encoding="utf-8")
        (fake_src / "client" / "desktop" / "dist").mkdir(parents=True)
        (fake_src / "client" / "desktop" / "dist" / "index.html").write_text("built", encoding="utf-8")
        (fake_src / "client" / "mobile").mkdir(parents=True)
        (fake_src / "client" / "mobile" / "pubspec.yaml").write_text("mobile", encoding="utf-8")
        (fake_src / "preview").mkdir()
        (fake_src / "preview" / "home.png").write_bytes(b"png")
        (fake_src / "tests").mkdir()
        (fake_src / "tests" / "test_x.py").write_text("x", encoding="utf-8")
        (fake_src / "client" / "desktop" / "update.test.cjs").write_text("test", encoding="utf-8")

        out_tar = self.tmp / "rovin-1.7.0.tar.gz"
        res = deploy.package_clean_source(fake_src, out_tar, version="1.7.0")
        self.assertTrue(out_tar.is_file())
        self.assertTrue((self.tmp / "rovin-1.7.0.tar.gz.sha256").is_file())
        self.assertEqual(res["sha256"], deploy.sha256_file(out_tar))

        with tarfile.open(out_tar, "r:gz") as tf:
            names = tf.getnames()
        for entry in ("rovin.py", "yourradar.py", "Rovin.cmd", "start.cmd"):
            self.assertIn(f"rovin-1.7.0/{entry}", names)
        self.assertIn("rovin-1.7.0/client/desktop/package.json", names)
        self.assertIn("rovin-1.7.0/deploy/rovin_deploy.py", names)
        for forbidden in ("signing.JKS", "release.keystore", "password.dpapi", "key.properties", "connection.json", "/.git/", "/.yourradar/", "/.env", "__pycache__", "node_modules", "/dist/", "client/mobile", "preview/", "tests/", "update.test.cjs"):
            self.assertFalse(any(forbidden in n for n in names), f"Found forbidden entry {forbidden} in package")

    def test_extract_archive_safe_blocks_traversal_and_symlinks(self):
        bad_tar = self.tmp / "evil.tar.gz"
        with tarfile.open(bad_tar, "w:gz") as tf:
            info = tarfile.TarInfo("../escape.txt")
            info.size = 4
            tf.addfile(info, io.BytesIO(b"evil"))
        with self.assertRaises(deploy.DeployError):
            deploy.extract_archive_safe(bad_tar, self.tmp / "out1")

        sym_tar = self.tmp / "sym.tar.gz"
        with tarfile.open(sym_tar, "w:gz") as tf:
            info = tarfile.TarInfo("rovin/link")
            info.type = tarfile.SYMTYPE
            info.linkname = "/etc/passwd"
            tf.addfile(info)
        with self.assertRaises(deploy.DeployError):
            deploy.extract_archive_safe(sym_tar, self.tmp / "out2")

        bad_zip = self.tmp / "evil.zip"
        with zipfile.ZipFile(bad_zip, "w") as zf:
            zf.writestr("../../pwn.txt", "evil")
        with self.assertRaises(deploy.DeployError):
            deploy.extract_archive_safe(bad_zip, self.tmp / "out3")

    def test_clean_install_upgrade_preserves_data_and_supports_rollback(self):
        # Build v1 and v2 clean packages
        src_v1 = self.tmp / "src_v1"
        src_v2 = self.tmp / "src_v2"
        deploy._copy_clean_tree(ROOT, src_v1, mode="package")
        deploy._copy_clean_tree(ROOT, src_v2, mode="package")
        # Mark v1 and v2 desktop package.json versions + add a harmless marker file in v2
        for d, ver in ((src_v1, "1.6.1"), (src_v2, "1.6.2")):
            pkg = d / "client" / "desktop" / "package.json"
            data = json.loads(pkg.read_text(encoding="utf-8"))
            data["version"] = ver
            pkg.write_text(json.dumps(data), encoding="utf-8")
        (src_v2 / "core" / "_release_marker.py").write_text("RELEASE_TAG = '1.6.2'\n", encoding="utf-8")

        pkg_v1 = self.tmp / "rovin-1.6.1.tar.gz"
        pkg_v2 = self.tmp / "rovin-1.6.2.tar.gz"
        info_v1 = deploy.package_clean_source(src_v1, pkg_v1, version="1.6.1")
        info_v2 = deploy.package_clean_source(src_v2, pkg_v2, version="1.6.2")

        install_dir = self.tmp / "opt" / "rovin"
        data_dir = self.tmp / "var" / ".yourradar"
        backup_dir = self.tmp / "backups"

        # 1. Clean install from v1 archive with SHA-256 verification
        r1 = deploy.install_or_upgrade(
            action="install",
            install_dir=install_dir,
            data_dir=data_dir,
            mode="server",
            archive_path=pkg_v1,
            expected_sha256=info_v1["sha256_file"],
            backup_dir=backup_dir,
            python_exe=sys.executable,
        )
        self.assertTrue(r1["ok"])
        self.assertEqual(r1["version"], "1.6.1")
        self.assertFalse((install_dir / "client").exists(), "server mode must not install client/")
        self.assertTrue((data_dir / "radar.db").is_file())
        self.assertTrue((data_dir / "workspace" / "docs" / "ME.md").is_file())

        # Populate user data in .yourradar
        _populate_user_data(data_dir)

        # 2. Tampered checksum must fail before touching install_dir
        with self.assertRaises(deploy.DeployError):
            deploy.install_or_upgrade(
                action="upgrade",
                install_dir=install_dir,
                data_dir=data_dir,
                mode="server",
                archive_path=pkg_v2,
                expected_sha256="0" * 64,
                backup_dir=backup_dir,
                python_exe=sys.executable,
            )

        # 3. Safe upgrade to v2
        r2 = deploy.install_or_upgrade(
            action="upgrade",
            install_dir=install_dir,
            data_dir=data_dir,
            mode="server",
            archive_path=pkg_v2,
            expected_sha256=info_v2["sha256"],
            backup_dir=backup_dir,
            python_exe=sys.executable,
        )
        self.assertTrue(r2["ok"])
        self.assertEqual(r2["action"], "upgrade")
        self.assertEqual(r2["version"], "1.6.2")
        self.assertTrue((install_dir / "core" / "_release_marker.py").is_file())
        self.assertIsNotNone(r2["backup"])
        self.assertTrue(Path(r2["backup"]["backup"]).is_file())
        self.assertTrue(Path(r2["previous_dir"]).is_dir())
        _assert_user_data_intact(self, data_dir)

        # Check workspace/bin/radar shim points to install_dir
        shim = data_dir / "workspace" / "bin" / ("radar.cmd" if os.name == "nt" else "radar")
        self.assertIn(str(install_dir / "rovin.py"), shim.read_text(encoding="utf-8"))

        # 4. Rollback to v1
        rb = deploy.rollback_install(install_dir, data_dir, python_exe=sys.executable)
        self.assertEqual(rb["restored_version"], "1.6.1")
        self.assertFalse((install_dir / "core" / "_release_marker.py").exists())
        _assert_user_data_intact(self, data_dir)

    def test_failed_upgrade_leaves_previous_install_and_data_untouched(self):
        install_dir = self.tmp / "app"
        data_dir = self.tmp / "data"
        deploy.install_or_upgrade(
            action="install",
            install_dir=install_dir,
            data_dir=data_dir,
            mode="server",
            source_dir=ROOT,
            python_exe=sys.executable,
        )
        _populate_user_data(data_dir)

        # Broken source (syntax error in rovin.py) must fail during staging smoke check
        broken_src = self.tmp / "broken"
        deploy._copy_clean_tree(ROOT, broken_src, mode="server")
        (broken_src / "rovin.py").write_text("def broken(:\n", encoding="utf-8")
        with self.assertRaises(deploy.DeployError):
            deploy.install_or_upgrade(
                action="upgrade",
                install_dir=install_dir,
                data_dir=data_dir,
                mode="server",
                source_dir=broken_src,
                python_exe=sys.executable,
            )
        self.assertTrue((install_dir / "rovin.py").is_file())
        self.assertNotIn("def broken(:", (install_dir / "rovin.py").read_text(encoding="utf-8"))
        _assert_user_data_intact(self, data_dir)

        # Post-swap init failure must automatically restore previous install_dir
        with patch.object(deploy, "_run_host_init", side_effect=deploy.DeployError("simulated init crash")):
            with self.assertRaises(deploy.DeployError):
                deploy.install_or_upgrade(
                    action="upgrade",
                    install_dir=install_dir,
                    data_dir=data_dir,
                    mode="server",
                    source_dir=ROOT,
                    python_exe=sys.executable,
                )
        self.assertTrue((install_dir / "rovin.py").is_file())
        _assert_user_data_intact(self, data_dir)

    def test_backup_and_restore_roundtrip_and_tamper_rejection(self):
        install_dir = self.tmp / "app"
        data_dir = self.tmp / "data"
        deploy.install_or_upgrade(
            action="install",
            install_dir=install_dir,
            data_dir=data_dir,
            mode="server",
            source_dir=ROOT,
            python_exe=sys.executable,
        )
        _populate_user_data(data_dir)

        bk_file = self.tmp / "snapshot.tar.gz"
        bk_res = deploy.backup_data_dir(data_dir, bk_file)
        self.assertTrue(bk_file.is_file())
        with tarfile.open(bk_file, "r:gz") as tf:
            names = tf.getnames()
        self.assertIn("radar.db", names)
        self.assertIn("runtime.db", names)
        self.assertIn(deploy.BACKUP_MANIFEST_FILE, names)
        self.assertFalse(any(n.endswith(("-wal", "-shm", "-journal")) for n in names))

        # Mutate live data directory
        (data_dir / "workspace" / "docs" / "ME.md").write_text("CORRUPTED", encoding="utf-8")
        with closing(sqlite3.connect(data_dir / "radar.db")) as db:
            db.execute("DELETE FROM user_marker")
            db.commit()

        # Restore without --force refuses non-empty target
        with self.assertRaises(deploy.DeployError):
            deploy.restore_data_dir(bk_file, data_dir, force=False)

        # Restore with --force restores exact snapshot and saves .pre-restore-*
        rs = deploy.restore_data_dir(bk_file, data_dir, force=True, expected_sha256=bk_res["sha256_file"])
        self.assertIsNotNone(rs["previous_copy"])
        self.assertTrue(Path(rs["previous_copy"]).is_dir())
        self.assertFalse((data_dir / deploy.BACKUP_MANIFEST_FILE).exists())
        _assert_user_data_intact(self, data_dir)

        # Tampering with a file inside backup must be rejected by manifest SHA-256 verification
        tampered = self.tmp / "tampered.tar.gz"
        extract_dir = self.tmp / "tamper_work"
        deploy.extract_archive_safe(bk_file, extract_dir)
        (extract_dir / "screening-profile.md").write_text("tampered", encoding="utf-8")
        with tarfile.open(tampered, "w:gz") as tf:
            for p in extract_dir.rglob("*"):
                if p.is_file():
                    tf.add(p, arcname=p.relative_to(extract_dir).as_posix())
        with self.assertRaises(deploy.DeployError):
            deploy.restore_data_dir(tampered, self.tmp / "restore_target", force=True)

    def test_rate_limited_official_beta_requires_checksum_and_opt_in(self):
        import hashlib

        body = b"fixture"
        name = "Rovin-0.1.1-beta-linux.tar.gz"
        url = f"https://github.com/artist123487654/Rovin/releases/download/v0.1.1-beta/{name}"
        digest = hashlib.sha256(body).hexdigest()

        def limited(req, **kwargs):
            if req.full_url.startswith("https://api.github.com/"):
                raise urllib.error.HTTPError(req.full_url, 403, "rate limited", {}, None)
            self.assertIsNone(req.get_header("Authorization"))
            if req.full_url == url + ".sha256":
                return _FakeHTTPResponse(f"{digest}  {name}".encode())
            self.assertEqual(req.full_url, url)
            return _FakeHTTPResponse(body)

        with patch.object(deploy, "_urlopen", side_effect=limited), patch.dict(os.environ, GH_TOKEN="fixture"):
            opts = dict(version="v0.1.1-beta", cache_dir=self.tmp / "limited")
            with self.assertRaises(deploy.DeployError):
                deploy.fetch_github_release(**opts)
            fetched = deploy.fetch_github_release(**opts, allow_prerelease=True)
            self.assertTrue(fetched["verified_checksum"])
            self.assertEqual(fetched["archive"].read_bytes(), body)
            digest = "f" * 64
            with self.assertRaises(deploy.DeployError):
                deploy.fetch_github_release(**opts, allow_prerelease=True)

    def test_pinned_github_release_download_checksum_and_cache_reuse(self):
        self.assertEqual(deploy.DEFAULT_GITHUB_REPO, "artist123487654/Rovin")
        # Build a clean zip archive simulating a GitHub Release asset for artist123487654/Rovin v1.7.0
        rel_zip = self.tmp / "rovin-v1.7.0.zip"
        rel_files = deploy._iter_clean_files(ROOT, mode="package")
        with zipfile.ZipFile(rel_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for rel in rel_files:
                zf.write(ROOT / rel, arcname=f"Rovin-v1.7.0/{rel.as_posix()}")
        zip_bytes = rel_zip.read_bytes()
        zip_sha = deploy.sha256_file(rel_zip)

        api_url = "https://api.github.com/repos/artist123487654/Rovin/releases/tags/v1.7.0"
        asset_url = "https://github.com/artist123487654/Rovin/releases/download/v1.7.0/rovin-v1.7.0.zip"
        sha_url = asset_url + ".sha256"

        release_payload = json.dumps({
            "tag_name": "v1.7.0",
            "draft": False,
            "prerelease": False,
            "assets": [
                {"name": "rovin-v1.7.0.zip", "browser_download_url": asset_url},
                {"name": "rovin-v1.7.0.zip.sha256", "browser_download_url": sha_url},
            ],
        }).encode("utf-8")

        calls: list[str] = []

        def fake_open(req, timeout=30):
            deploy._validate_github_url(req.full_url)
            calls.append(req.full_url)
            if req.full_url == api_url:
                return _FakeHTTPResponse(release_payload)
            if req.full_url == sha_url:
                return _FakeHTTPResponse(f"{zip_sha}  rovin-v1.7.0.zip\n".encode("utf-8"))
            if req.full_url == asset_url:
                return _FakeHTTPResponse(zip_bytes)
            if req.full_url.endswith("/releases/tags/rovin-v1.7.0"):
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", {}, None)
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
                version="v1.7.0",
                cache_dir=cache_dir,
                python_exe=sys.executable,
            )
            self.assertEqual(r1["version"], "v1.7.0")
            self.assertEqual(r1["origin"]["repo"], "artist123487654/Rovin")
            self.assertFalse(r1["origin"]["reused_cache"])
            self.assertTrue(r1["origin"]["verified_checksum"])
            self.assertEqual(calls.count(asset_url), 1)

            # Compatible rovin-v1.7.0 tag falls back to v1.7.0 and reuses verified cache!
            r2 = deploy.install_or_upgrade(
                action="upgrade",
                install_dir=install_dir,
                data_dir=data_dir,
                mode="server",
                version="rovin-v1.7.0",
                cache_dir=cache_dir,
                python_exe=sys.executable,
            )
            self.assertEqual(r2["version"], "v1.7.0")
            self.assertTrue(r2["origin"]["reused_cache"])
            self.assertEqual(calls.count(asset_url), 1)

        # Also test reverse fallback: asking for v1.7.0 when release is tagged rovin-v1.7.0
        rovin_tag_payload = json.dumps({
            "tag_name": "rovin-v1.7.0",
            "draft": False,
            "prerelease": False,
            "assets": [
                {"name": "rovin-v1.7.0.zip", "browser_download_url": asset_url},
                {"name": "rovin-v1.7.0.zip.sha256", "browser_download_url": sha_url},
            ],
        }).encode("utf-8")

        def fake_rovin_tag(req, timeout=30):
            if req.full_url.endswith("/releases/tags/v1.7.0"):
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", {}, None)
            if req.full_url.endswith("/releases/tags/rovin-v1.7.0"):
                return _FakeHTTPResponse(rovin_tag_payload)
            if req.full_url == sha_url:
                return _FakeHTTPResponse(f"{zip_sha}  rovin-v1.7.0.zip\n".encode("utf-8"))
            if req.full_url == asset_url:
                return _FakeHTTPResponse(zip_bytes)
            raise AssertionError(f"Unexpected URL: {req.full_url}")

        with patch.object(deploy, "_urlopen", side_effect=fake_rovin_tag):
            fetched = deploy.fetch_github_release(version="v1.7.0", cache_dir=self.tmp / "cache2")
            self.assertEqual(fetched["tag"], "rovin-v1.7.0")

        # Reject untrusted hosts & non-HTTPS URLs
        with self.assertRaises(deploy.DeployError):
            deploy._validate_github_url("http://github.com/artist123487654/Rovin")
        with self.assertRaises(deploy.DeployError):
            deploy._validate_github_url("https://evil.example/install.sh")

        # Reject prerelease by default
        pre_payload = json.dumps({"tag_name": "v1.7.0-rc1", "draft": False, "prerelease": True}).encode()
        with patch.object(deploy, "_urlopen", return_value=_FakeHTTPResponse(pre_payload)):
            with self.assertRaises(deploy.DeployError):
                deploy.fetch_github_release(version="v1.7.0-rc1", cache_dir=cache_dir)

    def test_nested_sqlite_wal_backup_and_restore(self):
        data = self.tmp / "nested_data"
        custom_dir = data / "workspace" / "tools" / "custom"
        custom_dir.mkdir(parents=True)
        nested_db = custom_dir / "notes.db"
        c = sqlite3.connect(nested_db)
        try:
            c.execute("PRAGMA journal_mode=WAL")
            c.execute("PRAGMA wal_autocheckpoint=0")
            c.execute("CREATE TABLE notes(v TEXT)")
            c.execute("INSERT INTO notes VALUES ('nested-wal-row')")
            c.commit()
            bk = self.tmp / "nested_bk.tar.gz"
            res = deploy.backup_data_dir(data, bk)
        finally:
            c.close()

        restored = self.tmp / "nested_restored"
        deploy.restore_data_dir(bk, restored, force=True, expected_sha256=res["sha256"])
        with closing(sqlite3.connect(restored / "workspace" / "tools" / "custom" / "notes.db")) as db:
            self.assertEqual(db.execute("SELECT v FROM notes").fetchall(), [("nested-wal-row",)])
            self.assertEqual(db.execute("PRAGMA integrity_check").fetchone()[0], "ok")

    def test_windows_readonly_git_and_locked_rollback_preserve_app(self):
        inst = self.tmp / "app"
        data = self.tmp / "data"
        bk = self.tmp / "backups"
        deploy.install_or_upgrade(
            action="install", install_dir=inst, data_dir=data,
            mode="server", source_dir=ROOT, backup_dir=bk, python_exe=sys.executable,
        )
        # Inject read-only file simulating legacy .git object
        ro_file = inst / ".git" / "objects" / "aa" / "obj1"
        ro_file.parent.mkdir(parents=True)
        ro_file.write_text("git-object", encoding="utf-8")
        os.chmod(ro_file, stat.S_IREAD)

        # Two consecutive upgrades must cleanly replace app.previous without WinError 5
        deploy.install_or_upgrade(
            action="upgrade", install_dir=inst, data_dir=data,
            mode="server", source_dir=ROOT, backup_dir=bk, python_exe=sys.executable,
        )
        r2 = deploy.install_or_upgrade(
            action="upgrade", install_dir=inst, data_dir=data,
            mode="server", source_dir=ROOT, backup_dir=bk, python_exe=sys.executable,
        )
        self.assertTrue(r2["ok"])
        self.assertEqual(list(self.tmp.glob(".rovin-prev-*")), [])

        # Locked file during post-swap rollback must NEVER partially delete install_dir
        held_fh = None

        def failing_init_with_lock(install_dir, data_dir, python_exe):
            nonlocal held_fh
            held_fh = open(install_dir / "rovin.py", "rb")
            raise deploy.DeployError("simulated init error")

        try:
            with patch.object(deploy, "_run_host_init", side_effect=failing_init_with_lock):
                with self.assertRaises(deploy.DeployError):
                    deploy.install_or_upgrade(
                        action="upgrade", install_dir=inst, data_dir=data,
                        mode="server", source_dir=ROOT, backup_dir=bk, python_exe=sys.executable,
                    )
        finally:
            if held_fh:
                held_fh.close()
        # App directory must remain intact (not gutted to just 1 file)
        self.assertTrue((inst / "rovin.py").is_file())
        self.assertTrue((inst / "core").is_dir())
        self.assertTrue((inst / "server").is_dir())

    def test_desktop_defaults_keep_previous_and_persist_custom_datadir(self):
        inst = self.tmp / "win_app"
        data = self.tmp / "custom_data"
        bk = self.tmp / "backups"
        deploy.install_or_upgrade(
            action="install", install_dir=inst, data_dir=data,
            mode="desktop", source_dir=ROOT, backup_dir=bk, skip_build=True, python_exe=sys.executable,
        )
        home_marker = inst / deploy.ROVIN_HOME_FILE
        self.assertTrue(home_marker.is_file())
        self.assertEqual(home_marker.read_text(encoding="utf-8").strip(), str(data.resolve()))

        # Default upgrade (keep_previous=None) in desktop mode must keep app.previous for rollback
        r_up = deploy.install_or_upgrade(
            action="upgrade", install_dir=inst, data_dir=data,
            mode="desktop", source_dir=ROOT, backup_dir=bk, skip_build=True, python_exe=sys.executable,
        )
        self.assertIsNotNone(r_up["previous_dir"])
        self.assertTrue(Path(r_up["previous_dir"]).is_dir())
        rb = deploy.rollback_install(inst, data, python_exe=sys.executable)
        self.assertTrue(rb["ok"])

    @unittest.skipUnless(os.name == "nt", "Windows-only PowerShell and Rovin.cmd checks")
    def test_windows_ps1_port_guards_and_start_cmd_special_chars(self):
        # 1. Verify install-windows.ps1 blocks install/upgrade/restore/rollback when port is busy
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        sock.listen(16)
        busy_port = sock.getsockname()[1]
        self.addCleanup(sock.close)

        ps1 = str(ROOT / "deploy" / "install-windows.ps1")
        for action, extra in (
            ("install", ["-Source", str(ROOT), "-SkipBuild"]),
            ("upgrade", ["-Source", str(ROOT), "-SkipBuild"]),
            ("restore", ["-BackupFile", str(self.tmp / "x.tar.gz")]),
            ("rollback", []),
        ):
            proc = subprocess.run(
                [
                    "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ps1,
                    "-Action", action, "-Port", str(busy_port),
                    "-InstallDir", str(self.tmp / "ps_app"),
                    "-DataDir", str(self.tmp / "ps_data"),
                    "-Python", sys.executable, *extra,
                ],
                capture_output=True, text=True, errors="replace", timeout=30,
            )
            self.assertNotEqual(proc.returncode, 0, f"{action} should fail on busy port")
            self.assertIn(str(busy_port), (proc.stderr or "") + (proc.stdout or ""))

        # 2. Verify Rovin.cmd does not syntax-crash with spaces/parentheses in paths & YOURRADAR_PYTHON
        app = self.tmp / "Rovin (Test) Dir"
        app.mkdir()
        shutil.copy2(ROOT / "Rovin.cmd", app / "Rovin.cmd")
        env = {
            "SystemRoot": os.environ["SystemRoot"],
            "ComSpec": os.environ["ComSpec"],
            "PATH": str(Path(os.environ["SystemRoot"]) / "System32"),
            "LOCALAPPDATA": str(self.tmp / "John Doe (1)" / "Local"),
            "USERPROFILE": str(self.tmp / "John Doe (1)"),
            "YOURRADAR_PYTHON": str(self.tmp / "Python (x86)" / "python.exe"),
        }
        proc = subprocess.run(
            ["cmd.exe", "/d", "/c", str(app / "Rovin.cmd")],
            cwd=str(app), env=env, input="\r\n", capture_output=True, text=True, errors="replace", timeout=15,
        )
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(proc.stderr.strip(), "")
        self.assertIn("YOURRADAR_PYTHON is invalid", proc.stdout)

        # 3. Verify Rovin.cmd loads UTF-8 Chinese + spaces + (1) #2 .rovin-home accurately under chcp 936
        cn_app = self.tmp / "cn_app"
        (cn_app / "client" / "desktop" / "dist").mkdir(parents=True)
        (cn_app / "client" / "desktop" / "node_modules" / "electron" / "dist").mkdir(parents=True)
        (cn_app / "client" / "desktop" / "dist" / "index.html").write_text("ok", encoding="utf-8")
        (cn_app / "client" / "desktop" / "node_modules" / "electron" / "dist" / "electron.exe").write_text("stub", encoding="utf-8")
        shutil.copy2(ROOT / "Rovin.cmd", cn_app / "Rovin.cmd")
        cn_home = str((self.tmp / "测试中文 数据目录 (1) #2" / ".yourradar").resolve())
        (cn_app / deploy.ROVIN_HOME_FILE).write_text(cn_home + "\n", encoding="utf-8")
        (cn_app / "rovin.py").write_text(
            "import json, os, sys\n"
            "from pathlib import Path\n"
            "Path('captured.json').write_text(json.dumps({'home': os.environ.get('YOURRADAR_HOME', ''), 'argv': sys.argv[1:]}, ensure_ascii=False), encoding='utf-8')\n",
            encoding="utf-8",
        )
        cn_env = dict(os.environ)
        cn_env.pop("YOURRADAR_HOME", None)
        cn_env["YOURRADAR_PYTHON"] = sys.executable
        runner_cmd = self.tmp / "run_936.cmd"
        runner_cmd.write_text(
            "@echo off\r\n"
            "chcp 936 >nul 2>nul\r\n"
            'call "%~dp0cn_app\\Rovin.cmd" --no-collect\r\n',
            encoding="ascii",
        )
        proc_cn = subprocess.run(
            ["cmd.exe", "/d", "/c", str(runner_cmd)],
            cwd=str(self.tmp), env=cn_env, capture_output=True, text=True, errors="replace", timeout=15,
        )
        self.assertEqual(proc_cn.returncode, 0, proc_cn.stderr + proc_cn.stdout)
        captured = json.loads((cn_app / "captured.json").read_text(encoding="utf-8"))
        self.assertEqual(captured["home"], cn_home)
        self.assertEqual(captured["argv"], ["start", "--desktop", "--no-collect"])

    def test_scripts_avoid_unverified_pipe_to_shell_and_root_service(self):
        sh_text = (ROOT / "deploy" / "install-server.sh").read_text(encoding="utf-8")
        ps_text = (ROOT / "deploy" / "install-windows.ps1").read_text(encoding="utf-8")
        for forbidden in ("| bash", "| sh", "curl -fsSL", "iwr ", "irm ", "| iex", "Invoke-Expression"):
            self.assertNotIn(forbidden, sh_text)
            self.assertNotIn(forbidden, ps_text)
        self.assertIn("artist123487654/Rovin", sh_text)
        self.assertIn("artist123487654/Rovin", ps_text)
        self.assertIn("User=$RUN_USER", sh_text)
        self.assertIn("ProtectSystem=strict", sh_text)
        self.assertIn('RUN_USER" == "root"', sh_text)
        self.assertIn("--no-tailscale", sh_text)
        self.assertIn("grep -q -- '--tailscale' /etc/systemd/system/yourradar.service", sh_text)
        self.assertIn("自动恢复先前运行中的 yourradar.service", sh_text)
        self.assertGreaterEqual(sh_text.count('chown -R "$RUN_USER:$RUN_USER" "$DATA_DIR"'), 4)
        # Never unconditionally chmod/chown an existing shared parent of ENV_FILE (e.g. /etc)
        self.assertNotIn('chmod 750 "$(dirname "$ENV_FILE")"', sh_text)
        self.assertIn('if [[ "$ENV_DIR" == "/etc/yourradar" || "$ENV_DIR_CREATED" -eq 1 ]]', sh_text)
        # Explicitly detect /root and /home for ProtectHome
        self.assertIn("ProtectHome=$PROTECT_HOME", sh_text)
        self.assertIn('PROTECT_HOME="no"', sh_text)
        self.assertIn("/root|/root/*", sh_text)


if __name__ == "__main__":
    unittest.main()
