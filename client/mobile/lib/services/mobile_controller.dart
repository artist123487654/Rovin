import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart';

import '../models/mobile_models.dart';
import 'mobile_api_client.dart';
import 'mobile_store.dart';

class MobileController extends ChangeNotifier {
  MobileController({
    MobileApiClient? apiClient,
    MobileStore? store,
    DateTime Function()? clock,
  }) : _api = apiClient ?? MobileApiClient(),
       _store = store ?? MobileStore(),
       _clock = clock ?? DateTime.now {
    _statsDate = beijingTodayYmd(_clock());
  }

  final MobileApiClient _api;
  final MobileStore _store;
  final DateTime Function() _clock;

  MobileServerConfig _config = const MobileServerConfig();
  String _token = '';
  bool _tokenSealed = false;
  bool _bootstrapped = false;

  MobilePayload? _homePayload;
  late String _statsDate;
  final Map<String, MobileStats> _statsByDate = {};
  final Map<String, String> _statsGeneratedAtByDate = {};

  StoryCollectionState _collections = const StoryCollectionState();

  bool _loadingHome = false;
  bool _loadingStats = false;
  bool _switching = false;
  int _connectionEpoch = 0;
  int _homeRequestSeq = 0;
  int _statsRequestSeq = 0;
  String? _homeError;
  String? _statsError;

  // Lazy-loaded News tab state (scoped strictly to current server epoch)
  static const int newsPageSize = 30;
  NewsScope _newsScope = NewsScope.keep;
  String _newsQuery = '';
  String _newsDate = '';
  String _newsSource = '';
  NewsPriority? _newsPriority;
  List<MobileNewsListItem> _newsItems = const [];
  List<MobileNewsSourceOption> _newsSources = const [];
  int _newsTotal = 0;
  bool _newsHasMore = false;
  bool _newsLoaded = false;
  bool _loadingNews = false;
  bool _loadingMoreNews = false;
  int _newsRequestSeq = 0;
  String? _newsError;
  final Map<int, MobileNewsDetail> _newsDetailCache = {};

  MobileServerConfig get config => _config;
  String get token => _token;
  bool get tokenSealed => _tokenSealed;
  bool get bootstrapped => _bootstrapped;

  bool get isConfigured =>
      !_switching &&
      MobileApiClient.validateBaseUrl(_config.baseUrl) == null &&
      _token.trim().isNotEmpty;

  MobilePayload? get homePayload => _homePayload;
  String get statsDate => _statsDate;
  String get todayYmd => beijingTodayYmd(_clock());
  MobileStats? get currentStats => _statsByDate[_statsDate];
  String get currentStatsGeneratedAt =>
      _statsGeneratedAtByDate[_statsDate] ?? '';

  StoryCollectionState get collections => _collections;
  bool get loadingHome => _loadingHome;
  bool get loadingStats => _loadingStats;
  String? get homeError => _homeError;
  String? get statsError => _statsError;

  NewsScope get newsScope => _newsScope;
  String get newsQuery => _newsQuery;
  String get newsDate => _newsDate;
  String get newsSource => _newsSource;
  NewsPriority? get newsPriority => _newsPriority;
  List<MobileNewsListItem> get newsItems => _newsItems;
  List<MobileNewsSourceOption> get newsSources => _newsSources;
  int get newsTotal => _newsTotal;
  bool get newsHasMore => _newsHasMore;
  bool get newsLoaded => _newsLoaded;
  bool get loadingNews => _loadingNews;
  bool get loadingMoreNews => _loadingMoreNews;
  String? get newsError => _newsError;
  bool get hasNewsFilter =>
      _newsQuery.isNotEmpty ||
      _newsDate.isNotEmpty ||
      _newsSource.isNotEmpty ||
      _newsPriority != null;

