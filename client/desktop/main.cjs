const {
  app,
  BrowserWindow,
  ipcMain,
  clipboard,
  shell,
  session,
  Menu,
} = require("electron");
const path = require("node:path");
const fs = require("node:fs/promises");
const { randomUUID } = require("node:crypto");
const { parseResponse, mt, setMainLocale, getMainLocale } = require("./response.cjs");
const { marked } = require("marked");
const sanitize = require("sanitize-html");
const {
  YOURRADAR_DESKTOP_TOKEN: token,
  YOURRADAR_DESKTOP_PORT: port,
  YOURRADAR_ATTACHMENTS: root,
} = process.env;
delete process.env.YOURRADAR_DESKTOP_TOKEN;
const { connections } = require("./hosts.cjs");
const { createUpdater, readLocalPackageVersion } = require("./update.cjs");
const local = {
  id: "local",
  get name() { return mt("localHost"); },
  url: port ? "http://127.0.0.1:" + Number(port) : "",
  token,
};
let hosts;
const pairing = require("./pairing.cjs");
app.on("before-quit", pairing.stop);
async function legacyProfile(data) {
  const file = path.resolve(root, "../docs/ME.md");
  if ((await fs.realpath(file)) !== file) throw Error(mt("profileOpenFailed"));
  const text = await fs.readFile(file, "utf8");
  if (data.text === undefined) return { text };
  if (data.original !== text) throw Error(mt("profileConflict"));
  if (typeof data.text !== "string" || Buffer.byteLength(data.text) > 65536)
    throw Error(mt("profileTooLarge"));
  const tmp = file + "." + randomUUID();
  await fs.writeFile(tmp, data.text, { flag: "wx" });
  await fs.rename(tmp, file);
  return { text: data.text };
}

