/* node acceptance.cjs <scratch-directory> — fresh profile, two loopback fixtures. */
const fs = require("node:fs");
const path = require("node:path");
const http = require("node:http");
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
if (!process.versions.electron) {
  const base = path.resolve(process.argv[2]);
  fs.mkdirSync(base, { recursive: true });
  const dir = fs.mkdtempSync(path.join(base, "run-"));
  console.log(dir);
  execFileSync(
    process.execPath,
    [
      "node_modules/vite/bin/vite.js",
      "build",
      "--base",
      "./",
      "--outDir",
      path.join(dir, "dist"),
    ],
    { cwd: __dirname, stdio: "inherit" },
  );
  for (const file of [
    "main.cjs",
    "hosts.cjs",
    "direct.cjs",
    "response.cjs",
    "pairing.cjs",
    "update.cjs",
    "preload.cjs",
    "package.json",
    "app.ico",
  ])
    fs.copyFileSync(path.join(__dirname, file), path.join(dir, file));
  const env = {
    ...process.env,
    LOCALAPPDATA: dir,
    TEMP: dir,
    TMP: dir,
    ROVIN_INSTALLED: "0",
  };
  for (const key in env)
    if (/^(YOURRADAR_|ELECTRON_RUN_AS_NODE)/i.test(key)) delete env[key];
  execFileSync(
    require("electron"),
    ["--lang=zh-CN", "--user-data-dir=" + path.join(dir, "YourRadar"), __filename, dir],
    { env, stdio: "inherit" },
  );
  return;
}
const { app } = require("electron");
const dir = process.argv.at(-1);
assert(path.basename(dir).startsWith("run-"));
app.setPath("appData", dir);
app.setPath("userData", path.join(dir, "YourRadar"));
app.setPath("sessionData", app.getPath("userData"));
// Optionally verify the same UI against a real host catalog captured by the test runner.
const catalog = process.env.ROVIN_TEST_CATALOG
  ? JSON.parse(fs.readFileSync(process.env.ROVIN_TEST_CATALOG, "utf8"))
  : { models: ["future-test-model", "another-future-id"] };
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let outage = "",
  remoteDown = true;
