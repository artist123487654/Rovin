const fs = require("node:fs/promises");
const fsSync = require("node:fs");
const path = require("node:path");

const GITHUB_RELEASE_REPO = "artist123487654/Rovin";
const GITHUB_RELEASES_API = `https://api.github.com/repos/${GITHUB_RELEASE_REPO}/releases?per_page=20`;
const GITHUB_RELEASES_PAGE = `https://github.com/${GITHUB_RELEASE_REPO}/releases`;
const AUTO_CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const ERROR_CACHE_TTL_MS = 15 * 60 * 1000;
const MAX_RELEASE_NOTES_LEN = 12000;

function normalizeVersion(raw) {
  return String(raw || "")
    .trim()
    .replace(/^[vV]/, "")
    .split("+")[0];
}

function parseSemver(raw) {
  const clean = normalizeVersion(raw);
  const match = /^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$/.exec(clean);
  if (!match) return null;
  const prerelease = match[4]
    ? match[4]
        .split(".")
        .filter(Boolean)
        .map((id) => (/^\d+$/.test(id) ? Number(id) : id))
    : [];
  return {
    major: Number(match[1]),
    minor: Number(match[2]),
    patch: Number(match[3]),
    prerelease,
    raw: clean,
  };
}

function isPrereleaseVersion(raw) {
  const parsed = parseSemver(raw);
  return Boolean(parsed && parsed.prerelease.length > 0);
}

/**
 * Compare two SemVer 2.0.0 version strings.
 * Returns -1 if a < b, 0 if a === b, 1 if a > b.
 */
function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa || !pb) return normalizeVersion(a).localeCompare(normalizeVersion(b));
  if (pa.major !== pb.major) return pa.major > pb.major ? 1 : -1;
  if (pa.minor !== pb.minor) return pa.minor > pb.minor ? 1 : -1;
  if (pa.patch !== pb.patch) return pa.patch > pb.patch ? 1 : -1;

  const aPre = pa.prerelease;
  const bPre = pb.prerelease;
  if (aPre.length === 0 && bPre.length === 0) return 0;
  if (aPre.length === 0) return 1;
  if (bPre.length === 0) return -1;

  const len = Math.max(aPre.length, bPre.length);
  for (let i = 0; i < len; i++) {
    if (i >= aPre.length) return -1;
    if (i >= bPre.length) return 1;
    const x = aPre[i];
    const y = bPre[i];
    if (x === y) continue;
    const xNum = typeof x === "number";
    const yNum = typeof y === "number";
    if (xNum && yNum) return x > y ? 1 : -1;
    if (xNum && !yNum) return -1;
    if (!xNum && yNum) return 1;
    return String(x) > String(y) ? 1 : -1;
  }
  return 0;
}

function selectLatestRelease(releases, currentVersion, includePrerelease = false) {
  if (!Array.isArray(releases)) return null;
  const allowPrerelease =
    Boolean(includePrerelease) || isPrereleaseVersion(currentVersion);
  let best = null;
  for (const rel of releases) {
    if (!rel || typeof rel !== "object" || rel.draft) continue;
    const tag = typeof rel.tag_name === "string" ? rel.tag_name.trim() : "";
    if (!tag || !parseSemver(tag)) continue;
    const isPre = Boolean(rel.prerelease) || isPrereleaseVersion(tag);
    if (isPre && !allowPrerelease) continue;
    if (!best || compareSemver(tag, best.tag_name) > 0) best = rel;
  }
  return best;
}

/**
 * Only allow links to official GitHub Releases pages of artist123487654/Rovin.
 */
