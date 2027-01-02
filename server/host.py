import base64
import ipaddress
import json
import os
import re
import secrets
import shutil
import ssl
import subprocess

from core.settings import HOME, ROOT, WORK, ENGINES, LOCK, atomic, config, models, save_config
from core.tools.radar.messages import service_error
from core.language import content_language, language_explicit, set_content_language
from core.runtime import jobs
from core.tools.radar.mobile import create_mobile_http_server


HOST_VERSION = "0.1.4-beta"


def profile(data):
    path = WORK / "docs" / "ME.md"
    with LOCK:
        if path.is_symlink() or path.resolve() != WORK.resolve() / "docs" / "ME.md":
            raise ValueError()
        current = path.read_text(encoding="utf-8") if path.exists() else ""
        if "text" in data:
            text = data["text"]
            if not isinstance(text, str) or len(text.encode("utf-8")) > 65536:
                return service_error("profile_size")
            if data.get("original") != current:
                return service_error("profile_conflict")
            atomic(path, text)
            current = text
        return {"text": current}


def save_files(files):
    if not isinstance(files,list) or not 1 <= len(files) <= 8:
        raise ValueError()
    if (WORK / "attachments").resolve() != WORK.resolve() / "attachments":
        raise ValueError()
    folder = WORK / "attachments" / secrets.token_hex(16)
    folder.mkdir(parents=True)
    remaining = 25 * 1024 * 1024
    paths = []
    try:
        for i, item in enumerate(files,1):
            name = re.sub(r"[^\w.-]", "_", item["name"])[-112:]
            if not re.search(r"\.(png|jpe?g|webp|gif|pdf|txt|md|csv|html?|json)$",name,re.I):
                raise ValueError()
            data = base64.b64decode(item["data"],validate=True)
            remaining -= len(data)
            if remaining < 0:
                raise ValueError()
            file = folder / f"{i}-{name}"
            file.write_bytes(data)
            paths.append(file.relative_to(WORK).as_posix())
        heading = ("Attachments (workspace-relative paths, read as reference material)"
                   if content_language(HOME) == "en" else "附件（工作区相对路径，按资料读取）")
        return "\n\n" + heading + "\n" + "\n".join(paths)
    except Exception:
        shutil.rmtree(folder,ignore_errors=True)
        raise


def week(end):
    from datetime import date, timedelta
    import sqlite3
    from contextlib import closing
    from core.tools.radar.mobile import beijing_day_utc_bounds
    days = [(date.fromisoformat(end)-timedelta(days=i)).isoformat() for i in range(6,-1,-1)]
    with closing(sqlite3.connect((HOME/"radar.db").as_uri()+"?mode=ro", uri=True)) as db:
        rows = db.execute("""
            SELECT date(i.fetched_at, '+8 hours'), count(DISTINCT i.group_id),
              count(DISTINCT CASE WHEN t.decision='keep' THEN i.group_id END),
              count(DISTINCT CASE WHEN r.decision='selected' THEN i.group_id END)
            FROM items i LEFT JOIN triage_results t ON t.group_id=i.group_id
              LEFT JOIN story_reviews r ON r.group_id=i.group_id
            WHERE i.fetched_at>=? AND i.fetched_at<? GROUP BY 1""",
            (beijing_day_utc_bounds(days[0])[0], beijing_day_utc_bounds(end)[1]))
        counts={d:values for d,*values in rows}
    return {"days":[{"date":d,"values":counts.get(d,[0,0,0])} for d in days]}


