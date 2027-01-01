"""Rovin host and CLI. Python 3.11+ with SQLite FTS5."""
import argparse
import json
import os
import shlex
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

from core.settings import HOME, ROOT, WORK, atomic, config
from core.tools.radar import cli
from core.tools.radar.db import IntelligenceDB
from core.tools.radar.triage import DEFAULT_TRIAGE_PROMPT, TriageConfig
from core.tools.radar.sources import source_cli
from core.runtime import jobs


_BUNDLED_SKILL_HASHES = frozenset({
    "20f720182939c8dd2cb12f230c74306d1f171387bf27740db59836ac5a5af4fc",  # 0.1.2 Beta
    "9ae38cc077d952353079a8400c8f26e7326d19fa4c45d1c38724672fffcdfa73",
    "9b04d1022fa51044ab5de2b85dc949333d6097e6a52430d025ef8c1fb104dbc1",
    "f076098fa35554b44499d2fff41ec0e4d93a8de492ef738fd292f7f2e3f8c27a",
    "b906d9f87754b73d8e2428410a44cb46da742f4460f2da461eea0eabdcd310ac",  # pre-targeted-consumption guide
    "6752e73ecaa04a925db3c1ad0e8e354aa6faeea3fc4e8b44a11bad148ffb4b43",  # legacy pre-global-interval
    "491ef139c3bdf572e13c2b51450a2a2ea68212d5c90304aa869768ca16e71a81",  # git HEAD template
    "a5c9ac2c05cd3752c93087a5e28c8d06903c08f6ef485676104e7a08f7175fc2",  # pre-interests/sources template
})


def initialize():
    HOME.mkdir(mode=0o700, parents=True, exist_ok=True)
    for name in ("docs/workdesk", "tools/custom", "bin"):
        (WORK / name).mkdir(parents=True, exist_ok=True)
    for name in ("AGENTS.md","docs/ME.md","docs/GUIDE.md","skills/yourradar/SKILL.md"):
        dst = WORK / name
        # Refresh only unmodified bundled guides; preserve user customizations.
        previous = {
            "AGENTS.md": {"cc87bd53b585f9424bd908c991ac6236be647c667c2c797c8dc91a8323ac4481"},
            "docs/GUIDE.md": {"5c05e68a910d9eb17b539006a12353003f04516ed0b8fc1374f6617c6bea4d74"},
            "skills/yourradar/SKILL.md": _BUNDLED_SKILL_HASHES,
        }
        if name in previous and dst.is_file():
            import hashlib
            if hashlib.sha256(dst.read_text("utf-8").encode()).hexdigest() in previous[name]:
                atomic(dst,(ROOT/"core"/name).read_text("utf-8"))
        if not dst.exists():
            dst.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(ROOT/"core"/name,dst)
    for name, text in {
        "sources.json": (ROOT/"core/tools/radar/sources.json").read_text("utf-8"),
        "TRIAGE_PROMPT.md": DEFAULT_TRIAGE_PROMPT, "TRIAGE_CONFIG.json":json.dumps({"enabled":False, "fetch_interval_minutes":60, "analysis_interval_hours":0, "keep_days":90}, indent=2),
        "RADAR.json":"[]", "screening-profile.md":""
    }.items():
        if not (HOME/name).exists():
            atomic(HOME/name,text)
    for command in ("radar","runtime"):
        args = [sys.executable,"-X","utf8",str(ROOT/"rovin.py"),command]
        if os.name == "nt":
            script = WORK/"bin"/(command+".cmd")
            body = "@echo off\n@" + subprocess.list2cmdline(args) + " %*\n"
        else:
            script = WORK/"bin"/command
            body = '#!/bin/sh\nexec '+shlex.join(args)+' "$@"\n'
        if not script.exists() or script.read_text("utf-8")!=body:
            atomic(script,body)
            script.chmod(0o700)


