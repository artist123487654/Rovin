import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/l10n/app_localizations.dart';
import 'package:yourradar/main.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/services/mobile_api_client.dart';
import 'package:yourradar/services/update_service.dart';

class _BilingualFixtureController extends MobileController {
  _BilingualFixtureController()
    : super(clock: () => DateTime.utc(2026, 12, 27));

  String hostLanguage = 'en';
  int languageWrites = 0;
  final List<Map<String, dynamic>> chatTurns = [
    {
      'id': 1,
      'source': 'user',
      'prompt': '请帮我保留原始中文提问不要翻译',
      'status': 'interrupted',
      'reply': '这是原始助手回复内容',
      'activity': {
        'tools': [
          {'id': 't1', 'title': 'radar publish', 'status': 'done'},
          {'id': 't2', 'title': 'radar fetch', 'status': 'running'},
        ],
      },
    },
  ];

  @override
  bool get bootstrapped => true;

  @override
  bool get isConfigured => true;

  @override
  String get token => 'fixture-token';

  @override
  MobileServerConfig get config =>
      const MobileServerConfig(baseUrl: 'http://127.0.0.1:8787');

  @override
  Future<void> refreshHome() async {}

  @override
  Future<void> refreshNews() async {}

  @override
  Future<void> ensureNewsLoaded() async {}

  @override
  Future<void> refreshStats([String? date]) async {}

  @override
  bool get newsLoaded => true;

  @override
  int get newsTotal => 2;

  @override
  Future<List<String>> savedHosts() async => [
    config.baseUrl,
    'https://radar.example.org',
  ];

  @override
  List<MobileNewsSourceOption> get newsSources => const [
    MobileNewsSourceOption(id: 's1', name: '独立开发者周刊'),
    MobileNewsSourceOption(id: 's2', name: 'Engineering Notes'),
  ];

  @override
  List<MobileNewsListItem> get newsItems => const [
    MobileNewsListItem(
      id: 101,
      title: 'Original English Article Title',
      titleZh: '这是一条保留原样的中文新闻标题',
      sourceId: 's1',
      sourceName: '独立开发者周刊',
      sourceCount: 3,
      category: 'Tech',
      publishedAt: '2026-12-27T01:00:00Z',
      selected: true,
      priority: NewsPriority.urgent,
    ),
  ];

  @override
  Future<MobileNewsDetail> fetchNewsDetail(int groupId) async =>
      const MobileNewsDetail(
        id: 101,
        title: 'Original English Article Title',
        titleZh: '这是一条保留原样的中文新闻标题',
        category: 'Tech',
        publishedAt: '2026-12-27T01:00:00Z',
        firstSeenAt: '2026-12-27T01:00:00Z',
        sourceId: 's1',
        sourceName: '独立开发者周刊',
        url: 'https://example.org/news/101',
        summary: 'Raw summary content stays untranslated.',
        content: 'Raw full text paragraph stays untranslated.',
        contentZh: '原始中文译文段落保持不变。',
        selected: true,
        selectedWhy: 'Why selected data stays untranslated.',
        priority: NewsPriority.urgent,
        sources: [
          MobileNewsDetailSource(
            sourceId: 's1',
            name: '独立开发者周刊',
            title: 'Source Headline',
            url: 'https://example.org/news/101',
            publishedAt: '2026-12-27T01:00:00Z',
            summary: '',
            content: '',
          ),
        ],
      );

  @override
  MobileStats get currentStats => MobileStats.fromJson({
    'fetched': 120,
    'kept': 35,
    'selected': 6,
    'pending': 4,
    'undigested_kept': 12,
    'cost_cny': 0.1234,
    'research': {
      'automatic': {'tokens': 0, 'cost_cny': 0.45},
      'chat': {'tokens': 278},
    },
    'month_to_date': {
      'screening': {
        'tokens': 2417921,
        'prompt_tokens': 2200000,
        'cached_tokens': 510000,
        'completion_tokens': 217921,
      },
    },
    'prompt_tokens': 45000,
    'completion_tokens': 3200,
    'cached_tokens': 12000,
    'batches_ok': 5,
    'batches_failed': 1,
    'sources': [
      {
        'id': 's1',
        'name': '独立开发者周刊',
        'fetched': 10,
        'kept': 5,
        'selected': 2,
        'consecutive_errors': 1,
        'last_fetch_at': '2026-12-27T01:00:00Z',
      },
      {
        'id': 's2',
        'name': 'Engineering Notes',
        'fetched': 8,
        'kept': 4,
        'selected': 1,
        'consecutive_errors': 0,
        'last_fetch_at': '2026-12-27T01:00:00Z',
      },
    ],
  });

