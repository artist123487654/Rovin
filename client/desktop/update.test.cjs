const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const {
  GITHUB_RELEASES_API,
  GITHUB_RELEASES_PAGE,
  compareSemver,
  isPrereleaseVersion,
  selectLatestRelease,
  sanitizeReleaseUrl,
  resolveApiUrl,
  checkForUpdates,
  createUpdater,
} = require("./update.cjs");

test("compareSemver implements SemVer 2.0.0 ordering", () => {
  assert.equal(compareSemver("1.6.0", "1.5.0"), 1);
  assert.equal(compareSemver("v1.5.0", "1.5.0+build.9"), 0);
  assert.equal(compareSemver("1.5.0", "1.5.0-beta.1"), 1);
  assert.equal(compareSemver("1.5.0-beta.1", "1.5.0"), -1);
  assert.equal(compareSemver("1.5.0-beta.10", "1.5.0-beta.2"), 1);
  assert.equal(compareSemver("1.6.0-rc.1", "1.6.0-beta.9"), 1);
  assert.equal(isPrereleaseVersion("1.6.0-beta.1"), true);
  assert.equal(isPrereleaseVersion("1.6.0"), false);
});

test("selectLatestRelease skips drafts, non-semver tags, and prereleases by default", () => {
  const releases = [
    { tag_name: "nightly", prerelease: false },
    { tag_name: "v1.7.0", draft: true },
    { tag_name: "v1.6.1-beta.1", prerelease: true },
    {
      tag_name: "v1.5.2",
      html_url: "https://github.com/artist123487654/Rovin/releases/tag/v1.5.2",
    },
    {
      tag_name: "v1.6.0",
      html_url: "https://github.com/artist123487654/Rovin/releases/tag/v1.6.0",
    },
  ];
  assert.equal(selectLatestRelease(releases, "1.5.0")?.tag_name, "v1.6.0");
  assert.equal(
    selectLatestRelease(releases, "1.6.1-beta.0")?.tag_name,
    "v1.6.1-beta.1",
  );
  assert.equal(
    selectLatestRelease(
      [{ tag_name: "v1.6.0-beta.1", prerelease: true }, { tag_name: "v1.6.0", draft: true }],
      "1.5.0",
    ),
    null,
  );
});

test("sanitizeReleaseUrl and resolveApiUrl enforce official repo & loopback-only test override", () => {
  assert.equal(
    sanitizeReleaseUrl(
      "https://github.com/artist123487654/Rovin/releases/tag/v1.6.0",
    ),
    "https://github.com/artist123487654/Rovin/releases/tag/v1.6.0",
  );
  assert.equal(
    sanitizeReleaseUrl("https://evil.example.com/artist123487654/Rovin/releases"),
    GITHUB_RELEASES_PAGE,
  );
  assert.equal(
    sanitizeReleaseUrl("javascript:alert(1)"),
    GITHUB_RELEASES_PAGE,
  );
  assert.equal(
    sanitizeReleaseUrl("https://github.com/artist123487654/Rovin/archive/main.zip"),
    GITHUB_RELEASES_PAGE,
  );
  assert.equal(
    resolveApiUrl("http://127.0.0.1:19999/releases"),
    "http://127.0.0.1:19999/releases",
  );
  assert.equal(
    resolveApiUrl("https://attacker.example.com/releases"),
    GITHUB_RELEASES_API,
  );
});

test("checkForUpdates handles new release, up-to-date, no-release, offline, HTTP error, and 304", async () => {
  const releasePayload = [
    {
      tag_name: "v1.6.0",
      name: "Rovin v1.6.0",
      body: "- 新增更新检查\n- 优化桌面端性能",
      html_url: "https://github.com/artist123487654/Rovin/releases/tag/v1.6.0",
      published_at: "2026-12-29T10:00:00Z",
    },
  ];

  // New version available
  const ok = await checkForUpdates({
    currentVersion: "1.5.0",
    fetchFn: async () => ({
      ok: true,
      status: 200,
      headers: new Headers({ etag: '"etag-1"' }),
      json: async () => releasePayload,
    }),
  });
  assert.equal(ok.result.status, "update-available");
  assert.equal(ok.result.latestVersion, "1.6.0");
  assert.equal(ok.etag, '"etag-1"');

  // 304 Not Modified reuses cached release cleanly
  const notModified = await checkForUpdates({
    currentVersion: "1.5.0",
    etag: '"etag-1"',
    cachedResult: ok.result,
    fetchFn: async (_url, init) => {
      assert.equal(init.headers["If-None-Match"], '"etag-1"');
      return { ok: false, status: 304, headers: new Headers() };
    },
  });
  assert.equal(notModified.result.status, "update-available");
  assert.equal(notModified.result.latestVersion, "1.6.0");

  // Up to date
  const same = await checkForUpdates({
    currentVersion: "1.6.0",
    fetchFn: async () => ({
      ok: true,
      status: 200,
      headers: new Headers(),
      json: async () => releasePayload,
    }),
  });
  assert.equal(same.result.status, "up-to-date");

  // No release (404 and empty array)
  const notFound = await checkForUpdates({
    currentVersion: "1.5.0",
    fetchFn: async () => ({
      ok: false,
      status: 404,
      headers: new Headers(),
    }),
  });
  assert.equal(notFound.result.status, "no-release");

  const empty = await checkForUpdates({
    currentVersion: "1.5.0",
    fetchFn: async () => ({
      ok: true,
      status: 200,
      headers: new Headers(),
      json: async () => [],
    }),
  });
  assert.equal(empty.result.status, "no-release");

  // Offline
  const offline = await checkForUpdates({
    currentVersion: "1.5.0",
    fetchFn: async () => {
      throw new TypeError("fetch failed: ENOTFOUND api.github.com");
    },
  });
  assert.equal(offline.result.status, "offline");

  // Rate limit
  const limited = await checkForUpdates({
    currentVersion: "1.5.0",
    fetchFn: async () => ({
      ok: false,
      status: 403,
      headers: new Headers({ "x-ratelimit-remaining": "0" }),
    }),
  });
  assert.equal(limited.result.status, "error");
  assert.match(limited.result.error, /频率受限/);
});