function sanitizeReleaseUrl(rawUrl) {
  if (typeof rawUrl !== "string" || !rawUrl.trim()) return GITHUB_RELEASES_PAGE;
  try {
    const u = new URL(rawUrl.trim());
    if (u.protocol !== "https:" || u.username || u.password)
      return GITHUB_RELEASES_PAGE;
    if (u.hostname.toLowerCase() !== "github.com") return GITHUB_RELEASES_PAGE;
    const prefix = `/${GITHUB_RELEASE_REPO.toLowerCase()}/releases`;
    const lowerPath = u.pathname.toLowerCase();
    if (lowerPath !== prefix && !lowerPath.startsWith(prefix + "/"))
      return GITHUB_RELEASES_PAGE;
    return u.href;
  } catch {
    return GITHUB_RELEASES_PAGE;
  }
}

/**
 * Allow loopback override solely for isolated local testing.
 */
function resolveApiUrl(overrideUrl) {
  if (typeof overrideUrl !== "string" || !overrideUrl.trim())
    return GITHUB_RELEASES_API;
  try {
    const u = new URL(overrideUrl.trim());
    if (
      u.protocol === "http:" &&
      !u.username &&
      !u.password &&
      ["127.0.0.1", "localhost", "[::1]"].includes(u.hostname.toLowerCase())
    ) {
      return u.href;
    }
  } catch {}
  return GITHUB_RELEASES_API;
}

function isNetworkOrOfflineError(err) {
  if (!(err instanceof Error)) return false;
  const cause = err.cause instanceof Error ? ` ${err.cause.message}` : "";
  const msg = `${err.name} ${err.message}${cause}`.toLowerCase();
  return (
    err.name === "AbortError" ||
    err.name === "TimeoutError" ||
    msg.includes("fetch failed") ||
    msg.includes("network") ||
    msg.includes("enotfound") ||
    msg.includes("econnrefused") ||
    msg.includes("econnreset") ||
    msg.includes("etimedout") ||
    msg.includes("eai_again") ||
    msg.includes("err_internet_disconnected") ||
    msg.includes("err_name_not_resolved") ||
    msg.includes("err_connection_") ||
    msg.includes("err_timed_out") ||
    msg.includes("offline") ||
    msg.includes("socket") ||
    msg.includes("timed out")
  );
}

async function fetchWithSystemProxy(input, init = {}) {
  const options = { ...init, credentials: "omit" };
  if (process.versions.electron && process.type === "browser") {
    const { app, net } = require("electron");
    await app.whenReady();
    return net.fetch(input, options);
  }
  return globalThis.fetch(input, options);
}

function readLocalPackageVersion(fallback = "0.0.0") {
  try {
    const pkgPath = path.join(__dirname, "package.json");
    const pkg = JSON.parse(fsSync.readFileSync(pkgPath, "utf8"));
    if (typeof pkg.version === "string" && parseSemver(pkg.version)) {
      return normalizeVersion(pkg.version);
    }
  } catch {}
  return normalizeVersion(fallback) || "0.0.0";
}

function clipNotes(raw) {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (trimmed.length <= MAX_RELEASE_NOTES_LEN) return trimmed;
  return trimmed.slice(0, MAX_RELEASE_NOTES_LEN) + "\n\n…（完整更新说明请前往 GitHub Release 页面查看）";
}

function applyIgnored(result, ignoredVersion, manual) {
  if (!result || !result.latestVersion) return result;
  if (result.status !== "update-available" && result.status !== "ignored")
    return result;
  const isIgnored = Boolean(
    ignoredVersion &&
      normalizeVersion(ignoredVersion) === normalizeVersion(result.latestVersion),
  );
  return {
    ...result,
    ignored: isIgnored,
    status: isIgnored && !manual ? "ignored" : "update-available",
  };
}

