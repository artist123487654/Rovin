const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { EventEmitter } = require("node:events");
const cp = require("node:child_process");

test("sharing is opt-in, resumes without a new invitation and stays off after revoke", async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "rovin-share-"));
  const local = { url: "http://127.0.0.1:8787" };
  let running = false,
    starts = 0,
    occupied = false;
  const actions = [];
  const request = async (route) => {
    actions.push(route);
    return { code: "test" };
  };
  // A proxy around execFile would retain Node's native promisify.custom.
  const original = cp.execFile;
  t.after(() => { cp.execFile = original; });
  cp.execFile = (_, args, opts, done) => {
    const state =
      args[0] === "status"
        ? { Self: { Online: true, DNSName: "desktop.example.ts.net." } }
        : occupied
          ? { TCP: { 8743: { HTTPS: true } } }
          : running
            ? {
                Foreground: {
                  test: {
                    TCP: { 8743: { HTTPS: true } },
                    Web: {
                      "desktop.example.ts.net:8743": {
                        Handlers: { "/": { Proxy: local.url } },
                      },
                    },
                  },
                },
              }
            : {};
    done(null, { stdout: JSON.stringify(state) });
  };
  t.mock.method(cp, "spawn", (_, args) => {
    assert.deepEqual(args, ["serve", "--https=8743", local.url]);
    starts++;
    running = true;
    const child = new EventEmitter();
    child.kill = () => {
      running = false;
      child.emit("exit");
    };
    return child;
  });
  const id = require.resolve("./pairing.cjs");
  delete require.cache[id];
  const sharing = require(id);
  t.after(() => {
    sharing.stop();
    delete require.cache[id];
    fs.rmSync(path.join(dir, "mobile-sharing.txt"), { force: true });
    fs.rmdirSync(dir);
  });
  const settle = () => new Promise((resolve) => setTimeout(resolve, 450));
  sharing.resume(local, dir);
  assert.equal(starts, 0);
  occupied = true;
  await assert.rejects(sharing.pair("invite", local, request), /8743/);
  assert.equal(starts, 0);
  occupied = false;
  await sharing.pair("invite", local, request);
  assert.equal(starts, 1);
  sharing.stop();
  assert.equal(running, false);
  sharing.resume(local, dir);
  await settle();
  assert.equal(starts, 2);
  assert.equal(running, true);
  assert.deepEqual(actions, ["control/invite", "control/invite"]);
  await sharing.pair("stop", local, request);
  assert.equal(actions.at(-1), "control/revoke");
  sharing.resume(local, dir);
  await settle();
  assert.equal(running, false);
  assert.equal(starts, 2);
});