  final MobilePayload _payload = MobilePayload.fromJson({
    'date': '2026-12-27',
    'generated_at': '2026-12-27T01:00:00Z',
    'brief': '这是保持原样的每日简报正文数据，不会被 UI 本地化篡改。',
    'opportunities': [
      {
        'id': 'opp-1',
        'title': '保留原样的机会标题',
        'kind': 'Product',
        'status': 'tracking',
        'thesis': '核心判断数据保持原样。',
        'counter': '反证路径数据保持原样。',
        'verify': '验证路径数据保持原样。',
        'url': 'https://example.org/opp',
        'updated_at': '2026-12-27T01:00:00Z',
        'story_ids': [1],
      },
      {
        'id': 'opp-2',
        'title': '已归档机会标题',
        'kind': 'Product',
        'status': 'archived',
        'thesis': '归档条目。',
        'updated_at': '2026-12-26T01:00:00Z',
        'story_ids': [],
      },
    ],
    'stories': [
      {
        'id': 1,
        'category': '独立开发者周刊',
        'title': '保留原样的重点新闻标题',
        'why': '保留原样的推荐理由文本。',
        'summary': '保留原样的正文摘要。',
        'updated_at': '2026-12-27T01:00:00Z',
        'sources': [
          {'name': '独立开发者周刊', 'title': '来源文章一', 'url': 'https://example.org/1'},
          {
            'name': 'Engineering Notes',
            'title': 'Source Two',
            'url': 'https://example.org/2',
          },
        ],
      },
    ],
  });

  @override
  MobilePayload get homePayload => _payload;

  @override
  List<MobileStory> get stories => _payload.stories;

  @override
  List<MobileOpportunity> get opportunities => _payload.opportunities;

  @override
  List<MobileOpportunity> get activeOpportunities =>
      _payload.activeOpportunities;

  @override
  List<MobileOpportunity> get archivedOpportunities =>
      _payload.archivedOpportunities;

  @override
  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async => switch (action) {
    'language' => {
      'contentLanguage': hostLanguage = data['contentLanguage'],
      'write': ++languageWrites,
    },
    'config' => {
      'contentLanguage': hostLanguage,
      'agent': '',
      'triage': '',
      'endpoint': '',
      'engine': 'opencode',
      'hasKey': false,
      'managed': false,
    },
    'profile' => {'text': '# 我的 ME.md 原文保持不变'},
    'history' => {'turns': chatTurns},
    _ => {},
  };
}