def recent_screenings():
    """One entry per recorded run. Never send raw provider errors or prompts."""
    import sqlite3
    from contextlib import closing
    path = HOME / "radar.db"
    if not path.exists():
        return []
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as db:
        db.row_factory = sqlite3.Row
        rows = db.execute("""
            SELECT id, started_at, finished_at, model, scanned_groups, kept_groups,
                   dropped_groups, urgent_groups, batches_ok, batches_failed,
                   prompt_tokens, cached_tokens, completion_tokens, total_tokens,
                   wake_triggered, error
            FROM triage_runs
            WHERE scanned_groups > 0 OR batches_ok > 0 OR batches_failed > 0 OR error <> ''
            ORDER BY started_at DESC, id DESC LIMIT 60
        """)
        results = []
        for row in rows:
            run = dict(row)
            error = run.pop("error")
            match = re.search(r"\bHTTP\s+([45]\d\d)\b", error)
            run["http"] = match[1] if match else None
            run["failed"] = bool(run["batches_failed"] or error)
            results.append(run)
        return results


def control(action, payload):
    if action == "schedule":
        from core.tools.radar.triage import schedule
        return schedule(HOME / "TRIAGE_CONFIG.json", payload)
    if action=="week":
        return week(payload["date"])
    if action == "opportunities":
        import sqlite3
        ids = payload["ids"]
        if not isinstance(ids,list) or not all(isinstance(i,str) and i for i in ids):
            raise ValueError()
        restore = payload.get("restore") is True
        db = sqlite3.connect(HOME/"radar.db")
        try:
            with db:
                db.executemany("UPDATE opportunities SET status=? WHERE id=? AND status "+
                               ("='dismissed'" if restore else "NOT IN ('archived','dismissed')"),
                               [(("tracking" if restore else "dismissed"),i) for i in ids])
            return {"ok":True}
        finally:
            db.close()
    if action == "profile":
        return profile(payload)
    if action in ("config", "save", "language"):
        with LOCK:
            if action == "language":
                set_content_language(HOME, payload["contentLanguage"])
            cfg = save_config(payload) if action == "save" else config()
            return {**cfg, "hostVersion": HOST_VERSION, "contentLanguage": content_language(HOME),
                    "contentLanguageExplicit": language_explicit(HOME)}
    if action == "agents":
        env = {k:v for k,v in os.environ.items() if not k.startswith("YOURRADAR_")}
        check = subprocess.run(["node",str(ROOT/"core/harness/models.ts"),"detect"],
                               cwd=WORK,env=env,timeout=10,capture_output=True,check=True)
        return json.loads(check.stdout)
    if action == "native":
        engine = payload.get("engine")
        if engine not in ENGINES:
            raise ValueError()
        env = {k:v for k,v in os.environ.items() if not k.startswith("YOURRADAR_")}
        instance = payload.get("nativeId", "")
        if not isinstance(instance, str) or (instance and not re.fullmatch("[a-f0-9]{16,64}", instance)):
            raise ValueError()
        result = subprocess.run(["node",str(ROOT/"core/harness/models.ts"),engine,instance],
                                cwd=WORK,env=env,timeout=14,capture_output=True,check=True)
        return json.loads(result.stdout)
    if action == "models":
        return models(payload)
    if action == "automation":
        if "stop" in payload:
            jobs.stop(jobs.AUTOMATION, payload["stop"])
        result = {"turns": jobs.history(jobs.AUTOMATION, payload.get("before"))}
        if payload.get("screenings") is True:
            result["screenings"] = recent_screenings()
        return result
    if action == "threads":
        return jobs.thread_list()
    if action == "thread":
        error = jobs.edit_thread(payload["thread"], payload["action"], payload.get("title"))
        return {"error": error} if error else jobs.thread_list()
    thread = payload.get("thread")
    if thread is None:
        with jobs.state() as db:
            thread = jobs.primary(db)
    if action == "send":
        cfg = config()
        if not cfg["agent"]:
            return service_error("agent_missing")
        if cfg["engine"]=="api" and (not cfg["hasKey"] or not cfg["endpoint"]):
            return service_error("agent_connection")
        text = payload["text"]
        if payload.get("files"):
            text += save_files(payload["files"])
        jobs.send(text,thread,payload.get("effort","auto"),payload.get("review"))
    elif action == "approval":
        return jobs.approval(thread,payload)
    elif action == "stop":
        jobs.stop(thread)
    elif action != "history":
        raise ValueError()
    return {"turns":jobs.history(thread,payload.get("before")), "approval":jobs.approval(thread)}


