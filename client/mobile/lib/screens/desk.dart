import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';

import 'package:flutter_svg/flutter_svg.dart';

import '../services/mobile_controller.dart';
import '../models/mobile_models.dart';
import 'saved_stories_screen.dart';
import 'stats_tab.dart';

class BookMark extends StatelessWidget {
  const BookMark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/swift.svg',
    width: size,
    height: size,
    excludeFromSemantics: true,
    colorFilter: ColorFilter.mode(AppPalette.of(context).ink, BlendMode.srcIn),
  );
}

class Masthead extends StatelessWidget {
  const Masthead({super.key});
  @override
  Widget build(BuildContext context) => FittedBox(
    alignment: Alignment.centerLeft,
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const BookMark(size: 34),
        const SizedBox(width: 7),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: SvgPicture.asset(
            'assets/rovin.svg',
            width: 111,
            semanticsLabel: 'Rovin',
            colorFilter: ColorFilter.mode(
              AppPalette.of(context).ink,
              BlendMode.srcIn,
            ),
          ),
        ),
      ],
    ),
  );
}

void library(BuildContext context, MobileController c) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SavedStoriesScreen(controller: c)),
  );
}

void statistics(BuildContext context, MobileController c) {
  c.refreshStats();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) =>
          StatsTab(controller: c, onGoToConfig: () => Navigator.pop(ctx)),
    ),
  );
}

class ReadingHeader extends StatelessWidget implements PreferredSizeWidget {
  const ReadingHeader(
    this.title, {
    super.key,
    this.titleWidget,
    this.compact = false,
    this.note = '',
    this.actions = const [],
    this.refresh,
    this.loading = false,
    this.brand = false,
    this.onBrand,
  });
  final bool compact;
  final Widget? titleWidget;
  final String title, note;
  final List<Widget> actions;
  final VoidCallback? refresh, onBrand;
  final bool loading, brand;
  @override
  Size get preferredSize => Size.fromHeight(
    brand
        ? 64
        : compact
        ? 50
        : 54,
  );
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SafeArea(
      bottom: false,
      child: Container(
        height: brand
            ? 64
            : compact
            ? 50
            : 54,
        padding: const EdgeInsets.only(left: 20, right: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: brand ? p.ink : p.hairline,
              width: brand ? 1.5 : 0.7,
            ),
          ),
        ),
        child: Row(
          children: [
            if (brand)
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    onTap: onBrand,
                    child: const SizedBox(height: 46, child: Masthead()),
                  ),
                ),
              )
            else
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child:
                          titleWidget ??
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 19,
                              color: p.ink,
                              letterSpacing: -.3,
                            ),
                          ),
                    ),
                    if (note.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        note,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          color: p.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ...actions,
            if (refresh != null) _Reload(refresh!, loading),
          ],
        ),
      ),
    );
  }
}

class QuietPage extends StatelessWidget {
  const QuietPage({
    super.key,
    required this.title,
    required this.body,
    required this.label,
    required this.action,
    this.icon,
    this.secondary,
    this.refreshAction = false,
  });
  final String title, body, label;
  final VoidCallback action;
  final IconData? icon;
  final bool refreshAction;
  final Widget? secondary;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Align(
            alignment: const Alignment(0, -.28),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 392),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon == null)
                      const BookMark(size: 72)
                    else
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, size: 32, color: p.accent),
                      ),
                    const SizedBox(height: 22),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.secondary,
                        fontSize: 14,
                        height: 1.65,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (refreshAction)
                      OutlinedButton.icon(
                        onPressed: action,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.ink,
                          side: BorderSide(color: p.hairline),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(label),
                      )
                    else if (icon == Icons.cloud_off_outlined ||
                        label == tr(context, '重试'))
                      FilledButton.icon(
                        onPressed: action,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(116, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(label),
                      )
                    else
                      FilledButton.icon(
                        onPressed: action,
                        label: Text(label),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      ),
                    if (secondary != null) ...[
                      const SizedBox(height: 6),
                      secondary!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Reload extends StatefulWidget {
  const _Reload(this.run, this.loading);
  final VoidCallback run;
  final bool loading;
  @override
  State<_Reload> createState() => _ReloadState();
}

class _ReloadState extends State<_Reload> {
  double turns = 0;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr(context, '刷新'),
    onPressed: widget.loading
        ? null
        : () {
            setState(() => turns++);
            widget.run();
          },
    icon: AnimatedRotation(
      turns: turns,
      duration: const Duration(milliseconds: 580),
      curve: Curves.easeInOut,
      child: const Icon(Icons.refresh_rounded, size: 21),
    ),
  );
}

/// Shared by Highlights and Opportunities. Activity keeps a separate date.
class EditionBar extends StatelessWidget {
  const EditionBar(this.controller, {super.key, this.highlights = false});
  final bool highlights;
  final MobileController controller;

  @override
  Widget build(BuildContext context) {
    final loc = l10n(context);
    final today = parseYmd(controller.todayYmd)!;
    final day = parseYmd(controller.editionDate) ?? today;
    final delta = today.difference(day).inDays;
    final date = formatYmd(day);
    final label = delta == 0
        ? loc.text('今天')
        : delta == 1
        ? loc.text('昨天')
        : '';
    final first = DateTime.utc(2025);
    void step(int n) =>
        controller.selectEdition(formatYmd(day.add(Duration(days: n))));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (highlights && delta == 0) ...[
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              loc.text('今日重点'),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppPalette.of(context).ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        IconButton(
          tooltip: loc.text('前一天'),
          icon: const Icon(Icons.chevron_left, size: 21),
          onPressed: day.isAfter(first) ? () => step(-1) : null,
        ),
        Flexible(
          child: TextButton(
            onPressed: () async {
              final picked = await showCompactDatePicker(
                context: context,
                initialDate: day.isAfter(today) ? today : day,
                firstDate: day.isBefore(first) ? day : first,
                lastDate: today,
                helpText: "${loc.text('选择阅读日期')} · UTC+8",
                cancelText: loc.text('取消'),
                confirmText: loc.text('确定'),
              );
              if (context.mounted && picked != null) {
                await controller.selectEdition(formatYmd(picked));
              }
            },
            child: Text(
              [
                if (label.isNotEmpty && !(highlights && delta == 0)) label,
                day.year == today.year ? loc.shortDate(date) : date,
              ].join(' · '),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppPalette.of(context).ink,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: loc.text('后一天'),
          icon: const Icon(Icons.chevron_right, size: 21),
          onPressed: delta > 0 ? () => step(1) : null,
        ),
        if (delta != 0)
          TextButton(
            onPressed: () => controller.selectEdition(controller.todayYmd),
            child: Text(loc.text('回今天')),
          ),
      ],
    );
  }
}
