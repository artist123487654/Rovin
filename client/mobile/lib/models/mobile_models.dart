import 'package:flutter/foundation.dart';

/// Beijing time (UTC+8) date helpers matching `/v1/mobile?date=YYYY-MM-DD`.
DateTime beijingNow([DateTime? now]) {
  final utc = (now ?? DateTime.now()).toUtc();
  return utc.add(const Duration(hours: 8));
}

String formatYmd(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String beijingTodayYmd([DateTime? now]) => formatYmd(beijingNow(now));

DateTime? parseYmd(String value) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final dt = DateTime.utc(y, mo, d);
  if (dt.year != y || dt.month != mo || dt.day != d) return null;
  return dt;
}

String formatRelativeIso(String iso, {DateTime? now}) {
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return '';
  final ref = (now ?? DateTime.now()).toUtc();
  final target = parsed.toUtc();
  final diff = ref.difference(target);
  if (diff.isNegative) return '刚刚';
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays == 1) return '昨天';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  final bj = target.add(const Duration(hours: 8));
  return '${bj.month}/${bj.day}';
}

String formatBeijingDateTime(String iso) {
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso.trim();
  final bj = parsed.toUtc().add(const Duration(hours: 8));
  final mm = bj.month.toString().padLeft(2, '0');
  final dd = bj.day.toString().padLeft(2, '0');
  final hh = bj.hour.toString().padLeft(2, '0');
  final mi = bj.minute.toString().padLeft(2, '0');
  return '${bj.year}-$mm-$dd $hh:$mi';
}

String formatIntComma(int value) {
  final neg = value < 0;
  final s = value.abs().toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  return neg ? '-$s' : s;
}

int _readInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}

String _readString(Object? raw) => raw == null ? '' : raw.toString();

@immutable
class MobileStorySource {
  const MobileStorySource({
    required this.name,
    required this.title,
    required this.url,
  });

  final String name;
  final String title;
  final String url;

  Map<String, dynamic> toJson() => {'name': name, 'title': title, 'url': url};

  factory MobileStorySource.fromJson(Map<String, dynamic> json) =>
      MobileStorySource(
        name: _readString(json['name']).trim(),
        title: _readString(json['title']).trim(),
        url: _readString(json['url']).trim(),
      );
}

@immutable
class MobileStory {
  const MobileStory({
    required this.id,
    required this.title,
    required this.summary,
    required this.why,
    required this.category,
    required this.updatedAt,
    required this.sources,
  });

  final int id;
  final String title;
  final String summary;
  final String why;
  final String category;
  final String updatedAt;
  final List<MobileStorySource> sources;

  DateTime? get updatedAtDate => DateTime.tryParse(updatedAt);

  String get primarySourceLabel {
    if (sources.isEmpty) return category;
    final first = sources.first.name.isNotEmpty ? sources.first.name : category;
    if (sources.length <= 1) return first;
    return '$first 等 ${sources.length} 源';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'summary': summary,
    'why': why,
    'category': category,
    'updated_at': updatedAt,
    'sources': sources.map((e) => e.toJson()).toList(),
  };

  factory MobileStory.fromJson(Map<String, dynamic> json) => MobileStory(
    id: _readInt(json['id']),
    title: _readString(json['title']).trim(),
    summary: _readString(json['summary']).trim(),
    why: _readString(json['why']).trim(),
    category: _readString(json['category']).trim(),
    updatedAt: _readString(json['updated_at']).trim(),
    sources: (json['sources'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MobileStorySource.fromJson)
        .toList(),
  );
}

@immutable
class MobileOpportunity {
  const MobileOpportunity({
    required this.id,
    required this.title,
    required this.kind,
    required this.status,
    required this.thesis,
    required this.counter,
    required this.verify,
    required this.url,
    required this.updatedAt,
    required this.storyIds,
  });

  final String id;
  final String title;
  final String kind;
  final String status;
  final String thesis;
  final String counter;
  final String verify;
  final String url;
  final String updatedAt;
  final List<int> storyIds;

  DateTime? get updatedAtDate => DateTime.tryParse(updatedAt);

  static const Set<String> _archivedStatuses = {
    'archived',
    'archive',
    'closed',
    'close',
    'done',
    'dismissed',
    'dropped',
    'expired',
    'rejected',
    'invalidated',
    'cancelled',
    'canceled',
    'resolved',
    'passed',
    '已归档',
    '归档',
    '已关闭',
    '关闭',
    '已结束',
    '结束',
    '已否决',
    '否决',
    '已失效',
    '失效',
    '已放弃',
    '放弃',
    '已忽略',
    '忽略',
  };

