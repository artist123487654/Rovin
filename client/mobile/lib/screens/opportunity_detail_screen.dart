import 'reading_options.dart';
import 'control.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_api_client.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'story_detail_screen.dart';

class OpportunityDetailScreen extends StatelessWidget {
  const OpportunityDetailScreen({
    super.key,
    required this.opportunity,
    required this.controller,
  });

  final MobileOpportunity opportunity;
  final MobileController controller;

  Future<void> _openUrl(BuildContext context, String rawUrl) async {
    if (!MobileApiClient.isSafeExternalUrl(rawUrl)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '链接无效或协议不受支持'))),
      );
      return;
    }
    try {
      await launchUrl(
        Uri.parse(rawUrl.trim()),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, '无法打开外部浏览器'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final live = controller.opportunities.firstWhere(
          (o) => o.id == opportunity.id,
          orElse: () => opportunity,
        );
        final storiesMap = controller.storiesById;

        final meta = <String>[
          if (live.kind.isNotEmpty) live.kind,
          loc.opportunityStatusLabel(live.status),
          if (live.updatedAt.isNotEmpty) loc.beijingDateTime(live.updatedAt),
        ].join(' · ');

        return ReadingDesk(
          controller: controller,
          reference: '${loc.text('机会详情')} ${live.id} · ${live.title}',
          builder: (ask) => Scaffold(
            appBar: AppBar(
              titleSpacing: 0,
              title: Text(
                live.kind.isNotEmpty ? live.kind : loc.text('机会详情'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontFamily: "Roboto",
                  fontWeight: FontWeight.w500,
                  color: p.secondary,
                ),
              ),
              actions: [
                CopyArticleButton(
                  [
                    live.title,
                    live.thesis,
                    live.counter,
                    live.verify,
                    live.url,
                  ].where((s) => s.trim().isNotEmpty).join('\n\n'),
                ),
                ReadingButton(
                  preview: live.thesis.isEmpty ? live.title : live.thesis,
                ),
                ask,
                if (live.url.isNotEmpty &&
                    MobileApiClient.isSafeExternalUrl(live.url))
                  IconButton(
                    tooltip: loc.text('打开参考链接'),
                    onPressed: () => _openUrl(context, live.url),
                    icon: Icon(
                      Icons.open_in_new_rounded,
                      size: 19,
                      color: p.secondary,
                    ),
                  ),
              ],
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(0.7),
                child: Divider(height: 0.7),
              ),
            ),
            body: SafeArea(
              child: ListView(
                padding: reading.padding(context),
                children: [
                  Text(live.title, style: reading.headline(p.ink)),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      meta,
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontFamily: 'Roboto',
                      ),
                    ),
                  ],
                  for (final section in [
                    (loc.text('核心判断'), live.thesis, true),
                    (loc.text('反证路径'), live.counter, false),
                    (loc.text('验证路径'), live.verify, false),
                  ])
                    if (section.$2.trim().isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _SectionBlock(
                        label: section.$1,
                        body: section.$2,
                        borderColor: section.$3 ? p.ink : p.hairline,
                      ),
                    ],
                  if (live.url.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    const Divider(height: 0.7),
                    InkWell(
                      onTap: () => _openUrl(context, live.url),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                live.url,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.accent,
                                  fontSize: 13,
                                  fontFamily: 'Roboto',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 16,
                              color: p.accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (live.storyIds.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Divider(height: 0.7),
                    const SizedBox(height: 16),
                    Text(
                      loc.plural('关联新闻 ({0})', live.storyIds.length),
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < live.storyIds.length; i++) ...[
                      _buildLinkedStoryRow(
                        context,
                        p,
                        live.storyIds[i],
                        storiesMap[live.storyIds[i]],
                      ),
                      if (i != live.storyIds.length - 1)
                        const Divider(height: 0.7),
                    ],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLinkedStoryRow(
    BuildContext context,
    AppPalette p,
    int storyId,
    MobileStory? story,
  ) {
    final loc = l10n(context);
    if (story == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          loc.text('关联情报 #{0}（不在近 30 天精选列表中）', [storyId]),
          style: TextStyle(color: p.muted, fontSize: 13),
        ),
      );
    }
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              StoryDetailScreen(story: story, controller: controller),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    story.title,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 15,
                      fontFamily: "Roboto",
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                  if (story.why.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      story.why,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.secondary,
                        fontSize: 13,
                        height: 1.48,
                      ),
                    ),
                  ],
                  if (loc.primarySourceLabel(story).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      loc.primarySourceLabel(story),
                      style: TextStyle(color: p.muted, fontSize: 11.5),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: p.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionBlock extends StatelessWidget {
  const _SectionBlock({
    required this.label,
    required this.body,
    required this.borderColor,
  });

  final String label;
  final String body;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: p.muted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: borderColor, width: 2)),
          ),
          child: ReadingParagraph(
            last: true,
            child: SelectableText(body, style: reading.style(p.ink)),
          ),
        ),
      ],
    );
  }
}
