#!/usr/bin/env python3
"""Minimal, safe cross-platform installer, packager, upgrader, and backup tool for Rovin.

Uses Python 3.11+ standard library only. Never executes downloaded scripts.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import locale
import os
import platform
import re
import secrets
import shutil
import sqlite3
import stat
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_GITHUB_REPO = "artist123487654/Rovin"
DEFAULT_SUBDIR = "YourRadar"
RELEASE_META_FILE = ".rovin-release.json"
ROVIN_HOME_FILE = ".rovin-home"
BACKUP_MANIFEST_FILE = "backup-manifest.json"
SQLITE_MAGIC = b"SQLite format 3\x00"
MAX_ARCHIVE_FILES = 10000
MAX_ARCHIVE_BYTES = 256 * 1024 * 1024
DEFAULT_TIMEOUT = 30

_REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
_TAG_RE = re.compile(r"^[A-Za-z0-9._+-]+$")
_REF_RE = re.compile(r"^[A-Za-z0-9._/+-]+$")
_COMMIT_SHA_RE = re.compile(r"^[0-9a-fA-F]{40}$")
_SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")

_ALLOWED_GITHUB_HOSTS = frozenset({
    "api.github.com",
    "github.com",
    "codeload.github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
})

_EXCLUDED_DIR_NAMES = frozenset({
    ".git",
    ".hg",
    ".svn",
    ".venv",
    "venv",
    "node_modules",
    "dist",
    "build",
    "__pycache__",
    ".pytest_cache",
    ".mypy_cache",
    ".yourradar",
    ".vite",
    "preview",
    "tests",
})

_EXCLUDED_FILE_NAMES = frozenset({
    ".DS_Store",
    "Thumbs.db",
    "acceptance.cjs",
})

_EXCLUDED_SUFFIXES = (
    ".pyc",
    ".pyo",
    ".pyd",
    ".db",
    ".db-wal",
    ".db-shm",
    ".db-journal",
    ".sqlite",
    ".sqlite3",
    ".pem",
    ".key",
    ".p12",
    ".pfx",
    ".jks",
    ".keystore",
    ".dpapi",
    ".log",
    ".tsbuildinfo",
)

_SERVER_FILES = ("yourradar.py",)
_SERVER_DIRS = ("core", "server", "deploy")
_OPTIONAL_FILES = ("rovin.py", "install.sh", "LICENSE", "docs/install.md", "docs/privacy.md", "THIRD_PARTY.md")
_DESKTOP_FILES = ("Rovin.cmd", "start.cmd")
_DESKTOP_DIRS = ("client/desktop",)


def _text(en: str, zh: str) -> str:
    # This installer also runs before the application package is available.
    lang = os.getenv("LC_ALL") or os.getenv("LC_MESSAGES") or os.getenv("LANG") or locale.getlocale()[0] or "en"
    return zh if lang.lower().startswith("zh") else en


class DeployError(RuntimeError):
    """Expected operational or validation error."""


class _StrictGitHubRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        resolved = urllib.parse.urljoin(req.full_url, newurl)
        _validate_github_url(resolved)
        redirected = super().redirect_request(req, fp, code, msg, headers, resolved)
        if redirected is not None and req.host != redirected.host:
            redirected.remove_header("Authorization")
        return redirected


def _validate_github_url(url: str) -> str:
    parsed = urllib.parse.urlsplit(url)
    if parsed.scheme != "https" or parsed.hostname not in _ALLOWED_GITHUB_HOSTS:
        raise DeployError(_text(f"Untrusted download URL {url}", f"拒绝访问非受信任下载地址：{url}"))
    if parsed.username or parsed.password:
        raise DeployError(_text("URLs containing credentials are not allowed.", "拒绝包含凭据的 URL。"))
    return url


def _urlopen(req: urllib.request.Request, timeout: int = DEFAULT_TIMEOUT):
    _validate_github_url(req.full_url)
    opener = urllib.request.build_opener(_StrictGitHubRedirect)
    return opener.open(req, timeout=timeout)


def _utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _timestamp_slug() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_sha256_spec(spec: str | None, archive_name: str = "") -> str | None:
    if not spec:
        return None
    raw = spec.strip()
    if _SHA256_RE.match(raw):
        return raw.lower()
    p = Path(raw)
    if not p.is_file():
        raise DeployError(_text(f"Invalid SHA-256 value or file {spec}", f"无效的 SHA-256 值或校验文件：{spec}"))
    return _extract_sha256_from_text(p.read_text(encoding="utf-8"), archive_name)


def _extract_sha256_from_text(text: str, archive_name: str = "") -> str:
    matches: list[tuple[str, str]] = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if parts and _SHA256_RE.match(parts[0]):
            fname = parts[1].lstrip("*") if len(parts) > 1 else ""
            matches.append((parts[0].lower(), fname))
    if not matches:
        raise DeployError(_text("No valid SHA-256 hash in checksum file.", "SHA-256 校验文件中未找到合法哈希。"))
    if archive_name:
        for digest, fname in matches:
            if fname == archive_name or Path(fname).name == archive_name:
                return digest
    if len(matches) == 1:
        return matches[0][0]
    raise DeployError(_text(f"No checksum found for {archive_name}.", f"SHA-256 校验文件中未匹配到 {archive_name}。"))


def _is_excluded_file(name: str) -> bool:
    if name in _EXCLUDED_FILE_NAMES:
        return True
    if name.lower() in {"key.properties", "connection.json", ".rovin-home", ".env"} or name.lower().startswith(".env."):
        return True
    lower = name.lower()
    if ".test." in lower or ".spec." in lower:
        return True
    return any(lower.endswith(suf) for suf in _EXCLUDED_SUFFIXES)


def _is_sqlite_file(path: Path) -> bool:
    try:
        with path.open("rb") as fh:
            return fh.read(len(SQLITE_MAGIC)) == SQLITE_MAGIC
    except OSError:
        return False


def _rmtree_force(path: Path) -> None:
    """Remove a directory tree, clearing read-only bits on Windows (e.g. legacy .git objects)."""
    if not path.exists():
        return

    def _clear_readonly(func, p, _exc):
        try:
            os.chmod(p, stat.S_IWRITE | stat.S_IREAD)
            func(p)
        except OSError:
            pass

    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=_clear_readonly)
    else:
        shutil.rmtree(path, onerror=_clear_readonly)


def _iter_clean_files(source_root: Path, mode: str) -> list[Path]:
    """Return sorted relative Paths of clean runtime/source files for the given mode."""
    if mode not in ("server", "desktop", "package"):
        raise DeployError(_text(f"Unsupported mode {mode}", f"不支持的模式：{mode}"))
    include_desktop = mode in ("desktop", "package")
    files_to_check = list(_SERVER_FILES) + list(_OPTIONAL_FILES)
    dirs_to_walk = list(_SERVER_DIRS)
    if include_desktop:
        files_to_check.extend(_DESKTOP_FILES)
        dirs_to_walk.extend(_DESKTOP_DIRS)

    collected: list[Path] = []
    for rel in files_to_check:
        candidate = source_root / rel
        if candidate.is_symlink():
            continue
        if candidate.is_file():
            collected.append(Path(rel))
        elif rel in _SERVER_FILES:
            raise DeployError(_text(f"Required source file missing ({rel})", f"源码目录缺少必要文件：{rel}"))

    for rel_dir in dirs_to_walk:
        base = source_root / rel_dir
        if not base.is_dir() or base.is_symlink():
            if rel_dir in _SERVER_DIRS:
                raise DeployError(_text(f"Required source directory missing ({rel_dir})", f"源码目录缺少必要目录：{rel_dir}"))
            continue
        for cur_root, dirnames, filenames in os.walk(base, followlinks=False):
            cur_path = Path(cur_root)
            dirnames[:] = sorted(
                d for d in dirnames
                if d not in _EXCLUDED_DIR_NAMES and not (cur_path / d).is_symlink()
            )
            for fname in sorted(filenames):
                if _is_excluded_file(fname):
                    continue
                fpath = cur_path / fname
                if fpath.is_symlink() or not fpath.is_file():
                    continue
                collected.append(fpath.relative_to(source_root))

    return sorted(set(collected), key=lambda p: p.as_posix())


def locate_source_root(base_dir: Path) -> Path:
    """Locate Rovin source root inside a directory or extracted archive."""
    base = base_dir.resolve()
    candidates = [base, base / DEFAULT_SUBDIR]
    entries = [p for p in base.iterdir() if not p.name.startswith(".")]
    if len(entries) == 1 and entries[0].is_dir():
        top = entries[0]
        candidates.extend([top, top / DEFAULT_SUBDIR])
    for cand in candidates:
        if (cand / "yourradar.py").is_file() and (cand / "core").is_dir() and (cand / "server").is_dir():
            return cand
    raise DeployError(_text(
        f"No valid Rovin source root in {base_dir}. Expected yourradar.py, core/ and server/.",
        f"未在 {base_dir} 中找到有效的 Rovin 源码根目录（需包含 yourradar.py、core/、server/）。",
    ))


def _detect_version(source_root: Path) -> str:
    pkg_meta = source_root / ".rovin-package.json"
    if pkg_meta.is_file():
        try:
            ver = json.loads(pkg_meta.read_text(encoding="utf-8")).get("version", "").strip()
            if ver:
                return ver
        except Exception:
            pass
    pkg = source_root / "client" / "desktop" / "package.json"
    if pkg.is_file():
        try:
            ver = json.loads(pkg.read_text(encoding="utf-8")).get("version", "").strip()
            if ver:
                return ver
        except Exception:
            pass
    return "source"


def _safe_rel_path(member_name: str) -> Path | None:
    if "\x00" in member_name:
        raise DeployError(_text(f"Null byte in archive path {member_name!r}", f"归档包含非法空字节路径：{member_name!r}"))
    norm = member_name.replace("\\", "/")
    if norm in ("", ".", "./"):
        return None
    if norm.startswith("/") or re.match(r"^[A-Za-z]:", norm):
        raise DeployError(_text(f"Absolute archive path {member_name}", f"拒绝归档中的绝对路径：{member_name}"))
    parts = [p for p in norm.split("/") if p and p != "."]
    if not parts:
        return None
    if any(p == ".." for p in parts):
        raise DeployError(_text(f"Path traversal in archive entry {member_name}", f"拒绝归档中的路径穿越：{member_name}"))
    return Path(*parts)


def extract_archive_safe(archive_path: Path, dest_dir: Path) -> None:
    """Safely extract .tar.gz/.tgz/.tar/.zip while blocking traversal, symlinks, and bombs."""
    dest_resolved = dest_dir.resolve()
    dest_resolved.mkdir(parents=True, exist_ok=True)
    name_lower = archive_path.name.lower()
    total_files = 0
    total_bytes = 0

    if name_lower.endswith(".zip"):
        with zipfile.ZipFile(archive_path, "r") as zf:
            for info in zf.infolist():
                mode = info.external_attr >> 16
                if stat.S_ISLNK(mode):
                    raise DeployError(_text(
                        f"Symbolic link in archive {info.filename}",
                        f"拒绝归档中的符号链接：{info.filename}",
                    ))
                rel = _safe_rel_path(info.filename)
                if rel is None:
                    continue
                target = (dest_resolved / rel).resolve()
                if not target.is_relative_to(dest_resolved):
                    raise DeployError(_text(
                        f"Archive entry outside destination {info.filename}",
                        f"归档目标超出解压目录：{info.filename}",
                    ))
                if info.is_dir():
                    target.mkdir(parents=True, exist_ok=True)
                    continue
                total_files += 1
                total_bytes += info.file_size
                if total_files > MAX_ARCHIVE_FILES or total_bytes > MAX_ARCHIVE_BYTES:
                    raise DeployError(_text("Archive exceeds the size or file count limit.", "归档体积或文件数超出安全上限。"))
                target.parent.mkdir(parents=True, exist_ok=True)
                with zf.open(info, "r") as src, target.open("wb") as dst:
                    shutil.copyfileobj(src, dst)
        return

    if name_lower.endswith((".tar.gz", ".tgz", ".tar")):
        with tarfile.open(archive_path, "r:*") as tf:
            for member in tf.getmembers():
                if member.issym() or member.islnk() or member.isdev():
                    raise DeployError(_text(
                        f"Link or device file in archive {member.name}",
                        f"拒绝归档中的链接或设备文件：{member.name}",
                    ))
                if not (member.isfile() or member.isdir()):
                    raise DeployError(_text(
                        f"Unsupported archive entry type {member.name}",
                        f"拒绝不支持的归档条目类型：{member.name}",
                    ))
                rel = _safe_rel_path(member.name)
                if rel is None:
                    continue
                target = (dest_resolved / rel).resolve()
                if not target.is_relative_to(dest_resolved):
                    raise DeployError(_text(
                        f"Archive entry outside destination {member.name}",
                        f"归档目标超出解压目录：{member.name}",
                    ))
                if member.isdir():
                    target.mkdir(parents=True, exist_ok=True)
                    continue
                total_files += 1
                total_bytes += member.size
                if total_files > MAX_ARCHIVE_FILES or total_bytes > MAX_ARCHIVE_BYTES:
                    raise DeployError(_text("Archive exceeds the size or file count limit.", "归档体积或文件数超出安全上限。"))
                target.parent.mkdir(parents=True, exist_ok=True)
                extracted = tf.extractfile(member)
                if extracted is None:
                    raise DeployError(_text(f"Cannot read archive entry {member.name}", f"无法读取归档条目：{member.name}"))
                with extracted, target.open("wb") as dst:
                    shutil.copyfileobj(extracted, dst)
                if os.name != "nt" and (member.mode & 0o111):
                    target.chmod(0o755)
        return

    raise DeployError(_text(
        f"Unsupported archive {archive_path.name}. Use .tar.gz, .tgz, .tar or .zip.",
        f"不支持的归档格式：{archive_path.name}（仅支持 .tar.gz / .tgz / .tar / .zip）",
    ))


def package_clean_source(source_dir: Path, output_path: Path, version: str | None = None) -> dict[str, Any]:
    """Create a clean, reproducible Rovin source package (.tar.gz or .zip) + .sha256."""
    src_root = locate_source_root(source_dir)
    ver = version or _detect_version(src_root)
    rel_files = _iter_clean_files(src_root, mode="package")
    top_dir = f"rovin-{ver}"
    output_path = output_path.resolve()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = output_path.with_name(f".{output_path.name}.{secrets.token_hex(6)}.tmp")

    pkg_meta_bytes = json.dumps({"version": ver, "packaged_at": _utc_now()}, indent=2).encode("utf-8")
    try:
        if output_path.name.lower().endswith(".zip"):
            with zipfile.ZipFile(tmp_out, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                for rel in rel_files:
                    arcname = f"{top_dir}/{rel.as_posix()}"
                    zf.write(src_root / rel, arcname=arcname)
                zf.writestr(f"{top_dir}/.rovin-package.json", pkg_meta_bytes)
        elif output_path.name.lower().endswith((".tar.gz", ".tgz")):
            with tarfile.open(tmp_out, "w:gz") as tf:
                for rel in rel_files:
                    src_file = src_root / rel
                    info = tarfile.TarInfo(name=f"{top_dir}/{rel.as_posix()}")
                    st = src_file.stat()
                    info.size = st.st_size
                    info.mtime = 0
                    info.uid = 0
                    info.gid = 0
                    info.uname = ""
                    info.gname = ""
                    info.mode = 0o755 if rel.suffix == ".sh" else 0o644
                    with src_file.open("rb") as fh:
                        tf.addfile(info, fh)
                meta_info = tarfile.TarInfo(name=f"{top_dir}/.rovin-package.json")
                meta_info.size = len(pkg_meta_bytes)
                meta_info.mtime = 0
                meta_info.mode = 0o644
                import io
                tf.addfile(meta_info, io.BytesIO(pkg_meta_bytes))
        else:
            raise DeployError(_text("Output must end in .tar.gz, .tgz or .zip.", "输出包文件名需以 .tar.gz / .tgz / .zip 结尾。"))
        os.replace(tmp_out, output_path)
    finally:
        tmp_out.unlink(missing_ok=True)

    digest = sha256_file(output_path)
    sha_file = output_path.with_name(output_path.name + ".sha256")
    sha_file.write_text(f"{digest}  {output_path.name}\n", encoding="utf-8")
    return {
        "archive": str(output_path),
        "sha256_file": str(sha_file),
        "sha256": digest,
        "version": ver,
        "file_count": len(rel_files),
    }


def _check_python(python_exe: str) -> dict[str, Any]:
    probe = (
        "import json, sqlite3, sys; "
        "c = sqlite3.connect(':memory:'); "
        "fts5 = True\n"
        "try:\n"
        "    c.execute('CREATE VIRTUAL TABLE _t USING fts5(x)')\n"
        "except Exception:\n"
        "    fts5 = False\n"
        "print(json.dumps({'version': list(sys.version_info[:3]), 'fts5': fts5, 'executable': sys.executable}))"
    )
    try:
        out = subprocess.check_output(
            [python_exe, "-c", probe],
            text=True,
            stderr=subprocess.PIPE,
            timeout=10,
        )
        data = json.loads(out)
        ver = tuple(data["version"])
        ok = ver >= (3, 11, 0) and bool(data["fts5"])
        return {
            "ok": ok,
            "version": ".".join(str(x) for x in ver),
            "fts5": bool(data["fts5"]),
            "path": data["executable"],
        }
    except Exception as exc:
        return {"ok": False, "error": str(exc), "path": python_exe}


def _parse_semver_major(raw: str) -> int | None:
    m = re.search(r"v?(\d+)\.(\d+)", raw.strip())
    return int(m.group(1)) if m else None


def _check_cmd_version(cmd: list[str]) -> tuple[str | None, str | None]:
    exe = shutil.which(cmd[0])
    if not exe:
        return None, None
    try:
        out = subprocess.check_output(
            [exe, *cmd[1:]],
            text=True,
            stderr=subprocess.STDOUT,
            timeout=10,
        ).strip()
        return exe, out.splitlines()[0] if out else ""
    except Exception:
        return exe, None


def _check_opencode(opencode_exe: str | None = None) -> dict[str, Any]:
    exe = opencode_exe or shutil.which("opencode")
    if not exe:
        return {"ok": False, "path": None, "version": None, "acp_ok": False}
    try:
        ver_out = subprocess.check_output(
            [exe, "--version"], text=True, stderr=subprocess.STDOUT, timeout=10
        ).strip()
        ver = ver_out.splitlines()[0].strip() if ver_out else ""
    except Exception:
        ver = ""
    acp_ok = False
    try:
        proc = subprocess.run(
            [exe, "acp", "--help"],
            capture_output=True, text=True, timeout=10,
        )
        acp_ok = proc.returncode == 0
    except Exception:
        acp_ok = False
    major = _parse_semver_major(ver)
    compatible = acp_ok and (major is None or major == 1)
    return {
        "ok": compatible,
        "path": exe,
        "version": ver or None,
        "acp_ok": acp_ok,
    }


def check_prereqs(mode: str = "server", python_exe: str | None = None, skip_build: bool = False) -> dict[str, Any]:
    py_exe = python_exe or sys.executable
    py = _check_python(py_exe)

    node_path, node_ver = _check_cmd_version(["node", "--version"])
    node_major = _parse_semver_major(node_ver or "")
    node_ok = bool(node_path and node_major is not None and node_major >= 24)

    npm_cmd = "npm.cmd" if os.name == "nt" else "npm"
    npm_path, npm_ver = _check_cmd_version([npm_cmd, "--version"])
    if not npm_path and os.name == "nt":
        npm_path, npm_ver = _check_cmd_version(["npm", "--version"])

    ts_path = shutil.which("tailscale")
    if not ts_path and os.name == "nt":
        win_ts = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Tailscale" / "tailscale.exe"
        if win_ts.is_file():
            ts_path = str(win_ts)

    opencode = _check_opencode()
    agents = {name: shutil.which(name) for name in ("opencode", "codex", "claude", "cursor")}
    errors: list[str] = []
    warnings: list[str] = []

    if not py["ok"]:
        errors.append(
            _text(
                f"Python 3.11+ with SQLite FTS5 required (found {py.get('version', 'unavailable')}, FTS5={py.get('fts5', False)}).",
                f"需要带 SQLite FTS5 的 Python 3.11+（当前：{py.get('version', '不可用')}，FTS5={py.get('fts5', False)}）。",
            )
        )
    if mode == "desktop" and not skip_build:
        if not node_ok:
            errors.append(_text(
                f"Desktop builds and the native harness require Node.js 24+ (found {node_ver or 'none'}).",
                f"桌面端构建与原生 Harness 需要 Node.js 24+（当前：{node_ver or '未安装'}）。",
            ))
        if not npm_path:
            errors.append(_text(
                "Desktop builds require npm bundled with Node.js 24+.",
                "桌面端构建需要 npm（随 Node.js 24+ 提供）。",
            ))
    else:
        if not node_ok:
            warnings.append(_text(
                f"Node.js 24+ required for native agent chat (found {node_ver or 'none'}). Collection and API service remain available.",
                f"未检测到 Node.js 24+（当前：{node_ver or '未安装'}）；仅采集/API 服务可运行，原生 Agent 对话需要 Node.js 24+。",
            ))
    if not ts_path:
        warnings.append(_text(
            "Tailscale is unavailable. It is optional for direct access and pairing.",
            "未检测到 Tailscale（可选，用于多设备直连与安全配对）。",
        ))
    if not opencode["ok"]:
        if opencode["path"]:
            warnings.append(
                _text(
                    f"Found OpenCode {opencode.get('version') or 'unknown'} (ACP={opencode['acp_ok']}). Tested with 1.x (opencode-ai@1.19.6).",
                    f"检测到 OpenCode（{opencode.get('version') or '未知版本'}，ACP={opencode['acp_ok']}），" "Rovin 现有 ACP 适配已验证 1.x（opencode-ai@1.19.6）。",
                )

            )
        elif not any(agents.values()):
            warnings.append(_text(
                "No ACP-compatible OpenCode or native CLI agent found (opencode/codex/claude/cursor).",
                "未检测到兼容 ACP 的 OpenCode 或其他原生 CLI Agent（opencode/codex/claude/cursor）。",
            ))

    return {
        "ok": len(errors) == 0,
        "mode": mode,
        "platform": platform.system(),
        "python": py,
        "node": {"ok": node_ok, "path": node_path, "version": node_ver},
        "npm": {"ok": bool(npm_path), "path": npm_path, "version": npm_ver},
        "opencode": opencode,
        "tailscale": {"ok": bool(ts_path), "path": ts_path},
        "agents": agents,
        "errors": errors,
        "warnings": warnings,
    }


def validate_path_isolation(install_dir: Path, data_dir: Path, source_dir: Path | None = None) -> None:
    inst = install_dir.resolve()
    data = data_dir.resolve()
    if inst == data or data.is_relative_to(inst) or inst.is_relative_to(data):
        raise DeployError(
            _text(
                f"Installation and data directories must be separate and cannot nest (install={inst}, data={data}).",
                f"安装目录与数据目录必须隔离，不能相同或互相嵌套：install={inst}, data={data}",
            )
        )
    if source_dir is not None:
        src = source_dir.resolve()
        if inst == src or inst.is_relative_to(src) or src.is_relative_to(inst):
            raise DeployError(
                _text(
                    f"Installation and source directories cannot overlap (install={inst}, source={src}).",
                    f"安装目录不能与源码目录重合或嵌套：install={inst}, source={src}",
                )
            )


def _sqlite_consistent_copy(src_db: Path, dst_db: Path) -> None:
    dst_db.parent.mkdir(parents=True, exist_ok=True)
    src_uri = src_db.resolve().as_uri() + "?mode=ro"
    src_conn = sqlite3.connect(src_uri, uri=True, timeout=15)
    try:
        dst_conn = sqlite3.connect(str(dst_db), timeout=15)
        try:
            src_conn.backup(dst_conn)
            check = dst_conn.execute("PRAGMA integrity_check").fetchone()
            if not check or check[0] != "ok":
                raise DeployError(_text(
                    f"Database snapshot integrity check failed ({src_db.name}, {check}).",
                    f"数据库快照完整性校验失败：{src_db.name} -> {check}",
                ))
        finally:
            dst_conn.close()
    finally:
        src_conn.close()


def backup_data_dir(data_dir: Path, output_path: Path) -> dict[str, Any]:
    """Create a SQLite-consistent, SHA-256 verified backup archive of YOURRADAR_HOME."""
    data_resolved = data_dir.resolve()
    if not data_resolved.is_dir():
        raise DeployError(_text(f"Data directory does not exist ({data_resolved}).", f"数据目录不存在：{data_resolved}"))
    output_path = output_path.resolve()
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="rovin-backup-") as td:
        stage = Path(td) / "data"
        stage.mkdir(parents=True, exist_ok=True)
        manifest_files: dict[str, str] = {}

        for cur_root, dirnames, filenames in os.walk(data_resolved, followlinks=False):
            cur_path = Path(cur_root)
            dirnames[:] = sorted(d for d in dirnames if not (cur_path / d).is_symlink())
            for fname in sorted(filenames):
                src = cur_path / fname
                if src.is_symlink() or not src.is_file():
                    continue
                for sidecar_suf in ("-wal", "-shm", "-journal"):
                    if fname.endswith(sidecar_suf):
                        base_db = cur_path / fname[: -len(sidecar_suf)]
                        if base_db.is_file() and _is_sqlite_file(base_db):
                            src = None
                        break
                if src is None:
                    continue
                rel = src.relative_to(data_resolved)
                dst = stage / rel
                dst.parent.mkdir(parents=True, exist_ok=True)
                if _is_sqlite_file(src):
                    _sqlite_consistent_copy(src, dst)
                else:
                    shutil.copy2(src, dst)
                manifest_files[rel.as_posix()] = sha256_file(dst)

        manifest = {
            "schema": 1,
            "created_at": _utc_now(),
            "source_dir": str(data_resolved),
            "file_count": len(manifest_files),
            "files": manifest_files,
        }
        (stage / BACKUP_MANIFEST_FILE).write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )

        tmp_out = output_path.with_name(f".{output_path.name}.{secrets.token_hex(6)}.tmp")
        try:
            with tarfile.open(tmp_out, "w:gz") as tf:
                for rel_str in sorted(manifest_files):
                    tf.add(stage / rel_str, arcname=rel_str, recursive=False)
                tf.add(stage / BACKUP_MANIFEST_FILE, arcname=BACKUP_MANIFEST_FILE, recursive=False)
            if os.name != "nt":
                tmp_out.chmod(0o600)
            os.replace(tmp_out, output_path)
        finally:
            tmp_out.unlink(missing_ok=True)

    digest = sha256_file(output_path)
    sha_file = output_path.with_name(output_path.name + ".sha256")
    sha_file.write_text(f"{digest}  {output_path.name}\n", encoding="utf-8")
    if os.name != "nt":
        sha_file.chmod(0o600)
    return {
        "backup": str(output_path),
        "sha256_file": str(sha_file),
        "sha256": digest,
        "file_count": len(manifest_files),
    }


def _verify_sqlite_integrity(db_path: Path) -> None:
    conn = sqlite3.connect(db_path.resolve().as_uri() + "?mode=ro", uri=True, timeout=15)
    try:
        row = conn.execute("PRAGMA integrity_check").fetchone()
        if not row or row[0] != "ok":
            raise DeployError(_text(
                f"SQLite integrity check failed ({db_path.name}, {row}).",
                f"SQLite 完整性校验失败：{db_path.name} -> {row}",
            ))
    finally:
        conn.close()


def restore_data_dir(
    backup_path: Path,
    data_dir: Path,
    *,
    force: bool = False,
    expected_sha256: str | None = None,
) -> dict[str, Any]:
    """Verify backup manifest + SQLite integrity, then atomically restore data_dir."""
    archive = backup_path.resolve()
    if not archive.is_file():
        raise DeployError(_text(f"Backup not found ({archive}).", f"备份文件不存在：{archive}"))
    want_sha = parse_sha256_spec(expected_sha256, archive.name)
    actual_sha = sha256_file(archive)
    if want_sha and actual_sha != want_sha:
        raise DeployError(_text(
            f"Backup checksum mismatch (expected={want_sha}, actual={actual_sha}).",
            f"备份校验和不一致：expected={want_sha}, actual={actual_sha}",
        ))

    target = data_dir.resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and any(target.iterdir()) and not force:
        raise DeployError(
            _text(
                f"Stop Rovin before restoring into nonempty {target}. Use --force to preserve the old directory as .pre-restore-*.",
                f"目标数据目录非空：{target}。请先停止 Rovin 服务，并加 --force 执行恢复（旧目录将自动保留为 .pre-restore-*）。",
            )
        )

    stage = target.parent / f".rovin-restore-{secrets.token_hex(6)}"
    safety_copy: Path | None = None
    try:
        extract_archive_safe(archive, stage)
        manifest_path = stage / BACKUP_MANIFEST_FILE
        if not manifest_path.is_file():
            raise DeployError(_text(
                "Backup lacks backup-manifest.json. Restore blocked.",
                "备份归档缺少 backup-manifest.json，拒绝恢复。",
            ))
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        expected_files = manifest.get("files")
        if not isinstance(expected_files, dict):
            raise DeployError(_text("Invalid backup-manifest.json.", "backup-manifest.json 格式无效。"))

        actual_files: set[str] = set()
        for cur_root, _, filenames in os.walk(stage, followlinks=False):
            for fname in filenames:
                rel = (Path(cur_root) / fname).relative_to(stage).as_posix()
                if rel != BACKUP_MANIFEST_FILE:
                    actual_files.add(rel)

        if actual_files != set(expected_files.keys()):
            raise DeployError(_text(
                "Backup archive does not match the manifest. Restore blocked.",
                "备份文件清单与归档内容不一致，拒绝恢复。",
            ))

        for rel_str, digest in expected_files.items():
            fpath = stage / rel_str
            if sha256_file(fpath) != digest:
                raise DeployError(_text(f"Backup file verification failed ({rel_str}).", f"备份文件校验失败：{rel_str}"))
            if _is_sqlite_file(fpath):
                _verify_sqlite_integrity(fpath)

        manifest_path.unlink()

        if target.exists():
            safety_copy = target.parent / f"{target.name}.pre-restore-{_timestamp_slug()}-{secrets.token_hex(3)}"
            try:
                os.replace(target, safety_copy)
            except PermissionError as exc:
                raise DeployError(_text(
                    f"Data directory in use. Stop Rovin before replacing {target}.",
                    f"无法替换数据目录（文件正被占用，请先停止 Rovin 服务）：{target}",
                )) from exc
        try:
            os.replace(stage, target)
        except Exception:
            if safety_copy and safety_copy.exists() and not target.exists():
                os.replace(safety_copy, target)
            raise
        if os.name != "nt":
            target.chmod(0o700)
        return {
            "restored_to": str(target),
            "file_count": len(expected_files),
            "previous_copy": str(safety_copy) if safety_copy else None,
            "archive_sha256": actual_sha,
        }
    finally:
        if stage.exists():
            _rmtree_force(stage)


def _candidate_release_tags(version: str) -> list[str]:
    """Return ordered compatible GitHub release tags (primary vX.Y.Z + compatible rovin-vX.Y.Z)."""
    if version == "latest":
        return ["latest"]
    if version.startswith("rovin-v"):
        return [version, version[len("rovin-"):]]
    if version.startswith("v"):
        return [version, f"rovin-{version}"]
    return [version, f"v{version}", f"rovin-v{version}"]


def fetch_github_release(
    *,
    repo: str = DEFAULT_GITHUB_REPO,
    version: str = "latest",
    cache_dir: Path,
    expected_sha256: str | None = None,
    allow_prerelease: bool = False,
) -> dict[str, Any]:
    """Fetch a pinned official GitHub Release tarball (reusing cache when verified)."""
    if not _REPO_RE.match(repo):
        raise DeployError(_text(f"Invalid GitHub repository {repo}", f"非法 GitHub 仓库名：{repo}"))
    if version != "latest" and not _TAG_RE.match(version):
        raise DeployError(_text(f"Invalid release tag {version}", f"非法版本号/Tag：{version}"))

    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "Rovin-Deploy/1.0",
    }
    token = os.getenv("GITHUB_TOKEN") or os.getenv("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token.strip()}"

    release = None
    last_exc: Exception | None = None
    last_url = ""
    for cand in _candidate_release_tags(version):
        api_url = (
            f"https://api.github.com/repos/{repo}/releases/latest"
            if cand == "latest"
            else f"https://api.github.com/repos/{repo}/releases/tags/{urllib.parse.quote(cand, safe='')}"
        )
        last_url = api_url
        req = urllib.request.Request(api_url, headers=headers)
        try:
            with _urlopen(req, timeout=DEFAULT_TIMEOUT) as resp:
                release = json.loads(resp.read(4 * 1024 * 1024).decode("utf-8"))
                break
        except urllib.error.HTTPError as exc:
            last_exc = exc
            # Only a pinned, explicitly opted-in official Beta has a predictable
            # asset name. Keep discovery, stable and custom repos on the API.
            beta = re.fullmatch(r"v?(\d+\.\d+\.\d+-beta)", version)
            if exc.code in (403, 429) and allow_prerelease and repo == DEFAULT_GITHUB_REPO and beta:
                tag = "v" + beta[1]
                name = f"Rovin-{beta[1]}-linux.tar.gz"
                base = f"https://github.com/{repo}/releases/download/{tag}/"
                release = {
                    "tag_name": tag, "prerelease": True,
                    "assets": [{"name": file, "browser_download_url": base + file}
                               for file in (name, name + ".sha256")],
                }
                break
            if exc.code == 404 and cand != _candidate_release_tags(version)[-1]:
                continue
            raise DeployError(_text(
                f"Release lookup failed (HTTP {exc.code}) at {api_url}",
                f"查询 GitHub Release 失败（HTTP {exc.code}）：{api_url}",
            )) from exc
        except Exception as exc:
            raise DeployError(_text(
                f"GitHub release API connection failed ({exc}).",
                f"连接 GitHub Release API 失败：{exc}",
            )) from exc
    if release is None:
        raise DeployError(_text(
            f"No matching GitHub release at {last_url}",
            f"未找到匹配的 GitHub Release：{last_url}",
        )) from last_exc

    if release.get("draft"):
        raise DeployError(_text("Cannot install a draft release.", "拒绝安装 draft（草稿）Release。"))
    if release.get("prerelease") and not allow_prerelease:
        raise DeployError(_text(
            "Use --allow-prerelease to install a pre-release.",
            "拒绝安装 prerelease（预发布）版本；如需安装请显式加 --allow-prerelease。",
        ))

    tag = str(release.get("tag_name") or "").strip()
    if not tag or not _TAG_RE.match(tag):
        raise DeployError(_text("Missing or invalid release tag_name.", "Release 元数据缺少合法 tag_name。"))

    assets = release.get("assets") or []
    chosen_asset = None
    for ext in (".tar.gz", ".tgz", ".zip"):
        for asset in assets:
            aname = str(asset.get("name") or "")
            if aname.lower().endswith(ext) and ("rovin" in aname.lower() or "yourradar" in aname.lower()):
                chosen_asset = asset
                break
        if chosen_asset:
            break

    if chosen_asset:
        download_url = str(chosen_asset.get("browser_download_url") or "")
        filename = Path(str(chosen_asset["name"])).name
    else:
        download_url = str(release.get("tarball_url") or f"https://api.github.com/repos/{repo}/tarball/{tag}")
        filename = f"rovin-{tag}.tar.gz"

    _validate_github_url(download_url)

    # Prefer explicit --sha256, otherwise check published release checksum asset.
    want_sha = parse_sha256_spec(expected_sha256, filename)
    if not want_sha and chosen_asset:
        checksum_asset = None
        for asset in assets:
            aname = str(asset.get("name") or "")
            if aname in (filename + ".sha256", "SHA256SUMS", "SHA256SUMS.txt"):
                checksum_asset = asset
                break
        if checksum_asset:
            cs_url = str(checksum_asset.get("browser_download_url") or "")
            _validate_github_url(cs_url)
            cs_req = urllib.request.Request(cs_url, headers={"User-Agent": "Rovin-Deploy/1.0"})
            with _urlopen(cs_req, timeout=DEFAULT_TIMEOUT) as resp:
                cs_text = resp.read(256 * 1024).decode("utf-8")
            want_sha = _extract_sha256_from_text(cs_text, filename)

    cache_dir.mkdir(parents=True, exist_ok=True)
    safe_repo = repo.replace("/", "_")
    cached_path = cache_dir / f"{safe_repo}-{tag}-{filename}"
    cached_sha_file = cached_path.with_name(cached_path.name + ".sha256")

    reused_cache = False
    if cached_path.is_file():
        existing_sha = sha256_file(cached_path)
        if want_sha and existing_sha == want_sha:
            reused_cache = True
        elif not want_sha and cached_sha_file.is_file():
            try:
                recorded = _extract_sha256_from_text(cached_sha_file.read_text(encoding="utf-8"), cached_path.name)
                if recorded == existing_sha:
                    reused_cache = True
            except DeployError:
                pass

    if not reused_cache:
        dl_headers = headers if download_url.startswith("https://api.github.com/") else {"User-Agent": headers["User-Agent"]}
        dl_req = urllib.request.Request(download_url, headers=dl_headers)
        tmp_dl = cache_dir / f".dl-{secrets.token_hex(6)}.tmp"
        try:
            with _urlopen(dl_req, timeout=max(DEFAULT_TIMEOUT, 120)) as resp, tmp_dl.open("wb") as out:
                total = 0
                while True:
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    total += len(chunk)
                    if total > MAX_ARCHIVE_BYTES:
                        raise DeployError(_text("Download exceeds the size limit.", "下载包超出安全大小限制。"))
                    out.write(chunk)
            dl_sha = sha256_file(tmp_dl)
            if want_sha and dl_sha != want_sha:
                raise DeployError(_text(
                    f"Release SHA-256 mismatch (expected={want_sha}, actual={dl_sha}).",
                    f"Release 归档 SHA-256 校验失败：expected={want_sha}, actual={dl_sha}",
                ))
            os.replace(tmp_dl, cached_path)
            cached_sha_file.write_text(f"{dl_sha}  {cached_path.name}\n", encoding="utf-8")
        finally:
            tmp_dl.unlink(missing_ok=True)
    else:
        dl_sha = sha256_file(cached_path)

    return {
        "repo": repo,
        "tag": tag,
        "archive": cached_path,
        "sha256": dl_sha,
        "download_url": download_url,
        "reused_cache": reused_cache,
        "verified_checksum": bool(want_sha),
    }


def _validate_git_ref(ref: str) -> str:
    val = ref.strip()
    if not val or not _REF_RE.match(val) or val.startswith("/") or val.endswith("/") or ".." in val:
        raise DeployError(_text(f"Invalid Git ref {ref}", f"非法 Git 引用（branch/tag/commit）：{ref}"))
    return val


def fetch_github_ref(
    *,
    repo: str = DEFAULT_GITHUB_REPO,
    ref: str = "main",
    cache_dir: Path,
    expected_sha256: str | None = None,
) -> dict[str, Any]:
    """Fetch Rovin source tarball directly from a GitHub branch/tag/commit (no Release required)."""
    if not _REPO_RE.match(repo):
        raise DeployError(_text(f"Invalid GitHub repository {repo}", f"非法 GitHub 仓库名：{repo}"))
    clean_ref = _validate_git_ref(ref)

    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "Rovin-Deploy/1.0",
    }
    token = os.getenv("GITHUB_TOKEN") or os.getenv("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token.strip()}"

    resolved_commit: str | None = clean_ref if _COMMIT_SHA_RE.match(clean_ref) else None
    if not resolved_commit:
        commit_url = f"https://api.github.com/repos/{repo}/commits/{urllib.parse.quote(clean_ref, safe='/')}"
        try:
            with _urlopen(urllib.request.Request(commit_url, headers=headers), timeout=DEFAULT_TIMEOUT) as resp:
                commit_data = json.loads(resp.read(1024 * 1024).decode("utf-8"))
            sha_cand = str(commit_data.get("sha") or "").strip()
            if _COMMIT_SHA_RE.match(sha_cand):
                resolved_commit = sha_cand
        except Exception:
            resolved_commit = None

    fetch_target = resolved_commit or clean_ref
    download_urls = [
        f"https://api.github.com/repos/{repo}/tarball/{urllib.parse.quote(fetch_target, safe='/')}",
        f"https://codeload.github.com/{repo}/tar.gz/{urllib.parse.quote(fetch_target, safe='/')}",
    ]
    for url in download_urls:
        _validate_github_url(url)

    safe_repo = repo.replace("/", "_")
    cache_key = resolved_commit or re.sub(r"[^A-Za-z0-9._-]+", "_", clean_ref)
    filename = f"rovin-{cache_key}.tar.gz"
    want_sha = parse_sha256_spec(expected_sha256, filename)

    cache_dir.mkdir(parents=True, exist_ok=True)
    cached_path = cache_dir / f"{safe_repo}-{filename}"
    cached_sha_file = cached_path.with_name(cached_path.name + ".sha256")

    # Only reuse cache automatically when pinned to an immutable commit SHA or explicit --sha256.
    reused_cache = False
    if cached_path.is_file() and (resolved_commit or want_sha):
        existing_sha = sha256_file(cached_path)
        if want_sha and existing_sha == want_sha:
            reused_cache = True
        elif not want_sha and resolved_commit and cached_sha_file.is_file():
            try:
                recorded = _extract_sha256_from_text(cached_sha_file.read_text(encoding="utf-8"), cached_path.name)
                if recorded == existing_sha:
                    reused_cache = True
            except DeployError:
                pass

    used_url = download_urls[0]
    if not reused_cache:
        last_exc: Exception | None = None
        dl_sha = ""
        for url in download_urls:
            used_url = url
            tmp_dl = cache_dir / f".dl-{secrets.token_hex(6)}.tmp"
            try:
                req_headers = headers if url.startswith("https://api.github.com/") else {"User-Agent": "Rovin-Deploy/1.0"}
                dl_req = urllib.request.Request(url, headers=req_headers)
                with _urlopen(dl_req, timeout=max(DEFAULT_TIMEOUT, 120)) as resp, tmp_dl.open("wb") as out:
                    total = 0
                    while True:
                        chunk = resp.read(65536)
                        if not chunk:
                            break
                        total += len(chunk)
                        if total > MAX_ARCHIVE_BYTES:
                            raise DeployError(_text("Download exceeds the size limit.", "下载包超出安全大小限制。"))
                        out.write(chunk)
                dl_sha = sha256_file(tmp_dl)
                if want_sha and dl_sha != want_sha:
                    raise DeployError(_text(
                        f"Repository archive SHA-256 mismatch (expected={want_sha}, actual={dl_sha}).",
                        f"仓库归档 SHA-256 校验失败：expected={want_sha}, actual={dl_sha}",
                    ))
                os.replace(tmp_dl, cached_path)
                cached_sha_file.write_text(f"{dl_sha}  {cached_path.name}\n", encoding="utf-8")
                last_exc = None
                break
            except DeployError:
                raise
            except Exception as exc:
                last_exc = exc
            finally:
                tmp_dl.unlink(missing_ok=True)
        if last_exc is not None:
            raise DeployError(_text(
                f"Failed to fetch {repo}@{clean_ref} ({last_exc}).",
                f"从 GitHub 仓库拉取 {repo}@{clean_ref} 失败：{last_exc}",
            )) from last_exc
    else:
        dl_sha = sha256_file(cached_path)

    return {
        "repo": repo,
        "ref": clean_ref,
        "commit": resolved_commit,
        "archive": cached_path,
        "sha256": dl_sha,
        "download_url": used_url,
        "reused_cache": reused_cache,
        "verified_checksum": bool(want_sha),
    }


def _copy_clean_tree(source_root: Path, dest_dir: Path, mode: str) -> int:
    rel_files = _iter_clean_files(source_root, mode=mode)
    dest_dir.mkdir(parents=True, exist_ok=True)
    for rel in rel_files:
        src = source_root / rel
        dst = dest_dir / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        if os.name != "nt" and rel.suffix == ".sh":
            dst.chmod(0o755)
    return len(rel_files)


def _smoke_check_stage(stage_dir: Path, python_exe: str) -> None:
    """Verify staged Python files compile and import without mutating user data."""
    probe = (
        "import py_compile, sys; "
        "sys.path.insert(0, sys.argv[1]); "
        "py_compile.compile(sys.argv[1] + '/yourradar.py', doraise=True); "
        "import yourradar, core.settings, server.host; "
        "print('OK')"
    )
    env = dict(os.environ)
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env["PYTHONUTF8"] = "1"
    with tempfile.TemporaryDirectory(prefix="rovin-smoke-") as td:
        env["YOURRADAR_HOME"] = td
        proc = subprocess.run(
            [python_exe, "-X", "utf8", "-c", probe, str(stage_dir)],
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
        )
        if proc.returncode != 0 or "OK" not in proc.stdout:
            raise DeployError(_text(
                f"Source check failed. {proc.stderr.strip() or proc.stdout.strip()}",
                f"新版本源码预检失败：{proc.stderr.strip() or proc.stdout.strip()}",
            ))


def _build_desktop_in_stage(stage_dir: Path) -> None:
    desktop_dir = stage_dir / "client" / "desktop"
    if not (desktop_dir / "package.json").is_file():
        raise DeployError(_text(
            "Desktop build requires client/desktop/package.json.",
            "源码包缺少 client/desktop/package.json，无法构建桌面端。",
        ))
    npm_exe = shutil.which("npm.cmd") if os.name == "nt" else shutil.which("npm")
    if not npm_exe:
        npm_exe = shutil.which("npm")
    if not npm_exe:
        raise DeployError(_text("Desktop build requires npm.", "未找到 npm，无法构建桌面端依赖。"))
    for cmd in ([npm_exe, "ci", "--no-audit", "--no-fund"], [npm_exe, "run", "build"]):
        proc = subprocess.run(cmd, cwd=str(desktop_dir), capture_output=True, text=True, timeout=600)
        if proc.returncode != 0:
            tail = "\n".join((proc.stderr or proc.stdout).splitlines()[-20:])
            raise DeployError(_text(
                f"Desktop build failed ({' '.join(cmd)}).\n{tail}",
                f"桌面端构建失败（{' '.join(cmd)}）：\n{tail}",
            ))
    if not (desktop_dir / "dist" / "index.html").is_file():
        raise DeployError(_text(
            "Missing client/desktop/dist/index.html after build.",
            "桌面端构建后缺少 client/desktop/dist/index.html。",
        ))
    if os.name == "nt" and not (desktop_dir / "node_modules" / "electron" / "dist" / "electron.exe").is_file():
        raise DeployError(_text("Missing electron.exe after build.", "桌面端构建后缺少 electron.exe。"))


def _run_host_init(install_dir: Path, data_dir: Path, python_exe: str) -> None:
    env = dict(os.environ)
    env["PYTHONUTF8"] = "1"
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env["YOURRADAR_HOME"] = str(data_dir.resolve())
    proc = subprocess.run(
        [python_exe, "-X", "utf8", str(install_dir / "yourradar.py"), "init"],
        cwd=str(install_dir),
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )
    if proc.returncode != 0:
        raise DeployError(_text(
            f"Data initialization failed. {proc.stderr.strip() or proc.stdout.strip()}",
            f"初始化数据目录失败：{proc.stderr.strip() or proc.stdout.strip()}",
        ))


def install_or_upgrade(
    *,
    action: str,
    install_dir: Path,
    data_dir: Path,
    mode: str,
    source_dir: Path | None = None,
    archive_path: Path | None = None,
    version: str | None = None,
    ref: str | None = None,
    repo: str = DEFAULT_GITHUB_REPO,
    expected_sha256: str | None = None,
    cache_dir: Path | None = None,
    backup_dir: Path | None = None,
    python_exe: str | None = None,
    skip_build: bool = False,
    no_backup: bool = False,
    keep_previous: bool | None = None,
    allow_prerelease: bool = False,
    dry_run: bool = False,
) -> dict[str, Any]:
    """Install or safely upgrade Rovin from clean source, verified archive, GitHub ref, or Release."""
    py_exe = python_exe or sys.executable
    install_resolved = install_dir.resolve()
    data_resolved = data_dir.resolve()

    provided_sources = sum(bool(x) for x in (source_dir, archive_path, version, ref))
    if provided_sources != 1:
        raise DeployError(_text(
            "Choose exactly one of --source, --archive, --ref or --version.",
            "请且仅指定一种来源：--source、--archive、--ref 或 --version。",
        ))

    if action == "upgrade" and not install_resolved.exists():
        raise DeployError(_text(
            f"Upgrade target not found ({install_resolved}). Use install for a fresh setup.",
            f"升级目标目录不存在：{install_resolved}（首次安装请使用 install）。",
        ))

    prereq = check_prereqs(mode=mode, python_exe=py_exe, skip_build=skip_build)
    if not prereq["ok"]:
        raise DeployError(_text("Prerequisite check failed.\n- ", "环境前置检查未通过：\n- ") + "\n- ".join(prereq["errors"]))

    validate_path_isolation(install_resolved, data_resolved, source_dir=source_dir)

    if dry_run:
        return {
            "dry_run": True,
            "action": action,
            "mode": mode,
            "install_dir": str(install_resolved),
            "data_dir": str(data_resolved),
            "prereq": prereq,
        }

    is_upgrade = install_resolved.exists() and (install_resolved / "yourradar.py").is_file()
    if keep_previous is None:
        keep_previous = True

    with tempfile.TemporaryDirectory(prefix="rovin-extract-") as extract_td:
        origin_info: dict[str, Any]
        if source_dir is not None:
            src_root = locate_source_root(source_dir)
            resolved_version = _detect_version(src_root)
            origin_info = {"type": "source", "source": str(src_root)}
        elif archive_path is not None:
            arc = archive_path.resolve()
            if not arc.is_file():
                raise DeployError(_text(f"Source archive not found ({arc}).", f"源码归档不存在：{arc}"))
            want_sha = parse_sha256_spec(expected_sha256, arc.name)
            actual_sha = sha256_file(arc)
            if want_sha and actual_sha != want_sha:
                raise DeployError(_text(
                    f"Archive SHA-256 mismatch (expected={want_sha}, actual={actual_sha}).",
                    f"归档 SHA-256 校验失败：expected={want_sha}, actual={actual_sha}",
                ))
            extract_archive_safe(arc, Path(extract_td))
            src_root = locate_source_root(Path(extract_td))
            resolved_version = _detect_version(src_root)
            origin_info = {"type": "archive", "archive": str(arc), "sha256": actual_sha}
        elif ref is not None:
            effective_cache = (cache_dir or (install_resolved.parent / "cache")).resolve()
            ref_info = fetch_github_ref(
                repo=repo,
                ref=ref,
                cache_dir=effective_cache,
                expected_sha256=expected_sha256,
            )
            extract_archive_safe(ref_info["archive"], Path(extract_td))
            src_root = locate_source_root(Path(extract_td))
            ver_base = _detect_version(src_root)
            short_sha = (ref_info["commit"] or "")[:7]
            resolved_version = f"{ver_base}+{short_sha}" if short_sha and ver_base != "source" else (short_sha or ref_info["ref"])
            origin_info = {
                "type": "github_ref",
                "repo": ref_info["repo"],
                "ref": ref_info["ref"],
                "commit": ref_info["commit"],
                "archive": str(ref_info["archive"]),
                "sha256": ref_info["sha256"],
                "reused_cache": ref_info["reused_cache"],
                "verified_checksum": ref_info["verified_checksum"],
            }
        else:
            effective_cache = (cache_dir or (install_resolved.parent / "cache")).resolve()
            rel_info = fetch_github_release(
                repo=repo,
                version=version or "latest",
                cache_dir=effective_cache,
                expected_sha256=expected_sha256,
                allow_prerelease=allow_prerelease,
            )
            extract_archive_safe(rel_info["archive"], Path(extract_td))
            src_root = locate_source_root(Path(extract_td))
            resolved_version = rel_info["tag"]
            origin_info = {
                "type": "github_release",
                "repo": rel_info["repo"],
                "tag": rel_info["tag"],
                "archive": str(rel_info["archive"]),
                "sha256": rel_info["sha256"],
                "reused_cache": rel_info["reused_cache"],
                "verified_checksum": rel_info["verified_checksum"],
            }

        install_resolved.parent.mkdir(parents=True, exist_ok=True)
        stage_dir = install_resolved.parent / f".rovin-stage-{secrets.token_hex(6)}"
        prev_tmp = install_resolved.parent / f".rovin-prev-{secrets.token_hex(6)}"
        prev_slot = install_resolved.parent / f"{install_resolved.name}.previous"
        backup_result = None

        try:
            file_count = _copy_clean_tree(src_root, stage_dir, mode=mode)
            if mode == "desktop" and not skip_build:
                _build_desktop_in_stage(stage_dir)
            _smoke_check_stage(stage_dir, py_exe)

            # Automatic consistent backup before upgrading when data_dir already exists.
            if is_upgrade and data_resolved.is_dir() and any(data_resolved.iterdir()) and not no_backup:
                bdir = (backup_dir or (install_resolved.parent / "backups")).resolve()
                bfile = bdir / f"rovin-pre-upgrade-{_timestamp_slug()}.tar.gz"
                backup_result = backup_data_dir(data_resolved, bfile)

            meta = {
                "version": resolved_version,
                "mode": mode,
                "installed_at": _utc_now(),
                "origin": origin_info,
                "file_count": file_count,
                "data_dir": str(data_resolved),
                "pre_upgrade_backup": backup_result["backup"] if backup_result else None,
            }
            (stage_dir / RELEASE_META_FILE).write_text(
                json.dumps(meta, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
            default_home = (Path.home() / ".yourradar").resolve()
            if mode == "desktop" and data_resolved != default_home:
                (stage_dir / ROVIN_HOME_FILE).write_text(str(data_resolved) + "\n", encoding="utf-8")

            # Atomic-style directory swap with non-destructive rollback on failure.
            moved_old = False
            if install_resolved.exists():
                try:
                    os.replace(install_resolved, prev_tmp)
                except PermissionError as exc:
                    raise DeployError(
                        _text(
                            f"Close the Rovin window and stop the host before replacing {install_resolved}.",
                            f"无法替换安装目录（文件正被占用，请先关闭正在运行的 Rovin 窗口和主机）：{install_resolved}",
                        )
                    ) from exc
                moved_old = True
            try:
                os.replace(stage_dir, install_resolved)
                _run_host_init(install_resolved, data_resolved, py_exe)
            except Exception as init_exc:
                # Move failed install aside first; NEVER partially delete install_resolved in-place.
                broken_tmp = install_resolved.parent / f".rovin-broken-{secrets.token_hex(6)}"
                if install_resolved.exists():
                    try:
                        os.replace(install_resolved, broken_tmp)
                    except PermissionError as lock_exc:
                        raise DeployError(
                            _text(
                                f"Upgrade initialization failed ({init_exc}). The new directory {install_resolved} is in use. Close the processes and restore the previous installation manually if available ({prev_tmp if moved_old else 'none'}).",
                                f"升级后初始化失败（{init_exc}），且新安装目录因文件被占用无法自动移开：{install_resolved}；" f"旧版本已完整保留在 {prev_tmp if moved_old else '无'}，关闭占用进程后可手工恢复。",
                            )

                        ) from lock_exc
                if moved_old and prev_tmp.exists():
                    os.replace(prev_tmp, install_resolved)
                if broken_tmp.exists():
                    _rmtree_force(broken_tmp)
                raise

            if moved_old and prev_tmp.exists():
                if keep_previous:
                    old_prev_tmp = install_resolved.parent / f".rovin-oldprev-{secrets.token_hex(6)}"
                    if prev_slot.exists():
                        try:
                            os.replace(prev_slot, old_prev_tmp)
                        except PermissionError:
                            _rmtree_force(prev_slot)
                    os.replace(prev_tmp, prev_slot)
                    if old_prev_tmp.exists():
                        _rmtree_force(old_prev_tmp)
                else:
                    _rmtree_force(prev_tmp)

            return {
                "ok": True,
                "action": "upgrade" if is_upgrade else "install",
                "version": resolved_version,
                "mode": mode,
                "install_dir": str(install_resolved),
                "data_dir": str(data_resolved),
                "file_count": file_count,
                "origin": origin_info,
                "backup": backup_result,
                "previous_dir": str(prev_slot) if (moved_old and keep_previous and prev_slot.exists()) else None,
                "warnings": prereq["warnings"],
            }
        finally:
            if stage_dir.exists():
                _rmtree_force(stage_dir)


def rollback_install(install_dir: Path, data_dir: Path, python_exe: str | None = None) -> dict[str, Any]:
    """Swap install_dir back to <install_dir>.previous and re-run host init."""
    inst = install_dir.resolve()
    prev_slot = inst.parent / f"{inst.name}.previous"
    if not prev_slot.is_dir() or not (prev_slot / "yourradar.py").is_file():
        raise DeployError(_text(f"No previous version at {prev_slot}.", f"未找到可回滚的上一版本目录：{prev_slot}"))
    failed_tmp = inst.parent / f".rovin-failed-{secrets.token_hex(6)}"
    try:
        if inst.exists():
            try:
                os.replace(inst, failed_tmp)
            except PermissionError as exc:
                raise DeployError(_text(
                    f"Cannot roll back while {inst} is in use. Close Rovin first.",
                    f"无法回滚（安装目录文件正被占用，请先关闭 Rovin）：{inst}",
                )) from exc
        os.replace(prev_slot, inst)
        _run_host_init(inst, data_dir.resolve(), python_exe or sys.executable)
        if failed_tmp.exists():
            _rmtree_force(failed_tmp)
    except Exception:
        if inst.exists() and not prev_slot.exists():
            try:
                os.replace(inst, prev_slot)
            except OSError:
                pass
        if failed_tmp.exists() and not inst.exists():
            try:
                os.replace(failed_tmp, inst)
            except OSError:
                pass
        raise
    meta = {}
    meta_file = inst / RELEASE_META_FILE
    if meta_file.is_file():
        try:
            meta = json.loads(meta_file.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {"ok": True, "install_dir": str(inst), "restored_version": meta.get("version", "unknown")}


def _default_mode() -> str:
    return "desktop" if os.name == "nt" else "server"


def _default_install_dir() -> Path:
    if os.name == "nt":
        base = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
        return base / "Rovin" / "app"
    return Path.home() / ".local" / "share" / "rovin" / "app"


def _default_data_dir() -> Path:
    return Path(os.environ.get("YOURRADAR_HOME", Path.home() / ".yourradar"))


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="rovin_deploy", description=_text(
        "Install, upgrade, package, back up and restore Rovin",
        "Rovin 正式安装、升级、打包与备份恢复工具",
    ))
    p.add_argument("--json", action="store_true", dest="as_json", help=_text("Print JSON results", "以 JSON 输出结果"))
    sub = p.add_subparsers(dest="command", required=True)

    c = sub.add_parser("check", help=_text("Check runtime and build requirements", "检查运行与构建前置条件"))
    c.add_argument("--mode", choices=["server", "desktop"], default=_default_mode())
    c.add_argument("--python", dest="python_exe")
    c.add_argument("--skip-build", action="store_true")

    pk = sub.add_parser("package", help=_text(
        "Export a clean source archive (.tar.gz or .zip) and SHA-256 file",
        "从源码导出干净可复用的 Rovin 源码包（.tar.gz/.zip）和 .sha256",
    ))
    pk.add_argument("--source", required=True, help=_text("Rovin source or monorepo", "Rovin 或 monorepo 源码目录"))
    pk.add_argument("--output", required=True, help=_text(
        "Destination archive (.tar.gz or .zip)",
        "输出归档路径（.tar.gz / .zip）",
    ))
    pk.add_argument("--version", help=_text("Override version", "显式指定版本号"))

    for name in ("install", "upgrade"):
        cmd = sub.add_parser(name, help=_text(
            "Install or upgrade while keeping user data",
            "干净安装或安全升级 Rovin（保留 .yourradar）",
        ))
        cmd.add_argument("--mode", choices=["server", "desktop"], default=_default_mode())
        cmd.add_argument("--install-dir", type=Path, default=_default_install_dir())
        cmd.add_argument("--data-dir", type=Path, default=_default_data_dir())
        cmd.add_argument("--source", type=Path, help=_text("Local source directory", "本地干净源码目录"))
        cmd.add_argument("--archive", type=Path, help=_text(
            "Local source or release archive (.tar.gz or .zip)",
            "本地源码/Release 归档包（.tar.gz/.zip）",
        ))
        cmd.add_argument("--ref", help=_text(
            "GitHub branch, tag or commit",
            "固定 GitHub 仓库分支/标签/提交（如 main，无需 Release）",
        ))
        cmd.add_argument("--version", help=_text(
            "GitHub release tag or latest",
            "固定 GitHub Release 标签（如 v1.6.2）或 latest",
        ))
        cmd.add_argument("--repo", default=DEFAULT_GITHUB_REPO, help=_text(
            f"GitHub repository (default {DEFAULT_GITHUB_REPO})",
            f"固定 GitHub 仓库（默认 {DEFAULT_GITHUB_REPO}）",
        ))
        cmd.add_argument("--sha256", help=_text(
            "Expected SHA-256 digest or checksum file",
            "期望的 SHA-256 哈希或 .sha256 文件路径",
        ))
        cmd.add_argument("--cache-dir", type=Path, help=_text("Release archive cache", "Release 归档缓存目录（可重复复用）"))
        cmd.add_argument("--backup-dir", type=Path, help=_text(
            "Automatic pre-upgrade backup directory",
            "升级前自动数据备份目录",
        ))
        cmd.add_argument("--python", dest="python_exe", help=_text("Python 3.11+ executable", "指定 Python 3.11+ 解释器路径"))
        cmd.add_argument("--skip-build", action="store_true", help=_text(
            "Skip npm ci && npm run build for desktop",
            "跳过桌面端 npm ci && npm run build",
        ))
        cmd.add_argument("--no-backup", action="store_true", help=_text("Skip the pre-upgrade backup", "跳过升级前自动备份"))
        cmd.add_argument("--keep-previous", action="store_true", default=None, help=_text(
            "Keep previous version for rollback",
            "保留上一版本以支持快速回滚",
        ))
        cmd.add_argument("--no-keep-previous", action="store_false", dest="keep_previous")
        cmd.add_argument("--allow-prerelease", action="store_true", help=_text(
            "Permit pre-releases",
            "允许安装 prerelease 版本",
        ))
        cmd.add_argument("--dry-run", action="store_true", help=_text(
            "Check paths and prerequisites without installing",
            "仅校验路径与前置依赖，不写入磁盘",
        ))

    bk = sub.add_parser("backup", help=_text(
        "Back up .yourradar with consistent SQLite snapshots",
        "对 .yourradar 执行 SQLite 一致性快照备份",
    ))
    bk.add_argument("--data-dir", type=Path, default=_default_data_dir())
    bk.add_argument("--output", type=Path, required=True, help=_text("Output .tar.gz", "输出 .tar.gz 路径"))

    rs = sub.add_parser("restore", help=_text("Verify and restore a .yourradar backup", "校验并恢复 .yourradar 备份"))
    rs.add_argument("--backup", type=Path, required=True, help=_text("Backup .tar.gz", "备份 .tar.gz 路径"))
    rs.add_argument("--data-dir", type=Path, default=_default_data_dir())
    rs.add_argument("--sha256", help=_text("Expected SHA-256 digest or checksum file", "期望的 SHA-256 哈希或 .sha256 文件"))
    rs.add_argument("--force", action="store_true", help=_text(
        "Restore into a nonempty directory and keep the old one as .pre-restore-*",
        "允许覆盖非空目标目录（旧目录自动另存为 .pre-restore-*）",
    ))

    rb = sub.add_parser("rollback", help=_text(
        "Restore the previous installation from <install-dir>.previous",
        "将安装目录回滚到上一版本（<install-dir>.previous）",
    ))
    rb.add_argument("--install-dir", type=Path, default=_default_install_dir())
    rb.add_argument("--data-dir", type=Path, default=_default_data_dir())
    rb.add_argument("--python", dest="python_exe")

    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        if args.command == "check":
            res = check_prereqs(mode=args.mode, python_exe=args.python_exe, skip_build=args.skip_build)
            code = 0 if res["ok"] else 1
        elif args.command == "package":
            res = package_clean_source(Path(args.source), Path(args.output), version=args.version)
            code = 0
        elif args.command in ("install", "upgrade"):
            res = install_or_upgrade(
                action=args.command,
                install_dir=args.install_dir,
                data_dir=args.data_dir,
                mode=args.mode,
                source_dir=args.source,
                archive_path=args.archive,
                version=args.version,
                ref=args.ref,
                repo=args.repo,
                expected_sha256=args.sha256,
                cache_dir=args.cache_dir,
                backup_dir=args.backup_dir,
                python_exe=args.python_exe,
                skip_build=args.skip_build,
                no_backup=args.no_backup,
                keep_previous=args.keep_previous,
                allow_prerelease=args.allow_prerelease,
                dry_run=args.dry_run,
            )
            code = 0
        elif args.command == "backup":
            res = backup_data_dir(args.data_dir, args.output)
            code = 0
        elif args.command == "restore":
            res = restore_data_dir(args.backup, args.data_dir, force=args.force, expected_sha256=args.sha256)
            code = 0
        elif args.command == "rollback":
            res = rollback_install(args.install_dir, args.data_dir, python_exe=args.python_exe)
            code = 0
        else:
            raise DeployError(_text(f"Unknown command {args.command}", f"未知命令：{args.command}"))
    except DeployError as exc:
        if args.as_json:
            print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False, indent=2))
        else:
            print(_text(f"[Rovin Deploy] Error - {exc}", f"[Rovin Deploy] 错误：{exc}"), file=sys.stderr)
        return 1

    if args.as_json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    return code


if __name__ == "__main__":
    raise SystemExit(main())
