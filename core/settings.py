"""Single-user host settings. Keep credentials out of SQLite and the workspace."""
import base64
import ctypes
import json
import os
import re
import secrets
import stat
import threading
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

from core.tools.radar.messages import service_error

ROOT = Path(__file__).resolve().parents[1]
# Embedded host and its CLI wrappers must share the installer profile even
# when launched from the Start menu with no inherited environment.
_bundled = (ROOT / "launcher.py").is_file() and (ROOT / "python/pythonw.exe").is_file()
_default_home = Path(os.environ["LOCALAPPDATA"]) / "Rovin/Data" if _bundled else Path.home() / ".yourradar"
HOME = Path(os.environ.get("YOURRADAR_HOME", _default_home)).resolve()
WORK = HOME / "workspace"
LOCK = threading.RLock()
ENGINES = ("opencode", "codex", "antigravity", "claude", "cursor", "api")


def _is_windows():
    return os.name == "nt"


def _has_control_chars(value):
    return any(ord(ch) < 32 or ord(ch) == 127 for ch in value)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


safe_open = urllib.request.build_opener(NoRedirect).open


def _fsync_dir(directory):
    if _is_windows():
        return
    flags = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(directory, flags)
    except OSError:
        return
    try:
        os.fsync(fd)
    except OSError:
        pass
    finally:
        os.close(fd)


def atomic(path, text, *, mode=None):
    path = Path(path)
    tmp = path.with_name(path.name + "." + secrets.token_hex(6))
    try:
        if mode is not None and not _is_windows():
            flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
            fd = os.open(tmp, flags, mode)
            try:
                if hasattr(os, "fchmod"):
                    os.fchmod(fd, mode)
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    fd = -1
                    f.write(text)
                    f.flush()
                    os.fsync(f.fileno())
            finally:
                if fd >= 0:
                    os.close(fd)
        else:
            with open(tmp, "x", encoding="utf-8") as f:
                f.write(text)
                f.flush()
                os.fsync(f.fileno())
        os.replace(tmp, path)
        _fsync_dir(path.parent)
    finally:
        tmp.unlink(missing_ok=True)


def protect(data, decrypt=False):
    from ctypes import wintypes
    class Blob(ctypes.Structure):
        _fields_ = [("size", wintypes.DWORD), ("ptr", ctypes.c_void_p)]
    source = ctypes.create_string_buffer(data)
    inp = Blob(len(data), ctypes.addressof(source))
    output = Blob()
    api = ctypes.windll.crypt32
    call = api.CryptUnprotectData if decrypt else api.CryptProtectData
    if not call(ctypes.byref(inp), None, None, None, None, 1, ctypes.byref(output)):
        raise ctypes.WinError()
    try:
        return ctypes.string_at(output.ptr, output.size)
    finally:
        ctypes.windll.kernel32.LocalFree(ctypes.c_void_p(output.ptr))


def endpoint_url(raw):
    url = raw.strip().rstrip("/")
    parsed = urlsplit(url)
    if url and ("\\" in url or parsed.netloc.find("@") >= 0 or any(ord(ch)<=32 for ch in url) or not parsed.hostname or parsed.username or parsed.password or parsed.query
                or parsed.fragment or parsed.scheme != "https" and not (
                    parsed.scheme == "http" and parsed.hostname in {"127.0.0.1", "::1", "localhost"})):
        raise ValueError("需要 HTTPS 或本机回环地址")
    return url


def _fchmod_dir_no_follow(directory, mode):
    if _is_windows() or not hasattr(os, "fchmod"):
        return
    flags = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(directory, flags)
    except OSError:
        return
    try:
        os.fchmod(fd, mode)
    except OSError:
        pass
    finally:
        os.close(fd)


