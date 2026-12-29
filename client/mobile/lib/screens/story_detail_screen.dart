import 'reading_options.dart';
import 'control.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/mobile_models.dart';
import '../services/mobile_api_client.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'opportunity_detail_screen.dart';

class StoryDetailScreen extends StatelessWidget {
  const StoryDetailScreen({
    super.key,
    required this.story,
    required this.controller,
  });

  final MobileStory story;
  final MobileController controller;

  Future<void> _openSourceUrl(BuildContext context, String rawUrl) async {
    if (!MobileApiClient.isSafeExternalUrl(rawUrl)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '原文链接无效或协议不受支持'))),
      );
      return;
    }
    final uri = Uri.parse(rawUrl.trim());
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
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
        final liveStory = controller.storiesById[story.id] ?? story;
        final bookmarked = controller.collections.isBookmarked(liveStory.id);
        final relatedOpps = controller.opportunitiesForStory(liveStory.id);

        final metaParts = <String>[
          if (liveStory.category.isNotEmpty) liveStory.category,
          if (liveStory.updatedAt.isNotEmpty)
            loc.beijingDateTime(liveStory.updatedAt),
        ];

        final summaryParagraphs = paragraphs(liveStory.summary);

        return ReadingDesk(
          controller: controller,
          reference: '${loc.text('重点新闻')} #${liveStory.id} · ${liveStory.title}',
          builder: (ask) => Scaffold(
            appBar: AppBar(
              titleSpacing: 0,
              title: Text(
                loc.text('重点新闻'),
                style: TextStyle(
                  fontSize: 15,
                  fontFamily: "Roboto",
                  fontWeight: FontWeight.w500,
                  color: p.secondary,
                ),
              ),
              actions: [
                CopyArticleButton(storyText(liveStory)),
                ReadingButton(
                  preview: summaryParagraphs.firstOrNull ?? liveStory.why,
                ),
                ask,
                IconButton(
                  tooltip: loc.text(bookmarked ? '取消收藏' : '收藏'),
                  onPressed: () => controller.toggleBookmark(liveStory),
                  icon: Icon(
                    bookmarked
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    size: 20,
                    color: bookmarked ? p.ink : p.secondary,
                  ),
                ),
                const SizedBox(width: 4),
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
                  Text(liveStory.title, style: reading.headline(p.ink)),
                  if (metaParts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      metaParts.join(' · '),
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontFamily: 'Roboto',
                      ),
                    ),
                  ],
                  if (liveStory.why.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: p.accent, width: 2),
                        ),
                      ),
                      child: SelectableText(
                        liveStory.why,
                        style: reading.subtitle(p.summary),
                      ),
                    ),
                  ],
                  if (summaryParagraphs.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Divider(height: 0.7),
                    const SizedBox(height: 18),
                    for (var i = 0; i < summaryParagraphs.length; i++)
                      ReadingParagraph(
                        last: i == summaryParagraphs.length - 1,
                        child: SelectableText(
                          summaryParagraphs[i],
                          style: reading.style(p.ink),
                        ),
                      ),
                  ],
                  if (relatedOpps.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const Divider(height: 0.7),
                    const SizedBox(height: 16),
                    Text(
                      loc.text('关联机会'),
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final opp in relatedOpps)
                      InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => OpportunityDetailScreen(
                              opportunity: opp,
                              controller: controller,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      opp.title,
                                      style: TextStyle(
                                        color: p.ink,
                                        fontSize: 15,
                                        fontFamily: "Roboto",
                                        fontWeight: FontWeight.w600,
                                        height: 1.38,
                                      ),
                                    ),
                                    if (opp.thesis.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        opp.thesis,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.secondary,
                                          fontSize: 13,
                                          height: 1.48,
                                        ),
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
                      ),
                  ],
                  if (liveStory.sources.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    const Divider(height: 0.7),
                    const SizedBox(height: 16),
                    Text(
                      loc.plural('来源 ({0})', liveStory.sources.length),
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final src in liveStory.sources)
                      InkWell(
                        onTap: src.url.isEmpty
                            ? null
                            : () => _openSourceUrl(context, src.url),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      src.title.isNotEmpty
                                          ? src.title
                                          : (src.name.isNotEmpty
                                                ? src.name
                                                : src.url),
                                      style: TextStyle(
                                        color: p.ink,
                                        fontSize: 14,
                                        height: 1.45,
                                      ),
                                    ),
                                    if (src.name.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        src.name,
                                        style: TextStyle(
                                          color: p.muted,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (src.url.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                    color: p.muted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String storyText(MobileStory story) => [
  story.title,
  story.why,
  story.summary,
  for (final s in story.sources)
    [s.name, s.url].where((v) => v.isNotEmpty).join('  '),
].where((s) => s.trim().isNotEmpty).join('\n\n');
