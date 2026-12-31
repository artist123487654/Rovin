import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const String githubReleaseRepo = 'artist123487654/Rovin';
const String githubReleasesApi =
    'https://api.github.com/repos/$githubReleaseRepo/releases?per_page=20';
const String githubReleasesPage =
    'https://github.com/$githubReleaseRepo/releases';
const String fallbackAppVersion = '0.1.1-beta';

class ParsedSemver {
  const ParsedSemver({
    required this.major,
    required this.minor,
    required this.patch,
    required this.prerelease,
    required this.raw,
  });

  final int major;
  final int minor;
  final int patch;
  final List<Object> prerelease;
  final String raw;
}

String normalizeVersion(String raw) {
  final trimmed = raw.trim();
  final noPrefix =
      trimmed.startsWith('v') || trimmed.startsWith('V')
          ? trimmed.substring(1)
          : trimmed;
  return noPrefix.split('+').first.trim();
}

ParsedSemver? parseSemver(String raw) {
  final clean = normalizeVersion(raw);
  final match = RegExp(
    r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$',
  ).firstMatch(clean);
  if (match == null) return null;
  final preRaw = match.group(4);
  final prerelease = <Object>[];
  if (preRaw != null && preRaw.isNotEmpty) {
    for (final part in preRaw.split('.')) {
      if (part.isEmpty) continue;
      if (RegExp(r'^\d+$').hasMatch(part)) {
        prerelease.add(int.parse(part));
      } else {
        prerelease.add(part);
      }
    }
  }
  return ParsedSemver(
    major: int.parse(match.group(1)!),
    minor: int.parse(match.group(2)!),
    patch: int.parse(match.group(3)!),
    prerelease: prerelease,
    raw: clean,
  );
}

bool isPrereleaseVersion(String raw) {
  final parsed = parseSemver(raw);
  return parsed != null && parsed.prerelease.isNotEmpty;
}

/// Compare two SemVer 2.0.0 version strings.
/// Returns -1 if a < b, 0 if a == b, 1 if a > b.
int compareSemver(String a, String b) {
  final pa = parseSemver(a);
  final pb = parseSemver(b);
  if (pa == null || pb == null) {
    return normalizeVersion(a).compareTo(normalizeVersion(b));
  }
  if (pa.major != pb.major) return pa.major > pb.major ? 1 : -1;
  if (pa.minor != pb.minor) return pa.minor > pb.minor ? 1 : -1;
  if (pa.patch != pb.patch) return pa.patch > pb.patch ? 1 : -1;

  final aPre = pa.prerelease;
  final bPre = pb.prerelease;
  if (aPre.isEmpty && bPre.isEmpty) return 0;
  // Stable release has higher precedence than pre-release of same version.
  if (aPre.isEmpty) return 1;
  if (bPre.isEmpty) return -1;

  final len = aPre.length > bPre.length ? aPre.length : bPre.length;
  for (var i = 0; i < len; i++) {
    if (i >= aPre.length) return -1;
    if (i >= bPre.length) return 1;
    final x = aPre[i];
    final y = bPre[i];
    if (x == y) continue;
    final xNum = x is int;
    final yNum = y is int;
    if (xNum && yNum) return x > y ? 1 : -1;
    if (xNum && !yNum) return -1;
    if (!xNum && yNum) return 1;
    return x.toString().compareTo(y.toString());
  }
  return 0;
}

/// Strictly validates external update URLs so the app only opens official
/// GitHub Releases pages or GitHub release asset downloads over HTTPS.
bool isTrustedReleaseUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (host == 'github.com') {
    final path = uri.path.toLowerCase();
    return path == '/${githubReleaseRepo.toLowerCase()}/releases' ||
        path.startsWith('/${githubReleaseRepo.toLowerCase()}/releases/');
  }
  return host == 'objects.githubusercontent.com' ||
      host == 'release-assets.githubusercontent.com';
}

class GitHubReleaseAsset {
  const GitHubReleaseAsset({
    required this.name,
    required this.browserDownloadUrl,
  });