def _read_connection_file(path):
    if path.is_symlink():
        raise ValueError("配置文件不能是符号链接")
    if not path.exists():
        return {}
    if not path.is_file():
        raise ValueError("配置文件无效")
    if not _is_windows():
        flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(path, flags)
        try:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode):
                raise ValueError("配置文件无效")
            with os.fdopen(fd, "r", encoding="utf-8") as f:
                fd = -1
                data = json.load(f)
                if not isinstance(data, dict):
                    raise ValueError("配置文件格式无效")
                if stat.S_IMODE(st.st_mode) & 0o077:
                    if hasattr(os, "fchmod"):
                        try:
                            os.fchmod(f.fileno(), 0o600)
                        except OSError:
                            pass
            return data
        finally:
            if fd >= 0:
                os.close(fd)
    data = json.loads(path.read_text("utf-8"))
    if not isinstance(data, dict):
        raise ValueError("配置文件格式无效")
    return data


def _write_connection_file(path, data):
    if path.is_symlink():
        raise ValueError("配置文件不能是符号链接")
    try:
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=False)
    except FileExistsError:
        pass
    else:
        _fchmod_dir_no_follow(path.parent, 0o700)
    atomic(path, json.dumps(data, ensure_ascii=False, indent=2), mode=0o600)


def _load_stored_credential(data, expected_endpoint):
    if not expected_endpoint:
        return False, ""
    if _is_windows():
        encrypted = data.get("protected")
        if not isinstance(encrypted, str) or not encrypted:
            return False, ""
        try:
            raw = protect(base64.b64decode(encrypted), True)
            parsed = json.loads(raw)
        except (OSError, ValueError, TypeError, json.JSONDecodeError):
            return False, ""
        if (not isinstance(parsed, list) or len(parsed) != 2
                or not isinstance(parsed[0], str) or not isinstance(parsed[1], str)):
            return False, ""
        try:
            stored_url = endpoint_url(parsed[0])
        except ValueError:
            return False, ""
        stored_key = parsed[1].strip()
        if stored_url == expected_endpoint and stored_key and not _has_control_chars(stored_key):
            return True, stored_key
        return False, ""
    cred = data.get("credential")
    if not isinstance(cred, dict):
        return False, ""
    raw_url = cred.get("endpoint")
    raw_key = cred.get("key")
    if not isinstance(raw_url, str) or not isinstance(raw_key, str):
        return False, ""
    try:
        stored_url = endpoint_url(raw_url)
    except ValueError:
        return False, ""
    stored_key = raw_key.strip()
    if stored_url == expected_endpoint and stored_key and not _has_control_chars(stored_key):
        return True, stored_key
    return False, ""


def config(secret=False):
    with LOCK:
        path = HOME / "connection.json"
        data = _read_connection_file(path)
        out = {
            k: data.get(k, "") if isinstance(data.get(k, ""), str) else ""
            for k in ("endpoint", "triage", "agent", "engine", "nativeId")
        }
        out["engine"] = out["engine"] or "opencode"
        out["endpoint"] = endpoint_url(out["endpoint"])
        env_key = os.getenv("YOURRADAR_API_KEY", "").strip()
        if env_key:
            if _has_control_chars(env_key):
                raise ValueError("环境变量密钥包含非法字符")
            out["endpoint"] = endpoint_url(os.getenv("YOURRADAR_API_URL", ""))
            has_key, key = True, env_key
        else:
            has_key, key = _load_stored_credential(data, out["endpoint"])
        out.update(hasKey=bool(has_key), managed=bool(env_key), canStore=True)
        # Legacy connections supply both roles until the first independent save.
        screen = data.get("screening")
        if isinstance(screen, dict):
            screen_url = endpoint_url(screen["endpoint"])
            screen_has, screen_key = _load_stored_credential(screen, screen_url)
        else:
            screen_url, screen_has, screen_key = out["endpoint"], has_key, key
        out.update(triageEndpoint=screen_url, triageHasKey=bool(screen_has),
                   triageManaged=bool(env_key) and screen is None)
        if secret:
            out.update(key=key, triageKey=screen_key)
        return out


