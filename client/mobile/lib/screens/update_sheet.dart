import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/update_service.dart';
import '../theme.dart';

class UpdateBanner extends StatelessWidget {
  const UpdateBanner({
    super.key,
    required this.controller,
    required this.onInspect,
  });

  final UpdateController controller;
  final VoidCallback onInspect;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loc = l10n(context);
    final latest = controller.result?.latestVersion ?? '';
    if (latest.isEmpty) return const SizedBox.shrink();
    return Material(
      color: p.sidebar,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.hairline, width: .7)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            child: Row(
              children: [
                Icon(Icons.system_update_outlined, size: 17, color: p.ink),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    loc.text('发现新版本 v{0}', [latest]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: p.ink,
                  ),
                  onPressed: onInspect,
                  child: Text(loc.text('查看')),
                ),
                IconButton(
                  tooltip: loc.text('暂不提示'),
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 36,
                  ),
                  iconSize: 18,
                  color: p.muted,
                  onPressed: controller.dismissBanner,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showUpdateSheet(
  BuildContext context,
  UpdateController controller, {
  Future<bool> Function(Uri uri)? launcher,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder:
        (sheetCtx) => _UpdateSheetContent(
          controller: controller,
          launcher: launcher,
        ),
  );
}

class _UpdateSheetContent extends StatelessWidget {
  const _UpdateSheetContent({required this.controller, this.launcher});

  final UpdateController controller;
  final Future<bool> Function(Uri uri)? launcher;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final loc = l10n(context);
        final info = controller.result;
        final latest = info?.latestVersion ?? '';
        final hasUpdate = controller.hasUpdate && latest.isNotEmpty;
        final published = loc.releaseDate(info?.publishedAt ?? '');
        final releaseUrl = info?.effectiveReleaseUrl ?? githubReleasesPage;
        final downloadUrl = info?.effectiveDownloadUrl ?? releaseUrl;
        final notes = loc.releaseNotes(info?.releaseNotes ?? '');

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasUpdate
                            ? loc.text('发现新版本 v{0}', [latest])
                            : loc.text('版本更新'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: loc.text('重新检查'),
                      onPressed:
                          controller.checking
                              ? null
                              : () => controller.checkForUpdates(manual: true),
                      icon:
                          controller.checking
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                              : const Icon(Icons.refresh_rounded, size: 20),
                    ),
                    IconButton(
                      tooltip: loc.text('关闭'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      loc.text('当前版本 v{0}', [controller.currentVersion]),
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                    if (published.isNotEmpty)
                      Text(
                        loc.text('发布于 {0}', [published]),
                        style: TextStyle(color: p.muted, fontSize: 13),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (hasUpdate) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 72,
                      maxHeight: 240,
                    ),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.sidebar,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.hairline, width: .8),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          notes.isNotEmpty ? notes : loc.text('该版本暂无更新日志说明。'),
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 13.5,
                            height: 1.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    loc.text('将通过系统浏览器前往 GitHub 官方发布页下载，应用不会自动执行下载代码。'),
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: () async {
                          await controller.ignoreVersion(latest);
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: Text(
                          loc.text('忽略此版本'),
                          style: TextStyle(color: p.muted),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (downloadUrl != releaseUrl)
                            OutlinedButton(
                              onPressed: () async {
                                final ok = await controller.openExternalUpdate(
                                  releaseUrl,
                                  launcher: launcher,
                                );
                                if (!ok && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(tr(context, '无法打开浏览器')),
                                    ),
                                  );
                                }
                              },
                              child: Text(loc.text('发布页')),
                            ),
                          FilledButton(
                            onPressed: () async {
                              final ok = await controller.openExternalUpdate(
                                downloadUrl,
                                launcher: launcher,
                              );
                              if (!ok && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(tr(context, '无法打开下载链接')),
                                  ),
                                );
                              }
                            },
                            child: Text(loc.text('前往下载')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    switch (info?.status) {
                      UpdateStatus.offline =>
                        loc.text('当前离线或无法连接 GitHub，请联网后再试。'),
                      UpdateStatus.error =>
                        info?.error != null
                            ? loc.message(info!.error!)
                            : loc.text('检查更新失败，请稍后再试。'),
                      UpdateStatus.upToDate when info?.noPublicRelease == true =>
                        loc.text('当前已是最新版本，GitHub 暂未发布更新包。'),
                      UpdateStatus.upToDate => loc.text('当前已是最新版本。'),
                      _ => loc.text('点右上角刷新即可检查 GitHub 官方发布。'),
                    },
                    style: TextStyle(
                      color: p.secondary,
                      fontSize: 14,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () async {
                          final ok = await controller.openExternalUpdate(
                            githubReleasesPage,
                            launcher: launcher,
                          );
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(tr(context, '无法打开浏览器'))),
                            );
                          }
                        },
                        child: Text(loc.text('查看 Releases')),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
