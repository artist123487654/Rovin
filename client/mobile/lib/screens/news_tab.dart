import 'reading_options.dart';
import 'desk.dart';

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

  @override
  void initState() {
    super.initState();
    _lastSyncedQuery = widget.controller.newsQuery;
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
    final q = widget.controller.newsQuery;
    if (q != _lastSyncedQuery) {
      _lastSyncedQuery = q;
      if (_searchCtrl.text != q) {
        _searchCtrl.text = q;
      }
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      widget.controller.loadMoreNews();
    }
  }

  void _submitSearch() {
    FocusScope.of(context).unfocus();
    widget.controller.setNewsFilter(q: _searchCtrl.text.trim());
  }

  Future<void> _pickDate() async {
    final ctrl = widget.controller;
    final today = parseYmd(ctrl.todayYmd) ?? DateTime.now();
    final initial = parseYmd(ctrl.newsDate) ?? today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(today) ? today : initial,
      firstDate: DateTime(2025, 1, 1),
      lastDate: today,
    );
    if (picked != null) {
      await ctrl.setNewsFilter(date: formatYmd(picked));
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
                heightFactor: .78,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: tr(ctx, '搜索来源'),
                          prefixIcon: const Icon(Icons.search),
                        ),
                        onChanged: (v) =>
                            update(() => query = v.trim().toLowerCase()),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        key: ValueKey(query),
                        itemCount: matches.length + 1,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemBuilder: (ctx, i) {
                          final id = i == 0 ? '' : matches[i - 1].id;
                          final active = ctrl.newsSource == id;
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 23,
                            ),
                            dense: true,
                            title: Text(
                              i == 0 ? tr(ctx, '全部来源') : matches[i - 1].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? p.accent : p.ink,
                                fontSize: 15,
                              ),
                            ),
                            trailing: active
                                ? Icon(Icons.check_rounded, color: p.accent)
                                : null,
                            onTap: () => Navigator.pop(ctx, id),
                          );
                        },
                      ),
                    ),
                    if (matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(tr(ctx, '没有匹配的来源')),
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
      await ctrl.setNewsFilter(source: chosen);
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
      animation: ctrl,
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
          body: LayoutBuilder(
            builder: (context, bounds) => Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (bounds.maxHeight * .72).clamp(0.0, 290.0),
                  ),
                  child: SingleChildScrollView(
                    child: _buildSearchAndFilters(
                      context,
                      p,
                      ctrl,
                      hasActiveFilter,
                    ),
                  ),
                ),
                const Divider(height: 0.7),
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
          ),
        );
      },
    );
  }

  bool filtersOpen = false;
  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AppPalette p,
    MobileController c,
  ) => ReadingHeader(
    tr(context, '初筛新闻'),
    note: c.newsLoaded ? c.newsTotal.toString() : '',
    refresh: c.isConfigured ? c.refreshNews : null,
    loading: c.loadingNews,
  );
  Widget _buildSearchAndFilters(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
    bool hasActiveFilter,
  ) {
    final loc = l10n(context);
    final active =
        ctrl.newsPriority != null ||
        ctrl.newsDate.isNotEmpty ||
        ctrl.newsSource.isNotEmpty;
    Widget chip(String label, bool selected, VoidCallback? tap) => TextButton(
      style: TextButton.styleFrom(
        backgroundColor: selected ? p.selectionFill : Colors.transparent,
        foregroundColor: selected ? p.accent : p.secondary,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: tap,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 665;
        final scopes = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final sc in NewsScope.values)
              chip(
                loc.newsScopeLabel(sc),
                sc == ctrl.newsScope,
                () => ctrl.setNewsFilter(scope: sc, q: _searchCtrl.text.trim()),
              ),
          ],
        );
        final filter = IconButton(
          tooltip: loc.text(filtersOpen ? '收起筛选' : '筛选'),
          isSelected: active || filtersOpen,
          style: IconButton.styleFrom(
            backgroundColor: active || filtersOpen ? p.accentSoft : p.surface,
          ),
          onPressed: () => setState(() => filtersOpen = !filtersOpen),
          icon: Icon(
            Icons.tune_rounded,
            size: 22,
            color: active || filtersOpen ? p.accent : p.secondary,
          ),
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (wide) ...[scopes, const SizedBox(width: 14)],
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      keyboardAppearance: p.brightness,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _submitSearch(),
                      style: TextStyle(fontSize: 16, color: p.ink),
                      decoration: InputDecoration(
                        hintText: loc.text('搜索标题或关键词'),
                        prefixIcon: IconButton(
                          tooltip: loc.text('搜索'),
                          onPressed: _submitSearch,
                          icon: const Icon(Icons.search, size: 21),
                        ),
                        suffixIcon: ValueListenableBuilder(
                          valueListenable: _searchCtrl,
                          builder: (_, value, child) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: loc.text('清空搜索'),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    ctrl.setNewsFilter(q: '');
                                  },
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  filter,
                ],
              ),
              if (!wide)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(top: 8),
                  child: scopes,
                ),
              if (filtersOpen || active)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height < 560
                          ? 68
                          : 156,
                    ),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          if (filtersOpen || ctrl.newsSource.isNotEmpty)
                            chip(
                              _selectedSourceName(context, ctrl),
                              ctrl.newsSource.isNotEmpty,
                              ctrl.newsSources.isEmpty ? null : _pickSource,
                            ),
                          if (filtersOpen || ctrl.newsDate.isNotEmpty)
                            chip(
                              ctrl.newsDate.isEmpty
                                  ? loc.text('日期')
                                  : ctrl.newsDate,
                              ctrl.newsDate.isNotEmpty,
                              _pickDate,
                            ),
                          for (final priority in NewsPriority.values)
                            if (filtersOpen || ctrl.newsPriority == priority)
                              chip(
                                loc.newsPriorityLabel(priority),
                                priority == ctrl.newsPriority,
                                () => ctrl.setNewsFilter(
                                  priority: priority,
                                  clearPriority: ctrl.newsPriority == priority,
                                ),
                              ),
                          if (hasActiveFilter)
                            chip(loc.text('重置'), false, () {
                              _searchCtrl.clear();
                              ctrl.resetNewsFilter();
                            }),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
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

    return ListView.separated(
      controller: _scrollCtrl,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length + 1,
      separatorBuilder: (_, idx) => idx < items.length - 1
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Divider(height: 0.7),
            )
          : const SizedBox.shrink(),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return _buildFooter(context, p, ctrl);
        }
        final item = items[index];
        return _CompactNewsRow(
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
  const _CompactNewsRow({required this.item, required this.onTap});

  final MobileNewsListItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final rel = loc.relativeIso(item.publishedAt);
    final sourceLabel = loc.newsSourceLabel(item);
    final priority = item.priority;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: reading.gap(context),
          vertical: 19,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    sourceLabel.isEmpty ? loc.text('新闻') : sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: p.secondary,
                      fontSize: 13,
                      letterSpacing: .2,
                    ),
                  ),
                ),
                if (rel.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Text(
                      rel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  ),
                ],
                if (item.selected || priority != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 3,
                    child: Text(
                      [
                        if (priority != null) loc.newsPriorityLabel(priority),
                        if (item.selected) loc.text('精选'),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: priority == NewsPriority.urgent
                            ? p.coral
                            : p.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 7),
            Text(item.displayTitle, style: reading.title(p.ink)),
          ],
        ),
      ),
    );
  }
}