function evaluateReleases(releases, opts, checkedAt) {
  const currentVersion = normalizeVersion(opts.currentVersion || "0.0.0");
  const latest = selectLatestRelease(
    releases,
    currentVersion,
    Boolean(opts.includePrerelease),
  );
  if (!latest || !latest.tag_name) {
    return {
      status: "no-release",
      currentVersion,
      releaseUrl: GITHUB_RELEASES_PAGE,
      checkedAt,
    };
  }
  const latestVersion = normalizeVersion(latest.tag_name);
  const releaseUrl = sanitizeReleaseUrl(latest.html_url);
  const prerelease =
    Boolean(latest.prerelease) || isPrereleaseVersion(latest.tag_name);
  const hasUpdate = compareSemver(latestVersion, currentVersion) > 0;
  if (!hasUpdate) {
    return {
      status: "up-to-date",
      currentVersion,
      latestVersion,
      tagName: latest.tag_name,
      releaseName: latest.name || latest.tag_name,
      releaseUrl,
      publishedAt: latest.published_at || "",
      prerelease,
      checkedAt,
    };
  }
  return applyIgnored(
    {
      status: "update-available",
      currentVersion,
      latestVersion,
      tagName: latest.tag_name,
      releaseName: latest.name || latest.tag_name,
      releaseNotes: clipNotes(latest.body),
      releaseUrl,
      publishedAt: latest.published_at || "",
      prerelease,
      ignored: false,
      checkedAt,
    },
    opts.ignoredVersion,
    Boolean(opts.manual),
  );
}

async function checkForUpdates(opts = {}) {
  const currentVersion = normalizeVersion(opts.currentVersion || "0.0.0");
  const checkedAt = typeof opts.now === "number" ? opts.now : Date.now();
  const fetchImpl = opts.fetchFn || fetchWithSystemProxy;
  const timeoutMs = opts.timeoutMs || 8000;
  const apiUrl = opts.fetchFn && opts.apiUrl
    ? opts.apiUrl
    : resolveApiUrl(opts.apiUrl);

  const headers = {
    Accept: "application/vnd.github+json",
    "User-Agent": `Rovin-Desktop/${currentVersion}`,
    "X-GitHub-Api-Version": "2022-11-28",
  };
  if (opts.etag && opts.cachedResult) {
    headers["If-None-Match"] = opts.etag;
  }

  try {
    const res = await fetchImpl(apiUrl, {
      method: "GET",
      headers,
      signal: AbortSignal.timeout(timeoutMs),
    });

    const etag =
      typeof res.headers?.get === "function"
        ? res.headers.get("etag") || opts.etag || ""
        : "";

    if (res.status === 304 && opts.cachedResult) {
      const refreshed = applyIgnored(
        {
          ...opts.cachedResult,
          currentVersion,
          releaseUrl: sanitizeReleaseUrl(opts.cachedResult.releaseUrl),
          checkedAt,
          cached: false,
        },
        opts.ignoredVersion,
        Boolean(opts.manual),
      );
      return { result: refreshed, etag };
    }

    if (res.status === 404) {
      return {
        result: {
          status: "no-release",
          currentVersion,
          releaseUrl: GITHUB_RELEASES_PAGE,
          checkedAt,
        },
        etag: "",
      };
    }

    if (res.status === 403 || res.status === 429) {
      const remaining =
        typeof res.headers?.get === "function"
          ? res.headers.get("x-ratelimit-remaining")
          : null;
      const rateLimited = res.status === 429 || remaining === "0" || !!res.headers?.get?.("retry-after");
      // Atom omits GitHub's prerelease flag. Only Beta clients opt in.
      if (apiUrl === GITHUB_RELEASES_API && (isPrereleaseVersion(currentVersion) || opts.includePrerelease)) {
        try {
          const feed = await fetchImpl(GITHUB_RELEASES_PAGE + ".atom", {
            headers: { Accept: "application/atom+xml" },
            signal: AbortSignal.timeout(timeoutMs),
          });
          if (feed.ok) {
            // Use Rovin entry IDs, never links from the release notes.
            const ids = /<entry>\s*<id>tag:github\.com,2008:Repository\/1516462854\/([vV]?[0-9A-Za-z.+-]{1,96})<\/id>/g;
            const releases = Array.from((await feed.text()).matchAll(ids), ([, tag]) => ({
              tag_name: tag,
              html_url: GITHUB_RELEASES_PAGE + "/tag/" + tag,
            }));
            const result = evaluateReleases(releases, opts, checkedAt);
            if (result.status !== "no-release") return { result, etag: "" };
          }
        } catch {
          // Retain the original API error if GitHub's feed is unavailable.
        }
      }
      return {
        result: {
          status: "error",
          currentVersion,
          releaseUrl: GITHUB_RELEASES_PAGE,
          checkedAt,
          error: rateLimited
            ? "GitHub 接口请求频率受限，请稍后重试或前往 Release 页面查看。"
            : `检查更新失败（HTTP ${res.status}）`,
        },
        etag: "",
      };
    }

    if (!res.ok) {
      return {
        result: {
          status: "error",
          currentVersion,
          releaseUrl: GITHUB_RELEASES_PAGE,
          checkedAt,
          error: `检查更新失败（HTTP ${res.status}）`,
        },
        etag: "",
      };
    }

    let payload;
    try {
      payload = await res.json();
    } catch {
      return {
        result: {
          status: "error",
          currentVersion,
          releaseUrl: GITHUB_RELEASES_PAGE,
          checkedAt,
          error: "无法解析 GitHub Release 数据",
        },
        etag: "",
      };
    }

    if (!Array.isArray(payload)) {
      return {
        result: {
          status: "error",
          currentVersion,
          releaseUrl: GITHUB_RELEASES_PAGE,
          checkedAt,
          error: "GitHub Release 返回格式异常",
        },
        etag: "",
      };
    }

    return {
      result: evaluateReleases(payload, opts, checkedAt),
      etag,
    };
  } catch (err) {
    const offline = isNetworkOrOfflineError(err);
    return {
      result: {
        status: offline ? "offline" : "error",
        currentVersion,
        releaseUrl: GITHUB_RELEASES_PAGE,
        checkedAt,
        error: offline
          ? "当前离线或无法连接 GitHub，请稍后重试。"
          : err instanceof Error
            ? err.message
            : String(err),
      },
      etag: "",
    };
  }
}

