import 'dart:async';

import 'reading_options.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/mobile_controller.dart';
import '../services/update_service.dart';
import '../theme.dart';
import 'intelligence_tab.dart';
import 'control.dart';
import 'news_tab.dart';
import 'opportunities_tab.dart';
import 'update_sheet.dart';

class MobileHomeScreen extends StatefulWidget {
  const MobileHomeScreen({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.language = AppLanguage.system,
    this.onLanguageChanged,
    this.controller,
    this.updateController,
  });

  final AppThemeMode themeMode;
  final Future<void> Function(AppThemeMode mode) onThemeModeChanged;
  final AppLanguage language;
  final Future<void> Function(AppLanguage language)? onLanguageChanged;
  final MobileController? controller;
  final UpdateController? updateController;

  @override
  State<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends State<MobileHomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _appearance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    value: 1,
  );
  late final _fade = _appearance
      .drive(CurveTween(curve: Curves.easeOut))
      .drive(Tween(begin: .76, end: 1.0));
  late final MobileController _controller;
  late final bool _ownsController;
  late final UpdateController _updateController;
  late final bool _ownsUpdateController;
  int _tabIndex = 0;
  Timer? _dayCheck;
  void _checkDate() {
    if (_controller.followsToday &&
        _controller.isArchive &&
        !_controller.loadingHome &&
        _controller.homeError == null &&
        _controller.isConfigured) {
      unawaited(_controller.refreshHome());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? MobileController();
    _dayCheck = Timer.periodic(const Duration(minutes: 1), (_) => _checkDate());
    _ownsUpdateController = widget.updateController == null;
    _updateController = widget.updateController ?? UpdateController();
    if (!_controller.bootstrapped) {
      _controller.bootstrap();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_updateController.checkForUpdates(manual: false));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.interfaceLanguage = Localizations.localeOf(context).languageCode;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkDate();
      unawaited(_updateController.checkForUpdates(manual: false));
    }
  }

  @override
  void dispose() {
    _dayCheck?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _appearance.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    if (_ownsUpdateController) {
      _updateController.dispose();
    }
    super.dispose();
  }

  static const icons = [
    Icons.newspaper_outlined,
    Icons.article_outlined,
    Icons.lightbulb_outline_rounded,
    Icons.chat_bubble_outline_rounded,
    Icons.settings_outlined,
  ];
  static const activeIcons = [
    Icons.newspaper_rounded,
    Icons.article_rounded,
    Icons.lightbulb_rounded,
    Icons.chat_bubble_rounded,
    Icons.settings_rounded,
  ];
  static const labels = ['重点', '初筛', '机会', '对话', '设置'];
  void _switchTab(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_tabIndex == index) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() => _tabIndex = index);
    if (!MediaQuery.disableAnimationsOf(context)) _appearance.forward(from: 0);
    if (index == 0 || index == 2) unawaited(_controller.ensureHomeLoaded());
    if (index == 1) unawaited(_controller.ensureNewsLoaded());
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: reading, builder: (ctx, _) => body(ctx));
  Widget body(BuildContext context) {
    final p = AppPalette.of(context);
    void configure() => _switchTab(4);
    final view = IndexedStack(
      index: _tabIndex,
      children: [
        IntelligenceTab(
          controller: _controller,
          onGoToOpportunities: () => _switchTab(2),
          onGoToConfig: configure,
          onNews: () => _switchTab(1),
        ),
        NewsTab(
          controller: _controller,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onGoToConfig: configure,
        ),
        OpportunitiesTab(controller: _controller, onGoToConfig: configure),
        ChatTab(
          controller: _controller,
          active: _tabIndex == 3,
          onConfig: configure,
        ),
        SettingsTab(
          active: _tabIndex == 4,
          controller: _controller,
          updateController: _updateController,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          language: widget.language,
          onLanguageChanged: widget.onLanguageChanged,
        ),
      ],
    );
    // Keep a stable bar footprint. Scaffold takes the larger of this and
    // the IME inset as the keyboard moves, including its first and last frame.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: FadeTransition(
        opacity: _fade,
        child: Column(
          children: [
            ListenableBuilder(
              listenable: _updateController,
              builder: (ctx, _) => _updateController.shouldShowBanner
                  ? UpdateBanner(
                      controller: _updateController,
                      onInspect: () => showUpdateSheet(ctx, _updateController),
                    )
                  : const SizedBox.shrink(),
            ),
            Expanded(child: view),
          ],
        ),
      ),
      bottomNavigationBar: IgnorePointer(
        ignoring: keyboard,
        child: ExcludeSemantics(
          excluding: keyboard,
          child: Material(
            color: p.surface,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.hairline, width: .7)),
              ),
              child: SafeArea(
                maintainBottomViewPadding: true,
                top: false,
                child: SizedBox(
                  height: 56,
                  child: ListenableBuilder(
                    listenable: _updateController,
                    builder: (_, _) => Row(
                      children: [
                        for (var i = 0; i < labels.length; i++)
                          Expanded(child: _bottomItem(i, p)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomItem(int i, AppPalette p) {
    final active = i == _tabIndex;
    final color = active ? p.ink : p.muted;
    final showBadge = i == 4 && _updateController.hasUnignoredUpdate;
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => _switchTab(i),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: TweenAnimationBuilder<Color?>(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 140),
            tween: ColorTween(end: color),
            builder: (_, tint, _) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      active ? activeIcons[i] : icons[i],
                      color: tint,
                      size: 20,
                    ),
                    if (showBadge)
                      Positioned(
                        top: -2,
                        right: -4,
                        child: Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: p.amber,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2.5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      l10n(context).navLabel(i),
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: tint,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