def _connection(url, raw_key, clear, previous_url, previous_key):
    if raw_key is None:
        raw_key = ""
    if not isinstance(raw_key, str) or len(raw_key) > 4096 or _has_control_chars(raw_key):
        raise ValueError()
    key = raw_key.strip()
    if clear and key:
        raise ValueError("不能同时保存和移除密钥。")
    if not key and url == previous_url and not clear:
        key = previous_key
    result = {"endpoint": url}
    if key:
        if not url:
            raise ValueError("请先填写 API 地址。")
        if _is_windows():
            wrapped = protect(json.dumps([url, key]).encode())
            result["protected"] = base64.b64encode(wrapped).decode()
        else:
            result["credential"] = {"version": 1, "endpoint": url, "key": key}
    return result


def save_config(payload):
    if not isinstance(payload, dict):
        raise ValueError()
    with LOCK:
        path = HOME / "connection.json"
        raw_disk = _read_connection_file(path)
        old = config(True)
        new = {}
        for k in ("engine", "agent", "triage", "endpoint"):
            val = payload.get(k)
            if not isinstance(val, str):
                raise ValueError()
            new[k] = val.strip()
        new["endpoint"] = endpoint_url(new["endpoint"])
        if new["engine"] not in ENGINES or any(len(v) > 1024 or _has_control_chars(v) for v in new.values()):
            raise ValueError()
        instance = payload.get("nativeId", old["nativeId"] if new["engine"] == old["engine"] else "")
        if not isinstance(instance, str) or (instance and not re.fullmatch("[a-f0-9]{16,64}", instance)):
            raise ValueError()
        if instance and new["engine"] != "api":
            new["nativeId"] = instance
        key = payload.get("key", "")
        clear_key = payload.get("clearKey") is True
        if old["managed"]:
            if key or clear_key or new["endpoint"] != old["endpoint"]:
                return service_error("managed_connection")
            disk_endpoint = raw_disk.get("endpoint", "")
            new["endpoint"] = endpoint_url(disk_endpoint) if isinstance(disk_endpoint, str) else ""
            if _is_windows() and isinstance(raw_disk.get("protected"), str) and raw_disk["protected"]:
                new["protected"] = raw_disk["protected"]
            elif not _is_windows() and isinstance(raw_disk.get("credential"), dict):
                new["credential"] = raw_disk["credential"]
        else:
            if clear_key and key:
                return service_error("key_conflict")
            if key and not new["endpoint"]:
                return service_error("endpoint_missing")
            new.update(_connection(new["endpoint"], key, clear_key, old["endpoint"], old["key"]))
        if "triageEndpoint" in payload:
            url = endpoint_url(payload["triageEndpoint"])
            if len(url) > 1024:
                raise ValueError()
            if old["triageManaged"]:
                if url != old["triageEndpoint"] or payload.get("triageKey") or payload.get("clearTriageKey"):
                    return service_error("managed_connection")
            else:
                new["screening"] = _connection(url, payload.get("triageKey"),
                    payload.get("clearTriageKey") is True, old["triageEndpoint"], old["triageKey"])
        elif "screening" in raw_disk:
            new["screening"] = raw_disk["screening"]
        _write_connection_file(path, new)
        return config()


def models(payload):
    if not isinstance(payload, dict):
        raise ValueError()
    saved = config(True)
    screen = payload.get("role") == "triage"
    saved_url = saved["triageEndpoint" if screen else "endpoint"]
    raw_url = payload.get("endpoint", saved_url)
    raw_key = payload.get("key", "")
    if raw_key is None:
        raw_key = ""
    if not isinstance(raw_url, str) or not isinstance(raw_key, str):
        raise ValueError()
    url = endpoint_url(raw_url)
    provided_key = raw_key.strip()
    if len(provided_key) > 4096 or _has_control_chars(provided_key):
        raise ValueError()
    key = provided_key or (saved["triageKey" if screen else "key"] if url == saved_url else "")
    if not url or not key:
        return service_error("credentials_missing")
    req = urllib.request.Request(url + "/models", headers={"Authorization": "Bearer " + key})
    with safe_open(req, timeout=12) as response:
        rows = json.loads(response.read(2_000_000))["data"]
    return {"models": sorted(set(row["id"] for row in rows if isinstance(row.get("id"), str)))}
