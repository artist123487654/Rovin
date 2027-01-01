import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';

enum SourceSortMode { count, rate }

/// Funnel segment math matching the protocol:
/// - green = all `selected`
/// - blue = `max(kept - selected_kept, 0)` (kept articles not already counted in green)
/// - gray = remaining fetched articles (`max(fetched - green - blue, 0)`)
/// This prevents double-counting `selected_kept` and never drops direct/backfill selections.
({int green, int blue, int gray, int total}) computeFunnelSegments({
  required int fetched,
  required int kept,
  required int selected,
  required int selectedKept,
}) {
  final green = math.max(0, selected);
  final clampedSelectedKept = math.max(0, math.min(selectedKept, kept));
  final blue = math.max(0, kept - clampedSelectedKept);
  final total = math.max(math.max(0, fetched), green + blue);
  final gray = math.max(0, total - green - blue);
  return (green: green, blue: blue, gray: gray, total: total);
}

class NestedFunnelBar extends StatelessWidget {
  const NestedFunnelBar({
    super.key,
    required this.fetched,
    required this.kept,
    required this.selected,
    required this.selectedKept,
    this.height = 8,
  });

  final int fetched;
  final int kept;
  final int selected;
  final int selectedKept;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final seg = computeFunnelSegments(
      fetched: fetched,
      kept: kept,
      selected: selected,
      selectedKept: selectedKept,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: seg.total == 0
            ? ColoredBox(color: p.surfaceElevated)
            : LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final greenW = (width * (seg.green / seg.total)).clamp(
                    0.0,
                    width,
                  );
                  final blueTotalW =
                      (width * ((seg.green + seg.blue) / seg.total)).clamp(
                        greenW,
                        width,
                      );
                  return Stack(
                    children: [
                      // Gray base: all fetched (remaining after blue + green)
                      Positioned.fill(child: ColoredBox(color: p.funnelGray)),
                      // Blue nested layer: green + (kept - selected_kept)
                      if (blueTotalW > 0)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: blueTotalW,
                          child: ColoredBox(color: p.funnelBlue),
                        ),
                      // Green nested layer: all selected
                      if (greenW > 0)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: greenW,
                          child: ColoredBox(color: p.funnelGreen),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class StatsTab extends StatefulWidget {
  const StatsTab({
    super.key,
    required this.controller,
    required this.onGoToConfig,
  });

  final MobileController controller;
  final VoidCallback onGoToConfig;

  @override
  State<StatsTab> createState() => _StatsTabState();
}

class _StatsTabState extends State<StatsTab> {
  SourceSortMode _sortMode = SourceSortMode.count;
  int page = 0;
  String? expandedUsage;
  final search = TextEditingController();
  String get query => search.text.trim().toLowerCase();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool failures = false;
  static const pageSize = 10;

  void _stepDate(MobileController ctrl, int deltaDays) {
    final current = parseYmd(ctrl.statsDate);
    final today = parseYmd(ctrl.todayYmd);
    if (current == null || today == null) return;
    final next = current.add(Duration(days: deltaDays));
    if (next.isAfter(today) || next.isBefore(DateTime(2025))) return;
    setState(() => page = 0);
    ctrl.selectStatsDate(formatYmd(next));
  }

  Future<void> _pickDate(BuildContext context, MobileController ctrl) async {
    final loc = l10n(context);
    final today = parseYmd(ctrl.todayYmd) ?? DateTime.now();
    final initial = parseYmd(ctrl.statsDate) ?? today;
    final picked = await showCompactDatePicker(
      context: context,
      initialDate: initial.isAfter(today) ? today : initial,
      helpText: "${loc.text('选择统计日期')} · UTC+8",
      cancelText: loc.text('取消'),
      confirmText: loc.text('确定'),
      firstDate: DateTime(2025, 1, 1),
      lastDate: today,
    );
    if (mounted && picked != null) {
      setState(() => page = 0);
      await ctrl.selectStatsDate(formatYmd(picked));
    }
  }

  List<MobileSourceStat> _sortedSources(List<MobileSourceStat> sources) {
    final list = List<MobileSourceStat>.from(sources);
    if (_sortMode == SourceSortMode.count) {
      list.sort((a, b) {
        final bySel = b.selected.compareTo(a.selected);
        if (bySel != 0) return bySel;
        final byKept = b.kept.compareTo(a.kept);
        if (byKept != 0) return byKept;
        final byFetched = b.fetched.compareTo(a.fetched);
        if (byFetched != 0) return byFetched;
        return a.name.compareTo(b.name);
      });
    } else {
      list.sort((a, b) {
        final byRate = b.selectionRate.compareTo(a.selectionRate);
        if (byRate != 0) return byRate;
        final bySel = b.selected.compareTo(a.selected);
        if (bySel != 0) return bySel;
        final byKept = b.kept.compareTo(a.kept);
        if (byKept != 0) return byKept;
        return b.fetched.compareTo(a.fetched);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final stats = ctrl.currentStats;
        final isToday = ctrl.statsDate == ctrl.todayYmd;
        final matches = stats == null
            ? const <MobileSourceStat>[]
            : _sortedSources(
                stats.sources
                    .where(
                      (row) =>
                          row.name.toLowerCase().contains(query) &&
                          (!failures || row.errors > 0),
                    )
                    .toList(),
              );
        final pages = (matches.length / pageSize).ceil();
        final current = page.clamp(0, math.max(0, pages - 1)).toInt();
        final sortedSources = matches
            .skip(current * pageSize)
            .take(pageSize)
            .toList();

        final loc = l10n(context);
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 20,
            title: Text(
              loc.text('运行统计'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: p.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(child: Text('UTC+8', style: TextStyle(color: p.muted, fontSize: 12))),
              ),
              if (ctrl.loadingStats)
                Padding(
                  padding: const EdgeInsets.only(right: 18),
                  child: Center(
                    child: SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.accent,
                      ),
                    ),
                  ),
                ),
            ],
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(0.7),
              child: Divider(height: 0.7),
            ),
          ),
          body: Column(
            children: [
              _buildDateBar(context, p, ctrl, isToday),
              const Divider(height: 0.7),
              Expanded(
                child: RefreshIndicator(
                  color: p.accent,
                  backgroundColor: p.surface,
                  onRefresh: () => ctrl.refreshStats(ctrl.statsDate),
                  child: stats == null
                      ? _buildEmpty(context, p, ctrl)
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                          children: [
                            if (ctrl.statsError != null) ...[
                              _errorStrip(context, p, ctrl.statsError!, () {
                                ctrl.refreshStats(ctrl.statsDate);
                              }),
                              const SizedBox(height: 14),
                            ],
                            _buildGlobalFunnel(context, p, stats),
                            const SizedBox(height: 22),
                            const Divider(height: 0.7),
                            const SizedBox(height: 18),
                            _buildTokenUsage(context, p, stats),
                            const SizedBox(height: 22),
                            const Divider(height: 0.7),
                            const SizedBox(height: 16),
                            _buildSourcesHeader(context, p, matches.length),
                            const SizedBox(height: 10),
                            TextField(
                              controller: search,
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                  horizontal: 12,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 40,
                                  minHeight: 40,
                                ),
                                suffixIconConstraints: const BoxConstraints(
                                  maxHeight: 42,
                                  minWidth: 42,
                                ),
                                hintText: loc.text('搜索来源'),
                                prefixIcon: const Icon(Icons.search, size: 19),
                                suffixIcon: IconButton(
                                  iconSize: 19,
                                  tooltip: loc.text('仅看最近异常'),
                                  onPressed: () => setState(() {
                                    page = 0;
                                    failures = !failures;
                                  }),
                                  icon: Icon(
                                    Icons.error_outline,
                                    color: failures ? p.coral : p.muted,
                                  ),
                                ),
                              ),
                              onChanged: (_) => setState(() => page = 0),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    loc.text(failures ? '最近异常' : '每页 10 个'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: failures ? p.coral : p.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: loc.text('上一页'),
                                  onPressed: current > 0
                                      ? () => setState(() => page = current - 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_left),
                                ),
                                Text(
                                  '${pages == 0 ? 0 : current + 1} / $pages',
                                ),
                                IconButton(
                                  tooltip: loc.text('下一页'),
                                  onPressed: current + 1 < pages
                                      ? () => setState(() => page = current + 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ],
                            ),

                            const SizedBox(height: 8),
                            if (sortedSources.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Text(
                                  loc.text('没有匹配的来源'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: p.muted,
                                    fontSize: 13,
                                  ),
                                ),
                              )
                            else
                              for (
                                var i = 0;
                                i < sortedSources.length;
                                i++
                              ) ...[
                                _SourceStatRow(source: sortedSources[i]),
                                if (i != sortedSources.length - 1)
                                  const Divider(height: 0.7),
                              ],
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDateBar(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
    bool isToday,
  ) {
    final loc = l10n(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          IconButton(
            tooltip: loc.text('前一天'),
            visualDensity: VisualDensity.compact,
            onPressed: () => _stepDate(ctrl, -1),
            icon: Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: p.secondary,
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _pickDate(context, ctrl),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        ctrl.statsDate,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      loc.text(isToday ? '今天' : '选日'),
                      style: TextStyle(color: p.secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!isToday)
            TextButton(
              onPressed: () {
                setState(() => page = 0);
                ctrl.selectStatsDate(ctrl.todayYmd);
              },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                loc.text('回今天'),
                style: TextStyle(color: p.accent, fontSize: 12),
              ),
            ),
          IconButton(
            tooltip: loc.text('后一天'),
            visualDensity: VisualDensity.compact,
            onPressed: isToday ? null : () => _stepDate(ctrl, 1),
            icon: Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: isToday ? p.hairline : p.secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalFunnel(
    BuildContext context,
    AppPalette p,
    MobileStats stats,
  ) {
    final loc = l10n(context);
    final fetched = stats.displayFetched;
    final kept = stats.displayKept;
    final selected = stats.displaySelected;
    final selectedKept = stats.displaySelectedKept;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricTriple(
                dotColor: p.funnelGray,
                label: loc.text('抓取'),
                value: formatIntComma(fetched),
              ),
            ),
            Expanded(
              child: _MetricTriple(
                dotColor: p.funnelBlue,
                label: loc.text('初筛'),
                value: formatIntComma(kept),
              ),
            ),
            Expanded(
              child: _MetricTriple(
                dotColor: p.funnelGreen,
                label: loc.text('精选'),
                value: formatIntComma(selected),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        NestedFunnelBar(
          fetched: fetched,
          kept: kept,
          selected: selected,
          selectedKept: selectedKept,
          height: 8,
        ),
        const SizedBox(height: 7),
        Text(
          loc.text(
            stats.keptGroups != null
                ? '按事件组统计  ·  精选 / 仅初筛 / 其余抓取'
                : '精选 / 仅初筛 / 其余抓取',
          ),
          style: TextStyle(color: p.muted, fontSize: 13),
        ),
      ],
    );
  }

  Widget _buildTokenUsage(
    BuildContext context,
    AppPalette p,
    MobileStats stats,
  ) {
    final loc = l10n(context);
    final daily = <String, dynamic>{
      ...stats.research,
      'screening': {
        'prompt_tokens': stats.promptTokens,
        'cached_tokens': stats.cachedTokens,
        'completion_tokens': stats.completionTokens,
      },
    };

    String number(dynamic row, String field) {
      if (row is! Map) return '—';
      final input = row['prompt_tokens'];
      final output = row['completion_tokens'];
      final hits = row['cached_tokens'];
      final value = switch (field) {
        'tokens' =>
          row[field] ?? (input is num && output is num ? input + output : null),
        'miss' =>
          input is num && hits is num ? math.max(0, input - hits) : null,
        _ => row[field],
      };
      return value is num ? formatIntComma(value.toInt()) : '—';
    }

    Widget line(
      String label,
      String day,
      String month, {
      bool heading = false,
      bool detail = false,
      bool? open,
    }) {
      final style = TextStyle(
        fontSize: heading || detail ? 12 : 14,
        color: heading
            ? p.muted
            : detail
            ? p.secondary
            : p.ink,
        fontWeight: heading || detail ? FontWeight.w400 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      return Padding(
        padding: EdgeInsets.symmetric(vertical: detail ? 4 : 10),
        child: Row(
          children: [
            Expanded(
              flex: 10,
              child: Row(
                children: [
                  if (open != null) ...[
                    AnimatedRotation(
                      turns: open ? 0.25 : 0,
                      duration: const Duration(milliseconds: 170),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: p.muted,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 3),
                  ] else if (detail)
                    const SizedBox(width: 19),
                  Flexible(child: Text(label, style: style)),
                ],
              ),
            ),
            for (final n in [day, month])
              Expanded(
                flex: 10,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(n, style: style),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget group(String key, String title) {
      final open = expandedUsage == key;
      Widget item(String label, String field, {bool detail = true}) => line(
        loc.text(label),
        number(daily[key], field),
        number(stats.monthToDate[key], field),
        detail: detail,
        open: detail ? null : open,
      );
      return Column(
        children: [
          const Divider(height: 1),
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: () => setState(() => expandedUsage = open ? null : key),
              child: item(title, 'tokens', detail: false),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      children: [
                        item('输入', 'prompt_tokens'),
                        item('命中缓存', 'cached_tokens'),
                        item('未命中缓存', 'miss'),
                        item('输出', 'completion_tokens'),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(
          loc.text('Token 用量'),
          loc.text('当日'),
          loc.text('本月累计'),
          heading: true,
        ),
        group('screening', '初筛'),
        if (daily['automatic'] != null ||
            stats.monthToDate['automatic'] != null)
          group('automatic', '自动研究'),
        if (daily['chat'] != null || stats.monthToDate['chat'] != null)
          group('chat', '用户对话'),
        const Divider(height: 1),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            if (stats.scannedGroups != null)
              Text(
                loc.text('初筛 {0} 组', [formatIntComma(stats.scannedGroups!)]),
                style: TextStyle(fontSize: 12, color: p.secondary),
              ),
            Text(
              loc.text('成功 {0} 批', [stats.batchesOk]),
              style: TextStyle(fontSize: 12, color: p.secondary),
            ),
            Text(
              loc.text('失败 {0} 批', [stats.batchesFailed]),
              style: TextStyle(
                fontSize: 12,
                color: stats.batchesFailed > 0 ? p.coral : p.secondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSourcesHeader(BuildContext context, AppPalette p, int count) {
    final loc = l10n(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            loc.text('RSS 来源 ({0})', [count]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: p.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ),
        _sortChoice(p, SourceSortMode.count, loc.text('按贡献量')),
        const SizedBox(width: 14),
        _sortChoice(p, SourceSortMode.rate, loc.text('按贡献率')),
      ],
    );
  }

  Widget _sortChoice(AppPalette p, SourceSortMode mode, String label) {
    final active = _sortMode == mode;
    return GestureDetector(
      onTap: () => setState(() {
        page = 0;
        _sortMode = mode;
      }),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: active ? p.accent : p.muted,
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _errorStrip(
    BuildContext context,
    AppPalette p,
    String message,
    VoidCallback onRetry,
  ) {
    return InkWell(
      onTap: onRetry,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                uiMessage(context, message),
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

  Widget _buildEmpty(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
  ) {
    final loc = l10n(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 72),
      children: [
        if (!ctrl.isConfigured) ...[
          Text(
            loc.text('尚未连接情报服务'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.ink,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: widget.onGoToConfig,
              child: Text(
                loc.text('前往配置'),
                style: TextStyle(
                  color: p.accent,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ] else if (ctrl.statsError != null) ...[
          Text(
            loc.message(ctrl.statsError!),
            textAlign: TextAlign.center,
            style: TextStyle(color: p.coral, fontSize: 13.5, height: 1.6),
          ),
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: () => ctrl.refreshStats(ctrl.statsDate),
              child: Text(
                loc.text('重试'),
                style: TextStyle(
                  color: p.accent,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ] else ...[
          Text(
            loc.text('暂无 {0} 统计数据', [ctrl.statsDate]),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            loc.text('下拉刷新获取当日初筛与用量统计。'),
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted, fontSize: 13.5),
          ),
        ],
      ],
    );
  }
}

class _MetricTriple extends StatelessWidget {
  const _MetricTriple({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  final Color dotColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.secondary, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: p.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontSize: 26,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }
}

class _SourceStatRow extends StatelessWidget {
  const _SourceStatRow({required this.source});

  final MobileSourceStat source;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final rateLabel = source.fetched > 0
        ? loc.text('精选率 {0}%', [
            (source.selectionRate * 100).toStringAsFixed(1),
          ])
        : loc.text('精选率 —');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  source.name.isNotEmpty ? source.name : source.id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                rateLabel,
                style: TextStyle(
                  color: p.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            source.errors > 0
                ? loc.plural('最近连续失败 {0} 次', source.errors)
                : source.lastFetch.isEmpty
                ? loc.text('暂无抓取记录')
                : loc.text('最近抓取正常'),
            style: TextStyle(
              color: source.errors > 0 ? p.coral : p.muted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          NestedFunnelBar(
            fetched: source.fetched,
            kept: source.kept,
            selected: source.selected,
            selectedKept: source.selectedKept,
            height: 8,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _miniCount(p, p.funnelGray, loc.text('抓取 {0}', [source.fetched])),
              _miniCount(p, p.funnelBlue, loc.text('初筛 {0}', [source.kept])),
              _miniCount(
                p,
                p.funnelGreen,
                loc.text('精选 {0}', [source.selected]),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniCount(AppPalette p, Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            color: p.secondary,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}