const threads = [
  { thread: "main", title: "本周观察" },
  { thread: "river", title: "河岸档案" },
];
const languageWrites = [];
const translations = [];
let legacyAutomation = false;
const screening = {
  id: 1, model: "qwen-flash", started_at: "2026-12-29T18:00:00+08:00",
  finished_at: "2026-12-29T18:00:14+08:00", batches_ok: 2, batches_failed: 0,
  scanned_groups: 86, kept_groups: 12, dropped_groups: 74, urgent_groups: 1,
  prompt_tokens: 9900, cached_tokens: 4900, completion_tokens: 800, total_tokens: 10700,
  wake_triggered: 1, failed: false, http: null,
};
async function serve(remote) {
  let contentLanguage = "zh";
  const items = [
    "夜航渡轮恢复运营",
    "河岸新建三处观景台",
    "旧车站的最后一班车",
    "春季列车时刻表公布",
    "港口试行预约通行",
    "博物馆延长开放时间",
  ].map((t, i) => ({
    id: i + 1,
    title: (remote ? "远端样报 · " : "") + t,
    source_name: "城市周刊",
    summary: "从码头到车站，沿江出行有了新选择。",
    published_at: "2026-12-29T10:00:00+08:00",
    selected: i === 0,
  }));
  const server = http.createServer(async (req, res) => {
    const url = new URL(req.url, "http://localhost"),
      route = url.pathname.slice(4);
    let body = "";
    for await (const chunk of req) body += chunk;
    const data = JSON.parse(body || "{}");
    if (route === "control/language") {
      languageWrites.push([remote, data.contentLanguage]);
      contentLanguage = data.contentLanguage;
    }
    for (const item of items) {
      item.content_language = contentLanguage;
      item.title_en = "River bulletin " + item.id;
      if (remote) item.content_zh = "主机已有的中文译文";
    }
    if (route.endsWith("/translate")) {
      translations.push([remote, req.headers["accept-language"], url.searchParams.get("target")]);
      const item = items[Number(route.split("/")[1]) - 1];
      item.content_en = "An evening ferry leaves the pier.";
      return res.end(JSON.stringify({ ...item, content: "岸边灯光逐盏亮起。" }));
    }
    const matches = items.filter((x) =>
      x.title.includes(url.searchParams.get("q") || ""),
    );
    if ((remote && remoteDown) || outage === route) {
      res.writeHead(502);
      return res.end("<html>gateway unavailable</html>");
    }
    const result =
      {
        mobile: url.searchParams.get("date") === "2026-12-28" ? {
          date: "2026-12-28",
          stories: [{id: 77, title:"昨日的河岸报告", summary:"旧城区的变化"}],
          opportunities: [{id:"yesterday", title:"昨日的候船厅机会", thesis:"改善等船体验"}],
          brief: "昨日简报内容",
        } : {
          stories: items.slice(0, 1),
          brief: "江面起雾时，渡轮会临时停航。",
          opportunities: [],
          date: "2026-12-29",
          stats: {
            sources: [], fetched_groups: 118, kept_groups: 12, selected_groups: 3,
            selected_kept_groups: 3, prompt_tokens: 9900, completion_tokens: 800,
            cached_tokens: 4900, batches_ok: 3, batches_failed: 1,
          },
        },
        "control/week": { days: Array.from({length:7}, (_, i) => ({
          date: "2026-12-" + (23 + i), values: [94 + i * 4, 12, 3],
        })) },
        "control/automation": {
          turns: [{
            id: 1, source: "radar", status: "done", prompt: "Review new stories", reply: "Reviewed.",
            activity: {started: Date.parse("2026-12-29T18:01:00+08:00"), elapsed: 83000, model: "deepseek-flash"},
          }],
          screenings: !data.screenings || legacyAutomation ? undefined : [
            {...screening, id: 3, started_at: "2026-12-29T19:00:00+08:00",
              finished_at: "2026-12-29T19:00:09+08:00", scanned_groups: 32, kept_groups: 0,
              dropped_groups: 32, urgent_groups: 0, batches_ok: 1, wake_triggered: 0},
            screening,
            {...screening, id: 2, started_at: "2026-12-29T17:00:00+08:00",
              finished_at: "2026-12-29T17:00:02+08:00", scanned_groups: 0, kept_groups: 0,
              dropped_groups: 0, urgent_groups: 0, batches_ok: 0, batches_failed: 1,
              failed: true, http: "429", wake_triggered: 0},
          ],
        },
        news: { items: url.searchParams.get("date") === "2026-12-28" ? [] : matches, total: matches.length, sources: [] },
        "control/config": {
          contentLanguage, contentLanguageExplicit: true,
          engine: "api",
          agent: "",
          triage: "",
          endpoint: "",
          hasKey: false,
          managed: false,
        },
        "control/agents": { installed: {codex:true, opencode:true} },
        "control/native": catalog,
        "control/threads": { threads, main: "main" },
        "control/history": {
          turns: [
            {
              id: 1,
              source: "user",
              status: "done",
              prompt:
                data.thread === "river" ? "河岸有何变化？" : "本周有什么消息？",
              reply: "样例回复，未调用模型。",
            },
          ],
        },
      }[route === "control/language" ? "control/config" : route] ||
      (/^news\/\d+$/.test(route)
        ? {
            ...items[Number(route.split("/")[1]) - 1],
            content: "岸边灯光逐盏亮起，渡轮缓缓离开码头。\n\n".repeat(48),
          }
        : {});
    res.end(JSON.stringify(result));
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  return server.address().port;
}
async function run(win) {
  const wc = win.webContents;
  wc.setBackgroundThrottling(false);
  // Keep native popovers active in a headless or locked Windows session.
  wc.debugger.attach("1.3");
  await wc.debugger.sendCommand("Emulation.setFocusEmulationEnabled", { enabled: true });
  const js = (code) => wc.executeJavaScript(code);
  const report = [];
  async function shot(name) {
    await sleep(320);
    await js("new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done(true))))");
    const img = await wc.capturePage();
    fs.writeFileSync(path.join(dir, name + ".png"), img.toPNG());
    fs.writeFileSync(
      path.join(dir, name + "-small.png"),
      img.resize({ width: 650 }).toPNG(),
    );
    console.log(name);
    report.push(name);
  }
  async function wait(code) {
    for (let i = 0; i < 60; i++) {
      if (await js(code).catch(() => false)) return;
      await sleep(90);
    }
    throw Error("Timed out " + code);
  }
  const find = (css, txt = "") =>
    "[...document.querySelectorAll(" +
    JSON.stringify(css) +
    ")].find(e=>e.getClientRects().length&&e.innerText.includes(" +
    JSON.stringify(txt) +
    "))";
  async function click(css, txt = "") {
    const el = find(css, txt);
    await wait("!!" + el + " && !" + el + ".disabled");
    await js(el + ".scrollIntoView({block: 'nearest'})");
    await js(el + ".click()");
    await sleep(180);
  }
  async function fill(css, value) {
    await js(
      "(()=>{const e=" +
        find(css) +
        ';Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,"value").set.call(e,' +
        JSON.stringify(value) +
        ');e.dispatchEvent(new Event("input",{bubbles:true}))})()',
    );
    await sleep(80);
  }
  async function key(keyCode, modifiers = []) {
    win.focus();
    wc.focus();
    await sleep(70);
    for (const type of ["keyDown", "keyUp"])
      wc.sendInputEvent({ type, keyCode, modifiers });
    await sleep(210);
  }
  const has = (t) =>
    wait("document.body.innerText.includes(" + JSON.stringify(t) + ")");

  try {
    await has("夜航渡轮");
    await shot("01-home");
    await click(".edition-picker > button:first-child");
    await has("昨日的河岸报告");
    await has("昨日的候船厅机会");
    assert.equal(await js("document.body.innerText.includes('夜航渡轮')"), false);
    await shot("01b-yesterday");
    await click(".section-links button", "潜在机会");
    await has("昨日的候船厅机会");
    win.focus();
    wc.focus();
    await click(".edition-picker .trigger");
    await shot("01c-calendar");
    await click(".calendar button", "今天");
    await has("还没有新机会");
    await click('[title="运行统计"]');
    await click(".background-tasks > summary");
    await has("保留 0 组");
    const taskLabels = "[...document.querySelectorAll('.job-row summary > b')].map(el => el.textContent)";
    assert.deepEqual(await js(taskLabels), ["初筛", "自动研究", "初筛", "初筛"]);
    await click(".job-row summary", "保留 12 组");
    await has("已触发研究");
    await js("document.querySelector('.background-tasks').scrollIntoView({block:'center'})");
    await shot("01d-tasks");
    await click(".job-filters button", "初筛");
    assert.deepEqual(await js(taskLabels), ["初筛", "初筛", "初筛"]);
    await click(".job-row summary", "初筛失败");
    await has("HTTP 429");
    await click(".job-filters button", "自动研究");
    assert.deepEqual(await js(taskLabels), ["自动研究"]);
    await click(".job-row summary", "已完成");
    await has("Reviewed.");
    await click(".section-links button", "初筛新闻");
    await wait("document.querySelectorAll('.wire .result').length===6");
    await shot("02-wire");
    await click(".wire .result", "夜航");
    await has("岸边灯光");
    assert.equal(await js("getComputedStyle(document.querySelector('.reader:not([hidden]) .choice .trigger')).borderWidth"), "0px");
    await shot("03-article");
    await key("F");
    await shot("04-focus");
    await key("Escape");
    await key("J");
    await wait(
      "document.querySelector('.reader:not([hidden]) h1')?.innerText.includes('河岸')",
    );
    await key("K");
    await key("Escape");
    await fill("#query", "车站");
    await wait("document.querySelectorAll('.wire .result').length===1");
    await shot("05-search");
    await fill("#query", "");
    await sleep(350);
    if (!(await js("!!" + find('[title="历史会话"]'))))
      await click('[aria-label="对话侧栏"]');
    await has("本周有什么消息");
    for (let i = 0; i < 4; i++) {
      win.focus();
      await click('[title="历史会话"]');
      if (await js("!!" + find("button", "河岸档案"))) break;
    }
    await shot("06-threads");
    await click("button", "河岸档案");
    await has("河岸有何变化");
    await shot("07-chat");
    await click('[title="设置"]');
    await shot("08-settings");
    await click(".settingNav button", "阅读外观");
    await click('[data-swatch="sand"]');
    await shot("08a-sand");
    assert.equal(await js("document.querySelector('.app').classList.contains('sand')"), true);
    await click('[data-swatch="night"]');
    await shot("08b-night");
    await click('[data-swatch="paper"]');
    await click(".settingNav button", "模型");
    assert.equal(await js("document.querySelector('.settingNav').innerText.includes('API')"), false);
    await click(".roleCard");
    await click(".engine-tabs button:last-child");
    await click(".engine-list button","Codex");
    await click(".model-trigger");
    await has(catalog.models[0]);
    await shot("09-native");
    await click(".choices button",catalog.models[0]);
    await key("Escape");
    await click(".settingNav button", "主机连接");
    for (const name of ["new-host", "other-host"]) {
      assert.equal(await js(`document.querySelectorAll('.host-manager .${name}').length`), 1);
    }
    await shot("09a-hosts");
    await has("正在配置主机：本机");
    await click("#local-start");
    await wait("!document.querySelector('#local-start').checked");
    await wait("!document.querySelector('#local-start').disabled");
    assert.ok(fs.existsSync(path.join(dir, "YourRadar", "disable-local-start")));
    await click("button","连接其他设备");
    await shot("09b-share");
    await click('[title="返回主机列表"]');
    await click("button", "添加主机");
    await shot("09c-add");
    await click("summary", "高级连接");
    await click("summary", "手动连接");
    await sleep(450);
    await fill('input[placeholder^="可选"]', "样报二号");
    await fill(
      'input[placeholder^="https:"]',
      "http://127.0.0.1:" + remotePort,
    );
    await fill("input[type=password]", "fixture");
    assert.equal(
      await js('document.querySelector(".add-direct input").value'),
      "",
    );
    await click("button", "验证并连接");
    await has("连接失败");
    // Layout and smooth scrolling can finish after the IPC failure is rendered.
    // Observe the real hit target, without scrolling the warning into view ourselves.
    await wait(
      `(() => {
        const e = document.querySelector(".host-manager .warning");
        if (!e) return false;
        const r = e.getBoundingClientRect();
        return [r.top + 5, r.bottom - 5].every(y =>
          e.contains(document.elementFromPoint(r.left + r.width / 2, y)));
      })()`,
    );
    await shot("10-refused");
    remoteDown = false;
    await click("button", "验证并连接");
    await has("远端样报");
    await shot("11-remote");
    await click(".host-pill");
    await has("正在配置主机：样报二号");
    assert.equal(await js("document.querySelector('#local-start').checked"), false);
    await click("#local-start");
    await wait("document.querySelector('#local-start').checked");
    await click(".computer button", "切换");
    await has("夜航渡轮");
    await wait("!document.body.innerText.includes('远端样报')");
    await shot("12-return");
    outage = "news/1";
    await click(".result", "夜航");
    await has("HTTP 502");
    await shot("13-error");
    outage = "";
    if (await js("!!" + find(".reader .error button")))
      await click(".reader .error button");
    await has("岸边灯光");
    await shot("14-retry");
    await key("Escape");
    outage = "news";
    await click(".section-links button", "初筛新闻");
    await fill("#query", "观景");
    await has("HTTP 502");
    await shot("15-search-error");
    outage = "";
    await click(".wire-article .error button");
    await wait("document.querySelectorAll('.wire .result').length===1");
    await has("河岸新建");
    await shot("16-search-retry");
    win.setSize(940, 640);
    await click(".host-pill");
    await shot("17-small");
    await has("正在配置主机：本机");
    assert.equal(await js("document.querySelector('#local-start').checked"), true);
    await click(".computer button", "切换");
    await has("远端样报");
    await shot("18-small-remote");
    // Device-local language, even when the active host has Chinese content.
    const language = '[data-testid="settings-lang-header"] button';
    await click('[title="设置"]');
    await click(language, "English");
    await wait("document.documentElement.lang.startsWith('en')");
    await has("Settings");
    await shot("19-english-settings");
    await key("Escape");
    await has("远端样报");
    const noCjkNav = String.raw`(() => {
      const buttons = [...document.querySelectorAll('.section-links button')];
      const labels = buttons.map(b => b.innerText.trim() || b.getAttribute("aria-label") || b.title);
      return labels.length >= 4 && labels.every(text => /[a-z]/i.test(text) && !/[\u3400-\u9fff]/.test(text));
    })()`;
    await wait(noCjkNav);
    await shot("20-english-small");
    const loaded = new Promise(resolve => wc.once("did-finish-load", resolve));
    wc.reload();
    await loaded;
    await wait(noCjkNav);
    await has("远端样报");
    await shot("21-english-restored");
    await click('[title="Settings"]');
    await click(language, "简体中文");
    await wait("document.documentElement.lang.startsWith('zh')");
    await key("Escape");
    await has("初筛新闻");
    await has("远端样报");
    await shot("22-chinese-restored");
    assert.deepEqual(languageWrites, []);
    await click('[title="设置"]');
    await click(language, "English");
    await click(".host-language button", "English");
    await key("Escape");
    await click(".section-links button", "News Feed");
    await wait("document.querySelector('.wire .result')?.innerText.includes('River bulletin')");
    await click(".wire .result", "River bulletin");
    await wait("document.querySelector('.reader:not([hidden]) h1')?.innerText.includes('River bulletin')");
    await has("岸边灯光");
    assert.equal(await js("document.body.innerText.includes('主机已有的中文译文')"), false);
    await click(".reader:not([hidden]) .choice .trigger");
    assert.deepEqual(translations, []);
    await click(".pickMenu [role=option]", "Translate to English");
    await has("An evening ferry leaves the pier.");
    assert.deepEqual(translations, [[true, "en-US", "en"]]);
    assert.deepEqual(languageWrites, [[true, "en"]]);
    await shot("23-explicit-translation");
    await click(".reader:not([hidden]) .choice .trigger");
    await click(".pickMenu [role=option]", "Original");
    await wait("document.querySelector('.reader:not([hidden]) h1')?.innerText.includes('远端样报')");
    await has("岸边灯光");
    assert.equal(translations.length, 1);
    await shot("24-original");
    await click('[title="Activity"]');
    await click(".background-tasks > summary");
    await has("Screened 86 · Kept 12");
    await js("document.querySelector('.background-tasks').style.maxWidth='460px'");
    await js("document.querySelector('.background-tasks').scrollIntoView({block:'center'})");
    await wait("[...document.querySelectorAll('.job-row')].every(el=>el.scrollWidth<=el.clientWidth)");
    await shot("25-tasks-compact");
    await click(".background-tasks > summary");
    legacyAutomation = true;
    await click(".background-tasks > summary");
    await wait("document.querySelectorAll('.job-row').length === 1");
    assert.deepEqual(await js(taskLabels), ["Research"]);
    fs.writeFileSync(path.join(dir, "passed.json"), JSON.stringify(report));
    app.exit(0);
  } catch (e) {
    await shot("failed");
    console.error(e.stack || e.message);
    app.exit(1);
  }
}
let remotePort;
(async () => {
  process.env.YOURRADAR_DESKTOP_PORT = String(await serve(false));
  process.env.YOURRADAR_DESKTOP_TOKEN = "fixture";
  process.env.YOURRADAR_ATTACHMENTS = path.join(dir, "attachments");
  remotePort = await serve(true);
  app.once("browser-window-created", (_, win) =>
    win.webContents.once("did-finish-load", () => run(win)),
  );
  // Resolve dependencies from this checkout without linking the scratch tree to it.
  const modules = path.join(dir, "node_modules");
  fs.mkdirSync(modules);
  for (const pkg of ["marked", "sanitize-html", "qrcode"]) {
    fs.writeFileSync(
      path.join(modules, pkg + ".js"),
      "module.exports = require(" + JSON.stringify(require.resolve(pkg)) + ");",
    );
  }
  require(path.join(dir, "main.cjs"));
})().catch((e) => {
  console.error(e.stack || e.message);
  app.exit(1);
});
