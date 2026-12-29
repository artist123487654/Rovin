import 'reading_options.dart';
import 'desk.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'opportunity_detail_screen.dart';
import 'story_detail_screen.dart';

import 'personal.dart';
import 'control.dart';

class IntelligenceTab extends StatefulWidget {
  const IntelligenceTab({
    super.key,
    required this.controller,
    required this.onGoToOpportunities,
    required this.onGoToConfig,
    required this.onNews,
  });

  final MobileController controller;
  final VoidCallback onGoToOpportunities;
  final VoidCallback onGoToConfig, onNews;

  @override
  State<IntelligenceTab> createState() => _IntelligenceTabState();
}

class _IntelligenceTabState extends State<IntelligenceTab> {
  static const int _maxHomeOpportunities = 2;
  bool _briefExpanded = false;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final payload = ctrl.homePayload;
        final brief = payload?.brief.trim() ?? '';
        final activeOpps = ctrl.activeOpportunities;
        final stories = ctrl.stories;
        final hasAnyContent =
            brief.isNotEmpty || activeOpps.isNotEmpty || stories.isNotEmpty;

        return Scaffold(
          appBar: ReadingHeader(
            tr(context, '今日重点'),
            brand: true,
            onBrand: !ctrl.isConfigured
                ? widget.onGoToConfig
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ProfilePage(ctrl)),
                  ),
            loading: ctrl.loadingHome,
            refresh: ctrl.isConfigured ? ctrl.refreshHome : null,
            actions: [
              IconButton(
                tooltip: tr(context, '我的收藏'),
                icon: const Icon(Icons.bookmarks_outlined, size: 21),
                onPressed: () => library(context, ctrl),
              ),
            ],
          ),
          body: RefreshIndicator(
            color: p.accent,
            backgroundColor: p.surface,
            onRefresh: ctrl.refreshHome,
            child: !hasAnyContent
                ? _buildEmptyBody(context, p, ctrl)
                : _buildFeedBody(
                    context,
                    p,
                    ctrl,
                    brief: brief,
                    generatedAt: payload?.generatedAt ?? '',
                    activeOpps: activeOpps,
                    stories: stories,
                  ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyBody(
    BuildContext context,
    AppPalette p,
    MobileController ctrl,
  ) {
    final loc = l10n(context);
    if (!ctrl.bootstrapped || ctrl.loadingHome && ctrl.homePayload == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!ctrl.isConfigured) {
      return QuietPage(
        title: loc.text('欢迎使用 Rovin'),
        body: loc.text('连接电脑上的 Rovin，随时阅读今日重点、收藏文章，或接着聊。'),
        label: loc.text('连接主机'),
        action: widget.onGoToConfig,
      );
    }
    if (ctrl.homeError != null) {
      return QuietPage(
        title: loc.text('暂时无法同步'),
        body: loc.message(ctrl.homeError!),
        label: loc.text('重试'),
        action: ctrl.refreshHome,
        icon: Icons.cloud_off_outlined,
        secondary: TextButton(
          onPressed: widget.onGoToConfig,
          child: Text(loc.text('检查连接')),
        ),
      );
    }
    final kept = ctrl.homePayload?.stats.kept ?? 0;
    return QuietPage(
      title: loc.text('今天还没有重点'),
      body: kept > 0
          ? loc.plural('初筛已经保留了 {0} 条新闻，可以先看看。', kept)
          : loc.text('当 Agent 发现值得关注的变化，会把它们放在这里。你也可以先查看新闻库。'),
      label: loc.text('浏览初筛新闻'),
      action: widget.onNews,
      secondary: TextButton(
        onPressed: widget.onGoToConfig,
        child: Text(loc.text('设置模型')),
      ),
    );
  }

  Widget _buildFeedBody(
    BuildContext context,
    AppPalette p,
    MobileController ctrl, {
    required String brief,
    required String generatedAt,
    required List<MobileOpportunity> activeOpps,
    required List<MobileStory> stories,
  }) {
    final visibleOpps = activeOpps.take(_maxHomeOpportunities).toList();
    final hasBrief = brief.isNotEmpty;
    final hasOpps = visibleOpps.isNotEmpty;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        if (ctrl.homeError != null)
          InkWell(
            onTap: ctrl.refreshHome,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
              decoration: BoxDecoration(
                color: p.sidebar,
                border: Border(
                  bottom: BorderSide(color: p.hairline, width: 0.7),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      uiMessage(context, ctrl.homeError!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.coral, fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 12),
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
          ),

        Padding(
          padding: EdgeInsets.fromLTRB(
            reading.gap(context),
            18,
            reading.gap(context),
            0,
          ),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  tr(context, '今日重点'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color: p.ink,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .5,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n(context).shortDate(ctrl.homePayload?.date ?? ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
              ),
            ],
          ),
        ),
        if (stories.isNotEmpty) _story(stories.first, lead: true),
        if (hasBrief) _buildBriefBlock(p, brief, generatedAt),
        if (stories.length > 1) _story(stories[1]),
        if (hasOpps)
          _buildOpportunitiesStrip(
            context,
            p,
            visibleOpps,
            totalActive: activeOpps.length,
          ),
        for (final story in stories.skip(2)) _story(story),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: TextButton.icon(
            iconAlignment: IconAlignment.end,
            onPressed: widget.onNews,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(tr(context, '浏览初筛新闻')),
          ),
        ),
      ],
    );
  }

  Widget _story(MobileStory story, {bool lead = false}) {
    final ctrl = widget.controller;
    final saved = ctrl.collections.isBookmarked(story.id);
    return _StoryRow(
      story: story,
      lead: lead,
      bookmarked: saved,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StoryDetailScreen(story: story, controller: ctrl),
        ),
      ),
      onHold: () async {
        final action = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          useSafeArea: true,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
                  child: Text(
                    story.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: reading.title(AppPalette.of(ctx).ink),
                  ),
                ),
                for (final entry in [
                  (
                    tr(ctx, saved ? '取消收藏' : '收藏'),
                    saved
                        ? Icons.bookmark_remove_outlined
                        : Icons.bookmark_outline,
                    'save',
                  ),
                  (tr(ctx, '复制文章'), Icons.copy_rounded, 'copy'),
                  (tr(ctx, '追问 Rovin'), Icons.chat_bubble_outline, 'ask'),
                ])
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    leading: Icon(entry.$2),
                    title: Text(entry.$1),
                    onTap: () => Navigator.pop(ctx, entry.$3),
                  ),
              ],
            ),
          ),
        );
        if (!mounted) return;
        if (action == 'save') ctrl.toggleBookmark(story);
        if (action == 'copy') copyArticle(context, storyText(story));
        if (action == 'ask') {
          final prefix = tr(context, '重点新闻');
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChatTab(
                controller: ctrl,
                article: '$prefix #${story.id} · ${story.title}',
              ),
            ),
          );
        }
      },
    );
  }

  Widget _buildBriefBlock(AppPalette p, String brief, String generatedAt) {
    final loc = l10n(context);
    final updated = loc.relativeIso(generatedAt);
    return Container(
      margin: EdgeInsets.symmetric(horizontal: reading.gap(context)),
      padding: const EdgeInsets.fromLTRB(0, 17, 0, 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.hairline)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final style = reading.subtitle(p.summary);
          final measure = TextPainter(
            text: TextSpan(text: brief, style: style),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
            maxLines: 3,
          )..layout(maxWidth: box.maxWidth);
          final more = measure.didExceedMaxLines;
          measure.dispose();
          return InkWell(
            onTap: more
                ? () => setState(() => _briefExpanded = !_briefExpanded)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      loc.text('今日简报'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        updated,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ),
                    if (more)
                      Text(
                        loc.text(_briefExpanded ? '收起' : '展开'),
                        style: TextStyle(fontSize: 13, color: p.accent),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                AnimatedSize(
                  duration: const Duration(milliseconds: 190),
                  alignment: Alignment.topLeft,
                  curve: Curves.easeOut,
                  child: Text(
                    brief,
                    style: style,
                    maxLines: _briefExpanded ? null : 3,
                    overflow: _briefExpanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildOpportunitiesStrip(
    BuildContext context,
    AppPalette p,
    List<MobileOpportunity> visibleOpps, {
    required int totalActive,
  }) {
    final gap = reading.gap(context);
    return Container(
      margin: EdgeInsets.symmetric(horizontal: gap),
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: p.ink, width: 1.6),
          bottom: BorderSide(color: p.hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: widget.onGoToOpportunities,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, '潜在机会'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    tr(context, '全部 {0}', [totalActive]),
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.arrow_forward, size: 17),
                ],
              ),
            ),
          ),
          for (final opp in visibleOpps)
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => OpportunityDetailScreen(
                    opportunity: opp,
                    controller: widget.controller,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(opp.title, style: reading.title(p.ink)),
                    if (opp.thesis.isNotEmpty)
                      Text(
                        opp.thesis,
                        style: reading.subtitle(p.summary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StoryRow extends StatelessWidget {
  const _StoryRow({
    required this.story,
    required this.bookmarked,
    required this.lead,
    required this.onHold,
    required this.onTap,
  });

  final MobileStory story;
  final bool bookmarked, lead;
  final VoidCallback onHold;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final rel = loc.relativeIso(story.updatedAt);
    final sourceText = loc.primarySourceLabel(story);
    final meta = [
      if (sourceText.isNotEmpty) sourceText,
      if (rel.isNotEmpty) rel,
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      onLongPress: onHold,
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: reading.gap(context)),
        padding: EdgeInsets.only(top: lead ? 14 : 20, bottom: 21),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              story.title,
              style: lead
                  ? reading.headline(p.ink, lead: true)
                  : reading.title(p.ink),
            ),
            if (story.why.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                story.why,
                maxLines: lead ? 4 : 2,
                overflow: TextOverflow.ellipsis,
                style: reading.subtitle(p.summary),
              ),
            ],
            if (meta.isNotEmpty || bookmarked) ...[
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (bookmarked) Icon(Icons.bookmark, size: 17, color: p.ink),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
