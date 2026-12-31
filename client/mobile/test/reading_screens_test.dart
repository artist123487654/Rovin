import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yourradar/l10n/app_localizations.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/screens/daily_brief_section.dart';
import 'package:yourradar/screens/intelligence_tab.dart';
import 'package:yourradar/screens/news_detail_screen.dart';
import 'package:yourradar/screens/news_tab.dart';
import 'package:yourradar/screens/opportunities_tab.dart';
import 'package:yourradar/screens/opportunity_detail_screen.dart';
import 'package:yourradar/screens/reading_options.dart';
import 'package:yourradar/screens/research_memo.dart';
import 'package:yourradar/screens/story_detail_screen.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/theme.dart';

class _TestReadingController extends MobileController {
  _TestReadingController({
    MobilePayload? payload,
    List<MobileNewsListItem>? news,
    bool newsHasMore = false,
    String? newsError,
    String edition = '2026-12-27',
  }) : _home = payload,
       _news = news ?? const [],
       _hasMore = newsHasMore,
       _err = newsError,
       _editionDay = edition,
       super(clock: () => DateTime.utc(2026, 12, 27, 10, 0));

  MobilePayload? _home;
  final List<MobileNewsListItem> _news;
  final bool _hasMore;
  String? _err;
  String _editionDay;
  int loadMoreCalls = 0;
  MobileNewsDetail? detailOverride;

  void switchEditionForTest(String day, MobilePayload payload) {
    _editionDay = day;
    _home = payload;
    notifyListeners();
  }

  void setNewsErrorForTest(String? err) {
    _err = err;
    notifyListeners();
  }

  @override
  bool get bootstrapped => true;

  @override
  bool get isConfigured => true;

  @override
  String get token => 'test-token';

  @override
  MobileServerConfig get config =>
      const MobileServerConfig(baseUrl: 'http://127.0.0.1:8787');

  @override
  String get editionDate => _editionDay;

  @override
  bool get isArchive => _editionDay != todayYmd;

  @override
  MobilePayload? get homePayload => _home;

  @override
  List<MobileStory> get stories => _home?.stories ?? const [];

  @override
  List<MobileOpportunity> get opportunities => _home?.opportunities ?? const [];

  @override
  List<MobileOpportunity> get activeOpportunities =>
      _home?.activeOpportunities ?? const [];

  @override
  List<MobileOpportunity> get archivedOpportunities =>
      _home?.archivedOpportunities ?? const [];

  @override
  bool get newsLoaded => true;

  @override
  int get newsTotal => _news.length + (_hasMore ? 30 : 0);

  @override
  bool get newsHasMore => _hasMore;

  @override
  String? get newsError => _err;

  @override
  List<MobileNewsListItem> get newsItems => _news;

  @override
  Future<void> refreshHome() async {}

  @override
  Future<void> refreshNews() async {}

  @override
  Future<void> loadMoreNews() async {
    loadMoreCalls++;
  }

  @override
  Future<MobileNewsDetail> fetchNewsDetail(int groupId) async =>
      detailOverride ??
      MobileNewsDetail(
        id: groupId,
        title: 'Original Headline',
        titleZh: '中文译文标题',
        category: 'Tech',
        publishedAt: '2026-12-27T01:00:00Z',
        firstSeenAt: '2026-12-27T01:00:00Z',
        sourceId: 's1',
        sourceName: '工程札记',
        url: 'https://example.org/news/$groupId',
        summary: 'Summary paragraph.',
        content: 'Body paragraph.',
        contentZh: '',
        selected: true,
        selectedWhy: '入选理由也应遵循阅读排版设置。',
        priority: NewsPriority.high,
        sources: const [],
      );
}

Widget _wrapApp(Widget child, {Locale locale = const Locale('zh')}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: AppPalette.buildTheme(AppThemeMode.paper),
    home: ListenableBuilder(
      listenable: reading,
      builder: (context, _) => child,
    ),
  );
}

