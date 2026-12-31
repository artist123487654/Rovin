import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yourradar/l10n/app_localizations.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/screens/desk.dart';
import 'package:yourradar/screens/news_tab.dart';
import 'package:yourradar/screens/stats_tab.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/theme.dart';

class _DateTestController extends MobileController {
  String pickedEdition = '2026-12-27';
  String pickedNewsDate = '';
  String pickedStatsDate = '2026-12-27';

  @override
  bool get bootstrapped => true;

  @override
  bool get isConfigured => true;

  @override
  String get todayYmd => '2026-12-27';

  @override
  String get editionDate => pickedEdition;

  @override
  String get newsDate => pickedNewsDate;

  @override
  String get statsDate => pickedStatsDate;

  @override
  bool get newsLoaded => true;

  @override
  List<MobileNewsListItem> get newsItems => const [];

  @override
  MobileStats get currentStats => MobileStats.fromJson(const {'sources': []});

  @override
  Future<void> selectEdition(String date) async {
    pickedEdition = date;
    notifyListeners();
  }

  @override
  Future<void> setNewsFilter({
    NewsScope? scope,
    String? q,
    String? date,
    String? source,
    NewsPriority? priority,
    bool clearPriority = false,
  }) async {
    if (date != null) pickedNewsDate = date;
    notifyListeners();
  }

  @override
  Future<void> selectStatsDate(String date) async {
    pickedStatsDate = date;
    notifyListeners();
  }
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: AppPalette.buildTheme(AppThemeMode.paper),
    home: child,
  );
}

void main() {
  testWidgets(
    'compact date picker keeps keyboard focus when viewInsets change and accepts manual input',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);

      DateTime? picked;
      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    picked = await showCompactDatePicker(
                      context: context,
                      initialDate: DateTime(2026, 12, 27),
                      firstDate: DateTime(2025, 1, 1),
                      lastDate: DateTime(2026, 12, 27),
                      helpText: l10n(context).text('选择阅读日期'),
                      cancelText: l10n(context).text('取消'),
                      confirmText: l10n(context).text('确定'),
                    );
                  },
                  child: const Text('打开日期'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('打开日期'));
      await tester.pumpAndSettle();

      // Compact dialog without Transform.scale shrinking and with CalendarDatePicker
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      for (final transform in tester.widgetList<Transform>(
        find.ancestor(
          of: find.byType(CalendarDatePicker),
          matching: find.byType(Transform),
        ),
      )) {
        expect(transform.transform.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
      }
      final cardSize = tester.getSize(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(cardSize.width, lessThanOrEqualTo(320));

      // Switch to manual edit mode
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode?.hasFocus, isTrue);

      // Simulate soft keyboard opening: focus must NOT be lost!
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
        isTrue,
      );

      // Invalid date keeps dialog open
      await tester.enterText(find.byType(TextField), '2026-02-30');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      // Out of range date keeps dialog open
      await tester.enterText(find.byType(TextField), '2024-05-01');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      // Valid manual input returns the chosen date
      await tester.enterText(find.byType(TextField), '2026-12-20');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 12, 20));
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'compact date picker handles small phone, large text scale, and cancel',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      addTearDown(tester.view.reset);

      DateTime? picked = DateTime(2026, 1, 1);
      await tester.pumpWidget(
        _wrapApp(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 620),
              textScaler: TextScaler.linear(1.25),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      picked = await showCompactDatePicker(
                        context: context,
                        initialDate: DateTime(2026, 12, 27),
                        firstDate: DateTime(2025, 1, 1),
                        lastDate: DateTime(2026, 12, 27),
                        cancelText: '取消',
                        confirmText: '确定',
                      );
                    },
                    child: const Text('选日'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('选日'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'all three date entry points (EditionBar, NewsTab, StatsTab) use unified compact picker',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final ctrl = _DateTestController();
      addTearDown(ctrl.dispose);

      // 1. EditionBar (desk.dart)
      await tester.pumpWidget(
        _wrapApp(Scaffold(body: EditionBar(ctrl))),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(EditionBar),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2026-12-18');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(ctrl.pickedEdition, '2026-12-18');

      // 2. NewsTab (news_tab.dart)
      await tester.pumpWidget(
        _wrapApp(
          NewsTab(
            controller: ctrl,
            themeMode: AppThemeMode.paper,
            onThemeModeChanged: (_) async {},
            onGoToConfig: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('筛选'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日期'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2026-12-19');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(ctrl.pickedNewsDate, '2026-12-19');

      // 3. StatsTab (stats_tab.dart)
      await tester.pumpWidget(
        _wrapApp(
          StatsTab(controller: ctrl, onGoToConfig: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-12-27'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        '2026-12-21',
      );
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(ctrl.pickedStatsDate, '2026-12-21');
    },
  );

  testWidgets('QuietPage sync-error retry button uses refresh icon instead of arrow', (
    tester,
  ) async {
    var retried = 0;
    await tester.pumpWidget(
      _wrapApp(
        Scaffold(
          body: QuietPage(
            title: '暂时无法同步',
            body: '网络不可用',
            label: '重试',
            action: () => retried++,
            icon: Icons.cloud_off_outlined,
            secondary: TextButton(onPressed: () {}, child: const Text('检查连接')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(retried, 1);
  });

  testWidgets('QuietPage refreshAction uses OutlinedButton with refresh icon', (
    tester,
  ) async {
    var refreshed = 0;
    await tester.pumpWidget(
      _wrapApp(
        Scaffold(
          body: QuietPage(
            title: '无法同步机会',
            body: '请求超时',
            label: '刷新',
            refreshAction: true,
            action: () => refreshed++,
            icon: Icons.lightbulb_outline_rounded,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(refreshed, 1);
  });
}