def collect_once(stop):
    path = HOME / "TRIAGE_CONFIG.json"

    def paused():
        cadence = TriageConfig(api_key="")
        cadence.apply_json_overrides(path)
        return stop.is_set() or not cadence.enabled

    if paused():
        return
    sources = cli.configured_sources(os.getenv("YOURRADAR_SOURCES", str(cli.DEFAULT_SOURCES_PATH)))
    with IntelligenceDB(os.getenv("YOURRADAR_DB", str(cli.DEFAULT_DB_PATH))) as db:
        result = cli.fetch_sources(db, sources, together=True, should_stop=paused)
        if paused():
            return
        if result["attempted"]:
            cfg = TriageConfig.from_env(config_path=path)
            if cfg.enabled and cfg.model and cfg.api_key and cfg.base_url:
                cli.run_triage(db, cfg, radar_path=cli.DEFAULT_RADAR_PATH,
                               me_path=cli.DEFAULT_ME_PATH, prompt_path=cli.DEFAULT_TRIAGE_PROMPT_PATH,
                               should_stop=paused)


def collect(stop):
    next_prune = 0
    while not stop.is_set():
        try:
            collect_once(stop)
            if not stop.is_set() and time.time() >= next_prune:
                cadence = TriageConfig(api_key="")
                cadence.apply_json_overrides(HOME/"TRIAGE_CONFIG.json")
                if cadence.keep_days:
                    with IntelligenceDB(HOME/"radar.db") as db:
                        db.prune_old_items(keep_days=cadence.keep_days,
                                           protect_pending=bool(config()["triage"]))
                next_prune = time.time() + 86400
        except Exception as exc:
            print("Radar:", type(exc).__name__, file=sys.stderr)
        stop.wait(60)


def _read_env_token():
    token = os.getenv("YOURRADAR_TOKEN", "").strip()
    if token:
        return token
    token_file = os.getenv("YOURRADAR_TOKEN_FILE")
    candidates = (Path(token_file),) if token_file else (Path("/etc/yourradar/env"), HOME / ".env")
    for candidate in candidates:
        if candidate.is_file():
            try:
                for line in candidate.read_text(encoding="utf-8").splitlines():
                    if line.startswith("YOURRADAR_TOKEN="):
                        val = line.split("=", 1)[1].strip().strip("\"'")
                        if val:
                            return val
            except OSError:
                pass
    return ""


def _pair_host_url(local_url, https_port):
    ts_bin = shutil.which("tailscale") or (
        r"C:\Program Files\Tailscale\tailscale.exe" if os.name == "nt" else ""
    )
    if not ts_bin or not Path(ts_bin).exists():
        print("错误：未检测到 Tailscale，请先安装并登录 Tailscale。", file=sys.stderr)
        return None
    try:
        status_out = subprocess.check_output([ts_bin, "status", "--json"], text=True, timeout=8, stderr=subprocess.PIPE)
        net = json.loads(status_out)
    except Exception as exc:
        print(f"错误：读取 Tailscale 状态失败：{exc}", file=sys.stderr)
        return None
    dns = (net.get("Self") or {}).get("DNSName", "").rstrip(".")
    if not (net.get("Self") or {}).get("Online") or not dns:
        print("错误：Tailscale 未在线，请先运行 tailscale up 登录。", file=sys.stderr)
        return None
    if not dns.endswith(".ts.net"):
        print("错误：配对需要 Tailscale HTTPS 域名（*.ts.net）。", file=sys.stderr)
        return None

    port = str(https_port)
    address = f"{dns}:{port}"

    def serve_status():
        raw = subprocess.check_output(
            [ts_bin, "serve", "status", "--json"], text=True, timeout=8, stderr=subprocess.PIPE,
        )
        return json.loads(raw) or {}

    def matches(state):
        web = (state.get("Web") or {}).get(address) or {}
        proxy = ((web.get("Handlers") or {}).get("/") or {}).get("Proxy", "")
        tcp = (state.get("TCP") or {}).get(port) or {}
        return tcp.get("HTTPS") and proxy.rstrip("/") == local_url

    try:
        state = serve_status()
        if (state.get("AllowFunnel") or {}).get(address):
            print("错误：该端口已启用公网 Funnel，请用 --https-port 指定其他端口。", file=sys.stderr)
            return None
        if not matches(state):
            configs = [state, *(state.get("Foreground") or {}).values()]
            if any(port in (cfg.get("TCP") or {}) for cfg in configs):
                print("错误：Tailscale 转发端口已占用，请用 --https-port 指定其他端口。", file=sys.stderr)
                return None
            subprocess.run(
                [ts_bin, "serve", "--bg", f"--https={port}", local_url],
                check=True, capture_output=True, timeout=12,
            )
            state = serve_status()
            if not matches(state) or (state.get("AllowFunnel") or {}).get(address):
                print("错误：未确认到本机 Rovin 的 HTTPS 转发，请检查 tailscale serve status。", file=sys.stderr)
                return None
    except (subprocess.SubprocessError, OSError, ValueError, AttributeError, TypeError):
        print("错误：Tailscale Serve 不可用，请检查 HTTPS 设置、运行权限和 tailscale serve status。", file=sys.stderr)
        return None
    return f"https://{address}"


