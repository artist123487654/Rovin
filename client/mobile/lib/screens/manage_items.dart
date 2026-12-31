import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/mobile_controller.dart';
import '../theme.dart';

Future<void> manageItems(
  BuildContext context,
  MobileController c, {
  required bool saved,
}) async {
  final host = c.config.baseUrl;
  final stories = c.bookmarkedStories;
  final items = saved
      ? stories.map((e) => e.title).toList()
      : c.activeOpportunities.map((e) => e.title).toList();
  final ids = c.activeOpportunities.map((e) => e.id).toList();
  final chosen = <int>{};
  final label = tr(context, saved ? '取消收藏' : '删除机会');
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(tr(ctx, '取消')),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        l10n(ctx).plural('已选 {0} 条', chosen.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => update(() {
                      if (chosen.length == items.length) {
                        chosen.clear();
                      } else {
                        chosen.addAll(Iterable.generate(items.length));
                      }
                    }),
                    child: Text(
                      tr(ctx, chosen.length == items.length ? '清空' : '全选'),
                    ),
                  ),
                ],
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (_, i) => CheckboxListTile(
                    value: chosen.contains(i),
                    title: Text(
                      items[i],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        chosen.add(i);
                      } else {
                        chosen.remove(i);
                      }
                    }),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: chosen.isEmpty
                        ? null
                        : () => Navigator.pop(ctx, true),
                    style: TextButton.styleFrom(
                      foregroundColor: saved
                          ? AppPalette.of(ctx).accent
                          : AppPalette.of(ctx).coral,
                    ),
                    icon: Icon(
                      saved
                          ? Icons.bookmark_remove_outlined
                          : Icons.delete_outline_rounded,
                      size: 18,
                    ),
                    label: Text(label),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted || host != c.config.baseUrl) return;
  final messenger = ScaffoldMessenger.of(context);
  Future<void> apply(bool undo) async {
    if (host != c.config.baseUrl) return;
    if (saved) {
      await c.changeBookmarks([for (final i in chosen) stories[i]], undo);
    } else {
      await c.callHost('opportunities', {
        'ids': [for (final i in chosen) ids[i]],
        'restore': undo,
      });
      await c.refreshHome();
    }
  }

  try {
    await apply(false);
    if (context.mounted) {
      final loc = l10n(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            persist: false,
            behavior: SnackBarBehavior.fixed,
            content: Text(loc.plural('已处理 {0} 条', chosen.length)),
            action: SnackBarAction(
              label: loc.text('撤销'),
              onPressed: () async {
                try {
                  await apply(true);
                } catch (_) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(loc.text('无法撤销，请检查主机连接'))),
                  );
                }
              },
            ),
          ),
        );
    }
  } catch (_) {
    if (context.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr(context, '请检查主机版本及连接'))),
      );
    }
  }
}