test("createUpdater persists cache throttling, ignored version, and safe release opening", async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), "rovin-update-test-"));
  const stateFile = path.join(dir, "update-check.json");
  let now = 1_700_000_000_000;
  let calls = 0;
  const opened = [];

  const mockFetch = async () => {
    calls += 1;
    return {
      ok: true,
      status: 200,
      headers: new Headers({ etag: '"e1"' }),
      json: async () => [
        {
          tag_name: "v1.6.0",
          name: "Rovin v1.6.0",
          body: "发布说明",
          html_url: "https://github.com/artist123487654/Rovin/releases/tag/v1.6.0",
          published_at: "2026-12-29T10:00:00Z",
        },
      ],
    };
  };

  try {
    const updater = createUpdater({
      stateFile,
      currentVersion: "1.5.0",
      fetchFn: mockFetch,
      nowFn: () => now,
      autoTtlMs: 60_000,
      errorTtlMs: 10_000,
      openExternal: async (url) => opened.push(url),
    });

    // First auto check hits network
    const first = await updater.check({ manual: false });
    assert.equal(first.status, "update-available");
    assert.equal(first.cached, false);
    assert.equal(calls, 1);

    // Second auto check within TTL hits cache without network call
    now += 30_000;
    const second = await updater.check({ manual: false });
    assert.equal(second.status, "update-available");
    assert.equal(second.cached, true);
    assert.equal(calls, 1);

    // Manual check bypasses cache
    const manual = await updater.check({ manual: true });
    assert.equal(manual.cached, false);
    assert.equal(calls, 2);

    // Ignore persists across restart
    const ignored = await updater.ignore("1.6.0");
    assert.equal(ignored.status, "ignored");
    assert.equal(ignored.ignored, true);

    const restarted = createUpdater({
      stateFile,
      currentVersion: "1.5.0",
      fetchFn: mockFetch,
      nowFn: () => now,
      autoTtlMs: 60_000,
      openExternal: async (url) => opened.push(url),
    });
    const autoAfterRestart = await restarted.check({ manual: false });
    assert.equal(autoAfterRestart.status, "ignored");
    assert.equal(autoAfterRestart.cached, true);
    assert.equal(calls, 2);

    // Manual check still surfaces ignored release so user can inspect it
    const manualAfterIgnore = await restarted.check({ manual: true });
    assert.equal(manualAfterIgnore.status, "update-available");
    assert.equal(manualAfterIgnore.ignored, true);
    assert.equal(calls, 3);

    // Safe open sanitizes foreign URLs
    await restarted.open("https://malicious.invalid/download.exe");
    assert.deepEqual(opened, [GITHUB_RELEASES_PAGE]);
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
});

test("Beta uses only this repository's Atom entry IDs when GitHub throttles", async () => {
  for (const status of [403, 429]) {
    const urls = [];
    const { result, etag } = await checkForUpdates({
      currentVersion: "0.1.0-beta",
      fetchFn: async (url, init) => {
        urls.push(url);
        if (url === GITHUB_RELEASES_API)
          return new Response("", { status, headers: { "x-ratelimit-remaining": "0" } });
        assert.equal(init.headers.Accept, "application/atom+xml");
        return new Response(
          '<feed><entry>\n<id>tag:github.com,2008:Repository/1516462854/v0.1.1-beta</id>' +
          '<link href="https://example.com/evil"/></entry>' +
          '<entry><id>tag:github.com,2008:Repository/99/v9.0.0</id></entry></feed>',
        );
      },
    });
    assert.deepEqual(urls, [GITHUB_RELEASES_API, GITHUB_RELEASES_PAGE + ".atom"]);
    assert.equal(result.status, "update-available");
    assert.equal(result.releaseUrl, GITHUB_RELEASES_PAGE + "/tag/v0.1.1-beta");
    assert.equal(etag, "");
  }
});

test("an unusable feed does not claim the Beta is up to date", async () => {
  const { result } = await checkForUpdates({
    currentVersion: "0.1.0-beta",
    fetchFn: async (url) => url === GITHUB_RELEASES_API
      ? new Response("", { status: 429 })
      : new Response("<html>no releases</html>"),
  });
  assert.equal(result.status, "error");
});