def pair_cli(argv):
    import urllib.request
    import urllib.parse
    p = argparse.ArgumentParser(prog="yourradar pair", description="生成 Tailscale 一次性配对邀请")
    p.add_argument("--port", type=int, default=8787)
    p.add_argument("--https-port", type=int, default=8743)
    p.add_argument("--revoke", action="store_true", help="撤销所有已配对设备")
    a = p.parse_args(argv)
    token = _read_env_token()
    if not token:
        print("错误：未找到 YOURRADAR_TOKEN。请先设置环境变量或通过 install-server.sh 部署。", file=sys.stderr)
        return 1
    local_url = f"http://127.0.0.1:{a.port}"
    if not a.revoke:
        host_url = _pair_host_url(local_url, a.https_port)
        if not host_url:
            return 1
    endpoint = "/v1/control/revoke" if a.revoke else "/v1/control/invite"
    req = urllib.request.Request(
        local_url + endpoint,
        data=b"{}",
        method="POST",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            result = json.loads(resp.read().decode("utf-8"))
    except Exception as exc:
        print(f"错误：无法连接本机 Rovin 主机（{local_url}）：{exc}", file=sys.stderr)
        return 1
    if a.revoke:
        print("已撤销所有已配对设备。")
        return 0
    invite = f"yourradar://pair?host={urllib.parse.quote(host_url, safe='')}#{result['code']}"
    print("\nRovin 配对邀请（一次性，5 分钟内有效）：\n")
    print(f"  {invite}\n")
    qrencode = shutil.which("qrencode")
    if qrencode:
        subprocess.run([qrencode, "-t", "ANSIUTF8", "-m", "2", invite], check=False)
    print("手机端：加入同一 Tailscale 网络后，在设置 → 主机管理扫码或粘贴邀请")
    print("桌面端：顶部主机按钮 → 粘贴上方邀请链接\n")
    return 0


def launch_client_only(argv):
    """Honor the desktop preference before initializing any local data or jobs."""
    if os.name != "nt" or argv[:1] != ["start"] or "--desktop" not in argv:
        return False
    if os.environ.pop("ROVIN_LOCAL_ONCE", "") == "1":
        return False
    bundled = (ROOT / "launcher.py").is_file() and (ROOT / "python/pythonw.exe").is_file()
    profile = (Path(os.environ["LOCALAPPDATA"]) / "Rovin/Desktop" if bundled
               else Path(os.environ["APPDATA"]) / "YourRadar")
    if not (profile / "disable-local-start").is_file():
        return False
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--port", type=int, default=8787)
    port = parser.parse_known_args(argv)[0].port
    from server.host import desktop_event
    if desktop_event(port):
        return True
    desktop = ROOT / "client/desktop"
    env = {k: v for k, v in os.environ.items() if not k.startswith("YOURRADAR_")}
    env.pop("ELECTRON_RUN_AS_NODE", None)
    env.update(ROVIN_CLIENT_HOME=str(HOME), ROVIN_CLIENT_PORT=str(port),
               ROVIN_CLIENT_PYTHON=sys.executable, ROVIN_BUNDLED="1" if bundled else "0")
    subprocess.Popen([str(desktop / "node_modules/electron/dist/electron.exe"),
                      str(desktop)], cwd=desktop, env=env)
    return True


def main(argv):
    if launch_client_only(argv):
        return
    initialize()
    if argv and argv[0]=="pair":
        return pair_cli(argv[1:])
    if argv and argv[0]=="runtime":
        return jobs.cli(argv[1:])
    if argv and argv[0]=="radar":
        if argv[1:2]==["source"]:
            return source_cli(argv[2:])
        if argv[1:2]==["import"]:
            from core.tools.radar.importer import import_cli
            return import_cli(argv[2:])
        if argv[1:]!=["start"]:
            return cli.run_cli(argv[1:])
        argv=["start","--radar-only"]
    parser=argparse.ArgumentParser(description="Rovin")
    parser.add_argument("command",choices=["start","init"])
    parser.add_argument("--tailscale",action="store_true",help="同一账号的 Tailscale 设备直连")
    parser.add_argument("--desktop", action="store_true")
    parser.add_argument("--no-server",action="store_true")
    parser.add_argument("--no-collect",action="store_true")
    parser.add_argument("--radar-only",action="store_true")
    parser.add_argument("--host",default="127.0.0.1")
    parser.add_argument("--port",type=int,default=8787)
    parser.add_argument("--cert")
    parser.add_argument("--key")
    args=parser.parse_args(argv)
    with IntelligenceDB(HOME/"radar.db"):
        pass
    print("工作目录",WORK,flush=True)
    if args.command=="init":
        return
    # Non-systemd launchers and pairing must use the same persistent host token.
    if os.getenv("YOURRADAR_TOKEN_FILE") and not args.no_server and not args.radar_only:
        token = _read_env_token()
        if not token:
            parser.error("无法读取主机令牌，请检查安装目录的认证配置及权限。")
        os.environ["YOURRADAR_TOKEN"] = token
    from server.host import server, desktop_event
    if args.desktop and os.name == "nt" and args.host == "127.0.0.1" and desktop_event(args.port):
        return
    stop=threading.Event()
    http = shared = None
    threads=[]
    if not args.no_server and not args.radar_only:
        if args.desktop and args.host != "127.0.0.1":
            # Keep the desktop on loopback. Only the explicitly selected interface serves TLS.
            if not args.cert or not args.key:
                parser.error("请指定 --cert 和 --key 后启用远程连接")
            from secrets import token_urlsafe
            from argparse import Namespace
            shared = server(Namespace(**{**vars(args), "desktop": False}))
            try:
                http = server(Namespace(**{**vars(args), "host": "127.0.0.1", "cert": None, "key": None}),
                              local_token=token_urlsafe(32))
            except Exception:
                shared.server_close()
                raise
            threads.append(threading.Thread(target=shared.serve_forever,daemon=True))
        else:
            http = server(args)
    if not args.radar_only:
        # Keep the interactive worker available while a provider retries a scheduled run.
        for automatic in (False, True):
            threads.append(threading.Thread(target=jobs.run, args=(stop,),
                                            kwargs={"automatic": automatic}, daemon=True))
    if not args.no_collect:
        threads.append(threading.Thread(target=collect,args=(stop,),daemon=True))
    try:
        for thread in threads:
            thread.start()
        if http:
            http.serve_forever()
        else:
            while not stop.wait(1):
                pass
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        jobs.stop_turn.set()
        if http:
            if hasattr(http,"direct"):
                http.direct.close()
            http.server_close()
        if shared:
            shared.shutdown()
            shared.server_close()
        for thread in threads:
            thread.join(2)


if __name__=="__main__":
    raise SystemExit(main(sys.argv[1:]))