  final String name;
  final String browserDownloadUrl;

  factory GitHubReleaseAsset.fromJson(Map<String, dynamic> json) =>
      GitHubReleaseAsset(
        name: json['name'] is String ? (json['name'] as String).trim() : '',
        browserDownloadUrl:
            json['browser_download_url'] is String
                ? (json['browser_download_url'] as String).trim()
                : '',
      );
}

class GitHubReleaseItem {
  const GitHubReleaseItem({
    required this.tagName,
    this.name = '',
    this.body = '',
    this.htmlUrl = '',
    this.draft = false,
    this.prerelease = false,
    this.publishedAt = '',
    this.assets = const [],
  });

  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final bool draft;
  final bool prerelease;
  final String publishedAt;
  final List<GitHubReleaseAsset> assets;

  factory GitHubReleaseItem.fromJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    final assets = <GitHubReleaseAsset>[];
    if (rawAssets is List) {
      for (final entry in rawAssets) {
        if (entry is Map<String, dynamic>) {
          assets.add(GitHubReleaseAsset.fromJson(entry));
        }
      }
    }
    return GitHubReleaseItem(
      tagName:
          json['tag_name'] is String ? (json['tag_name'] as String).trim() : '',
      name: json['name'] is String ? (json['name'] as String).trim() : '',
      body: json['body'] is String ? (json['body'] as String).trim() : '',
      htmlUrl:
          json['html_url'] is String ? (json['html_url'] as String).trim() : '',
      draft: json['draft'] == true,
      prerelease: json['prerelease'] == true,
      publishedAt:
          json['published_at'] is String
              ? (json['published_at'] as String).trim()
              : '',
      assets: assets,
    );
  }
}

// GitHub's Atom feed has no draft/prerelease flags. Use it only for Beta
// clients and derive links from this repository's entry IDs, never HTML.
List<GitHubReleaseItem> parseReleaseFeed(String feed) {
  final ids = RegExp(
    r'<entry>\s*<id>tag:github\.com,2008:Repository/1516462854/'
    r'([vV]?[0-9A-Za-z.+-]{1,96})</id>',
  );
  return [
    for (final match in ids.allMatches(feed))
      GitHubReleaseItem(
        tagName: match[1]!,
        htmlUrl: '$githubReleasesPage/tag/${match[1]}',
      ),
  ];
}

/// Picks the latest formal GitHub Release by SemVer 2.0.0.
/// Drafts are always ignored. Pre-releases are ignored unless [includePrerelease]
/// is true or the currently installed build is itself a pre-release.
GitHubReleaseItem? selectLatestRelease(
  List<GitHubReleaseItem> releases,
  String currentVersion, {
  bool includePrerelease = false,
}) {
  final allowPrerelease =
      includePrerelease || isPrereleaseVersion(currentVersion);
  GitHubReleaseItem? best;
  for (final rel in releases) {
    if (rel.draft) continue;
    final tag = rel.tagName.trim();
    if (tag.isEmpty || parseSemver(tag) == null) continue;
    final isPre = rel.prerelease || isPrereleaseVersion(tag);
    if (isPre && !allowPrerelease) continue;
    if (best == null || compareSemver(tag, best.tagName) > 0) {
      best = rel;
    }
  }
  return best;
}

final RegExp _abiSpecificApkPattern = RegExp(
  r'(?:^|[-_.])(arm64[-_]?v8a|armeabi[-_]?v7a|armeabi|x86_64|x86|arm64|aarch64|armv7|mips64|mips)(?:[-_.]|$)',
  caseSensitive: false,
);

final RegExp _universalApkPattern = RegExp(
  r'(?:^|[-_.])(universal|fat|all)(?:[-_.]|$)',
  caseSensitive: false,
);

String pickReleasePageUrl(GitHubReleaseItem release) {
  if (isTrustedReleaseUrl(release.htmlUrl)) return release.htmlUrl;
  return githubReleasesPage;
}