async function request(
  route,
  data,
  target = hosts.current(),
  timeout = 120000,
) {
  if (target === local && (!token || !port)) throw Error(mt("startViaCmd"));
  const post = data !== undefined;
  const valid = post
    ? /^(control\/(config|language|profile|opportunities|invite|revoke|models|native|history|automation|send|save|stop|threads|thread|direct|agents|approval|week|schedule)|news\/\d+\/(fetch-body|translate(?:\?target=(?:en|zh))?))$/
    : /^(mobile|news)(\?[^#]*)?$|^news\/\d+$/;
  if (!valid.test(route)) throw Error(mt("invalidRequest"));
  if (target.node)
    return require("./direct.cjs").directRequest(target, route, data, timeout);
  const response = await fetch(target.url + "/v1/" + route, {
    method: post ? "POST" : "GET",
    redirect: "error",
    signal: AbortSignal.timeout(timeout),
    headers: {
      Authorization: "Bearer " + target.token,
      "Accept-Language": getMainLocale(),
      "Content-Type": "application/json",
    },
    body: post ? JSON.stringify(data) : undefined,
  }).catch((e) => {
    throw Error(
      e.name === "TimeoutError" ? mt("connectTimeout") : mt("connectFailed"),
    );
  });
  if (response.status === 401) throw Error(mt("tokenExpired"));
  if (
    route === "control/profile" &&
    target === local &&
    [400, 404].includes(response.status)
  )
    return legacyProfile(data);
  if (
    [400, 404].includes(response.status) &&
    /^control\/(threads?|schedule|automation|language)$/.test(route)
  )
    throw Error(mt("hostUnsupported"));
  const text = await response.text().catch(() => {
    throw Error(mt("readInterrupted"));
  });
  return parseResponse(route, response.status, text);
}

// Only copy bytes explicitly selected, pasted or dropped by the user.
async function send({ thread, text, files, effort, review }) {
  if (!Array.isArray(files) || files.length > 8)
    throw Error(mt("tooManyFiles"));
  if (hosts.current() !== local && files.length) {
    if (files.reduce((n, f) => n + f.bytes.byteLength, 0) > 25 * 1024 * 1024)
      throw Error(mt("filesTooLarge"));
    return request("control/send", {
      effort,
      review,
      thread,
      text: text.trim() || mt("attachmentPrompt"),
      files: files.map((f) => ({
        name: f.name,
        data: Buffer.from(f.bytes).toString("base64"),
      })),
    });
  }
  const target = hosts.current();
  let dir;
  const paths = [];
  try {
    if (files.length) {
      await fs.mkdir(root, { recursive: true });
      const folder = randomUUID();
      dir = path.join(root, folder);
      await fs.mkdir(dir);
      let total = 0;
      for (const [index, { name, bytes }] of files.entries()) {
        if (
          !(bytes instanceof Uint8Array) ||
          (total += bytes.length) > 25 * 1024 * 1024 ||
          !/\.(png|jpg|jpeg|webp|gif|pdf|txt|md|csv|html?|json)$/i.test(name)
        )
          throw Error(mt("unsupportedFiles"));
        const file =
          index + 1 + "-" + name.replace(/[^\p{L}\p{N}_.-]/gu, "_").slice(-112);
        await fs.writeFile(path.join(dir, file), bytes, { flag: "wx" });
        paths.push("attachments/" + folder + "/" + file);
      }
    }
  } catch (e) {
    if (dir) await fs.rm(dir, { recursive: true, force: true });
    throw e;
  }
  const suffix = paths.length
    ? "\n\n" + mt("attachmentHeading") + "\n" + paths.join("\n")
    : "";
  return request(
    "control/send",
    {
      thread,
      effort,
      review,
      text: (text.trim() || mt("attachmentPrompt")) + suffix,
    },
    target,
  );
}
function markdown(raw) {
  return sanitize(marked.parse(raw), {
    allowedTags: [
      "p",
      "br",
      "hr",
      "a",
      "strong",
      "em",
      "del",
      "ol",
      "ul",
      "li",
      "blockquote",
      "pre",
      "code",
      "table",
      "thead",
      "tbody",
      "tr",
      "th",
      "td",
      "h1",
      "h2",
      "h3",
      "h4",
      "h5",
      "h6",
      "sup",
      "sub",
    ],
    allowedAttributes: { a: ["href", "title"] },
    allowedSchemes: ["http", "https"],
    allowProtocolRelative: false,
  });
}
app.setName("Rovin");
// Keep the existing Electron profile, including saved hosts and reading state.
app.setPath("userData",
  process.env.ROVIN_INSTALLED === "1" && process.env.LOCALAPPDATA
    ? path.join(process.env.LOCALAPPDATA, "Rovin", "Desktop")
    : path.join(app.getPath("appData"), "YourRadar"),
);
const noLocal = path.join(app.getPath("userData"), "disable-local-start");
async function localPreference(action, data) {
  if (action === "autostart") {
    if (typeof data?.enabled !== "boolean") throw Error(mt("invalidRequest"));
    if (data.enabled) await fs.rm(noLocal, { force: true });
    else await fs.writeFile(noLocal, "");
  }
  if (action === "startLocal") {
    if (port || !process.env.ROVIN_CLIENT_PYTHON) throw Error(mt("startViaCmd"));
    const root = path.resolve(__dirname, "../..");
    const bundled = process.env.ROVIN_BUNDLED === "1";
    const execPath = bundled ? path.join(root, "python/pythonw.exe") : process.env.ROVIN_CLIENT_PYTHON;
    const entry = path.join(root, bundled ? "launcher.py" : "rovin.py");
    await Promise.all([fs.access(entry), fs.access(execPath)]);
    await hosts.selectLocal();
    process.env.ROVIN_LOCAL_ONCE = "1";
    process.env.YOURRADAR_HOME = process.env.ROVIN_CLIENT_HOME;
    const args = ["-B", "-X", "utf8", entry];
    if (!bundled) args.push("start", "--desktop", "--port", process.env.ROVIN_CLIENT_PORT);
    app.relaunch({ execPath, args });
    app.quit();
  }
}
if (!app.requestSingleInstanceLock()) app.quit();
else
  app.whenReady().then(async () => {
    setMainLocale(app.getLocale());
    hosts = await connections(local, (h) =>
      request("control/config", {}, h, 10000),
    );
    if (token && port) pairing.resume(local, app.getPath("userData"));
    const updater = createUpdater({
      stateFile: path.join(app.getPath("userData"), "update-check.json"),
      currentVersion: readLocalPackageVersion(app.getVersion()),
      apiUrl: process.env.YOURRADAR_UPDATE_API,
      autoTtlMs: process.env.YOURRADAR_UPDATE_TTL_MS
        ? Number(process.env.YOURRADAR_UPDATE_TTL_MS)
        : undefined,
      openExternal: (url) => shell.openExternal(url),
    });
    session.defaultSession.setPermissionRequestHandler(
      (_wc, _permission, reply) => reply(false),
    );
    Menu.setApplicationMenu(null);
    const host = Number(process.env.YOURRADAR_HOST_PID);
    if (host)
      setInterval(() => {
        try {
          process.kill(host, 0);
        } catch {
          app.quit();
        }
      }, 2000).unref();
    const win = new BrowserWindow({
      width: 1400,
      height: 910,
      minWidth: 940,
      minHeight: 640,
      title: "Rovin",
      icon: path.join(__dirname, "app.ico"),
      frame: false,
      backgroundColor: "#ffffff",
      show: false,
      webPreferences: {
        preload: path.join(__dirname, "preload.cjs"),
        contextIsolation: true,
        nodeIntegration: false,
        sandbox: true,
        additionalArguments: process.env.ROVIN_INSTALLED === "1" || process.env.ROVIN_BUNDLED === "1"
          ? ["--rovin-installed"] : [],
      },
    });
    win.webContents.setWindowOpenHandler(() => ({ action: "deny" }));
    win.webContents.on("will-navigate", (event) => event.preventDefault());
    const load = () =>
      win.loadFile(path.join(__dirname, "dist", "index.html"), {
        query: { host: hosts.current().id },
      });
    const handlers = {
      locale: (next) => setMainLocale(next),
      copy: (text) => {
        if (typeof text !== "string" || !text.trim())
          throw Error(mt("nothingToCopy"));
        clipboard.writeText(text);
      },
      pair: (action) => {
        if (hosts.current() !== local) throw Error(mt("pairLocalOnly"));
        return pairing.pair(action, local, request);
      },
      hosts: async (action, data) => {
        if (action === "add" && data.url?.startsWith("yourradar://")) {
          const invite = new URL(data.url.trim()),
            origin = new URL(invite.searchParams.get("host"));
          if (
            invite.hostname !== "pair" ||
            origin.protocol !== "https:" ||
            origin.username ||
            origin.password ||
            !origin.hostname.endsWith(".ts.net")
          )
            throw Error(mt("invalidInvite"));
          const res = await fetch(origin.origin + "/v1/pair", {
            method: "POST",
            redirect: "error",
            signal: AbortSignal.timeout(12000),
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ code: invite.hash.slice(1) }),
          });
          if (!res.ok) throw Error(mt("inviteExpired"));
          data = {
            url: origin.origin,
            name: data.name || "",
            token: (await res.json()).token,
          };
        }
        if (action === "autostart" || action === "startLocal") {
          await localPreference(action, data);
          action = "list";
        }
        const result = await hosts.manage(action, data);
        result.localRunning = !!(token && port);
        result.autoStart = !require("node:fs").existsSync(noLocal);
        if (action === "add" || action === "switch") void load();
        return result;
      },
      request: async (route, data) => {
        if (route !== "host-version") return request(route, data);
        const { parseSemver, compareSemver } = require("./update.cjs");
        const { hostVersion } = await request("control/config", {}, hosts.current(), 10000);
        if (typeof hostVersion !== "string" || !parseSemver(hostVersion)) return {};
        const latest = data?.latest;
        return {
          version: hostVersion,
          available: typeof latest === "string" && parseSemver(latest)
            ? compareSemver(latest, hostVersion) > 0 : null,
        };
      },
      send,
      markdown,
      update: (action, data) => updater.handle(action, data),
      open: async (link) => {
        const url = new URL(link);
        if (["https:", "http:"].includes(url.protocol))
          await shell.openExternal(url.href);
      },
      win: (action) => {
        if (action === "minimize") win.minimize();
        else if (action === "maximize")
          win.isMaximized() ? win.unmaximize() : win.maximize();
        else if (action === "close") win.close();
        return { maximized: win.isMaximized() };
      },
    };
    for (const [name, fn] of Object.entries(handlers)) {
      ipcMain.handle(name, async (event, ...args) => {
        if (event.senderFrame !== win.webContents.mainFrame)
          throw Error(mt("invalidWindow"));
        if (
          new URL(event.senderFrame.url).searchParams.get("host") !==
          hosts.current().id
        )
          throw Error(mt("hostSwitched"));
        return fn(...args);
      });
    }
    app.on("second-instance", () => {
      if (win.isMinimized()) win.restore();
      win.show();
      win.focus();
    });
    win.once("ready-to-show", () => win.show());
    await load();
  });
app.on("window-all-closed", () => app.quit());