  bool get isArchived =>
      _archivedStatuses.contains(status.trim().toLowerCase());

  String get statusLabel {
    final s = status.trim();
    if (s.isEmpty) return '观察中';
    return switch (s.toLowerCase()) {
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
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind,
    'status': status,
    'thesis': thesis,
    'counter': counter,
    'verify': verify,
    'url': url,
    'updated_at': updatedAt,
    'story_ids': storyIds,
  };

  factory MobileOpportunity.fromJson(Map<String, dynamic> json) =>
      MobileOpportunity(
        id: _readString(json['id']).trim(),
        title: _readString(json['title']).trim(),
        kind: _readString(json['kind']).trim(),
        status: _readString(json['status']).trim(),
        thesis: _readString(json['thesis']).trim(),
        counter: _readString(json['counter']).trim(),
        verify: _readString(json['verify']).trim(),
        url: _readString(json['url']).trim(),
        updatedAt: _readString(json['updated_at']).trim(),
        storyIds: (json['story_ids'] as List? ?? const [])
            .map(_readInt)
            .where((e) => e != 0)
            .toList(),
      );
}

@immutable
class MobileSourceStat {
  const MobileSourceStat({
    required this.id,
    required this.name,
    required this.fetched,
    required this.kept,
    required this.selected,
    required this.pending,
    this.lastFetch = '',
    this.errors = 0,
    int? selectedKept,
  }) : selectedKept = selectedKept ?? (selected < kept ? selected : kept);

  final int errors;
  final String lastFetch;
  final String id;
  final String name;
  final int fetched;
  final int kept;
  final int selected;
  final int selectedKept;
  final int pending;

  double get selectionRate => fetched > 0 ? selected / fetched : 0.0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'last_fetch_at': lastFetch,
    'consecutive_errors': errors,
    'name': name,
    'fetched': fetched,
    'kept': kept,
    'selected': selected,
    'selected_kept': selectedKept,
    'pending': pending,
  };

  factory MobileSourceStat.fromJson(Map<String, dynamic> json) {
    final kept = _readInt(json['kept']);
    final selected = _readInt(json['selected']);
    final selectedKept = json.containsKey('selected_kept')
        ? _readInt(json['selected_kept'])
        : (selected < kept ? selected : kept);
    return MobileSourceStat(
      id: _readString(json['id']).trim(),
      errors: _readInt(json['consecutive_errors']),
      lastFetch: _readString(json['last_fetch_at']),
      name: _readString(json['name']).trim(),
      fetched: _readInt(json['fetched']),
      kept: kept,
      selected: selected,
      selectedKept: selectedKept,
      pending: _readInt(json['pending']),
    );
  }
}

@immutable
class MobileStats {
  const MobileStats({
    required this.fetched,
    required this.kept,
    required this.selected,
    required this.pending,
    required this.promptTokens,
    required this.completionTokens,
    required this.cachedTokens,
    this.scannedGroups,
    required this.batchesOk,
    required this.batchesFailed,
    required this.sources,
    int? selectedKept,
    this.fetchedGroups,
    this.keptGroups,
    this.selectedGroups,
    this.selectedKeptGroups,
    this.pendingGroups,
    this.research = const {},
    this.monthToDate = const {},
  }) : selectedKept = selectedKept ?? (selected < kept ? selected : kept);

  static const empty = MobileStats(
    fetched: 0,
    kept: 0,
    selected: 0,
    selectedKept: 0,
    pending: 0,
    promptTokens: 0,
    completionTokens: 0,
    cachedTokens: 0,
    batchesOk: 0,
    batchesFailed: 0,
    sources: [],
  );

  final int fetched;
  final int kept;
  final int selected;
  final int selectedKept;
  final int pending;
  final int? fetchedGroups;
  final int? keptGroups;
  final int? selectedGroups;
  final int? selectedKeptGroups;
  final int? pendingGroups;
  final Map<String, dynamic> research;
  final Map<String, dynamic> monthToDate;
  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int? scannedGroups;
  final int batchesOk;
  final int batchesFailed;
  final List<MobileSourceStat> sources;