/// Picks a direct APK download URL only when a universal/generic APK can be
/// identified unambiguously. For multi-ABI split releases without a clear
/// universal APK (or ABI-only single APKs), falls back to the Release page so
/// the user does not download a mismatched architecture.
String pickDownloadUrl(GitHubReleaseItem release) {
  final apkAssets =
      release.assets
          .where(
            (a) =>
                a.name.toLowerCase().endsWith('.apk') &&
                isTrustedReleaseUrl(a.browserDownloadUrl),
          )
          .toList();
  if (apkAssets.isEmpty) return pickReleasePageUrl(release);

  final explicitUniversal =
      apkAssets
          .where(
            (a) =>
                _universalApkPattern.hasMatch(a.name) &&
                !_abiSpecificApkPattern.hasMatch(a.name),
          )
          .toList();
  if (explicitUniversal.isNotEmpty) {
    for (final asset in explicitUniversal) {
      if (RegExp(
        r'(rovin|yourradar|android|release)',
        caseSensitive: false,
      ).hasMatch(asset.name)) {
        return asset.browserDownloadUrl;
      }
    }
    return explicitUniversal.first.browserDownloadUrl;
  }

  final genericApks =
      apkAssets
          .where((a) => !_abiSpecificApkPattern.hasMatch(a.name))
          .toList();
  if (genericApks.length == 1) {
    return genericApks.first.browserDownloadUrl;
  }

  return pickReleasePageUrl(release);
}

enum UpdateStatus {
  idle,
  upToDate,
  updateAvailable,
  ignored,
  offline,
  error,
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    required this.currentVersion,
    required this.checkedAtMs,
    this.latestVersion,
    this.tagName,
    this.releaseName,
    this.releaseNotes = '',
    this.releaseUrl = githubReleasesPage,
    this.downloadUrl,
    this.publishedAt = '',
    this.prerelease = false,
    this.ignored = false,
    this.noPublicRelease = false,
    this.error,
  });

  final UpdateStatus status;
  final String currentVersion;
  final int checkedAtMs;
  final String? latestVersion;
  final String? tagName;
  final String? releaseName;
  final String releaseNotes;
  final String releaseUrl;
  final String? downloadUrl;
  final String publishedAt;
  final bool prerelease;
  final bool ignored;
  final bool noPublicRelease;
  final String? error;

  String get effectiveDownloadUrl =>
      (downloadUrl != null && isTrustedReleaseUrl(downloadUrl!))
          ? downloadUrl!
          : effectiveReleaseUrl;

  String get effectiveReleaseUrl =>
      isTrustedReleaseUrl(releaseUrl) ? releaseUrl : githubReleasesPage;

  UpdateCheckResult copyWith({
    UpdateStatus? status,
    String? currentVersion,
    bool? ignored,
    String? error,
  }) => UpdateCheckResult(
    status: status ?? this.status,
    currentVersion: currentVersion ?? this.currentVersion,
    checkedAtMs: checkedAtMs,
    latestVersion: latestVersion,
    tagName: tagName,
    releaseName: releaseName,
    releaseNotes: releaseNotes,
    releaseUrl: releaseUrl,
    downloadUrl: downloadUrl,
    publishedAt: publishedAt,
    prerelease: prerelease,
    ignored: ignored ?? this.ignored,
    noPublicRelease: noPublicRelease,
    error: error ?? this.error,
  );

  Map<String, dynamic> toJson() => {
    'status': status.name,
    'currentVersion': currentVersion,
    'checkedAtMs': checkedAtMs,
    'latestVersion': latestVersion,
    'tagName': tagName,
    'releaseName': releaseName,
    'releaseNotes': releaseNotes,
    'releaseUrl': releaseUrl,
    'downloadUrl': downloadUrl,
    'publishedAt': publishedAt,
    'prerelease': prerelease,
    'ignored': ignored,
    'noPublicRelease': noPublicRelease,
    'error': error,
  };

  static UpdateCheckResult? fromJson(Map<String, dynamic> json) {
    final statusName = json['status'];
    if (statusName is! String) return null;
    final status = UpdateStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => UpdateStatus.idle,
    );
    final currentVersion =
        json['currentVersion'] is String
            ? json['currentVersion'] as String
            : fallbackAppVersion;
    final checkedAtMs =
        json['checkedAtMs'] is int ? json['checkedAtMs'] as int : 0;
    return UpdateCheckResult(
      status: status,
      currentVersion: currentVersion,
      checkedAtMs: checkedAtMs,
      latestVersion:
          json['latestVersion'] is String
              ? json['latestVersion'] as String
              : null,
      tagName: json['tagName'] is String ? json['tagName'] as String : null,
      releaseName:
          json['releaseName'] is String ? json['releaseName'] as String : null,
      releaseNotes:
          json['releaseNotes'] is String ? json['releaseNotes'] as String : '',
      releaseUrl:
          json['releaseUrl'] is String
              ? json['releaseUrl'] as String
              : githubReleasesPage,
      downloadUrl:
          json['downloadUrl'] is String ? json['downloadUrl'] as String : null,
      publishedAt:
          json['publishedAt'] is String ? json['publishedAt'] as String : '',
      prerelease: json['prerelease'] == true,
      ignored: json['ignored'] == true,
      noPublicRelease: json['noPublicRelease'] == true,
      error: json['error'] is String ? json['error'] as String : null,
    );
  }
}

