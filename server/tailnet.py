"""Direct listener for personal untagged Tailscale devices only."""
import ipaddress
import json
import os
import shutil
import subprocess
import threading
from pathlib import Path

from core.language import content_language
from core.settings import HOME
from core.tools.radar.messages import service_error, localize_response
from core.tools.radar.mobile import create_mobile_http_server


def cli(*args):
    exe = shutil.which("tailscale")
    if not exe and os.name == "nt":
        exe = str(Path(os.environ["ProgramFiles"]) / "Tailscale/tailscale.exe")
    if not exe:
        raise OSError()
    return json.loads(subprocess.check_output(
        [exe, *args], timeout=4, stderr=subprocess.DEVNULL,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)))


def identity():
    state = cli("status", "--json")
    me = state["Self"]
    if (state["BackendState"] != "Running" or not me.get("Online") or
            not me.get("UserID") or me.get("Tags")):
        raise ValueError()
    ip = next(ip for ip in me["TailscaleIPs"]
              if ipaddress.ip_address(ip) in ipaddress.ip_network("100.64.0.0/10"))
    return me["UserID"], ip


def authorized(owner, address):
    try:
        peer = cli("whois", "--json", f"{address[0]}:{address[1]}")
        node = peer["Node"]
        return (bool(owner) and node["User"] == owner == peer["UserProfile"]["ID"]
                and not node.get("Tags") and not node.get("Expired")
                and address[0] + "/32" in node["Addresses"])
    except Exception:
        return False


class Direct:
    def __init__(self, port, control):
        self.port, self.control = port, control
        self.lock = threading.Lock()
        self.http = None
        self.pref = HOME / "tailscale.enabled"

    def manage(self, action):
        with self.lock:
            if action == "stop":
                self.pref.unlink(missing_ok=True)
                self.close()
            elif action in ("start", "enable") and not self.http:
                try:
                    owner, ip = identity()
                    http = create_mobile_http_server(
                        HOME / "radar.db", host=ip, port=self.port, quiet=True,
                        token=os.urandom(32).hex(), control=self.control,
                        direct=lambda addr: authorized(owner, addr))
                    if action == "enable":
                        self.pref.touch()
                    self.http = http
                    threading.Thread(target=http.serve_forever, daemon=True).start()
                except Exception:
                    return localize_response(service_error("direct_failed"), content_language(HOME))
            return {"address": "%s:%d" % self.http.server_address if self.http else "",
                    "enabled": self.pref.exists()}

    def close(self):
        if self.http:
            self.http.shutdown()
            self.http.server_close()
            self.http = None