def desktop_event(port, create=False):
    """Signal an existing Windows host without saving the bearer token to disk."""
    import ctypes
    from ctypes import wintypes
    kernel = ctypes.WinDLL("kernel32",use_last_error=True)
    name = "Local\\YourRadar.Desktop." + str(port)
    kernel.CreateEventW.restype = kernel.OpenEventW.restype = wintypes.HANDLE
    if create:
        handle = kernel.CreateEventW(None, False, False, name)
        if not handle:
            raise ctypes.WinError()
        return wintypes.HANDLE(handle)
    handle = kernel.OpenEventW(2, False, name)
    if not handle:
        return False
    try:
        return bool(kernel.SetEvent(wintypes.HANDLE(handle)))
    finally:
        kernel.CloseHandle(wintypes.HANDLE(handle))


def launch_desktop(exe, desktop, env, port):
    import threading
    import ctypes
    event = desktop_event(port, create=True)
    def watch():
        while ctypes.windll.kernel32.WaitForSingleObject(event, 0xFFFFFFFF)==0:
            subprocess.Popen([str(exe),str(desktop)],cwd=desktop,env=env)
    threading.Thread(target=watch,daemon=True).start()
    subprocess.Popen([str(exe),str(desktop)],cwd=desktop,env=env)


def server(args, *, local_token=None):
    tls = None
    if args.cert and args.key:
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.load_cert_chain(args.cert,args.key)
    addr = ipaddress.ip_address(args.host)
    if addr.is_unspecified or not addr.is_loopback and not tls:
        raise ValueError('Only local addresses are allowed. For LAN or Tailscale use --cert and --key.' if content_language(HOME) == "en" else "仅允许指定本机地址。局域网或 Tailscale 需要 --cert 和 --key。")
    token = local_token or os.getenv("YOURRADAR_TOKEN") or secrets.token_urlsafe(32)
    def dispatch(action, data):
        if action == "direct":
            return http.direct.manage(data.get("action"))
        return control(action, data)
    http = create_mobile_http_server(HOME/"radar.db", host=args.host, port=args.port,
                                     token=token, quiet=True, control=dispatch, tls=tls)
    if not tls:
        from server.tailnet import Direct
        http.direct = Direct(http.server_port, control)
        if getattr(args,"tailscale",False) or http.direct.pref.exists():
            result=http.direct.manage("start")
            print("Tailscale", result.get("address") or result.get("error"), flush=True)
    print("Rovin", "https" if tls else "http", args.host, http.server_port, flush=True)
    if not local_token and not os.getenv("YOURRADAR_TOKEN"):
        print('Access token for this session (only share with your own devices)' if content_language(HOME) == "en" else "本次访问令牌（仅交给自己的设备）", token, flush=True)
    if getattr(args,"desktop",False):
        if args.host!="127.0.0.1" or tls:
            raise ValueError('Quick launch requires a loopback address.' if content_language(HOME) == "en" else "桌面快捷启动仅允许本机回环")
        desktop = ROOT/"client/desktop"
        exe = desktop/"node_modules/electron/dist/electron.exe"
        if not exe.is_file() or not (desktop/"dist/index.html").is_file():
            raise FileNotFoundError('Run npm ci and npm run build in client/desktop first.' if content_language(HOME) == "en" else "请先在 client/desktop 运行 npm ci 和 npm run build")
        env = {k:v for k,v in os.environ.items() if not k.startswith("YOURRADAR_")}
        env.update(YOURRADAR_DESKTOP_PORT=str(http.server_port),YOURRADAR_DESKTOP_TOKEN=token)
        env.pop("ELECTRON_RUN_AS_NODE", None)
        env["YOURRADAR_HOST_PID"] = str(os.getpid())
        env["YOURRADAR_ATTACHMENTS"] = str(WORK/"attachments")
        launch_desktop(exe, desktop, env, http.server_port)
    return http