  int get displayFetched => fetchedGroups ?? fetched;
  int get displayKept => keptGroups ?? kept;
  int get displaySelected => selectedGroups ?? selected;
  int get displaySelectedKept =>
      selectedKeptGroups ??
      (displaySelected < displayKept ? displaySelected : displayKept);
  int get displayPending => pendingGroups ?? pending;

  Map<String, dynamic> toJson() => {
    'fetched': fetched,
    'kept': kept,
    'selected': selected,
    'selected_kept': selectedKept,
    'pending': pending,
    if (fetchedGroups != null) 'fetched_groups': fetchedGroups,
    if (keptGroups != null) 'kept_groups': keptGroups,
    if (selectedGroups != null) 'selected_groups': selectedGroups,
    if (selectedKeptGroups != null) 'selected_kept_groups': selectedKeptGroups,
    if (pendingGroups != null) 'pending_groups': pendingGroups,
    'research': research,
    'month_to_date': monthToDate,
    'prompt_tokens': promptTokens,
    'completion_tokens': completionTokens,
    'cached_tokens': cachedTokens,
    'scanned_groups': scannedGroups,
    'batches_ok': batchesOk,
    'batches_failed': batchesFailed,
    'sources': sources.map((e) => e.toJson()).toList(),
  };

  factory MobileStats.fromJson(Map<String, dynamic> json) {
    final kept = _readInt(json['kept']);
    final selected = _readInt(json['selected']);
    final selectedKept = json.containsKey('selected_kept')
        ? _readInt(json['selected_kept'])
        : (selected < kept ? selected : kept);
    return MobileStats(
      fetched: _readInt(json['fetched']),
      kept: kept,
      selected: selected,
      selectedKept: selectedKept,
      pending: _readInt(json['pending']),
      fetchedGroups: json.containsKey('fetched_groups')
          ? _readInt(json['fetched_groups'])
          : null,
      keptGroups: json.containsKey('kept_groups')
          ? _readInt(json['kept_groups'])
          : null,
      selectedGroups: json.containsKey('selected_groups')
          ? _readInt(json['selected_groups'])
          : null,
      selectedKeptGroups: json.containsKey('selected_kept_groups')
          ? _readInt(json['selected_kept_groups'])
          : null,
      pendingGroups: json.containsKey('pending_groups')
          ? _readInt(json['pending_groups'])
          : null,
      research: json['research'] is Map<String, dynamic>
          ? json['research']
          : const {},
      monthToDate: json['month_to_date'] is Map<String, dynamic>
          ? json['month_to_date']
          : const {},
      promptTokens: _readInt(json['prompt_tokens']),
      completionTokens: _readInt(json['completion_tokens']),
      cachedTokens: _readInt(json['cached_tokens']),
      scannedGroups: (json['scanned_groups'] as num?)?.toInt(),
      batchesOk: _readInt(json['batches_ok']),
      batchesFailed: _readInt(json['batches_failed']),
      sources: (json['sources'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MobileSourceStat.fromJson)
          .toList(),
    );
  }
}

@immutable
class MobilePayload {
  const MobilePayload({
    required this.date,
    required this.generatedAt,
    required this.brief,
    required this.stories,
    required this.opportunities,
    required this.stats,
  });

  final String date;
  final String generatedAt;
  final String brief;
  final List<MobileStory> stories;
  final List<MobileOpportunity> opportunities;
  final MobileStats stats;

  DateTime? get generatedAtDate => DateTime.tryParse(generatedAt);

  List<MobileOpportunity> get activeOpportunities {
    final list = opportunities.where((o) => !o.isArchived).toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  List<MobileOpportunity> get archivedOpportunities {
    final list = opportunities.where((o) => o.isArchived).toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    'generated_at': generatedAt,
    'brief': brief,
    'stories': stories.map((e) => e.toJson()).toList(),
    'opportunities': opportunities.map((e) => e.toJson()).toList(),
    'stats': stats.toJson(),
  };

  factory MobilePayload.fromJson(Map<String, dynamic> json) {
    final rawStats = json['stats'];
    return MobilePayload(
      date: _readString(json['date']).trim(),
      generatedAt: _readString(json['generated_at']).trim(),
      brief: _readString(json['brief']).trim(),
      stories: (json['stories'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MobileStory.fromJson)
          .toList(),
      opportunities: (json['opportunities'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MobileOpportunity.fromJson)
          .toList(),
      stats: rawStats is Map<String, dynamic>
          ? MobileStats.fromJson(rawStats)
          : MobileStats.empty,
    );
  }
}

@immutable
class MobileServerConfig {
  const MobileServerConfig({this.baseUrl = '', this.persistToken = true});

  final String baseUrl;
  final bool persistToken;

  MobileServerConfig copyWith({String? baseUrl, bool? persistToken}) =>
      MobileServerConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        persistToken: persistToken ?? this.persistToken,
      );

  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'persistToken': persistToken,
  };

  factory MobileServerConfig.fromJson(Map<String, dynamic> json) =>
      MobileServerConfig(
        baseUrl: _readString(json['baseUrl']).trim(),
        persistToken: json['persistToken'] != false,
      );
}

@immutable
class StoryCollectionState {
  const StoryCollectionState({
    this.bookmarkedIds = const {},
    this.snapshots = const {},
  });