void main() {
  test(
    'parseDailyBrief handles plain text and appended timestamped briefs',
    () {
      expect(parseDailyBrief('   '), isEmpty);

      final plain = parseDailyBrief('今天只有一段简报。');
      expect(plain, hasLength(1));
      expect(plain.first.heading, isEmpty);
      expect(plain.first.blocks.map((b) => b.text).toList(), ['今天只有一段简报。']);

      final appended = parseDailyBrief(
        '## 08:30 早间汇总\n'
        '芯片供应链出现新报价。\n'
        '- 重点一\n'
        '- 重点二\n\n'
        '---\n\n'
        '[14:20] 午间补充\n'
        '第二条观察更新。\n\n'
        '【19:05】晚间追加：收尾说明。',
      );
      expect(appended, hasLength(3));
      expect(appended[0].heading, '08:30 早间汇总');
      expect(appended[0].blocks.length, 3);
      expect(appended[0].blocks[1].isBullet, isTrue);
      expect(appended[0].blocks[1].text, '重点一');
      expect(appended[1].heading, '14:20');
      expect(appended[1].blocks.first.text, contains('午间补充'));
      expect(appended[2].heading, '19:05');
      expect(appended[2].blocks.first.text, '晚间追加：收尾说明。');
    },
  );

  testWidgets(
    'DailyBriefSection expands appended entries and resets when switching edition',
    (tester) async {
      final ctrl = _TestReadingController(
        edition: '2026-12-27',
        payload: MobilePayload.fromJson({
          'date': '2026-12-27',
          'generated_at': '2026-12-27T09:00:00Z',
          'brief': '## 09:00\n早间简报正文。\n\n---\n\n## 16:30\n下午追加的**关键更新**。',
          'stories': const [],
          'opportunities': const [],
        }),
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        _wrapApp(
          IntelligenceTab(
            controller: ctrl,
            onGoToOpportunities: () {},
            onGoToConfig: () {},
            onNews: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Collapsed initially: shows first entry and Expand control.
      expect(find.text('今日简报'), findsOneWidget);
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('16:30'), findsNothing);

      // Expand to read appended afternoon entry.
      await tester.tap(find.text('展开'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
      expect(find.text('16:30'), findsOneWidget);
      expect(find.textContaining('关键更新', findRichText: true), findsOneWidget);

      // Switch to yesterday's archive edition: expanded state resets cleanly.
      ctrl.switchEditionForTest(
        '2026-12-26',
        MobilePayload.fromJson({
          'date': '2026-12-26',
          'generated_at': '2026-12-26T12:00:00Z',
          'brief': '[08:00] 昨日早报。\n\n[20:00] 昨日晚间追加。',
          'stories': const [],
          'opportunities': const [],
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('当日简报'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('20:00'), findsNothing);
    },
  );

  testWidgets(
    'ResearchMemoRow & OpportunityDetailScreen show hierarchy without empty tags',
    (tester) async {
      final minimalOpp = MobileOpportunity.fromJson({
        'id': 'minimal',
        'title': '极简线索标题',
        'thesis': '仅有核心判断，没有其他字段。',
      });
      final richChallenge = MobileOpportunity.fromJson({
        'id': 'risk-1',
        'title': '算力租赁价格下行的潜在挑战',
        'kind': '风险挑战',
        'status': 'verifying',
        'thesis': '第一段核心判断。\n\n第二段补充判断。',
        'counter': '头部厂商可能通过长约锁价缓冲跌幅。',
        'verify': '对比未来两周二级市场 Spot 报价曲线。',
        'updated_at': '2026-12-27T08:00:00Z',
        'story_ids': [10],
      });
      final story = MobileStory.fromJson({
        'id': 10,
        'title': '云厂商公布新季度资本开支',
        'why': '资本开支增速放缓。',
        'summary': '正文摘要。',
        'category': '财经观察',
        'updated_at': '2026-12-27T07:00:00Z',
        'sources': const [],
      });

      final ctrl = _TestReadingController(
        payload: MobilePayload(
          date: '2026-12-27',
          generatedAt: '2026-12-27T09:00:00Z',
          brief: '',
          stories: [story],
          opportunities: [richChallenge, minimalOpp],
          stats: MobileStats.empty,
        ),
      );
      addTearDown(ctrl.dispose);

      // 1. Minimal opportunity renders zero empty badges or fabricated status/labels.
      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: ResearchMemoRow(opportunity: minimalOpp, onTap: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(ResearchMemoRow),
          matching: find.byType(Card),
        ),
        findsNothing,
      );
      final loc = l10n(tester.element(find.byType(ResearchMemoRow)));
      expect(loc.opportunityKindLabel('opportunity'), '机会');
      expect(loc.opportunityKindLabel('risk'), '风险');
      expect(loc.opportunityKindLabel('自定义方向'), '自定义方向');
      expect(find.text('极简线索标题'), findsOneWidget);
      expect(find.text('仅有核心判断，没有其他字段。'), findsOneWidget);
      expect(find.text('观察中'), findsNothing);
      expect(find.text('反证路径'), findsNothing);
      expect(find.text('验证路径'), findsNothing);

      // 2. OpportunitiesTab renders challenge summary and evidence count.
      await tester.pumpWidget(
        _wrapApp(OpportunitiesTab(controller: ctrl, onGoToConfig: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ResearchMemoRow), findsNWidgets(2));
      expect(find.text('风险挑战'), findsOneWidget);
      expect(find.textContaining('待验证'), findsOneWidget);
      expect(find.textContaining('关联 1 条'), findsOneWidget);
      expect(find.textContaining('头部厂商可能通过长约锁价缓冲跌幅'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(ResearchMemoRow),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );

      // 3. OpportunityDetailScreen splits multi-paragraph thesis & shows hierarchy cleanly.
      await tester.pumpWidget(
        _wrapApp(
          OpportunityDetailScreen(opportunity: richChallenge, controller: ctrl),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('核心判断'), findsOneWidget);
      expect(find.text('第一段核心判断。'), findsOneWidget);
      expect(find.text('第二段补充判断。'), findsOneWidget);
      expect(find.text('反证路径'), findsOneWidget);
      expect(find.text('头部厂商可能通过长约锁价缓冲跌幅。'), findsOneWidget);
      expect(find.text('验证路径'), findsOneWidget);

      // 4. StoryDetailScreen renders related opportunities as ResearchMemoRow.
      await tester.pumpWidget(
        _wrapApp(StoryDetailScreen(story: story, controller: ctrl)),
      );
      await tester.pumpAndSettle();
      expect(find.text('关联机会'), findsOneWidget);
      expect(find.byType(ResearchMemoRow), findsOneWidget);
    },
  );

  testWidgets(
    'NewsTab follows ReadingOptions typography and paginates large lists safely',
    (tester) async {
      final prevSize = reading.size;
      final prevBook = reading.book;
      addTearDown(() {
        reading.size = prevSize;
        reading.book = prevBook;
      });

      final manyItems = List.generate(
        120,
        (i) => MobileNewsListItem(
          id: i + 1,
          title: 'Raw Title $i',
          titleZh: '初筛新闻标题 #$i',
          sourceId: 's1',
          sourceName: '科技日报',
          sourceCount: 1,
          category: '科技',
          publishedAt: '2026-12-27T08:00:00Z',
          selected: i == 0,
          summary: '这是第 $i 条新闻的摘要内容。',
          priority: i == 0 ? NewsPriority.urgent : NewsPriority.normal,
        ),
      );

      final ctrl = _TestReadingController(news: manyItems, newsHasMore: true);
      addTearDown(ctrl.dispose);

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

      // Lazy building: item #119 is not built when at the top of 120 items.
      expect(find.text('初筛新闻标题 #0'), findsOneWidget);
      expect(find.text('初筛新闻标题 #119'), findsNothing);

      // Typography follows reading options dynamically.
      Text titleWidget() => tester.widget<Text>(find.text('初筛新闻标题 #0'));
      Text summaryWidget() => tester.widget<Text>(find.text('这是第 0 条新闻的摘要内容。'));
      expect(titleWidget().style?.fontSize, reading.size + 1);
      expect(summaryWidget().style?.fontSize, reading.size - 1);

      reading.update(() {
        reading.size = 20;
        reading.book = true;
      });
      await tester.pumpAndSettle();

      expect(titleWidget().style?.fontSize, 21);
      expect(titleWidget().style?.fontFamily, 'serif');
      expect(summaryWidget().style?.fontSize, 19);
      expect(summaryWidget().style?.fontFamily, 'serif');

      // Scroll to bottom triggers loadMoreNews.
      final listFinder = find.byType(ListView).first;
      await tester.scrollUntilVisible(
        find.text('加载更多'),
        800,
        scrollable: find.descendant(
          of: listFinder,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.loadMoreCalls, greaterThanOrEqualTo(1));

      // When newsError is present, scrolling near bottom must NOT loop loadMoreNews.
      final callsBeforeError = ctrl.loadMoreCalls;
      ctrl.setNewsErrorForTest('连接情报服务超时，请检查网络或服务状态');
      await tester.pumpAndSettle();

      await tester.drag(listFinder, const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(ctrl.loadMoreCalls, callsBeforeError);

      // Explicit tap on footer Retry triggers loadMoreNews once.
      await tester.tap(find.text('重试').last);
      await tester.pumpAndSettle();
      expect(ctrl.loadMoreCalls, callsBeforeError + 1);
    },
  );

  testWidgets('NewsDetailScreen selectedWhy follows ReadingOptions', (
    tester,
  ) async {
    final prevSize = reading.size;
    addTearDown(() => reading.size = prevSize);

    final ctrl = _TestReadingController();
    addTearDown(ctrl.dispose);

    const item = MobileNewsListItem(
      id: 42,
      title: 'Original Headline',
      titleZh: '中文译文标题',
      sourceId: 's1',
      sourceName: '工程札记',
      sourceCount: 1,
      category: 'Tech',
      publishedAt: '2026-12-27T01:00:00Z',
      selected: true,
      summary: 'Summary paragraph.',
      priority: NewsPriority.high,
    );

    reading.update(() => reading.size = 19);

    await tester.pumpWidget(
      _wrapApp(
        NewsDetailScreen(
          item: item,
          controller: ctrl,
          themeMode: AppThemeMode.paper,
          onThemeModeChanged: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final whyWidget = tester.widget<SelectableText>(
      find.ancestor(
        of: find.text('入选理由也应遵循阅读排版设置。'),
        matching: find.byType(SelectableText),
      ),
    );
    expect(whyWidget.style?.fontSize, 18);
  });
}
