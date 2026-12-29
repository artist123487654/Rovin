const { execFile, spawn } = require("node:child_process");
const { promisify } = require("node:util");
const path = require("node:path");
const fs = require("node:fs");
const QRCode = require("qrcode");
const { mt } = require("./response.cjs");
const exe = path.join(
  process.env.ProgramFiles || "C:\\Program Files",
  "Tailscale",
  "tailscale.exe",
);
const binary = fs.existsSync(exe) ? exe : "tailscale";
async function status(...args) {
  const { stdout } = await promisify(execFile)(binary, [...args, "--json"], {
    windowsHide: true,
    timeout: 5500,
    maxBuffer: 8 * 1024 * 1024,
  });
  return JSON.parse(stdout);
}
let child;
function stop() {
  child?.kill();
  child = null;
}
async function pair(action, local, request) {
  if (action === "status") return { active: !!child };
  if (action === "stop") {
    stop();
    await request("control/revoke", {}, local);
    return { active: false };
  }
  if (action !== "invite") throw Error(mt("unknownAction"));
  const net = await status("status").catch((err) => {
    if (err?.code === "ENOENT") throw Error(mt("tailscaleMissing"));
    return null;
  });
  if (!net?.Self?.Online || !net.Self.DNSName)
    throw Error(mt("tailscaleSameNet"));
  const name = net.Self.DNSName.replace(/\.$/, "");
  const port = 8743;
  const address = "https://" + name + ":" + port;
  const ticket = await request("control/invite", {}, local).catch(() => {
    throw Error(mt("restartForPairing"));
  });
  if (!child) {
    const before = await status("serve", "status");
    if (before?.TCP?.[port] || before?.AllowFunnel?.[name + ":" + port])
      throw Error(mt("port8743InUse"));
    const p = spawn(binary, ["serve", "--https=" + port, local.url], {
      windowsHide: true,
      stdio: "ignore",
    });
    child = p;
    const clear = () => {
      if (child === p) child = null;
    };
    p.once("error", clear);
    p.once("exit", clear);
    try {
      for (let i = 0; i < 24 && child; i++) {
        await new Promise((r) => setTimeout(r, 350));
        const s = await status("serve", "status");
        if (
          [s, ...Object.values(s?.Foreground || {})].some(
            (v) =>
              v?.TCP?.[port]?.HTTPS &&
              v.Web?.[name + ":" + port]?.Handlers?.["/"]?.Proxy?.replace(
                /\/$/,
                "",
              ) === local.url,
          )
        )
          break;
        if (i === 23) throw Error();
      }
      if (!child) throw Error();
    } catch {
      stop();
      throw Error(mt("serveStartFailed"));
    }
  }
  const url =
    "yourradar://pair?host=" + encodeURIComponent(address) + "#" + ticket.code;
  return {
    active: true,
    url,
    image: await QRCode.toDataURL(url, { width: 440, margin: 3 }),
  };
}
module.exports = { pair, stop };

module.exports.status = status;
