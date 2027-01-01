import 'desk.dart';
import 'reading_options.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'news_detail_screen.dart';

Color newsPriorityColor(AppPalette p, NewsPriority priority) =>
    switch (priority) {
      NewsPriority.urgent => p.coral,
      NewsPriority.high => p.amber,
      NewsPriority.normal => p.funnelBlue,
    };

class NewsTab extends StatefulWidget {
  const NewsTab({
    super.key,
    required this.controller,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onGoToConfig,
  });

  final MobileController controller;
  final AppThemeMode themeMode;
  final Future<void> Function(AppThemeMode mode) onThemeModeChanged;
  final VoidCallback onGoToConfig;

  @override
  State<NewsTab> createState() => _NewsTabState();
}

class _NewsTabState extends State<NewsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  String _lastSyncedQuery = '';
  String _lastFilterKey = '';

  String _currentFilterKey(MobileController ctrl) =>
      '${ctrl.newsScope.apiValue}|${ctrl.newsQuery}|${ctrl.newsDate}|${ctrl.newsSource}|${ctrl.newsPriority?.apiValue ?? ''}';

  @override
  void initState() {
    super.initState();
    _lastSyncedQuery = widget.controller.newsQuery;
    _lastFilterKey = _currentFilterKey(widget.controller);
    _searchCtrl.text = _lastSyncedQuery;
    widget.controller.addListener(_onControllerChanged);
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final ctrl = widget.controller;
    final q = ctrl.newsQuery;
    if (q != _lastSyncedQuery) {
      _lastSyncedQuery = q;
      if (_searchCtrl.text != q) {
        _searchCtrl.text = q;
      }
    }
    final nextFilterKey = _currentFilterKey(ctrl);
    if (nextFilterKey != _lastFilterKey) {
      _lastFilterKey = nextFilterKey;
      if (_scrollCtrl.hasClients && _scrollCtrl.offset > 0) {
        _scrollCtrl.jumpTo(0);
      }
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final ctrl = widget.controller;
    if (ctrl.loadingNews ||
        ctrl.loadingMoreNews ||
        !ctrl.newsHasMore ||
        ctrl.newsError != null) {
      return;
    }
    final pos = _scrollCtrl.position;
    if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 360) {
      ctrl.loadMoreNews();
    }
  }

  bool _searching = false;
  NewsScope? _pendingScope;

  void _submitSearch() {
    FocusScope.of(context).unfocus();
    widget.controller.setNewsFilter(
      q: _searchCtrl.text.trim(),
      scope: _pendingScope,
    );
    _pendingScope = null;
  }

  Future<void> _pickDate() async {
    final loc = l10n(context);
    final ctrl = widget.controller;
    final today = parseYmd(ctrl.todayYmd) ?? DateTime.now();
    final initial = parseYmd(ctrl.newsDate) ?? today;
    final picked = await showCompactDatePicker(
      context: context,
      initialDate: initial.isAfter(today) ? today : initial,
      firstDate: DateTime(2025, 1, 1),
      lastDate: today,
      helpText: "${loc.text('日期')} · UTC+8",
      cancelText: loc.text('取消'),
      confirmText: loc.text('确定'),
    );
    if (mounted && picked != null) {
      await ctrl.setNewsFilter(date: formatYmd(picked), scope: _pendingScope);
      _pendingScope = null;
    }
  }

  Future<void> _pickSource() async {
    final ctrl = widget.controller;
    final sources = ctrl.newsSources;
    if (sources.isEmpty) return;
    final p = AppPalette.of(context);
    String query = '';
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final matches = sources
              .where((s) => s.name.toLowerCase().contains(query))
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SafeArea(
              child: FractionallySizedBox(
                heightFactor: .72,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          style: TextStyle(color: p.ink, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: tr(ctx, '搜索来源'),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: p.muted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          onChanged: (v) =>
                              update(() => query = v.trim().toLowerCase()),
                        ),
                      ),
                    ),
                    const Divider(height: 0.7),
                    Expanded(
                      child: ListView.separated(
                        key: ValueKey(query),
                        itemCount: matches.length + 1,
                        separatorBuilder: (_, _) => const Divider(height: 0.7),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemBuilder: (ctx, i) {
                          final id = i == 0 ? '' : matches[i - 1].id;
                          final active = ctrl.newsSource == id;
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                            ),
                            dense: true,
                            title: Text(
                              i == 0 ? tr(ctx, '全部来源') : matches[i - 1].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? p.accent : p.ink,
                                fontSize: 14.5,
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            trailing: active
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: p.accent,
                                  )
                                : null,
                            onTap: () => Navigator.pop(ctx, id),
                          );
                        },
                      ),
                    ),
                    if (matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          tr(ctx, '没有匹配的来源'),
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (chosen != null) {
      await ctrl.setNewsFilter(source: chosen, scope: _pendingScope);
      _pendingScope = null;
    }
  }

  String _selectedSourceName(BuildContext context, MobileController ctrl) {
    if (ctrl.newsSource.isEmpty) return tr(context, '来源');
    for (final s in ctrl.newsSources) {
      if (s.id == ctrl.newsSource) return s.name;
    }
    return ctrl.newsSource;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: Listenable.merge([ctrl, reading]),
      builder: (context, _) {
        if (!ctrl.isConfigured) {
          return Scaffold(
            appBar: _buildAppBar(context, p, ctrl),
            body: _buildUnconfigured(context, p),
          );
        }

        final items = ctrl.newsItems;
        final hasActiveFilter =
            ctrl.hasNewsFilter || ctrl.newsScope != NewsScope.keep;

        return Scaffold(
          appBar: _buildAppBar(context, p, ctrl),
          body: Column(
            children: [
              if (ctrl.newsError != null && items.isNotEmpty)
                _buildErrorStrip(context, p, ctrl.newsError!, ctrl.refreshNews),
              Expanded(
                child: RefreshIndicator(
                  color: p.accent,
                  backgroundColor: p.surface,
                  onRefresh: ctrl.refreshNews,
                  child: _buildListBody(
                    context,
                    p,
                    ctrl,
                    items,
                    hasActiveFilter,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AppPalette p,
    MobileController c,
  ) {
    final loc = l10n(context);
    final title = loc.text('初筛新闻');
    if (!c.isConfigured) return ReadingHeader(title);
    final active =
        c.newsPriority != null ||
        c.newsDate.isNotEmpty ||
        c.newsSource.isNotEmpty;
    final label = c.newsScope == NewsScope.keep
        ? title
        : loc.newsScopeLabel(c.newsScope);
    return ReadingHeader(
      title,
      compact: true,
      titleWidget: _searching
          ? TextField(
              autofocus: true,
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 15, color: p.ink),
              onSubmitted: (_) => _submitSearch(),
              decoration: InputDecoration(
                hintText: _pendingScope == NewsScope.all
                    ? loc.text('全库')
                    : loc.text('搜索标题或关键词'),
                isDense: true,
                contentPadding: EdgeInsets.zero,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            )
          : PopupMenuButton<NewsScope>(
              tooltip: label,
              initialValue: c.newsScope,
              onSelected: (sc) {
                if (sc == NewsScope.all && !c.hasNewsFilter) {
                  setState(() => _searching = true);
                  _pendingScope = sc;
                  return;
                }
                c.setNewsFilter(scope: sc);
              },
              itemBuilder: (_) => [
                for (final sc in NewsScope.values)
                  PopupMenuItem(value: sc, child: Text(loc.newsScopeLabel(sc))),
              ],
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          letterSpacing: -.3,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(Icons.expand_more_rounded, color: p.muted, size: 19),
                  ],
                ),
              ),
            ),
      note: !_searching && c.newsLoaded && c.newsTotal > 0
          ? c.newsTotal.toString()
          : '',
      actions: [
        IconButton(
          tooltip: loc.text(_searching ? '清空搜索' : '搜索'),
          icon: Icon(
            _searching ? Icons.close_rounded : Icons.search_rounded,
            size: 20,
            color: p.secondary,
          ),
          onPressed: () {
            if (_searching) {
              _pendingScope = null;
              _searchCtrl.clear();
              if (c.newsQuery.isNotEmpty) {
                c.setNewsFilter(
                  q: '',
                  scope: c.newsScope == NewsScope.all
                      ? NewsScope.keep
                      : c.newsScope,
                );
              }
            }
            setState(() => _searching = !_searching);
          },
        ),
        IconButton(
          tooltip: loc.text('筛选'),
          icon: Icon(
            active ? Icons.filter_alt_rounded : Icons.tune_rounded,
            size: 20,
            color: active ? p.emerald : p.secondary,
          ),
          onPressed: () => _openFilters(c, p),
        ),
      ],
      refresh: _searching ? null : c.refreshNews,
      loading: c.loadingNews,
    );
  }

  Future<void> _openFilters(MobileController c, AppPalette p) async {
    final loc = l10n(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        loc.text('筛选'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, 'reset'),
                      child: Text(loc.text('重置')),
                    ),
                  ],
                ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.rss_feed_rounded, size: 19),
                  title: Text(_selectedSourceName(context, c)),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 19),
                  onTap: c.newsSources.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, 'source'),
                ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined, size: 18),
                  title: Text(c.newsDate.isEmpty ? loc.text('日期') : c.newsDate),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 19),
                  onTap: () => Navigator.pop(ctx, 'date'),
                ),
                const Divider(),
                for (final level in NewsPriority.values)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(loc.newsPriorityLabel(level)),
                    trailing: c.newsPriority == level
                        ? Icon(Icons.check_rounded, size: 18, color: p.accent)
                        : null,
                    onTap: () => Navigator.pop(ctx, level.apiValue),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'source') return _pickSource();
    if (choice == 'date') return _pickDate();
    if (choice == 'reset') {
      setState(() {
        _searching = false;
        _pendingScope = null;
        _searchCtrl.clear();
      });
      return c.resetNewsFilter();
    }
    final priority = NewsPriority.tryParse(choice);
    await c.setNewsFilter(
      priority: priority,
      scope: _pendingScope,
      clearPriority: c.newsPriority == priority,
    );
    _pendingScope = null;
  }

  Widget _buildErrorStrip(
    BuildContext context,
    AppPalette p,
    String msg,
    VoidCallback onRetry,
  ) {
    return InkWell(
      onTap: onRetry,
      child: Container(
        width: double.infinity,
        color: p.sidebar,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                uiMessage(context, msg),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.coral, fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              tr(context, '重试'),
              style: TextStyle(
                color: p.accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListBody(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
    List<MobileNewsListItem> items,
    bool hasActiveFilter,
  ) {
    final loc = l10n(context);
    if (ctrl.loadingNews && items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 96),
          Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
            ),
          ),
        ],
      );
    }

    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 64),
        children: [
          if (ctrl.newsError != null) ...[
            Text(
              loc.message(ctrl.newsError!),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.coral, fontSize: 13.5, height: 1.6),
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton(
                onPressed: ctrl.refreshNews,
                child: Text(
                  loc.text('重试'),
                  style: TextStyle(
                    color: p.accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ] else ...[
            Text(
              loc.text(hasActiveFilter ? '未找到匹配新闻' : '暂无初筛新闻'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: p.ink,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              loc.text(
                hasActiveFilter ? '可调整关键词、范围、来源或日期后重试。' : '下拉刷新同步最新新闻列表。',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13, height: 1.55),
            ),
            if (hasActiveFilter) ...[
              const SizedBox(height: 14),
              Center(
                child: TextButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    ctrl.resetNewsFilter();
                  },
                  child: Text(
                    loc.text('重置筛选'),
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      );
    }

    final gap = reading.gap(context);
    return ListView.separated(
      controller: _scrollCtrl,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      addAutomaticKeepAlives: false,
      itemCount: items.length + 1,
      separatorBuilder: (_, idx) => idx < items.length - 1
          ? Padding(
              padding: EdgeInsets.symmetric(horizontal: gap),
              child: const Divider(height: 0.7),
            )
          : const SizedBox.shrink(),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return _buildFooter(context, p, ctrl);
        }
        final item = items[index];
        return _CompactNewsRow(
          key: ValueKey(item.id),
          item: item,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => NewsDetailScreen(
                item: item,
                controller: ctrl,
                themeMode: widget.themeMode,
                onThemeModeChanged: widget.onThemeModeChanged,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFooter(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
  ) {
    final loc = l10n(context);
    if (ctrl.loadingMoreNews) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 1.8, color: p.accent),
          ),
        ),
      );
    }
    if (ctrl.newsHasMore && ctrl.newsError != null) {
      return InkWell(
        onTap: ctrl.loadMoreNews,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              loc.text('重试'),
              style: TextStyle(
                color: p.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }
    if (ctrl.newsHasMore) {
      return InkWell(
        onTap: ctrl.loadMoreNews,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              loc.text('加载更多'),
              style: TextStyle(
                color: p.accent,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Text(
          loc.plural('已显示全部 {0} 条', ctrl.newsItems.length),
          style: TextStyle(color: p.muted, fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildUnconfigured(BuildContext context, AppPalette p) {
    final loc = l10n(context);
    return QuietPage(
      title: loc.text('浏览初筛新闻'),
      body: loc.text('连接主机后就能查看初筛结果，也可以按日期、来源和关键词搜索原始报道。'),
      action: widget.onGoToConfig,
      label: loc.text('连接主机'),
      icon: Icons.newspaper_outlined,
    );
  }
}

class _CompactNewsRow extends StatelessWidget {
  const _CompactNewsRow({super.key, required this.item, required this.onTap});

  final MobileNewsListItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final gap = reading.gap(context);
    final rel = loc.relativeIso(item.publishedAt);
    final sourceLabel = loc.newsSourceLabel(item);
    final meta = [
      if (sourceLabel.isNotEmpty) sourceLabel,
      if (rel.isNotEmpty) rel,
    ].join(' · ');
    final priority = item.priority;
    final priorityTone = priority == null
        ? null
        : newsPriorityColor(p, priority);
    final isUrgent = priority == NewsPriority.urgent;

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: isUrgent
            ? BoxDecoration(
                border: Border(left: BorderSide(color: p.coral, width: 2.5)),
              )
            : null,
        padding: EdgeInsets.fromLTRB(
          isUrgent ? (gap - 2.5).clamp(0.0, double.infinity) : gap,
          15,
          gap,
          16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.headline(loc.locale.languageCode),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: reading.title(p.ink),
            ),
            if (item.summary.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: reading.subtitle(p.summary),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                if (priority != null && priorityTone != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: priorityTone.withValues(
                        alpha: p.isDark ? 0.16 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: priorityTone.withValues(alpha: 0.4),
                        width: 0.6,
                      ),
                    ),
                    child: Text(
                      loc.newsPriorityLabel(priority),
                      style: TextStyle(
                        color: priorityTone,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Expanded(
                  child: Text(
                    meta.isEmpty ? loc.text('新闻') : meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                ),
                if (item.selected) ...[
                  const SizedBox(width: 8),
                  Text(
                    loc.text('精选'),
                    style: TextStyle(
                      color: p.emerald,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
