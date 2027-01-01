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
  assert.equal(setMainLocale("unknown"), "en-US");
  assert.equal(setMainLocale("zh-Hant"), "zh-CN");
  assert.equal(mt("localHost"), "本机");
});

const {
  readingMode, headline, translation, translationRoute, releaseSection,
} = require("./contentLanguage.ts");
const { localReply, splitAttachments } = require("./systemNotes.ts");
const { chatEn, chatZh } = require("./i18n/chat.ts");

test("host content preference stays independent of the UI and original title", () => {
  const article = {
    title: "À la une", title_en: "In the news", title_zh: "今日要闻",
    content_zh: "中文", content_en: "English", content_language: "en",
  };
  for (const locale of ["zh-CN", "en-US"]) {
    const mode = readingMode(article, locale);
    assert.equal(mode, "en");
    assert.equal(headline(article, mode), "In the news");
    assert.equal(translation(article, mode), "English");
  }
  assert.equal(headline(article, "original"), article.title);
  assert.equal(translation(article, "original"), "");
  assert.equal(translationRoute(article, "en"), "translate?target=en");
  assert.equal(translationRoute(article, "zh"), "translate?target=zh");
  assert.equal(headline({ ...article, title_en: "" }, "en"), article.title);
  assert.equal(translation({ ...article, content_en: undefined }, "en"), "");
});

test("legacy hosts only support translation to Chinese", () => {
  const article = { title: "Original", title_zh: "译文", content_zh: "译文正文" };
  assert.equal(readingMode(article, "en-US"), "original");
  assert.equal(readingMode(article, "zh-CN"), "zh");
  assert.equal(translationRoute(article, "zh"), "translate");
  assert.throws(() => translationRoute(article, "en"));
  setMainLocale("en-US");
  assert.throws(() => parseResponse("news/7/translate", 502, JSON.stringify({
    error: "translate_failed", message: "服务端未配置 初筛模型连接",
  })), /screening model/);
  assert.throws(() => parseResponse("control/send", 200, '{"error":"请求已失效"}'), /expired/);
});

test("chat notes translate independently of the model text", () => {
  const t = (key, locale) => (locale === "zh-CN" ? chatZh : chatEn)[key] || key;
  const key = "chat.notes.approval_timeout";
  const text = chatZh[key];
  const reply = "原始回答\n" + text;
  const notes = [{ code: "approval_timeout", text }];
  assert.equal(localReply(reply, notes, t), "原始回答\n" + chatEn[key]);
  assert.equal(localReply(text, undefined, t), chatEn[key]);
  assert.equal(localReply(reply, undefined, t), reply);
  assert.equal(localReply(text, [], t), text);
  assert.equal(localReply(reply + "!", notes, t), reply + "!");
  assert.equal(localReply(reply, [{ code: "custom", text }], t), reply);
});

test("attachment headers survive language switches", () => {
  assert.deepEqual(splitAttachments("Hello"), ["Hello", ""]);
  const paths = "attachments/abc/1-file.pdf";
  for (const locale of ["en-US", "zh-CN"]) {
    setMainLocale(locale);
    const prompt = mt("attachmentPrompt");
    const payload = prompt + "\n\n" + mt("attachmentHeading") + "\n" + paths;
    assert.deepEqual(splitAttachments(payload), [prompt, paths]);
  }
});

test("release notes follow device locale without discarding older releases", () => {
  const notes = "# Rovin\r\n## English\r\nImproved\r\n### Detail\r\nTest\r\n## 简体中文\r\n改进";
  assert.equal(releaseSection(notes, true), "Improved\r\n### Detail\r\nTest");
  assert.equal(releaseSection(notes, false), "改进");
  assert.equal(releaseSection("Legacy", true), "Legacy");
});
