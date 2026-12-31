const test = require("node:test");
const assert = require("node:assert/strict");
const { mt, setMainLocale, parseResponse } = require("./response.cjs");

const params = text => [...new Set(text.match(/\{\w+\}/g) || [])].sort();

test("each UI message belongs to one catalog and retains its placeholders", () => {
  const seen = new Set();
  for (const domain of ["common", "settings", "chat"]) {
    const catalogs = require("./i18n/" + domain + ".ts");
    const source = catalogs[domain + "Zh"];
    for (const key of Object.keys(source)) {
      assert(!seen.has(key), "duplicate UI key " + key);
      seen.add(key);
    }
    for (const [name, messages] of Object.entries(catalogs)) {
      assert.deepEqual(Object.keys(messages).sort(), Object.keys(source).sort(), name);
      for (const [key, text] of Object.entries(messages)) {
        // Some languages omit the unit or the trailing clause around inline code.
        if (!["stats.sourceFetchedUnit", "settings.schedule.noteSuffix"].includes(key))
          assert(text.trim(), name + ": " + key);
        assert.deepEqual(params(text), params(source[key]), name + ": " + key);
      }
    }
  }
});

test("main process handles regional variants and unknown locales", () => {
  assert.equal(setMainLocale("en-GB"), "en-US");
  assert.throws(() => parseResponse("news/7/fetch-body", 504, '{"error":"source_timeout"}'), /source website timed out/);
  assert.match(mt("httpFailed", { status: 502 }), /502/);
  assert.equal(setMainLocale("unknown"), "zh-CN");
  assert.equal(mt("localHost"), "本机");
});