UpdateController _updateControllerWithRelease() {
  final client = MockClient(
    (_) async => http.Response.bytes(
      utf8.encode(
        jsonEncode([
          {
            'tag_name': 'v1.8.0',
            'name': 'Rovin v1.8.0',
            'body': 'Raw GitHub release notes stay untouched.',
            'html_url':
                'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
            'published_at': '2026-12-29T08:00:00Z',
            'assets': [
              {
                'name': 'rovin-v1.8.0-universal-release.apk',
                'browser_download_url': 'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-universal-release.apk',
              },
            ],
          },
        ]),
      ),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  );
  return UpdateController(httpClient: client, currentVersionOverride: '1.7.0');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AppLocalizations formats dates, plurals, statuses and errors cleanly',
    () async {
      await initializeDateFormatting('en');
      await initializeDateFormatting('zh');
      const zh = AppLocalizations(Locale('zh'));
      const en = AppLocalizations(Locale('en'));

      // Cross-platform unified terms & registry checks
      expect(
        AppLocalizations.nativeNameForLocale(const Locale('en')),
        'English',
      );
      expect(AppLocalizations.nativeNameForLocale(const Locale('zh')), '简体中文');
      expect(en.text('今日重点'), 'Highlights');
      expect(en.text('初筛新闻'), 'News Feed');
      expect(en.text('潜在机会'), 'Opportunities');
      expect(en.text('我的收藏'), 'Saved');
      expect(en.text('关于我'), 'About Me');
      expect(en.text('初筛/翻译模型'), 'Screening / translation model');
      expect(en.text('对话模型'), 'Chat model');
      expect(en.text('运行统计'), 'Activity');
      expect(en.text('主机连接'), 'Hosts');
      expect(en.text('主机管理'), 'Hosts');

      // Locale resolution
      expect(
        AppLocalizations.resolveLocale(AppLanguage.zh),
        const Locale('zh'),
      );
      expect(
        AppLocalizations.resolveLocale(AppLanguage.en),
        const Locale('en'),
      );
      expect(
        AppLocalizations.resolveLocale(
          AppLanguage.system,
          const Locale('en', 'US'),
        ),
        const Locale('en'),
      );
      expect(
        AppLocalizations.resolveLocale(
          AppLanguage.system,
          const Locale('zh', 'CN'),
        ),
        const Locale('zh'),
      );
      expect(
        AppLocalizations.resolveLocale(AppLanguage.system, const Locale('ja')),
        const Locale('en'),
      );

      // Dates
      expect(zh.shortDate('2026-12-27'), '12月27日   星期日');
      expect(en.shortDate('2026-12-27'), 'Sun, Dec 27');
      expect(zh.articleDateTime('2026-12-27T09:30:00'), '2026-12-27 09:30');
      expect(en.articleDateTime('2026-12-27T09:30:00'), 'Dec 27, 2026, 09:30');

      // Relative time & plurals
      final ref = DateTime.utc(2026, 12, 27, 12, 0, 0);
      expect(en.relativeIso('2026-12-27T11:59:40Z', now: ref), 'Just now');
      expect(en.relativeIso('2026-12-27T11:59:00Z', now: ref), '1 min ago');
      expect(en.relativeIso('2026-12-27T11:55:00Z', now: ref), '5 mins ago');
      expect(en.relativeIso('2026-12-27T11:00:00Z', now: ref), '1 hr ago');
      expect(en.relativeIso('2026-12-27T09:00:00Z', now: ref), '3 hrs ago');
      expect(en.relativeIso('2026-12-26T12:00:00Z', now: ref), 'Yesterday');
      expect(en.relativeIso('2026-12-24T12:00:00Z', now: ref), '3 days ago');
      expect(en.relativeIso('2026-12-10T01:00:00Z', now: ref), 'Dec 10');

      // Status labels & pass-through for unknown custom values
      expect(en.opportunityStatusLabel('tracking'), 'Tracking');
      expect(en.opportunityStatusLabel('archived'), 'Archived');
      expect(en.opportunityStatusLabel('CustomStatus'), 'CustomStatus');

      // Error translation & preservation of non-UI text
      expect(
        en.message('访问令牌无效或未授权（HTTP 401）'),
        'Invalid or unauthorized access token (HTTP 401).',
      );
      expect(
        en.message('检查更新失败 (HTTP 503)'),
        'Update check failed (HTTP 503).',
      );
      expect(
        en.message('Arbitrary server payload text'),
        'Arbitrary server payload text',
      );
    },
  );

  testWidgets(
    'language switch updates UI live, persists across restart, and preserves content data',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _BilingualFixtureController();
      final updates = _updateControllerWithRelease();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      // Default is Chinese.
      expect(find.text('今日重点'), findsOneWidget);
      expect(find.text('重点'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);

      // Switch to English in Settings.
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      expect(find.text('界面语言'), findsOneWidget);
      await tester.tap(find.text('界面语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      // Immediate live switch without restart.
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('News'), findsOneWidget);
      expect(find.text('Ideas'), findsOneWidget);
      expect(find.text('Chat'), findsOneWidget);

      // Persisted in SharedPreferences.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppLocalizations.storageKey), 'en');

      // Simulated app restart loads persisted English language.
      final restartedLang = AppLanguage.fromKey(
        prefs.getString(AppLocalizations.storageKey),
      );
      expect(restartedLang, AppLanguage.en);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        YourRadarApp(
          mobileController: controller,
          updateController: updates,
          initialLanguage: restartedLang,
        ),
      );
      await tester.pumpAndSettle();

      // Home opens in English while preserving Chinese news/brief data untouched.
      expect(find.text('Highlights'), findsOneWidget);
      expect(find.text('Sun, Dec 27'), findsOneWidget);
      expect(find.text('Daily Brief'), findsOneWidget);
      expect(find.text('保留原样的重点新闻标题'), findsOneWidget);
      expect(find.text('这是保持原样的每日简报正文数据，不会被 UI 本地化篡改。'), findsOneWidget);
      expect(find.textContaining('独立开发者周刊 · 2 sources'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'narrow phone (320px) English walkthrough across all screens has zero overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);

      final controller = _BilingualFixtureController();
      final updates = _updateControllerWithRelease();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.2),
          ),
          child: YourRadarApp(
            mobileController: controller,
            updateController: updates,
            initialLanguage: AppLanguage.en,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Update banner & sheet in English
      expect(find.text('Update available: v1.8.0'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(
        find.text('Raw GitHub release notes stay untouched.'),
        findsOneWidget,
      );
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Release page'), findsOneWidget);
      expect(find.text('Ignore version'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Story detail & Reading Typography
      await tester.tap(find.text('保留原样的重点新闻标题'));
      await tester.pumpAndSettle();
      expect(find.text('Highlight'), findsOneWidget);
      expect(find.text('Related opportunities'), findsOneWidget);
      expect(find.text('Sources (2)'), findsOneWidget);
      await tester.tap(find.byTooltip('Reading Typography'));
      await tester.pumpAndSettle();
      expect(find.text('Reading Typography'), findsOneWidget);
      expect(find.text('Sans'), findsOneWidget);
      expect(find.text('Serif'), findsOneWidget);
      expect(find.text('Wide'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('Narrow'), findsOneWidget);
      await tester.tapAt(const Offset(10, 20));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // News Feed tab & detail
      await tester.tap(find.text('News').last);
      await tester.pumpAndSettle();
      expect(find.text('News Feed'), findsOneWidget);
      expect(find.text('Showing all 1 item'), findsOneWidget);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Source'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Urgent'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('这是一条保留原样的中文新闻标题'), findsNothing);
      await tester.tap(find.text('Original English Article Title'));
      await tester.pumpAndSettle();
      expect(find.text('Bilingual'), findsNothing);
      expect(find.text('原始中文译文段落保持不变。'), findsNothing);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('RSS Summary'), findsOneWidget);
      expect(find.text('Full Text'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Source (1)'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Opportunities tab & detail
      await tester.tap(find.text('Ideas').last);
      await tester.pumpAndSettle();
      expect(find.text('Opportunities'), findsOneWidget);
      expect(find.text('Archived (1)'), findsOneWidget);
      expect(find.textContaining('1 linked story'), findsOneWidget);
      await tester.tap(find.text('保留原样的机会标题'));
      await tester.pumpAndSettle();
      expect(find.text('Thesis'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Counter-thesis'), findsOneWidget);
      expect(find.text('How to verify'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Linked story (1)'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Chat tab with interrupted turn & pluralized tool cue (preserves user/reply data)
      await tester.tap(find.text('Chat').last);
      await tester.pumpAndSettle();
      expect(find.text('请帮我保留原始中文提问不要翻译'), findsOneWidget);
      expect(find.text('这是原始助手回复内容'), findsOneWidget);
      expect(find.text('Interrupted'), findsOneWidget);
      expect(
        find.text('2 tool calls · 1 done · 1 interrupted'),
        findsOneWidget,
      );
      expect(find.text('Auto'), findsOneWidget);

      // Settings -> Run Statistics -> Model Settings -> Providers -> Profile
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('About Me'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Activity'), findsOneWidget);
      expect(find.text('Fetched'), findsOneWidget);
      expect(find.text('Token usage'), findsOneWidget);
      expect(find.textContaining('¥'), findsNothing);
      expect(find.text('Month to date'), findsOneWidget);
      expect(find.text('2,417,921'), findsOneWidget);
      await tester.tap(find.text('48,200'));
      await tester.pumpAndSettle();
      expect(find.text('33,000'), findsOneWidget);
      expect(find.text('1,690,000'), findsOneWidget);
      expect(find.textContaining('¥'), findsNothing);
      await tester.tap(find.text('48,200'));
      await tester.pumpAndSettle();
      expect(find.text('33,000'), findsNothing);
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('RSS Sources (2)'), findsOneWidget);
      expect(find.text('1 consecutive failure'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).last, const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Model Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Model Settings'), findsOneWidget);
      expect(find.text('Host content language'), findsOneWidget);
      expect(controller.languageWrites, 0);
      await tester.ensureVisible(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('简体中文').last);
      await tester.pumpAndSettle();
      expect(controller.hostLanguage, 'zh');
      expect(controller.languageWrites, 1);
      expect(find.text('Host content language'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(find.text('Screening / translation model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screening / translation model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose provider'));
      await tester.pumpAndSettle();
      expect(find.text('Qwen'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      await tester.tap(find.text('Qwen'));
      await tester.pumpAndSettle();
      expect(
        find.text('https://dashscope.aliyuncs.com/compatible-mode/v1'),
        findsOneWidget,
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).last, const Offset(0, 500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About Me'));
      await tester.pumpAndSettle();
      expect(find.text('Help Rovin know you better'), findsOneWidget);
      expect(find.text('# 我的 ME.md 原文保持不变'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets('fresh install follows platform changes without modifying the host', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final device = tester.binding.platformDispatcher;
    addTearDown(device.clearLocaleTestValue);
    device.localeTestValue = const Locale('en', 'US');
    expect(AppLanguage.fromKey(null), AppLanguage.system);
    await tester.pumpWidget(const YourRadarApp());
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Rovin'), findsOneWidget);
    device.localeTestValue = const Locale('zh', 'CN');
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用 Rovin'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('host language and cached translations stay separate from UI language', () async {
    final client = MobileApiClient(httpClient: MockClient((request) async {
      expect(request.headers['Accept-Language'], 'en-US');
      expect(request.url.queryParameters['target'], 'en');
      return http.Response.bytes(utf8.encode(jsonEncode({
        'id': 4, 'title': 'Nouvelles', 'title_zh': '新闻',
        'title_en': 'News', 'content_language': 'en',
        'content_en': 'Released today', 'content_zh': '今天发布',
      })), 200);
    }));
    addTearDown(client.close);
    final article = await client.translateNews(
      baseUrl: 'https://example.org', token: 'fixture', groupId: 4, target: 'en',
    );
    expect(article.headline('zh'), 'News');
    expect(article.translationFor('en'), 'Released today');
    expect(article.translationFor('zh'), '今天发布');
    final legacy = MobileNewsListItem.fromJson({'title': 'News', 'title_zh': '新闻'});
    expect(legacy.headline('en'), 'News');
    expect(legacy.headline('zh'), '新闻');
    const en = AppLocalizations(Locale('en'));
    const zh = AppLocalizations(Locale('zh'));
    const notes = '## English\r\nFixed.\r\n## 简体中文\r\n已修复。';
    expect(en.releaseNotes(notes), 'Fixed.');
    expect(zh.releaseNotes(notes), '已修复。');
    expect(en.message('未能识别二维码，请对准二维码重新拍摄'), contains('QR code'));
    expect(en.message('连接失败：Offline'), 'Connection failed: Offline');
    const original = '原始模型回答';
    const timeout = '审批超时';
    final activity = {'systemNotes': [{'text': timeout, 'code': 'approval_timeout'}]};
    expect(en.systemReply(original, activity), original);
    expect(en.systemReply('$original\n$timeout', activity), startsWith('$original\nApproval expired.'));
    expect(en.systemReply('本次需要额外授权的操作已拒绝。', null), contains('denied'));
  });

  testWidgets('disconnected settings also exposes Language switcher', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const YourRadarApp(initialLanguage: AppLanguage.zh));
    await tester.pumpAndSettle();

    expect(find.text('欢迎使用 Rovin'), findsOneWidget);
    await tester.tap(find.text('连接主机'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('界面语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Connect host'), findsOneWidget);
    expect(find.text('Scan QR'), findsOneWidget);
    expect(find.text('Paste invite'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