  final Set<int> bookmarkedIds;
  final Map<int, MobileStory> snapshots;

  bool isBookmarked(int storyId) => bookmarkedIds.contains(storyId);

  StoryCollectionState toggleBookmark(MobileStory story) {
    final nextIds = Set<int>.from(bookmarkedIds);
    final nextSnapshots = Map<int, MobileStory>.from(snapshots);
    if (nextIds.contains(story.id)) {
      nextIds.remove(story.id);
      nextSnapshots.remove(story.id);
    } else {
      nextIds.add(story.id);
      nextSnapshots[story.id] = story;
    }
    return StoryCollectionState(
      bookmarkedIds: nextIds,
      snapshots: nextSnapshots,
    );
  }

  StoryCollectionState refreshSnapshots(Iterable<MobileStory> liveStories) {
    if (bookmarkedIds.isEmpty) return this;
    var changed = false;
    final next = Map<int, MobileStory>.from(snapshots);
    for (final s in liveStories) {
      if (bookmarkedIds.contains(s.id)) {
        next[s.id] = s;
        changed = true;
      }
    }
    if (!changed) return this;
    return StoryCollectionState(bookmarkedIds: bookmarkedIds, snapshots: next);
  }

  Map<String, dynamic> toJson() => {
    'bookmarkedIds': bookmarkedIds.toList()..sort(),
    'snapshots': [
      for (final entry in snapshots.entries)
        if (bookmarkedIds.contains(entry.key)) entry.value.toJson(),
    ],
  };

  factory StoryCollectionState.fromJson(Map<String, dynamic> json) {
    final bookmarked = (json['bookmarkedIds'] as List? ?? const [])
        .map(_readInt)
        .where((e) => e != 0)
        .toSet();
    final snaps = <int, MobileStory>{};
    for (final item in (json['snapshots'] as List? ?? const [])) {
      if (item is Map<String, dynamic>) {
        final s = MobileStory.fromJson(item);
        if (s.id != 0) snaps[s.id] = s;
      }
    }
    return StoryCollectionState(bookmarkedIds: bookmarked, snapshots: snaps);
  }
}

enum NewsScope {
  keep('keep', '初筛'),
  selected('selected', '精选'),
  all('all', '全库');

  const NewsScope(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static NewsScope fromApi(String? raw) => NewsScope.values.firstWhere(
    (s) => s.apiValue == (raw ?? '').trim().toLowerCase(),
    orElse: () => NewsScope.keep,
  );
}

enum NewsPriority {
  urgent('urgent', '紧急'),
  high('high', '重要'),
  normal('normal', '普通');

  const NewsPriority(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static NewsPriority? tryParse(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final p in NewsPriority.values) {
      if (p.apiValue == norm) return p;
    }
    return null;
  }
}

@immutable
class MobileNewsSourceOption {
  const MobileNewsSourceOption({required this.id, required this.name});

  final String id;
  final String name;

  factory MobileNewsSourceOption.fromJson(Map<String, dynamic> json) =>
      MobileNewsSourceOption(
        id: _readString(json['id']).trim(),
        name: _readString(json['name']).trim(),
      );
}

/// Old hosts do not advertise a content language. Prefer the original title
/// on English devices in that case.
mixin NewsTitles {
  String get title;
  String get titleZh;
  String get titleEn;
  String get contentLanguage;

  String headline(String deviceLanguage) {
    final translated = switch (contentLanguage.isEmpty ? deviceLanguage : contentLanguage) {
      'en' => titleEn,
      'zh' => titleZh,
      _ => '',
    };
    return translated.trim().isEmpty ? title : translated.trim();
  }
}

@immutable
class MobileNewsListItem with NewsTitles {
  const MobileNewsListItem({
    required this.id,
    required this.title,
    required this.titleZh,
    this.titleEn = '',
    this.contentLanguage = '',
    required this.sourceId,
    required this.sourceName,
    required this.sourceCount,
    required this.category,
    required this.publishedAt,
    required this.selected,
    this.summary = '',
    this.priority,
  });

