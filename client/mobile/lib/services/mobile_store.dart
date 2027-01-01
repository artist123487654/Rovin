import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/mobile_models.dart';

/// Persistence layer for YourRadar mobile intelligence.
/// - Server URL & persistence preference live in SharedPreferences (non-secret).
/// - Bearer token NEVER touches SharedPreferences: it uses Android Keystore
///   (`sealMobileToken` / `unsealMobileToken`) or stays strictly in memory.
/// - Bookmarks and offline payload cache live in SharedPreferences.
class MobileStore {
  MobileStore({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('yourradar/vault');

  static const _keyServerConfig = 'mobile_server_config_v1';
  static const _keyLastPayload = 'mobile_last_payload_v1';
  String _collectionScope = "";
  String get _keyCollections => "mobile_story_collections_v1@$_collectionScope";
  static const _legacyCollections = 'mobile_story_collections_v1';
  static const _statsCachePrefix = 'mobile_stats_cache_';
  static String _keyStatsCache(String date) => '$_statsCachePrefix${date}_v1';

  final MethodChannel _channel;
  String _memoryToken = '';
  String _memoryTokenBaseUrl = '';

  String get memoryToken => _memoryToken;

  void clearMemoryToken() {
    _memoryToken = '';
    _memoryTokenBaseUrl = '';
  }

  static String normalizeBaseKey(String rawUrl) {
    var s = rawUrl.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  Future<MobileServerConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyServerConfig);
    if (raw == null || raw.isEmpty) return const MobileServerConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MobileServerConfig.fromJson(decoded);
      }
    } catch (_) {}
    return const MobileServerConfig();
  }

  Future<void> saveConfig(MobileServerConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyServerConfig, jsonEncode(config.toJson()));
  }

  // Read older single-host vaults as a one-entry address book.
  Future<Map<String, String>> _vault() async {
    final raw = await _channel.invokeMethod<String>('unsealMobileToken');
    if (raw == null || raw.isEmpty) return {};
    final map = jsonDecode(raw) as Map<String, dynamic>;
    if (map['hosts'] is Map) return Map<String, String>.from(map['hosts']);
    return {normalizeBaseKey(map['baseUrl'] as String): map['token'] as String};
  }

  Future<List<String>> hosts() async {
    try {
      return (await _vault()).keys.toList();
    } catch (_) {
      return [];
    }
  }

  Future<String> loadToken({
    required bool persistToken,
    required String expectedBaseUrl,
  }) async {
    final key = normalizeBaseKey(expectedBaseUrl);
    if (key.isEmpty) return '';
    if (persistToken) {
      try {
        return (await _vault())[key] ?? '';
      } catch (_) {}
    }
    return key == _memoryTokenBaseUrl ? _memoryToken : '';
  }

  Future<void> forget(String url) async {
    final key = normalizeBaseKey(url);
    if (key == _memoryTokenBaseUrl) clearMemoryToken();
    final vault = await _vault()
      ..remove(key);
    await _channel.invokeMethod<void>(
      'sealMobileToken',
      vault.isEmpty ? null : jsonEncode({'hosts': vault}),
    );
  }

  Future<StoryCollectionState> selectCollections(
    String url, {
    bool migrate = false,
  }) async {
    _collectionScope = normalizeBaseKey(url);
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(_legacyCollections);
    if (migrate && legacy != null && _collectionScope.isNotEmpty) {
      if (!prefs.containsKey(_keyCollections)) {
        await prefs.setString(_keyCollections, legacy);
      }
      await prefs.remove(_legacyCollections);
    }
    return loadCollections();
  }

  Future<bool> saveToken(
    String token, {
    required String baseUrl,
    required bool persistToken,
  }) async {
    final clean = token.trim();
    final key = normalizeBaseKey(baseUrl);
    _memoryToken = clean;
    _memoryTokenBaseUrl = clean.isEmpty ? '' : key;
    // Direct hosts have no bearer credential. Keep their address in the same host list.
    if (!persistToken || key.isEmpty || (clean.isEmpty && !key.startsWith('tailscale://'))) return false;
    try {
      final vault = await _vault();
      vault[key] = clean;
      await _channel.invokeMethod<void>(
        'sealMobileToken',
        jsonEncode({'hosts': vault}),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static const _newsKey = 'mobile_keep_page_v1';

  Future<void> saveNews(String url, MobileNewsPage page) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _newsKey,
      jsonEncode({'host': normalizeBaseKey(url), 'page': page.toJson()}),
    );
  }

  Future<MobileNewsPage?> loadNews(String url) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_newsKey);
      if (raw == null) return null;
      final entry = jsonDecode(raw);
      if (entry['host'] != normalizeBaseKey(url)) return null;
      return MobileNewsPage.fromJson(entry['page']);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearServerCaches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLastPayload);
    await prefs.remove(_newsKey);
    final keys = prefs
        .getKeys()
        .where((k) => k.startsWith(_statsCachePrefix))
        .toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  }

  Future<MobilePayload?> loadLastPayload() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyLastPayload);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MobilePayload.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveLastPayload(MobilePayload payload) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastPayload, jsonEncode(payload.toJson()));
    if (payload.date.isNotEmpty) {
      await prefs.setString(
        _keyStatsCache(payload.date),
        jsonEncode(payload.stats.toJson()),
      );
    }
  }

  Future<MobileStats?> loadCachedStats(String date) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyStatsCache(date));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MobileStats.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveCachedStats(String date, MobileStats stats) async {
    if (date.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyStatsCache(date), jsonEncode(stats.toJson()));
  }

  Future<StoryCollectionState> loadCollections() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyCollections);
    if (raw == null || raw.isEmpty) return const StoryCollectionState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return StoryCollectionState.fromJson(decoded);
      }
    } catch (_) {}
    return const StoryCollectionState();
  }

  Future<void> saveCollections(StoryCollectionState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCollections, jsonEncode(state.toJson()));
  }
}
