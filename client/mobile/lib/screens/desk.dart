import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';

import 'package:flutter_svg/flutter_svg.dart';

import '../services/mobile_controller.dart';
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
    this.note = '',
    this.actions = const [],
    this.refresh,
    this.loading = false,
    this.brand = false,
    this.onBrand,
  });
  final String title, note;
  final List<Widget> actions;
  final VoidCallback? refresh, onBrand;
  final bool loading, brand;
  @override
  Size get preferredSize => Size.fromHeight(brand ? 72 : 62);
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SafeArea(
      bottom: false,
      child: Container(
        height: brand ? 72 : 62,
        padding: const EdgeInsets.only(left: 20, right: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: brand ? p.ink : p.hairline,
              width: brand ? 2 : 1,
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
                    child: const SizedBox(height: 50, child: Masthead()),
                  ),
                ),
              )
            else
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 23,
                          color: p.ink,
                          letterSpacing: -.5,
                        ),
                      ),
                    ),
                    if (note.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(
                        note,
                        style: TextStyle(fontSize: 13, color: p.muted),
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
  });
  final String title, body, label;
  final VoidCallback action;
  final IconData? icon;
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