  final int id;
  @override
  final String title;
  @override
  final String titleZh;
  @override
  final String titleEn;
  @override
  final String contentLanguage;
  final String sourceId;
  final String sourceName;
  final int sourceCount;
  final String category;
  final String publishedAt;
  final bool selected;
  final String summary;
  final NewsPriority? priority;

  String get sourceLabel {
    final base = sourceName.isNotEmpty ? sourceName : category;
    if (base.isEmpty) return '';
    if (sourceCount > 1) return '$base 等 $sourceCount 源';
    return base;
  }

  factory MobileNewsListItem.fromJson(Map<String, dynamic> json) =>
      MobileNewsListItem(
        id: _readInt(json['id']),
        title: _readString(json['title']).trim(),
        titleZh: _readString(json['title_zh']).trim(),
        titleEn: _readString(json['title_en']).trim(),
        contentLanguage: _readString(json['content_language']).trim(),
        sourceId: _readString(json['source_id']).trim(),
        sourceName: _readString(json['source_name']).trim(),
        sourceCount: _readInt(json['source_count']),
        category: _readString(json['category']).trim(),
        publishedAt: _readString(json['published_at']).trim(),
        selected: json['selected'] == true,
        summary: _readString(json['summary']).trim(),
        priority: NewsPriority.tryParse(_readString(json['priority'])),
      );
}

@immutable
class MobileNewsPage {
  const MobileNewsPage({
    required this.scope,
    required this.q,
    required this.date,
    required this.source,
    this.priority,
    required this.total,
    required this.limit,
    required this.offset,
    required this.hasMore,
    required this.items,
    required this.sources,
  });

  final NewsScope scope;
  final String q;
  final String date;
  final String source;
  final NewsPriority? priority;
  final int total;
  final int limit;
  final int offset;
  final bool hasMore;
  final List<MobileNewsListItem> items;
  final List<MobileNewsSourceOption> sources;

  Map<String, dynamic> toJson() => {
    'scope': scope.apiValue,
    'q': q,
    'date': date,
    'source': source,
    'priority': priority?.apiValue,
    'total': total,
    'limit': limit,
    'offset': offset,
    'has_more': hasMore,
    'sources': [
      for (final s in sources) {'id': s.id, 'name': s.name},
    ],
    'items': [
      for (final i in items)
        {
          'id': i.id,
          'title': i.title,
          'title_zh': i.titleZh,
          'title_en': i.titleEn,
          'content_language': i.contentLanguage,
          'summary': i.summary,
          'source_id': i.sourceId,
          'source_name': i.sourceName,
          'source_count': i.sourceCount,
          'category': i.category,
          'published_at': i.publishedAt,
          'selected': i.selected,
          'priority': i.priority?.apiValue,
        },
    ],
  };

