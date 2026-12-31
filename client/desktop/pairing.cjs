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
let child, preference, retry, starting;
let generation = 0;
const port = 8743;

function enabled(local) {
  if (!preference) return false;
  try {
    return fs.readFileSync(preference, "utf8").trim() === local.url;
  } catch {
    return false;
  }
}

function stop() {
  generation++;
  clearTimeout(retry);
  child?.kill();
  child = null;
}

function schedule(local) {
  clearTimeout(retry);
  if (!enabled(local)) return;
  retry = setTimeout(() => resume(local), 15000);
  retry.unref();
}

function resume(local, folder) {
  if (folder) preference = path.join(folder, "mobile-sharing.txt");
  if (!enabled(local) || child) return;
  ensureSharing(local).catch(() => {
    if (enabled(local)) schedule(local);
  });
}

function ensureSharing(local) {
  if (!starting) {
    starting = start(local, generation).finally(() => {
      starting = null;
    });
  }
  return starting;
}

async function start(local, epoch) {
  if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(local.url))
    throw Error(mt("serveStartFailed"));
  const net = await status("status").catch((err) => {
    if (err?.code === "ENOENT") throw Error(mt("tailscaleMissing"));
    return null;
  });
  if (!net?.Self?.Online || !net.Self.DNSName)
    throw Error(mt("tailscaleSameNet"));
  const name = net.Self.DNSName.replace(/\.$/, "");

  const address = "https://" + name + ":" + port;
  if (!child) {
    const before = await status("serve", "status");
    if (epoch !== generation) throw Error(mt("serveStartFailed"));
    if (
      [before, ...Object.values(before?.Foreground || {})].some(
        (v) => v?.TCP?.[port] || v?.AllowFunnel?.[name + ":" + port],
      )
    )
      throw Error(mt("port8743InUse"));
    const p = spawn(binary, ["serve", "--https=" + port, local.url], {
      windowsHide: true,
      stdio: "ignore",
    });
    child = p;
    const clear = () => {
      if (child === p) {
        child = null;
        schedule(local);
      }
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
      if (child === p) p.kill();
      throw Error(mt("serveStartFailed"));
    }
  }

  if (epoch !== generation || !child) throw Error(mt("serveStartFailed"));
  return address;
}

async function pair(action, local, request) {
  if (action === "status") return { active: !!child, enabled: enabled(local) };
  if (action === "stop") {
    if (preference) fs.rmSync(preference, { force: true });
    stop();
    await request("control/revoke", {}, local);
    return { active: false };
  }
  if (action !== "invite") throw Error(mt("unknownAction"));
  const epoch = generation;
  const ticket = await request("control/invite", {}, local).catch(() => {
    throw Error(mt("restartForPairing"));
  });
  if (epoch !== generation) throw Error(mt("serveStartFailed"));
  const address = await ensureSharing(local);
  if (epoch !== generation) throw Error(mt("serveStartFailed"));
  if (preference) fs.writeFileSync(preference, local.url);
  const url =
    "yourradar://pair?host=" + encodeURIComponent(address) + "#" + ticket.code;
  return {
    active: true,
    url,
    image: await QRCode.toDataURL(url, { width: 440, margin: 3 }),
  };
}
module.exports = { pair, stop, resume };

module.exports.status = status;
