const { app, safeStorage } = require("electron");
const path = require("node:path");
const fs = require("node:fs/promises");
const { randomUUID } = require("node:crypto");
const { mt } = require("./response.cjs");

function destination(value) {
  let u;
  try {
    u = new URL(value.trim());
  } catch {
    throw Error(mt("urlExample"));
  }
  if (
    u.username ||
    u.password ||
    u.search ||
    u.hash ||
    !(
      u.protocol === "https:" ||
      (u.protocol === "http:" &&
        ["localhost", "127.0.0.1", "[::1]"].includes(u.hostname))
    )
  )
    throw Error(mt("httpsRequired"));
  return u.href.replace(/\/+$/, "");
}

async function connections(local, test) {
  const file = path.join(app.getPath("userData"), "hosts.bin");
  let saved = [],
    active = local,
    warning = "";
  try {
    const db = JSON.parse(safeStorage.decryptString(await fs.readFile(file)));
    saved = db.saved;
    active = saved.find((h) => h.id === db.active) || local;
  } catch (e) {
    if (e.code !== "ENOENT") warning = "hostsDecryptWarn";
  }
  const view = () => ({
    current: active.id,
    warning: warning ? mt(warning) : "",
    list: [local, ...saved].map(({ id, name, url }) => ({ id, name, url })),
  });
  async function persist(list, next) {
    if (!safeStorage.isEncryptionAvailable())
      throw Error(mt("safeStorageUnavailable"));
    const raw = safeStorage.encryptString(
      JSON.stringify({ saved: list, active: next.id }),
    );
    await fs.writeFile(file + ".tmp", raw, { mode: 0o600 });
    await fs.rename(file + ".tmp", file);
    saved = list;
    active = next;
    warning = "";
  }
  let busy = false;
  async function manage(action = "list", data = {}) {
    if (action === "list") return view();
    if (busy) throw Error(mt("hostBusy"));
    busy = true;
    try {
      const existing = [local, ...saved].find((h) => h.id === data.id);
      if (action === "remove") {
        if (!existing || existing === local || existing === active)
          throw Error(mt("switchHostFirst"));
        await persist(
          saved.filter((h) => h !== existing),
          active,
        );
      } else if (action === "switch" || action === "add") {
        let candidate = existing;
        if (action === "add") {
          const token = data.token?.trim() || "";
          if (!token) {
            const { node, port } = await require("./direct.cjs").resolve(
              data.url,
            );
            const label = data.url
              .trim()
              .replace(/^http:\/\//i, "")
              .split(/[:/]/)[0];
            const url = "http://" + label + ":" + port;
            candidate = {
              url,
              node,
              id:
                saved.find(
                  (h) =>
                    h.node === node &&
                    new URL(h.url).port === new URL(url).port,
                )?.id || randomUUID(),
              name: data.name?.trim().slice(0, 40) || label,
            };
          } else {
            const url = destination(data.url);
            if (!token || /\s/.test(token)) throw Error(mt("tokenRequired"));
            if (url === local.url) throw Error(mt("hostAlreadyListed"));
            const old = saved.find((h) => h.url === url);
            candidate = {
              url,
              token,
              id: old?.id || randomUUID(),
              name: data.name.trim().slice(0, 40) || new URL(url).host,
            };
          }
        }
        if (!candidate) throw Error(mt("hostNotFound"));
        try {
          const cfg = await test(candidate);
          if (typeof cfg.engine !== "string" || typeof cfg.triage !== "string")
            throw Error();
        } catch (e) {
          if (candidate.node) throw e;
          throw Error(mt("hostConnectFailed"));
        }
        const list =
          action === "add"
            ? [...saved.filter((h) => h.id !== candidate.id), candidate]
            : saved;
        await persist(list, candidate);
      } else throw Error(mt("unknownAction"));
      return view();
    } finally {
      busy = false;
    }
  }
  async function selectLocal() {
    if (busy) throw Error(mt("hostBusy"));
    if (active !== local) await persist(saved, local);
  }
  return { manage, current: () => active, selectLocal };
}
module.exports = { connections };