bool isOfflineOrNetworkError(Object err) {
  if (err is SocketException ||
      err is TimeoutException ||
      err is HandshakeException ||
      err is http.ClientException) {
    return true;
  }
  final msg = err.toString().toLowerCase();
  return msg.contains('socket') ||
      msg.contains('timed out') ||
      msg.contains('timeout') ||
      msg.contains('network') ||
      msg.contains('failed host lookup') ||
      msg.contains('connection refused') ||
      msg.contains('connection reset') ||
      msg.contains('offline');
}

class UpdateController extends ChangeNotifier {
  UpdateController({
    http.Client? httpClient,
    DateTime Function()? now,
    MethodChannel? channel,
    String? currentVersionOverride,
    String? apiUrlOverride,
    this.autoCheckInterval = const Duration(hours: 6),
    this.autoErrorBackoff = const Duration(minutes: 5),
    this.requestTimeout = const Duration(seconds: 8),
    this.autoCheckEnabled = true,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _now = now ?? DateTime.now,
       _channel = channel ?? const MethodChannel('yourradar/vault'),
       _currentVersionOverride = currentVersionOverride?.trim(),
       _apiUrl = apiUrlOverride ?? githubReleasesApi;

  static const _keyLastChecked = 'mobile_update_last_checked_v1';
  static const _keyIgnoredVersion = 'mobile_update_ignored_v1';
  static const _keyCachedResult = 'mobile_update_cached_result_v1';
  static const _keyRateLimitUntil = 'mobile_update_rate_limit_until_v1';

  final http.Client _httpClient;
  final bool _ownsClient;
  final DateTime Function() _now;
  final MethodChannel _channel;
  final String? _currentVersionOverride;
  final String _apiUrl;
  final Duration autoCheckInterval;
  final Duration autoErrorBackoff;
  final Duration requestTimeout;
  final bool autoCheckEnabled;

  String _currentVersion = fallbackAppVersion;
  bool _initialized = false;
  bool _checking = false;
  bool _bannerDismissed = false;
  bool _disposed = false;
  int? _lastCheckedAtMs;
  int? _rateLimitUntilMs;
  DateTime? _lastAutoAttempt;
  String? _ignoredVersion;
  UpdateCheckResult? _result;
  Future<UpdateCheckResult>? _inFlight;

  String get currentVersion => _currentVersion;
  bool get checking => _checking;
  bool get bannerDismissed => _bannerDismissed;
  String? get ignoredVersion => _ignoredVersion;
  UpdateCheckResult? get result => _result;
  int? get lastCheckedAtMs => _lastCheckedAtMs;

  bool get hasUpdate =>
      _result != null &&
      _result!.latestVersion != null &&
      compareSemver(_result!.latestVersion!, _currentVersion) > 0 &&
      (_result!.status == UpdateStatus.updateAvailable ||
          _result!.status == UpdateStatus.ignored);

  bool get hasUnignoredUpdate =>
      _result != null &&
      _result!.status == UpdateStatus.updateAvailable &&
      !_result!.ignored &&
      _result!.latestVersion != null &&
      compareSemver(_result!.latestVersion!, _currentVersion) > 0;

  bool get shouldShowBanner => hasUnignoredUpdate && !_bannerDismissed;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    await _resolveVersion();
    final prefs = await SharedPreferences.getInstance();
    _lastCheckedAtMs = prefs.getInt(_keyLastChecked);
    _ignoredVersion = prefs.getString(_keyIgnoredVersion);
    _rateLimitUntilMs = prefs.getInt(_keyRateLimitUntil);
    final rawCached = prefs.getString(_keyCachedResult);
    if (rawCached != null && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached);
        if (decoded is Map<String, dynamic>) {
          final parsed = UpdateCheckResult.fromJson(decoded);
          if (parsed != null) {
            _result = _reconcileWithCurrentVersion(parsed);
          }
        }
      } catch (_) {}
    }
    _notify();
  }

  Future<void> _resolveVersion() async {
    if (_currentVersionOverride != null &&
        _currentVersionOverride.trim().isNotEmpty) {
      _currentVersion = normalizeVersion(_currentVersionOverride);
      return;
    }
    try {
      final raw = await _channel.invokeMethod<String>('appVersion');
      if (raw != null && raw.trim().isNotEmpty) {
        final normalized = normalizeVersion(raw);
        if (parseSemver(normalized) != null) {
          _currentVersion = normalized;
          return;
        }
      }
    } catch (_) {}
    _currentVersion = fallbackAppVersion;
  }

  UpdateCheckResult _reconcileWithCurrentVersion(UpdateCheckResult item) {
    final latest = item.latestVersion;
    if (latest == null) {
      return item.copyWith(currentVersion: _currentVersion);
    }
    if (compareSemver(latest, _currentVersion) <= 0) {
      return UpdateCheckResult(
        status: UpdateStatus.upToDate,
        currentVersion: _currentVersion,
        checkedAtMs: item.checkedAtMs,
        latestVersion: latest,
        tagName: item.tagName,
        releaseName: item.releaseName,
        releaseUrl: item.effectiveReleaseUrl,
        publishedAt: item.publishedAt,
        prerelease: item.prerelease,
      );
    }
    final isIgnored =
        _ignoredVersion != null &&
        normalizeVersion(_ignoredVersion!) == normalizeVersion(latest);
    return item.copyWith(
      currentVersion: _currentVersion,
      ignored: isIgnored,
      status: isIgnored ? UpdateStatus.ignored : UpdateStatus.updateAvailable,
    );
  }

  Future<UpdateCheckResult> checkForUpdates({
    bool manual = false,
    bool force = false,
  }) async {
    await ensureInitialized();
    if (!manual && !autoCheckEnabled) {
      return _result ??
          UpdateCheckResult(
            status: UpdateStatus.idle,
            currentVersion: _currentVersion,
            checkedAtMs: _now().millisecondsSinceEpoch,
          );
    }
    if (_inFlight != null) return _inFlight!;

    final nowDt = _now();
    final nowMs = nowDt.millisecondsSinceEpoch;

    if (!force && _rateLimitUntilMs != null && nowMs < _rateLimitUntilMs!) {
      if (!manual && _result != null) return _result!;
      final rateLimited = UpdateCheckResult(
        status: UpdateStatus.error,
        currentVersion: _currentVersion,
        checkedAtMs: nowMs,
        error: '检查过于频繁，请稍后再试',
      );
      if (manual) {
        _result = rateLimited;
        _notify();
      }
      return rateLimited;
    }

    if (!manual && !force) {
      if (_lastCheckedAtMs != null &&
          nowMs - _lastCheckedAtMs! < autoCheckInterval.inMilliseconds) {
        return _result ??
            UpdateCheckResult(
              status: UpdateStatus.upToDate,
              currentVersion: _currentVersion,
              checkedAtMs: _lastCheckedAtMs!,
            );
      }
      if (_lastAutoAttempt != null &&
          nowDt.difference(_lastAutoAttempt!) < autoErrorBackoff) {
        return _result ??
            UpdateCheckResult(
              status: UpdateStatus.idle,
              currentVersion: _currentVersion,
              checkedAtMs: nowMs,
            );
      }
    }

    final future = _performCheck(manual: manual);
    _inFlight = future;
    try {
      return await future;
    } finally {
      _inFlight = null;
    }
  }

  Future<UpdateCheckResult> _performCheck({required bool manual}) async {
    _checking = true;
    if (!manual) _lastAutoAttempt = _now();
    _notify();

    final checkedAtMs = _now().millisecondsSinceEpoch;
    try {
      final res = await _httpClient
          .get(
            Uri.parse(_apiUrl),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Rovin-Android/$_currentVersion',
            },
          )
          .timeout(requestTimeout);

      if (res.statusCode == 404) {
        final out = UpdateCheckResult(
          status: UpdateStatus.upToDate,
          currentVersion: _currentVersion,
          checkedAtMs: checkedAtMs,
          noPublicRelease: true,
        );
        await _persistSuccess(out);
        _result = out;
        return out;
      }

      final releases = <GitHubReleaseItem>[];
      if (res.statusCode == 403 || res.statusCode == 429) {
        if (isPrereleaseVersion(_currentVersion) && _apiUrl == githubReleasesApi) {
          try {
            final feed = await _httpClient
                .get(Uri.parse('$githubReleasesPage.atom'),
                    headers: {'Accept': 'application/atom+xml'})
                .timeout(requestTimeout);
            if (feed.statusCode == 200) {
              releases.addAll(parseReleaseFeed(utf8.decode(feed.bodyBytes)));
              if (selectLatestRelease(releases, _currentVersion) != null) {
                return await _evaluate(releases, manual, checkedAtMs);
              }
            }
          } catch (_) {
            // Preserve the API backoff when the feed is also unavailable.
          }
        }
        await _recordRateLimit(res.headers, checkedAtMs);
        final out = UpdateCheckResult(
          status: UpdateStatus.error,
          currentVersion: _currentVersion,
          checkedAtMs: checkedAtMs,
          error: 'GitHub 接口请求受限，请稍后再试',
        );
        if (manual || !hasUpdate) _result = out;
        return out;
      }

      if (res.statusCode < 200 || res.statusCode >= 300) {
        final out = UpdateCheckResult(
          status: UpdateStatus.error,
          currentVersion: _currentVersion,
          checkedAtMs: checkedAtMs,
          error: '检查更新失败 (HTTP ${res.statusCode})',
        );
        if (manual || !hasUpdate) _result = out;
        return out;
      }

      final decoded = jsonDecode(
        utf8.decode(res.bodyBytes, allowMalformed: true),
      );
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map<String, dynamic>) {
            releases.add(GitHubReleaseItem.fromJson(entry));
          }
        }
      }

      return await _evaluate(releases, manual, checkedAtMs);
    } catch (err) {
      final offline = isOfflineOrNetworkError(err);
      final out = UpdateCheckResult(
        status: offline ? UpdateStatus.offline : UpdateStatus.error,
        currentVersion: _currentVersion,
        checkedAtMs: checkedAtMs,
        error: offline ? '当前离线或无法连接 GitHub' : '检查更新时出现异常',
      );
      if (manual || !hasUpdate) _result = out;
      return out;
    } finally {
      _checking = false;
      _notify();
    }
  }

  Future<UpdateCheckResult> _evaluate(
    List<GitHubReleaseItem> releases,
    bool manual,
    int checkedAtMs,
  ) async {
    final latest = selectLatestRelease(releases, _currentVersion);
    if (latest == null) {
      final out = UpdateCheckResult(
        status: UpdateStatus.upToDate,
        currentVersion: _currentVersion,
        checkedAtMs: checkedAtMs,
        noPublicRelease: true,
      );
      await _persistSuccess(out);
      _result = out;
      return out;
    }

    final latestVersion = normalizeVersion(latest.tagName);
    final hasNewer = compareSemver(latestVersion, _currentVersion) > 0;
    final releaseUrl = pickReleasePageUrl(latest);
    final downloadUrl = pickDownloadUrl(latest);
    final isPre = latest.prerelease || isPrereleaseVersion(latest.tagName);

    if (!hasNewer) {
      final out = UpdateCheckResult(
        status: UpdateStatus.upToDate,
        currentVersion: _currentVersion,
        checkedAtMs: checkedAtMs,
        latestVersion: latestVersion,
        tagName: latest.tagName,
        releaseName: latest.name.isNotEmpty ? latest.name : latest.tagName,
        releaseUrl: releaseUrl,
        publishedAt: latest.publishedAt,
        prerelease: isPre,
      );
      await _persistSuccess(out);
      _result = out;
      return out;
    }

    final isIgnored =
        _ignoredVersion != null &&
        normalizeVersion(_ignoredVersion!) == latestVersion;
    final status =
        (isIgnored && !manual)
            ? UpdateStatus.ignored
            : UpdateStatus.updateAvailable;
    final out = UpdateCheckResult(
      status: status,
      currentVersion: _currentVersion,
      checkedAtMs: checkedAtMs,
      latestVersion: latestVersion,
      tagName: latest.tagName,
      releaseName: latest.name.isNotEmpty ? latest.name : latest.tagName,
      releaseNotes: latest.body,
      releaseUrl: releaseUrl,
      downloadUrl: downloadUrl,
      publishedAt: latest.publishedAt,
      prerelease: isPre,
      ignored: isIgnored,
    );
    await _persistSuccess(out);
    if (!isIgnored) _bannerDismissed = false;
    _result = out;
    return out;
  }

  Future<void> _recordRateLimit(Map<String, String> headers, int nowMs) async {
    int backoffMs = const Duration(minutes: 15).inMilliseconds;
    final retryAfter = int.tryParse(headers['retry-after'] ?? '');
    if (retryAfter != null && retryAfter > 0) {
      backoffMs = (retryAfter * 1000).clamp(60000, 3600000);
    } else {
      final resetSec = int.tryParse(headers['x-ratelimit-reset'] ?? '');
      if (resetSec != null) {
        final delta = resetSec * 1000 - nowMs;
        if (delta > 0) {
          backoffMs = delta.clamp(60000, 3600000);
        }
      }
    }
    _rateLimitUntilMs = nowMs + backoffMs;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyRateLimitUntil, _rateLimitUntilMs!);
  }

  Future<void> _persistSuccess(UpdateCheckResult result) async {
    _lastCheckedAtMs = result.checkedAtMs;
    _rateLimitUntilMs = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastChecked, result.checkedAtMs);
    await prefs.remove(_keyRateLimitUntil);
    await prefs.setString(_keyCachedResult, jsonEncode(result.toJson()));
  }

  Future<void> ignoreVersion(String version) async {
    final normalized = normalizeVersion(version);
    if (normalized.isEmpty) return;
    _ignoredVersion = normalized;
    _bannerDismissed = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyIgnoredVersion, normalized);
    if (_result != null && _result!.latestVersion == normalized) {
      _result = _result!.copyWith(status: UpdateStatus.ignored, ignored: true);
      await prefs.setString(_keyCachedResult, jsonEncode(_result!.toJson()));
    }
    _notify();
  }

  void dismissBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    _notify();
  }

  Future<bool> openExternalUpdate(
    String url, {
    Future<bool> Function(Uri uri)? launcher,
  }) async {
    if (!isTrustedReleaseUrl(url)) return false;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    try {
      if (launcher != null) return await launcher(uri);
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_ownsClient) _httpClient.close();
    super.dispose();
  }
}
