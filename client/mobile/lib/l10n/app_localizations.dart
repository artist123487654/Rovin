import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mobile_models.dart';
import '../theme.dart';
import 'en.dart';

/// Persisted interface language preference.
/// Fresh installs follow the device. Explicit preferences survive an upgrade.
/// Adding a 3rd language requires:
/// 1. Adding its catalog file under `lib/l10n/<lang>.dart`
/// 2. Adding its enum value here and registering a [LanguageSpec] in [AppLocalizations.languages].
enum AppLanguage {
  zh('zh'),
  en('en'),
  system('system');

  const AppLanguage(this.key);
  final String key;

  static AppLanguage fromKey(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    if (norm == 'system' || norm == 'auto') return AppLanguage.system;
    final prefix = norm.split(RegExp(r'[-_]')).first;
    for (final lang in AppLanguage.values) {
      if (lang != AppLanguage.system && lang.key == prefix) {
        return lang;
      }
    }
    return AppLanguage.system;
  }
}

@immutable
class LanguageSpec {
  const LanguageSpec({
    required this.language,
    required this.locale,
    required this.nativeName,
    this.catalog,
  });

  final AppLanguage language;
  final Locale locale;
  final String nativeName;
  final Map<String, String>? catalog;
}

/// Extensible Flutter localization catalog inspired by RedPen mobile.
/// Chinese keys are the source/default and fallback for missing translations.
/// Only UI-owned text passes through here; news, chat messages, and ME.md data bypass it.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const String storageKey = 'interface_language';

  /// Single source of truth for all concrete languages supported by the app.
  /// Language picker options, supportedLocales, native labels, and catalogs all
  /// derive from this list.
  static const List<LanguageSpec> languages = [
    LanguageSpec(
      language: AppLanguage.zh,
      locale: Locale('zh'),
      nativeName: '简体中文',
    ),
    LanguageSpec(
      language: AppLanguage.en,
      locale: Locale('en'),
      nativeName: 'English',
      catalog: englishCatalog,
    ),
  ];

  static List<Locale> get supportedLocales => [
    for (final spec in languages) spec.locale,
  ];

  static LanguageSpec _specForCode(String code) {
    final norm = code.toLowerCase();
    for (final spec in languages) {
      if (spec.locale.languageCode == norm) return spec;
    }
    return languages.firstWhere((item) => item.language == AppLanguage.en);
  }

  static String nativeNameForLocale(Locale locale) =>
      _specForCode(locale.languageCode).nativeName;

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static Locale resolveLocale(
    AppLanguage preference, [
    Locale? platformLocale,
  ]) {
    if (preference == AppLanguage.system) {
      final sys = platformLocale ?? WidgetsBinding.instance.platformDispatcher.locale;
      return _specForCode(sys.languageCode).locale;
    }
    for (final spec in languages) {
      if (spec.language == preference) return spec.locale;
    }
    return _specForCode('en').locale;
  }

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      AppLocalizations(resolveLocale(AppLanguage.system));

  Map<String, String>? get _catalog =>
      _specForCode(locale.languageCode).catalog;

  String text(String key, [List<Object?> arguments = const []]) {
    final catalog = _catalog;
    var value = catalog != null ? (catalog[key] ?? key) : key;
    for (var i = 0; i < arguments.length; i++) {
      value = value.replaceAll('{$i}', '${arguments[i]}');
    }
    return value;
  }

  /// Catalog-driven pluralization.
  /// Any registered catalog can supply `<key>#one` and `<key>#other` (or `<key>`).
  /// When no catalog is active (default Chinese), [key] itself is formatted directly.
  String plural(String key, int count, [List<Object?> extraArgs = const []]) {
    final catalog = _catalog;
    String template = key;
    if (catalog != null) {
      if (count == 1 && catalog.containsKey('$key#one')) {
        template = catalog['$key#one']!;
      } else if (catalog.containsKey('$key#other')) {
        template = catalog['$key#other']!;
      } else if (catalog.containsKey(key)) {
        template = catalog[key]!;
      }
    }
    var value = template.replaceAll('{0}', '$count');
    for (var i = 0; i < extraArgs.length; i++) {
      value = value.replaceAll('{${i + 1}}', '${extraArgs[i]}');
    }
    return value;
  }

  /// Translates stable Chinese domain/network/platform error messages at display time
  /// without mutating protocol payloads or arbitrary user/server content.
  String message(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return value;
    final catalog = _catalog;
    if (catalog == null) return value;
    if (catalog.containsKey(trimmed)) return catalog[trimmed]!;

    if (trimmed.startsWith('连接失败：')) {
      return text('连接失败：{0}', [trimmed.substring('连接失败：'.length)]);
    }
    final redirectMissing = RegExp(r'^服务返回跳转但缺少目标地址（HTTP (\d+)）$')
        .firstMatch(trimmed);
    if (redirectMissing != null) {
      return text('error.redirect_missing', [redirectMissing[1]]);
    }
    final crossOrigin = RegExp(r'^已拦截跨站或不安全跳转（(.+)），防止令牌泄露$')
        .firstMatch(trimmed);
    if (crossOrigin != null) {
      return text('error.cross_origin_redirect', [crossOrigin[1]]);
    }
    final unsafeRedirect = RegExp(r'^已拦截不安全跳转：(.+)$').firstMatch(trimmed);
    if (unsafeRedirect != null) {
      return text('error.unsafe_redirect', [message(unsafeRedirect[1]!)]);
    }
    final tooManyRedirects = RegExp(r'^服务跳转次数过多（HTTP (\d+)）$')
        .firstMatch(trimmed);
    if (tooManyRedirects != null) {
      return text('error.too_many_redirects', [tooManyRedirects[1]]);
    }
    final unauthorized = RegExp(r'^访问令牌无效或未授权（HTTP (\d+)）$')
        .firstMatch(trimmed);
    if (unauthorized != null) {
      return text('error.unauthorized', [unauthorized[1]]);
    }
    final serviceError = RegExp(r'^情报服务返回异常（HTTP (\d+)）$').firstMatch(trimmed);
    if (serviceError != null) {
      return text('error.service_http', [serviceError[1]]);
    }
    final updateHttp = RegExp(r'^检查更新失败 \(HTTP (\d+)\)$').firstMatch(trimmed);
    if (updateHttp != null) {
      return text('error.update_http', [updateHttp[1]]);
    }
    if (trimmed.startsWith('已连接并同步最新情报')) {
      if (trimmed.contains('本次内存')) {
        return text('status.connected_memory');
      }
      if (trimmed.contains('本机安全存储加密')) {
        return text('status.connected_sealed');
      }
      return text('status.connected');
    }
    return value;
  }

  /// Only select a section if both supported headings are present.
  /// Older, single-language release notes are displayed verbatim.
  String releaseNotes(String body) {
    final parts = RegExp(r'^##[ \t]+(English|简体中文)[ \t]*\r?$', multiLine: true)
        .allMatches(body).toList();
    if (parts.length != 2 || parts.first[1] == parts.last[1]) return body.trim();
    final heading = locale.languageCode == 'zh' ? '简体中文' : 'English';
    if (parts.first[1] == heading) {
      return body.substring(parts.first.end, parts.last.start).trim();
    }
    return body.substring(parts.last.end).trim();
  }

  /// Localize only system-owned suffixes. Never translate arbitrary agent text.
  String systemReply(String raw, Object? activity) {
    final notes = activity is Map ? activity['systemNotes'] : null;
    if (notes is! List || notes.isEmpty) {
      // Older hosts returned these notices as a standalone reply.
      for (final legacy in _systemMessages.values) {
        if (raw == legacy) return text(legacy);
      }
      return raw;
    }
    var prefix = raw;
    final localized = <String>[];
    for (final note in notes.reversed) {
      if (note is! Map || note['text'] is! String) return raw;
      final suffix = note['text'] as String;
      if (suffix.isEmpty || !prefix.endsWith(suffix)) return raw;
      prefix = prefix.substring(0, prefix.length - suffix.length).trimRight();
      final key = _systemMessages[note['code']];
      localized.add(key == null ? suffix : text(key));
    }
    return [if (prefix.isNotEmpty) prefix, ...localized.reversed].join('\n');
  }

  static const _systemMessages = {
    'approval_timeout': '审批已超时，操作未执行。请重新发送请求并在两分钟内审批。',
    'approval_denied': '已拒绝本次操作。如需执行，请重新发送请求。',
    'approval_disabled': '命令审批已关闭。请选择「逐次询问」后重新发送请求。',
    'blocked': '本次需要额外授权的操作已拒绝。',
    'cancelled': '已停止',
    'interrupted': '任务因进程异常中断，未自动重放；请先核实已执行副作用后再决定是否重试。',
    'no_findings': '本轮没有新发现。',
    'tool_failure': '工具执行失败，自动唤醒未返回最终答复。',
    'no_reply': '自动唤醒未返回最终答复。',
    'harness_incomplete': 'Harness 未完成请求，检查 Node 24 和原生 CLI。',
  };

  String _formatIntlDate(
    DateTime dt,
    DateFormat Function(String localeTag) build,
    String fallback,
  ) {
    final tag = locale.toLanguageTag();
    try {
      return build(tag).format(dt);
    } catch (_) {
      try {
        return build('en').format(dt);
      } catch (_) {
        return fallback;
      }
    }
  }

  /// Localized short masthead date for YYYY-MM-DD (e.g. `12月27日   星期日` / `Sun, Dec 27`).
  String shortDate(String ymd) {
    final dt = parseYmd(ymd);
    if (dt == null) return ymd;
    if (locale.languageCode == 'zh') {
      return '${dt.month}月${dt.day}日   星期${'一二三四五六日'[dt.weekday - 1]}';
    }
    return _formatIntlDate(dt, DateFormat.MMMEd, ymd);
  }

  /// Article timestamps follow the device. Edition dates stay in UTC+8.
  String relativeIso(String iso, {DateTime? now}) {
    final parsed = DateTime.tryParse(iso.trim());
    if (parsed == null) return '';
    final ref = (now ?? DateTime.now()).toUtc();
    final target = parsed.toUtc();
    final diff = ref.difference(target);
    if (diff.isNegative || diff.inMinutes < 1) return text('刚刚');
    if (diff.inMinutes < 60) return plural('{0} 分钟前', diff.inMinutes);
    if (diff.inHours < 24) return plural('{0} 小时前', diff.inHours);
    if (diff.inDays == 1) return text('昨天');
    if (diff.inDays < 7) return plural('{0} 天前', diff.inDays);
    final local = target.toLocal();
    if (locale.languageCode == 'zh') return '${local.month}/${local.day}';
    return _formatIntlDate(local, DateFormat.MMMd, '${local.month}/${local.day}');
  }

  /// Device-local datetime (`2026-12-27 09:30` / `Dec 27, 2026, 09:30`).
  String articleDateTime(String iso) {
    final parsed = DateTime.tryParse(iso.trim());
    if (parsed == null) return iso.trim();
    final local = parsed.toLocal();
    final mm = local.month.toString().padLeft(2, '0');
    final dd = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mi = local.minute.toString().padLeft(2, '0');
    final isoFmt = '${local.year}-$mm-$dd $hh:$mi';
    if (locale.languageCode == 'zh') return isoFmt;
    final dayPart = _formatIntlDate(local, DateFormat.yMMMd, '${local.year}-$mm-$dd');
    return '$dayPart, $hh:$mi';
  }

  /// Localized release date for update sheet.
  String releaseDate(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final isoFmt = '${local.year}-$m-$d';
    if (locale.languageCode == 'zh') return isoFmt;
    return _formatIntlDate(local, DateFormat.yMMMd, isoFmt);
  }

  static const List<String> _navZh = ['重点', '初筛', '机会', '对话', '设置'];
  static const List<String> _navKeys = [
    'nav.highlights',
    'nav.news',
    'nav.opportunities',
    'nav.chat',
    'nav.settings',
  ];

  String navLabel(int index) {
    final catalog = _catalog;
    if (catalog == null) return _navZh[index];
    return catalog[_navKeys[index]] ?? _navZh[index];
  }

  String newsScopeLabel(NewsScope scope) => switch (scope) {
    NewsScope.keep => text('初筛'),
    NewsScope.selected => text('精选'),
    NewsScope.all => text('全库'),
  };

  String newsPriorityLabel(NewsPriority priority) => switch (priority) {
    NewsPriority.urgent => text('紧急'),
    NewsPriority.high => text('重要'),
    NewsPriority.normal => text('普通'),
  };

  String opportunityKindLabel(String kind) =>
      switch (kind.trim().toLowerCase()) {
        'opportunity' || '机会' => text('机会'),
        'risk' || '风险' => text('风险'),
        'challenge' || '挑战' => text('挑战'),
        'watch' || 'watchlist' || '观察' => text('观察'),
        _ => kind.trim(),
      };

  String opportunityStatusLabel(String rawStatus) {
    final s = rawStatus.trim();
    if (s.isEmpty) return text('观察中');
    final normalized = switch (s.toLowerCase()) {
      'new' => '新发现',
      'tracking' || 'track' => '追踪中',
      'open' || 'active' => '跟踪中',
      'watching' || 'watch' => '观察中',
      'verifying' || 'pending' => '待验证',
      'verified' || 'confirmed' => '已验证',
      'archived' || 'archive' => '已归档',
      'closed' || 'resolved' || 'done' => '已结束',
      'rejected' || 'invalidated' => '已证伪',
      'dismissed' || 'dropped' => '已放弃',
      'expired' => '已过期',
      _ => s,
    };
    return text(normalized);
  }

  String primarySourceLabel(MobileStory story) {
    if (story.sources.isEmpty) return story.category;
    final first = story.sources.first.name.isNotEmpty
        ? story.sources.first.name
        : story.category;
    if (story.sources.length <= 1) return first;
    return plural('{1} 等 {0} 源', story.sources.length, [first]);
  }

  String newsSourceLabel(MobileNewsListItem item) {
    final base = item.sourceName.isNotEmpty ? item.sourceName : item.category;
    if (base.isEmpty) return '';
    if (item.sourceCount > 1) {
      return plural('{1} 等 {0} 源', item.sourceCount, [base]);
    }
    return base;
  }

  String providerName(String id, String zhName) {
    final catalog = _catalog;
    if (catalog == null) return zhName;
    return catalog['provider.$id'] ?? zhName;
  }

  String engineLabel(String id) {
    const defaults = {
      'opencode': 'OpenCode',
      'codex': 'Codex',
      'antigravity': 'Antigravity',
      'claude': 'Claude Code',
      'cursor': 'Cursor',
      'api': 'API 密钥 · OpenCode',
    };
    final catalog = _catalog;
    if (catalog != null && catalog.containsKey('engine.$id')) {
      return catalog['engine.$id']!;
    }
    return defaults[id] ?? id;
  }

  String themeModeLabel(AppThemeMode mode) => text(mode.label);

  String languageOptionLabel(AppLanguage lang) {
    if (lang == AppLanguage.system) return text('跟随系统');
    for (final spec in languages) {
      if (spec.language == lang) return spec.nativeName;
    }
    return languages.first.nativeName;
  }
}

AppLocalizations l10n(BuildContext context) => AppLocalizations.of(context);

String tr(
  BuildContext context,
  String key, [
  List<Object?> arguments = const [],
]) => AppLocalizations.of(context).text(key, arguments);

String uiMessage(BuildContext context, String value) =>
    AppLocalizations.of(context).message(value);

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => AppLocalizations.supportedLocales.any(
    (item) => item.languageCode == locale.languageCode,
  );

  @override
  Future<AppLocalizations> load(Locale locale) async {
    try {
      await initializeDateFormatting(locale.toLanguageTag());
    } catch (_) {}
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