function createUpdater(options = {}) {
  const currentVersion = normalizeVersion(
    options.currentVersion || readLocalPackageVersion("0.0.0"),
  );
  const stateFile = options.stateFile || "";
  const apiUrl = options.fetchFn && options.apiUrl
    ? options.apiUrl
    : resolveApiUrl(options.apiUrl);
  const autoTtlMs =
    Number.isFinite(options.autoTtlMs) && options.autoTtlMs >= 0
      ? options.autoTtlMs
      : AUTO_CACHE_TTL_MS;
  const errorTtlMs =
    Number.isFinite(options.errorTtlMs) && options.errorTtlMs >= 0
      ? options.errorTtlMs
      : ERROR_CACHE_TTL_MS;
  const nowFn = options.nowFn || Date.now;
  const openExternal = options.openExternal;

  let loaded = false;
  let store = {
    version: currentVersion,
    apiUrl,
    etag: "",
    ignoredVersion: "",
    result: null,
  };
  let inflight = null;

  async function ensureLoaded() {
    if (loaded) return;
    loaded = true;
    if (!stateFile) return;
    try {
      const raw = JSON.parse(await fs.readFile(stateFile, "utf8"));
      if (raw && typeof raw === "object") {
        store.ignoredVersion =
          typeof raw.ignoredVersion === "string" ? raw.ignoredVersion : "";
        if (
          raw.version === currentVersion &&
          raw.apiUrl === apiUrl &&
          raw.result &&
          typeof raw.result === "object"
        ) {
          store.etag = typeof raw.etag === "string" ? raw.etag : "";
          store.result = {
            ...raw.result,
            currentVersion,
            releaseUrl: sanitizeReleaseUrl(raw.result.releaseUrl),
          };
        }
      }
    } catch {}
  }

  async function persist() {
    if (!stateFile) return;
    try {
      await fs.mkdir(path.dirname(stateFile), { recursive: true });
      const tmp = stateFile + ".tmp";
      await fs.writeFile(tmp, JSON.stringify(store, null, 2), "utf8");
      await fs.rename(tmp, stateFile);
    } catch {}
  }

  function idleResult() {
    return {
      status: "idle",
      currentVersion,
      releaseUrl: GITHUB_RELEASES_PAGE,
      checkedAt: 0,
      cached: false,
    };
  }

  async function getState() {
    await ensureLoaded();
    if (!store.result) return idleResult();
    return {
      ...applyIgnored(store.result, store.ignoredVersion, false),
      cached: true,
    };
  }

  async function check({ manual = false } = {}) {
    await ensureLoaded();
    const now = nowFn();

    if (!manual && store.result && typeof store.result.checkedAt === "number") {
      const age = now - store.result.checkedAt;
      const ttl =
        store.result.status === "offline" || store.result.status === "error"
          ? errorTtlMs
          : autoTtlMs;
      if (age >= 0 && age < ttl) {
        return {
          ...applyIgnored(store.result, store.ignoredVersion, false),
          cached: true,
        };
      }
    }

    if (inflight) {
      const pending = await inflight;
      return applyIgnored(pending, store.ignoredVersion, Boolean(manual));
    }

    const canUseEtag =
      Boolean(store.etag) &&
      store.result &&
      ["update-available", "ignored", "up-to-date", "no-release"].includes(
        store.result.status,
      );

    inflight = (async () => {
      try {
        const { result, etag } = await checkForUpdates({
          currentVersion,
          ignoredVersion: store.ignoredVersion || null,
          manual: Boolean(manual),
          apiUrl,
          fetchFn: options.fetchFn,
          timeoutMs: options.timeoutMs,
          now,
          etag: canUseEtag ? store.etag : "",
          cachedResult: canUseEtag ? store.result : null,
        });
        const finalResult = { ...result, cached: false };
        store.version = currentVersion;
        store.apiUrl = apiUrl;
        store.result = finalResult;
        if (etag) store.etag = etag;
        else if (result.status !== "offline" && result.status !== "error")
          store.etag = "";
        await persist();
        return finalResult;
      } finally {
        inflight = null;
      }
    })();

    return inflight;
  }

  async function ignore(version) {
    await ensureLoaded();
    store.ignoredVersion = version ? normalizeVersion(version) : "";
    if (store.result) {
      store.result = applyIgnored(store.result, store.ignoredVersion, false);
    }
    await persist();
    return store.result
      ? { ...store.result, cached: true }
      : idleResult();
  }

  async function open(url) {
    const safeUrl = sanitizeReleaseUrl(url);
    if (typeof openExternal === "function") {
      await openExternal(safeUrl);
    }
    return { url: safeUrl };
  }

  async function handle(action = "state", data = {}) {
    if (action === "state") return getState();
    if (action === "check") return check({ manual: Boolean(data?.manual) });
    if (action === "ignore")
      return ignore(data?.version ? String(data.version) : null);
    if (action === "open") return open(data?.url);
    throw Error("未知更新操作");
  }

  return {
    getState,
    check,
    ignore,
    open,
    handle,
  };
}

module.exports = {
  GITHUB_RELEASE_REPO,
  GITHUB_RELEASES_API,
  GITHUB_RELEASES_PAGE,
  AUTO_CACHE_TTL_MS,
  ERROR_CACHE_TTL_MS,
  normalizeVersion,
  parseSemver,
  isPrereleaseVersion,
  compareSemver,
  selectLatestRelease,
  sanitizeReleaseUrl,
  resolveApiUrl,
  readLocalPackageVersion,
  checkForUpdates,
  createUpdater,
};
