import 'manage_items.dart';
import 'reading_options.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';
import 'story_detail_screen.dart';

class SavedStoriesScreen extends StatelessWidget {
  const SavedStoriesScreen({super.key, required this.controller});

  final MobileController controller;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final title = loc.text('我的收藏');

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final stories = controller.bookmarkedStories;

        return Scaffold(
          appBar: AppBar(
            title: Text('$title (${stories.length})'),
            actions: [
              if (stories.isNotEmpty)
                IconButton(
                  tooltip: loc.text('批量管理'),
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () =>
                      manageItems(context, controller, saved: true),
                ),
            ],
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(0.7),
              child: Divider(height: 0.7),
            ),
          ),
          body: stories.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Text(
                      loc.text('暂无收藏。点开任意情报即可收藏并保存在本机。'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13.5,
                        height: 1.6,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 28),
                  itemCount: stories.length,
                  separatorBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Divider(height: 0.7),
                  ),
                  itemBuilder: (context, index) {
                    final s = stories[index];
                    return InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => StoryDetailScreen(
                            story: s,
                            controller: controller,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: reading.gap(context),
                          vertical: 16,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.title, style: reading.title(p.ink)),
                                  if (s.why.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      s.why,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: reading.subtitle(p.summary),
                                    ),
                                  ],
                                  if (loc.primarySourceLabel(s).isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text(
                                      [
                                        loc.primarySourceLabel(s),
                                        if (s.updatedAt.isNotEmpty)
                                          loc.relativeIso(s.updatedAt),
                                      ].where((e) => e.isNotEmpty).join(' · '),
                                      style: TextStyle(
                                        color: p.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: loc.text('取消收藏'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => controller.toggleBookmark(s),
                              icon: Icon(
                                Icons.bookmark_rounded,
                                size: 18,
                                color: p.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
