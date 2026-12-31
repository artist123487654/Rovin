const test = require("node:test");
const assert = require("node:assert/strict");
const {
  compactTokens,
  summarizeUsage,
  formatTurnTime,
  isMultiBlockBrief,
} = require("./usageFormat.ts");

test("summarizeUsage extracts input/cache/output/total and ignores legacy costs", () => {
  assert.equal(summarizeUsage(null), null);
  assert.equal(summarizeUsage({}), null);

  assert.deepEqual(
    summarizeUsage({
      promptTokens: 12400,
      cachedTokens: 8200,
      completionTokens: 640,
      totalTokens: 13040,
      costCny: 0.0186,
    }),
    {
      total: 13040,
      prompt: 12400,
      cached: 8200,
      completion: 640,
      estimated: false,
    },
  );

  assert.deepEqual(
    summarizeUsage({
      promptTokens: 500,
      cachedTokens: 0,
      completionTokens: 120,
      costCny: null,
    }),
    {
      total: 620,
      prompt: 500,
      cached: 0,
      completion: 120,
      estimated: false,
    },
  );

  // separateCache adds cachedTokens when totalTokens is omitted
  assert.deepEqual(
    summarizeUsage({
      promptTokens: 200,
      cachedTokens: 300,
      completionTokens: 50,
      separateCache: true,
      costCny: 0.0042,
    }),
    {
      total: 550,
      prompt: 200,
      cached: 300,
      completion: 50,
      estimated: false,
    },
  );
});

test("formatTurnTime formats same-day and earlier-day timestamps in zh-CN and en-US", () => {
  assert.equal(formatTurnTime(undefined), null);
  assert.equal(formatTurnTime(0), null);

  const now = new Date(2026, 11, 30, 18, 0, 0);
  const sameDay = new Date(2026, 11, 30, 17, 30, 0).getTime();
  const resSame = formatTurnTime(sameDay, 120_000, "zh-CN", now);
  assert(resSame);
  assert.match(resSame.short, /17:32/);
  assert.match(resSame.full, /2026/);

  const prevDay = new Date(2026, 11, 29, 9, 15, 0).getTime();
  const resPrevEn = formatTurnTime(prevDay, 0, "en-US", now);
  assert(resPrevEn);
  assert.match(resPrevEn.short, /Dec 29/);
});

test("isMultiBlockBrief distinguishes single-line standfirst from time-appended briefs", () => {
  assert.equal(isMultiBlockBrief(""), false);
  assert.equal(isMultiBlockBrief("江面起雾时，渡轮会临时停航。"), false);
  assert.equal(
    isMultiBlockBrief("### 08:30\n早间简报\n\n---\n\n### 14:20\n午后追加更新"),
    true,
  );
  assert.equal(isMultiBlockBrief("第一段更新。\n\n第二段追加。"), true);
});

test("token label stays short while the tooltip has exact counters", () => {
  assert.equal(compactTokens(1199882), "1.20M");
  assert.equal(compactTokens(2170), "2.2k");
  assert.equal(compactTokens(998), "998");
});
