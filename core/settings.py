"""Single-user host settings. Keep credentials out of SQLite and the workspace."""
import base64
import ctypes
import json
import os
import secrets
import threading
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
HOME = Path(os.environ.get("YOURRADAR_HOME", Path.home() / ".yourradar")).resolve()
WORK = HOME / "workspace"
LOCK = threading.RLock()
ENGINES = ("opencode", "codex", "antigravity", "claude", "cursor", "api")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


safe_open = urllib.request.build_opener(NoRedirect).open


def atomic(path, text):
    tmp = path.with_name(path.name + "." + secrets.token_hex(6))
    try:
        with open(tmp, "x", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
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


def model_id(model):
    return model.strip().casefold().rsplit("/", 1)[-1]


def config(secret=False):
    with LOCK:
        path = HOME / "connection.json"
        data = json.loads(path.read_text("utf-8")) if path.exists() else {}
        out = {k: data.get(k, "") for k in ("endpoint", "triage", "agent", "engine")}
        out["engine"] = out["engine"] or "opencode"
        out["endpoint"] = endpoint_url(out["endpoint"])
        if out["agent"] and model_id(out["agent"]) == model_id(out["triage"]):
            raise ValueError("初筛与 Agent 请选择不同的模型")
        encrypted = data.get("protected")
        env_key = os.getenv("YOURRADAR_API_KEY", "")
        if env_key:
            out["endpoint"] = endpoint_url(os.getenv("YOURRADAR_API_URL", ""))
        out.update(hasKey=bool(env_key or encrypted), managed=bool(env_key), canStore=os.name == "nt")
        if secret:
            out["key"] = env_key
            if encrypted and not env_key:
                url, key = json.loads(protect(base64.b64decode(encrypted), True))
                if url == out["endpoint"]:
                    out["key"] = key
        return out


def save_config(payload):
    with LOCK:
        old = config(True)
        new = {k: payload[k].strip() for k in ("engine", "agent", "triage", "endpoint")}
        new["endpoint"] = endpoint_url(new["endpoint"])
        if new["engine"] not in ENGINES or any(len(v)>1024 or "\n" in v for v in new.values()):
            raise ValueError()
        if new["agent"] and model_id(new["agent"]) == model_id(new["triage"]):
            return {"error": "初筛与 Agent 请选择不同的模型。"}
        key = payload.get("key", "").strip()
        if old["managed"] and (key or new["endpoint"] != old["endpoint"]):
            return {"error": "共享连接已由主机环境变量管理。"}
        if not old["managed"]:
            if not key and old["endpoint"] == new["endpoint"] and not payload.get("clearKey"):
                key = old["key"]
            if key:
                if os.name != "nt":
                    return {"error": "请在主机设置 YOURRADAR_API_URL 和 YOURRADAR_API_KEY。"}
                if not new["endpoint"]:
                    return {"error": "请先填写共享 API 地址。"}
                wrapped = protect(json.dumps([new["endpoint"], key]).encode())
                new["protected"] = base64.b64encode(wrapped).decode()
        atomic(HOME / "connection.json", json.dumps(new, ensure_ascii=False, indent=2))
        return config()


def models(payload):
    saved = config(True)
    url = endpoint_url(payload.get("endpoint", saved["endpoint"]))
    key = payload.get("key", "").strip() or (saved["key"] if url == saved["endpoint"] else "")
    if not url or not key:
        return {"error": "请先填写 API 地址和密钥。"}
    req = urllib.request.Request(url + "/models", headers={"Authorization": "Bearer " + key})
    with safe_open(req, timeout=12) as response:
        rows = json.loads(response.read(2_000_000))["data"]
    return {"models": sorted(set(row["id"] for row in rows if isinstance(row.get("id"), str)))}