  List<MobileStory> get stories => _homePayload?.stories ?? const [];
  List<MobileOpportunity> get opportunities =>
      _homePayload?.opportunities ?? const [];
  List<MobileOpportunity> get activeOpportunities =>
      _homePayload?.activeOpportunities ?? const [];
  List<MobileOpportunity> get archivedOpportunities =>
      _homePayload?.archivedOpportunities ?? const [];

  Map<int, MobileStory> get storiesById {
    final map = <int, MobileStory>{};
    for (final entry in _collections.snapshots.entries) {
      map[entry.key] = entry.value;
    }
    for (final s in stories) {
      map[s.id] = s;
    }
    return map;
  }

  List<MobileOpportunity> opportunitiesForStory(int storyId) =>
      opportunities.where((o) => o.storyIds.contains(storyId)).toList();

  List<MobileStory> get bookmarkedStories =>
      _resolveCollection(_collections.bookmarkedIds);

  List<MobileStory> _resolveCollection(Set<int> ids) {
    final map = storiesById;
    final list = <MobileStory>[];
    for (final id in ids) {
      final story = map[id];
      if (story != null) list.add(story);
    }
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Future<void> bootstrap() async {
    final epoch = _connectionEpoch;
    _config = await _store.loadConfig();
    _token = await _store.loadToken(
      persistToken: _config.persistToken,
      expectedBaseUrl: _config.baseUrl,
    );
    _tokenSealed = _config.persistToken && _token.isNotEmpty;
    _collections = await _store.selectCollections(
      _config.baseUrl,
      migrate: true,
    );
    if (_config.baseUrl.isNotEmpty) {
      final cached = await _store.loadLastPayload();
      if (cached != null && epoch == _connectionEpoch) {
        _homePayload = cached;
        if (cached.date.isNotEmpty) {
          _statsByDate[cached.date] = cached.stats;
          _statsGeneratedAtByDate[cached.date] = cached.generatedAt;
        }
      }
      final cachedTodayStats = await _store.loadCachedStats(_statsDate);
      if (cachedTodayStats != null &&
          !_statsByDate.containsKey(_statsDate) &&
          epoch == _connectionEpoch) {
        _statsByDate[_statsDate] = cachedTodayStats;
      }
    }
    _bootstrapped = true;
    notifyListeners();

    if (isConfigured && epoch == _connectionEpoch) {
      await refreshHome();
    }
  }

  Future<void> refreshHome() async {
    if (_switching) return;
    if (!isConfigured) {
      _homeError = null;
      notifyListeners();
      return;
    }
    final epoch = _connectionEpoch;
    final seq = ++_homeRequestSeq;
    final url = _config.baseUrl;
    final tok = _token;
    _loadingHome = true;
    _homeError = null;
    notifyListeners();

    try {
      final payload = await _api.fetchMobile(baseUrl: url, token: tok);
      if (epoch != _connectionEpoch || seq != _homeRequestSeq) return;
      _homePayload = payload;
      if (payload.date.isNotEmpty) {
        _statsByDate[payload.date] = payload.stats;
        _statsGeneratedAtByDate[payload.date] = payload.generatedAt;
      }
      final refreshedCollections = _collections.refreshSnapshots(
        payload.stories,
      );
      if (refreshedCollections != _collections) {
        _collections = refreshedCollections;
        await _store.saveCollections(_collections);
        if (epoch != _connectionEpoch || seq != _homeRequestSeq) return;
      }
      await _store.saveLastPayload(payload);
    } catch (e) {
      if (epoch != _connectionEpoch || seq != _homeRequestSeq) return;
      _homeError = e.toString();
    } finally {
      if (epoch == _connectionEpoch && seq == _homeRequestSeq) {
        _loadingHome = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectStatsDate(String ymd) async {
    if (_switching) return;
    if (parseYmd(ymd) == null) return;
    final epoch = _connectionEpoch;
    _statsDate = ymd;
    _statsError = null;
    if (!_statsByDate.containsKey(ymd)) {
      final cached = await _store.loadCachedStats(ymd);
      if (cached != null && epoch == _connectionEpoch) {
        _statsByDate[ymd] = cached;
      }
    }
    if (epoch != _connectionEpoch || _statsDate != ymd) return;
    notifyListeners();
    if (isConfigured) {
      await refreshStats(ymd);
    }
  }

  Future<void> refreshStats([String? date]) async {
    if (_switching) return;
    final targetDate = date ?? _statsDate;
    if (!isConfigured) {
      _statsError = null;
      notifyListeners();
      return;
    }
    final epoch = _connectionEpoch;
    final seq = ++_statsRequestSeq;
    final url = _config.baseUrl;
    final tok = _token;
    _loadingStats = true;
    _statsError = null;
    notifyListeners();

    try {
      final isToday = targetDate == todayYmd;
      final payload = await _api.fetchMobile(
        baseUrl: url,
        token: tok,
        date: isToday ? null : targetDate,
      );
      if (epoch != _connectionEpoch || seq != _statsRequestSeq) return;
      final keyDate = payload.date.isNotEmpty ? payload.date : targetDate;
      _statsByDate[keyDate] = payload.stats;
      _statsGeneratedAtByDate[keyDate] = payload.generatedAt;
      await _store.saveCachedStats(keyDate, payload.stats);
      if (epoch != _connectionEpoch || seq != _statsRequestSeq) return;

      if (isToday || _homePayload == null) {
        _homePayload = payload;
        await _store.saveLastPayload(payload);
        if (epoch != _connectionEpoch || seq != _statsRequestSeq) return;
      } else {
        // Keep today's brief intact while syncing latest 30-day stories & opportunities.
        _homePayload = MobilePayload(
          date: _homePayload!.date,
          generatedAt: _homePayload!.generatedAt,
          brief: _homePayload!.brief,
          stories: payload.stories,
          opportunities: payload.opportunities,
          stats: _homePayload!.stats,
        );
      }
      final refreshedCollections = _collections.refreshSnapshots(
        payload.stories,
      );
      if (refreshedCollections != _collections) {
        _collections = refreshedCollections;
        await _store.saveCollections(_collections);
      }
    } catch (e) {
      if (epoch != _connectionEpoch || seq != _statsRequestSeq) return;
      _statsError = e.toString();
    } finally {
      if (epoch == _connectionEpoch && seq == _statsRequestSeq) {
        _loadingStats = false;
        notifyListeners();
      }
    }
  }

  /// Tests the candidate connection first, and only persists config/token after success.
  /// Switching server URL invalidates in-flight requests, clears old caches, and binds
  /// the token strictly to the new URL (falling back to memory-only if Keystore fails).
  Future<({bool ok, String message, bool sealedInKeystore})> saveConnection({
    required String baseUrl,
    required String token,
    required bool persistToken,
  }) async {
    final cleanUrl = baseUrl.trim();
    final cleanToken = token.trim();
    final urlErr = MobileApiClient.validateBaseUrl(cleanUrl);
    if (urlErr != null) {
      return (ok: false, message: urlErr, sealedInKeystore: false);
    }
    if (cleanToken.isEmpty) {
      return (ok: false, message: '请输入访问令牌', sealedInKeystore: false);
    }

    // 1. Test the connection BEFORE mutating saved config/token or cache.
    MobilePayload payload;
    try {
      payload = await _api.fetchMobile(baseUrl: cleanUrl, token: cleanToken);
    } catch (e) {
      return (ok: false, message: e.toString(), sealedInKeystore: false);
    }

    // Old credentials remain visible until secure storage finishes. Do not
    // allow requests using them to acquire the new connection epoch.
    if (_switching) {
      return (ok: false, message: '正在切换主机，请稍后重试', sealedInKeystore: false);
    }
    _switching = true;
    late final bool sealed;
    try {
      // 2. Test succeeded: invalidate any in-flight requests from prior server.
      final urlChanged =
          MobileStore.normalizeBaseKey(cleanUrl) !=
          MobileStore.normalizeBaseKey(_config.baseUrl);
      _connectionEpoch++;
      _homeRequestSeq++;
      _statsRequestSeq++;
      _loadingHome = false;
      _loadingStats = false;
      _homeError = null;
      _statsError = null;

      if (urlChanged ||
          cleanToken != _token ||
          _loadingNews ||
          _loadingMoreNews) {
        _resetNewsState();
      }
      if (urlChanged) {
        _homePayload = null;
        _statsByDate.clear();
        _statsGeneratedAtByDate.clear();
        _statsDate = todayYmd;
        _collections = await _store.selectCollections(cleanUrl);
        await _store.clearServerCaches();
      }

      // 3. Persist token (bound to baseUrl). If Keystore fails, force persistToken=false
      //    so next startup can never pair an old Keystore token with this URL.
      sealed = await _store.saveToken(
        cleanToken,
        baseUrl: cleanUrl,
        persistToken: persistToken,
      );
      final effectivePersist = persistToken && sealed;
      _config = MobileServerConfig(
        baseUrl: cleanUrl,
        persistToken: effectivePersist,
      );
      _token = cleanToken;
      _tokenSealed = sealed;
      await _store.saveConfig(_config);

      // 4. Populate fresh state and cache from the verified payload.
      _homePayload = payload;
      if (payload.date.isNotEmpty) {
        _statsByDate[payload.date] = payload.stats;
        _statsGeneratedAtByDate[payload.date] = payload.generatedAt;
      }
      final refreshedCollections = _collections.refreshSnapshots(
        payload.stories,
      );
      if (refreshedCollections != _collections) {
        _collections = refreshedCollections;
        await _store.saveCollections(_collections);
      }
      await _store.saveLastPayload(payload);
    } finally {
      _switching = false;
    }
    notifyListeners();

    final modeNote = !persistToken
        ? '（令牌仅保留在本次内存）'
        : sealed
        ? '（令牌已使用本机安全存储加密）'
        : '（安全存储不可用，已自动改为仅本次内存）';
    return (
      ok: true,
      message: '已连接并同步最新情报 $modeNote',
      sealedInKeystore: sealed,
    );
  }

  Future<List<String>> savedHosts() => _store.hosts();
  Future<String> savedCredential(String url) =>
      _store.loadToken(persistToken: true, expectedBaseUrl: url);
  Future<void> forgetHost(String url) => _store.forget(url);

  Future<void> clearToken() async {
    if (_tokenSealed) await _store.forget(_config.baseUrl);
    _store.clearMemoryToken();
    _connectionEpoch++;
    _homeRequestSeq++;
    _statsRequestSeq++;
    _token = '';
    _tokenSealed = false;
    _loadingHome = false;
    _loadingStats = false;
    _homeError = null;
    _statsError = null;
    _resetNewsState();
    _homePayload = null;
    _statsByDate.clear();
    _statsGeneratedAtByDate.clear();
    _collections = const StoryCollectionState();
    _config = const MobileServerConfig();
    await _store.clearServerCaches();
    await _store.saveConfig(_config);
    notifyListeners();
  }

  void _resetNewsState() {
    _newsRequestSeq++;
    _newsScope = NewsScope.keep;
    _newsQuery = '';
    _newsDate = '';
    _newsSource = '';
    _newsPriority = null;
    _newsItems = const [];
    _newsSources = const [];
    _newsTotal = 0;
    _newsHasMore = false;
    _newsLoaded = false;
    _loadingNews = false;
    _loadingMoreNews = false;
    _newsError = null;
    _newsDetailCache.clear();
  }

  /// Lazily loads the first page of `/v1/news` only when the user visits the News tab.
  Future<void> ensureNewsLoaded() async {
    if (!isConfigured || _newsLoaded || _loadingNews) return;
    await refreshNews();
  }

  Future<void> setNewsFilter({
    NewsScope? scope,
    String? q,
    String? date,
    String? source,
    NewsPriority? priority,
    bool clearPriority = false,
  }) async {
    final nextScope = scope ?? _newsScope;
    final nextQ = (q ?? _newsQuery).trim();
    final nextDate = (date ?? _newsDate).trim();
    final nextSource = (source ?? _newsSource).trim();
    final nextPriority = clearPriority ? null : (priority ?? _newsPriority);

    if (nextScope == NewsScope.all &&
        nextQ.isEmpty &&
        nextDate.isEmpty &&
        nextSource.isEmpty &&
        nextPriority == null) {
      _newsError = '检索全库时请先输入关键词或选择等级/日期/来源';
      notifyListeners();
      return;
    }

    final filterChanged =
        nextScope != _newsScope ||
        nextQ != _newsQuery ||
        nextDate != _newsDate ||
        nextSource != _newsSource ||
        nextPriority != _newsPriority;

    _newsScope = nextScope;
    _newsQuery = nextQ;
    _newsDate = nextDate;
    _newsSource = nextSource;
    _newsPriority = nextPriority;
    _newsError = null;
    if (filterChanged) {
      _newsItems = const [];
      _newsTotal = 0;
      _newsHasMore = false;
    }
    notifyListeners();
    await refreshNews();
  }

  Future<void> resetNewsFilter() async {
    final filterChanged =
        _newsScope != NewsScope.keep ||
        _newsQuery.isNotEmpty ||
        _newsDate.isNotEmpty ||
        _newsSource.isNotEmpty ||
        _newsPriority != null;
    _newsScope = NewsScope.keep;
    _newsQuery = '';
    _newsDate = '';
    _newsSource = '';
    _newsPriority = null;
    _newsError = null;
    if (filterChanged) {
      _newsItems = const [];
      _newsTotal = 0;
      _newsHasMore = false;
    }
    notifyListeners();
    await refreshNews();
  }

  Future<void> refreshNews() async {
    if (!isConfigured) {
      _newsError = null;
      notifyListeners();
      return;
    }
    if (_newsScope == NewsScope.all && !hasNewsFilter) {
      _newsError = '检索全库时请先输入关键词或选择等级/日期/来源';
      notifyListeners();
      return;
    }
    final epoch = _connectionEpoch;
    final seq = ++_newsRequestSeq;
    final url = _config.baseUrl;
    final tok = _token;
    final scope = _newsScope;
    final q = _newsQuery;
    final date = _newsDate;
    final source = _newsSource;
    final priority = _newsPriority;

    _loadingNews = true;
    _loadingMoreNews = false;
    _newsError = null;
    notifyListeners();

    try {
      final page = await _api.fetchNewsList(
        baseUrl: url,
        token: tok,
        scope: scope,
        q: q,
        date: date.isEmpty ? null : date,
        source: source,
        priority: priority,
        limit: newsPageSize,
        offset: 0,
      );
      if (epoch != _connectionEpoch || seq != _newsRequestSeq) return;
      _newsItems = page.items;
      if (page.sources.isNotEmpty || _newsSources.isEmpty) {
        _newsSources = page.sources;
      }
      _newsTotal = page.total;
      _newsHasMore = page.hasMore;
      _newsLoaded = true;
    } catch (e) {
      if (epoch != _connectionEpoch || seq != _newsRequestSeq) return;
      _newsError = e.toString();
    } finally {
      if (epoch == _connectionEpoch && seq == _newsRequestSeq) {
        _loadingNews = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMoreNews() async {
    if (!isConfigured || _loadingNews || _loadingMoreNews || !_newsHasMore) {
      return;
    }
    final epoch = _connectionEpoch;
    final seq = _newsRequestSeq;
    final url = _config.baseUrl;
    final tok = _token;
    final offset = _newsItems.length;

    _loadingMoreNews = true;
    _newsError = null;
    notifyListeners();

    try {
      final page = await _api.fetchNewsList(
        baseUrl: url,
        token: tok,
        scope: _newsScope,
        q: _newsQuery,
        date: _newsDate.isEmpty ? null : _newsDate,
        source: _newsSource,
        priority: _newsPriority,
        limit: newsPageSize,
        offset: offset,
      );
      if (epoch != _connectionEpoch || seq != _newsRequestSeq) return;
      final seen = {for (final it in _newsItems) it.id};
      final merged = List<MobileNewsListItem>.from(_newsItems);
      for (final it in page.items) {
        if (seen.add(it.id)) merged.add(it);
      }
      _newsItems = merged;
      _newsTotal = page.total;
      _newsHasMore = page.hasMore;
    } catch (e) {
      if (epoch != _connectionEpoch || seq != _newsRequestSeq) return;
      _newsError = e.toString();
    } finally {
      if (epoch == _connectionEpoch && seq == _newsRequestSeq) {
        _loadingMoreNews = false;
        notifyListeners();
      }
    }
  }

  Future<MobileNewsDetail> fetchNewsDetail(int groupId) async {
    if (!isConfigured) {
      throw const MobileApiException('尚未配置情报服务');
    }
    final cached = _newsDetailCache[groupId];
    if (cached != null) return cached;
    final epoch = _connectionEpoch;
    final detail = await _api.fetchNewsDetail(
      baseUrl: _config.baseUrl,
      token: _token,
      groupId: groupId,
    );
    if (epoch == _connectionEpoch) {
      _newsDetailCache[groupId] = detail;
    }
    return detail;
  }

  Future<MobileNewsDetail> fetchNewsBody(int groupId) async {
    if (!isConfigured) {
      throw const MobileApiException('尚未配置情报服务');
    }
    final epoch = _connectionEpoch;
    final detail = await _api.fetchNewsBody(
      baseUrl: _config.baseUrl,
      token: _token,
      groupId: groupId,
    );
    if (epoch == _connectionEpoch) {
      _newsDetailCache[groupId] = detail;
    }
    return detail;
  }

  Future<MobileNewsDetail> translateNews(int groupId) async {
    if (!isConfigured) {
      throw const MobileApiException('尚未配置情报服务');
    }
    final epoch = _connectionEpoch;
    final detail = await _api.translateNews(
      baseUrl: _config.baseUrl,
      token: _token,
      groupId: groupId,
    );
    if (epoch == _connectionEpoch) {
      _newsDetailCache[groupId] = detail;
    }
    return detail;
  }

  Future<void> changeBookmarks(List<MobileStory> stories, bool add) async {
    if (_switching) return;
    for (final s in stories) {
      if (_collections.isBookmarked(s.id) != add) {
        _collections = _collections.toggleBookmark(s);
      }
    }
    notifyListeners();
    await _store.saveCollections(_collections);
  }

  Future<void> toggleBookmark(MobileStory story) async {
    if (_switching) return;
    _collections = _collections.toggleBookmark(story);
    notifyListeners();
    await _store.saveCollections(_collections);
  }

  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async {
    if (!isConfigured) throw '请先连接主机';
    final base = config.baseUrl
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(RegExp(r'/v1/(mobile|news)$'), '');
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse('$base/v1/control/$action'))
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode(data);
      final response = await http.Response.fromStream(
        await client.send(req).timeout(const Duration(seconds: 16)),
      ).timeout(const Duration(seconds: 16));
      if (response.statusCode == 401) throw '连接已失效，请重新连接';
      final result =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (result['error'] != null) throw result['error'].toString();
      if (response.statusCode != 200) throw '请求失败';
      return result;
    } on String {
      rethrow;
    } catch (_) {
      throw '连接失败，请检查主机地址和服务状态';
    } finally {
      client.close();
    }
  }
}