  factory MobileNewsPage.fromJson(Map<String, dynamic> json) => MobileNewsPage(
    scope: NewsScope.fromApi(_readString(json['scope'])),
    q: _readString(json['q']).trim(),
    date: _readString(json['date']).trim(),
    source: _readString(json['source']).trim(),
    priority: NewsPriority.tryParse(_readString(json['priority'])),
    total: _readInt(json['total']),
    limit: _readInt(json['limit']),
    offset: _readInt(json['offset']),
    hasMore: json['has_more'] == true,
    items: (json['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MobileNewsListItem.fromJson)
        .toList(),
    sources: (json['sources'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(MobileNewsSourceOption.fromJson)
        .where((s) => s.id.isNotEmpty)
        .toList(),
  );
}

@immutable
class MobileNewsDetailSource {
  const MobileNewsDetailSource({
    required this.sourceId,
    required this.name,
    required this.title,
    required this.url,
    required this.publishedAt,
    required this.summary,
    required this.content,
  });

  final String sourceId;
  final String name;
  final String title;
  final String url;
  final String publishedAt;
  final String summary;
  final String content;

  factory MobileNewsDetailSource.fromJson(Map<String, dynamic> json) =>
      MobileNewsDetailSource(
        sourceId: _readString(json['source_id']).trim(),
        name: _readString(json['name']).trim(),
        title: _readString(json['title']).trim(),
        url: _readString(json['url']).trim(),
        publishedAt: _readString(json['published_at']).trim(),
        summary: _readString(json['summary']).trim(),
        content: _readString(json['content']).trim(),
      );
}

@immutable
class MobileNewsDetail with NewsTitles {
  const MobileNewsDetail({
    required this.id,
    required this.title,
    required this.titleZh,
    this.titleEn = '',
    this.contentLanguage = '',
    required this.category,
    required this.publishedAt,
    required this.firstSeenAt,
    required this.sourceId,
    required this.sourceName,
    required this.url,
    required this.summary,
    required this.content,
    this.contentZh = '',
    this.contentEn = '',
    required this.selected,
    required this.selectedWhy,
    this.priority,
    required this.sources,
  });

  final int id;
  @override
  final String title;
  @override
  final String titleZh;
  @override
  final String titleEn;
  @override
  final String contentLanguage;
  final String category;
  final String publishedAt;
  final String firstSeenAt;
  final String sourceId;
  final String sourceName;
  final String url;
  final String summary;
  final String content;
  final String contentZh;
  final String contentEn;
  final bool selected;
  final String selectedWhy;
  final NewsPriority? priority;
  final List<MobileNewsDetailSource> sources;

  String translationFor(String target) => switch (target) {
    'en' => contentEn,
    'zh' => contentZh,
    _ => '',
  };

  factory MobileNewsDetail.fromJson(Map<String, dynamic> json) =>
      MobileNewsDetail(
        id: _readInt(json['id']),
        title: _readString(json['title']).trim(),
        titleZh: _readString(json['title_zh']).trim(),
        titleEn: _readString(json['title_en']).trim(),
        contentLanguage: _readString(json['content_language']).trim(),
        category: _readString(json['category']).trim(),
        publishedAt: _readString(json['published_at']).trim(),
        firstSeenAt: _readString(json['first_seen_at']).trim(),
        sourceId: _readString(json['source_id']).trim(),
        sourceName: _readString(json['source_name']).trim(),
        url: _readString(json['url']).trim(),
        summary: _readString(json['summary']).trim(),
        content: _readString(json['content']).trim(),
        contentZh: _readString(json['content_zh']).trim(),
        contentEn: _readString(json['content_en']).trim(),
        selected: json['selected'] == true,
        selectedWhy: _readString(json['selected_why']).trim(),
        priority: NewsPriority.tryParse(_readString(json['priority'])),
        sources: (json['sources'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MobileNewsDetailSource.fromJson)
            .toList(),
      );
}

String formatCompactTokens(int value) {
  final n = value < 0 ? 0 : value;
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(2)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
  return '$n';
}

String formatElapsedMs(int ms, {bool english = false}) {
  if (ms <= 0) return english ? '0s' : '0秒';
  if (ms < 1000) {
    final sec = (ms / 1000).toStringAsFixed(1);
    return english ? '${sec}s' : '$sec秒';
  }
  final totalSec = ms / 1000.0;
  if (totalSec < 60) {
    final sec = totalSec < 10
        ? totalSec.toStringAsFixed(1)
        : totalSec.round().toString();
    return english ? '${sec}s' : '$sec秒';
  }
  final wholeSec = totalSec.round();
  final mins = wholeSec ~/ 60;
  final secs = wholeSec % 60;
  if (mins < 60) {
    if (secs == 0) return english ? '${mins}m' : '$mins分';
    return english ? '${mins}m ${secs}s' : '$mins分$secs秒';
  }
  final hours = mins ~/ 60;
  final remMins = mins % 60;
  return english ? '${hours}h ${remMins}m' : '$hours小时$remMins分';
}

String formatTurnStartedTime(int epochMs, {DateTime? now}) {
  if (epochMs <= 0) return '';
  final bj = DateTime.fromMillisecondsSinceEpoch(
    epochMs,
    isUtc: true,
  ).add(const Duration(hours: 8));
  final ref = beijingNow(now);
  final hh = bj.hour.toString().padLeft(2, '0');
  final mi = bj.minute.toString().padLeft(2, '0');
  if (bj.year == ref.year && bj.month == ref.month && bj.day == ref.day) {
    return '$hh:$mi';
  }
  final mm = bj.month.toString().padLeft(2, '0');
  final dd = bj.day.toString().padLeft(2, '0');
  if (bj.year == ref.year) {
    return '$mm-$dd $hh:$mi';
  }
  return '${bj.year}-$mm-$dd $hh:$mi';
}

@immutable
class ChatThreadEntry {
  const ChatThreadEntry({
    required this.thread,
    required this.title,
    this.named = false,
    this.deletedAt,
  });

  final String thread;
  final String title;
  final bool named;
  final double? deletedAt;

  String displayLabel({
    required String mainId,
    required String mainLabel,
    required String newLabel,
  }) {
    if (thread == mainId && !named && mainId == 'main') return mainLabel;
    if (named && title.trim().isNotEmpty) return title.trim();
    final cleaned = title
        .replaceFirst(RegExp(r'^\[(?:新闻 #|机会 |News #|Opportunity #?)\d+ · '), '')
        .split(RegExp(r'，可用 radar read |, use radar read |\n\n(?:附件|Attachments \()'))
        .first
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isNotEmpty ? cleaned : newLabel;
  }

  factory ChatThreadEntry.fromJson(Map<String, dynamic> json) {
    final rawNamed = json['named'];
    final rawDeleted = json['deleted'];
    return ChatThreadEntry(
      thread: _readString(json['thread']).trim(),
      title: _readString(json['title']),
      named: rawNamed == true || rawNamed == 1,
      deletedAt: rawDeleted is num ? rawDeleted.toDouble() : null,
    );
  }
}

@immutable
class ChatThreadDirectory {
  const ChatThreadDirectory({
    this.main = 'main',
    this.threads = const [],
    this.deleted = const [],
  });

  static const empty = ChatThreadDirectory();

  final String main;
  final List<ChatThreadEntry> threads;
  final List<ChatThreadEntry> deleted;

  factory ChatThreadDirectory.fromJson(Map<String, dynamic> json) {
    final mainId = _readString(json['main']).trim();
    return ChatThreadDirectory(
      main: mainId.isEmpty ? 'main' : mainId,
      threads: (json['threads'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ChatThreadEntry.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.thread.isNotEmpty)
          .toList(),
      deleted: (json['deleted'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ChatThreadEntry.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.thread.isNotEmpty)
          .toList(),
    );
  }
}

@immutable
class ChatTurnUsage {
  const ChatTurnUsage({
    required this.promptTokens,
    required this.completionTokens,
    required this.cachedTokens,
    required this.totalTokens,
    this.separateCache = false,
    this.estimated = false,
    this.threadTotal = false,
  });

  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int totalTokens;
  final bool separateCache;
  final bool estimated;
  final bool threadTotal;

  int get cacheHitTokens => cachedTokens < 0 ? 0 : cachedTokens;

  int get cacheMissTokens {
    final safePrompt = promptTokens < 0 ? 0 : promptTokens;
    if (separateCache) return safePrompt;
    return (safePrompt - cacheHitTokens).clamp(0, safePrompt);
  }

  int get inputTokens => separateCache
      ? cacheMissTokens + cacheHitTokens
      : (promptTokens < 0 ? 0 : promptTokens);

  int get outputTokens => completionTokens < 0 ? 0 : completionTokens;

  int get effectiveTotalTokens =>
      totalTokens > 0 ? totalTokens : inputTokens + outputTokens;

  bool get hasTokens =>
      effectiveTotalTokens > 0 ||
      inputTokens > 0 ||
      outputTokens > 0 ||
      cacheHitTokens > 0;

  static ChatTurnUsage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final prompt = _readInt(map['promptTokens'] ?? map['prompt_tokens']);
    final completion = _readInt(
      map['completionTokens'] ?? map['completion_tokens'],
    );
    final cached = _readInt(map['cachedTokens'] ?? map['cached_tokens']);
    final total = _readInt(map['totalTokens'] ?? map['total_tokens']);
    final separateCache = map['separateCache'] == true;
    final estimated = map['estimated'] == true;
    final threadTotal = map['threadTotal'] == true;
    final usage = ChatTurnUsage(
      promptTokens: prompt,
      completionTokens: completion,
      cachedTokens: cached,
      totalTokens: total,
      separateCache: separateCache,
      estimated: estimated,
      threadTotal: threadTotal,
    );
    if (!usage.hasTokens) return null;
    return usage;
  }
}
