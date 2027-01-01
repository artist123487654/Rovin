import 'package:yourradar/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/main.dart';
import 'package:yourradar/screens/desk.dart';
import 'package:yourradar/screens/reading_options.dart';
import 'package:yourradar/services/mobile_store.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/models/mobile_models.dart';

class Reader extends MobileController {
  @override
  MobileStats get currentStats => MobileStats.fromJson({
    'sources': List.generate(
      27,
      (i) => {
        'id': 'rss$i',
        'name': 'RSS $i',
        'fetched': 24,
        'kept': 13,
        'selected': 5,
        'selected_kept': 5,
        'consecutive_errors': i == 2 ? 1 : 0,
      },
    ),
  });
  @override
  Future<void> refreshStats([String? date]) async {}
  String remoteAgent = '';
  int refreshes = 0;
  @override
  Future<void> refreshNews() async {
    refreshes++;
  }

  @override
  bool get bootstrapped => true;
  @override
  bool get isConfigured => true;
  @override
  String get token => 'test';
  @override
  MobileServerConfig get config =>
      const MobileServerConfig(baseUrl: 'http://127.0.0.1:8787');
  @override
  Future<void> refreshHome() async {
    homeRequests++;
    await reconnectGate?.future;
  }

  Completer<void>? reconnectGate;
  int homeRequests = 0;
  @override
  bool get newsLoaded => true;
  @override
  int get newsTotal => stories.length;
  @override
  List<MobileNewsSourceOption> get newsSources => const [
    MobileNewsSourceOption(id: 'a', name: '独立开发者周刊'),
    MobileNewsSourceOption(id: 'b', name: '工程札记'),
  ];
  @override
  Future<List<String>> savedHosts() async => [
    config.baseUrl,
    'https://radar.example.org',
  ];
  @override
  List<MobileNewsListItem> get newsItems => stories
      .map(
        (story) => MobileNewsListItem(
          id: story.id,
          title: story.title,
          titleZh: '',
          sourceId: 'fixture',
          sourceName: story.category,
          sourceCount: 1,
          category: '产品',
          publishedAt: '',
          selected: true,
          summary: story.summary.isNotEmpty ? story.summary : story.why,
          priority: NewsPriority.high,
        ),
      )
      .toList();
  @override
  Future<MobileNewsDetail> fetchNewsDetail(int groupId) async =>
      MobileNewsDetail.fromJson({
        'id': groupId,
        'title': stories.first.title,
        'source_name': '独立开发者周刊',
        'summary': stories.first.summary,
        'url': 'https://example.org/reader',
      });
  @override
  MobilePayload get homePayload => sample;
  @override
  List<MobileStory> get stories => sample.stories;
  @override
  List<MobileOpportunity> get activeOpportunities => sample.activeOpportunities;
  final sample = MobilePayload.fromJson({
    'date': '2026-12-27',
    'brief': '今天有两件事值得留意。离线检索开始走进个人阅读器，几个小团队也在尝试把长文章的批注留在设备上。',
    'opportunities': [
      {
        'id': 'reading',
        'title': '给离线阅读器加上跨文档搜索',
        'thesis': '从自己的收藏开始，试试能否找回那些只记得一句话的文章。',
      },
    ],
    'stories': [
      {
        'id': 1,
        'category': '独立开发者周刊',
        'summary': '电脑里的资料越积越多，最难找的往往是自己读过、却想不起标题的那一篇。这个小工具允许读者从印象最深的一句话开始搜。\n\n测试者把五万份文档放到一台闲置笔记本上，分别记录首次建立索引和之后每日更新的耗时。建议先用自己的中文笔记做一次小规模测试，再决定是否迁移整个资料库。',
        'sources': [
          {
            'name': '独立开发者周刊',
            'title': '在旧笔记本上搭建本地搜索',
            'url': 'https://example.org/reader',
          },
        ],
        'title': '一台旧电脑，也能跑起个人全文搜索',
        'why': '一份公开的测试记录了导入五万份文档的时间和内存占用。',
      },
      {
        'id': 2,
        'category': '开源社区',
        'title': '浏览器批注可以跟着文章一起导出了',
        'why': '导出的 Markdown 文件保留了原文位置，适合接入现有的笔记工作流。',
      },
      {
        'id': 3,
        'category': '设计手记',
        'title': '从空白页开始，怎样让阅读器少打扰用户？',
        'why': '作者记录了三轮访谈，以及读者每天真正使用的四个动作。',
      },
      {
        'id': 4,
        'category': '工程札记',
        'title': '把一周的阅读记录带到另一台设备',
        'why': '首次配对之后，只传输新增的文章和笔记。',
      },
    ],
  });
  @override
  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async => switch (action) {
    'config' => {
      'agent': remoteAgent,
      'triage': '',
      'triageEndpoint': '',
      'triageManaged': false,
      'triageHasKey': false,
      'nativeId': '',
      'endpoint': '',
      'engine': 'opencode',
      'hasKey': false,
      'managed': false,
    },
    'profile' => {'text': data['text'] ?? '# 我的偏好'},
    'models' => {
      'models': ['model-a', 'model-b'],
    },
    'agents' => {
      'instances': [
        {'engine': 'codex', 'label': 'Codex Plus', 'id': '1234567890abcdef'},
      ],
    },
    'native' => {
      'models': ['model-a', 'model-b'],
    },
    'history' => {'turns': []},
    _ => {},
  };
}

class CountingReader extends Reader {
  int histories = 0;

  @override
  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) {
    if (action == 'history') histories++;
    return super.callHost(action, data);
  }
}

void main() {
  testWidgets('idle chat polls only while visible', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final reader = CountingReader();
    await tester.pumpWidget(YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: reader));
    await tester.pump(const Duration(seconds: 4));
    expect(reader.histories, 0);
    await tester.tap(find.text('对话').last);
    await tester.pumpAndSettle();
    expect(reader.histories, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(reader.histories, 2);
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('127.0.0.1:8787'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(reader.histories, 2);
    await tester.pumpWidget(const SizedBox());
    reader.dispose();
  });

  test('RSS line endings preserve soft breaks and one gap per paragraph', () {
    expect(paragraphs('  甲\r\n乙\r\n \r\n\r\n丙\n\n丁  '), ['甲\n乙', '丙', '丁']);
    expect(paragraphs('\r\n   '), isEmpty);
  });

  testWidgets('keystore migrates single host and separates credentials', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('test/vault');
    String? sealed = '{"baseUrl":"https://one","token":"first"}';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'sealMobileToken') {
        sealed = call.arguments as String?;
        return null;
      }
      return sealed;
    });
    final store = MobileStore(channel: channel);
    expect(
      await store.saveToken(
        'second',
        baseUrl: 'https://two',
        persistToken: true,
      ),
      isTrue,
    );
    expect(
      await store.loadToken(persistToken: true, expectedBaseUrl: 'https://one'),
      'first',
    );
    expect(
      await store.loadToken(
        persistToken: true,
        expectedBaseUrl: 'https://two/',
      ),
      'second',
    );
    expect(
      await store.loadToken(
        persistToken: true,
        expectedBaseUrl: 'https://two/other',
      ),
      '',
    );
    await store.forget('https://one');
    expect(await store.hosts(), ['https://two']);
  });

  testWidgets('reading controls anchor the current paragraph', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 690);
    addTearDown(tester.view.reset);
    final controller = ScrollController(initialScrollOffset: 400);
    addTearDown(controller.dispose);
    final previous = reading.size;
    addTearDown(() => reading.size = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: reading,
            builder: (context, _) => ListView(
              controller: controller,
              children: [
                for (int i = 0; i < 20; i++)
                  ReadingParagraph(
                    child: SizedBox(key: ValueKey(i), height: reading.size * 7),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final paragraph = find.byKey(const ValueKey(3));
    final y = tester.getTopLeft(paragraph).dy;
    reading.update(() => reading.size = 21);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(paragraph).dy, closeTo(y, 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('first connection and small phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const YourRadarApp(initialLanguage: AppLanguage.zh));
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用 Rovin'), findsOneWidget);
    await tester.tap(find.text('连接主机'));
    await tester.pumpAndSettle();
    expect(find.text('访问令牌'), findsNothing);
    await tester.tap(find.text('手动连接'));
    await tester.pumpAndSettle();
    expect(find.text('访问令牌'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'http://127.0.0.1:8787',
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.pumpWidget(const SizedBox());
  });

  for (final wide in [false, true]) {
    testWidgets(
      'reading, chat and independent model settings - ${wide ? 'tablet' : 'phone'}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = wide
            ? const Size(735, 920)
            : const Size(360, 844);
        addTearDown(tester.view.reset);
        final font = Platform.environment['RADAR_TEST_FONT'];
        if (font != null) {
          await tester.runAsync(() async {
            final loader = FontLoader('Roboto');
            loader.addFont(
              File(font)
                  .readAsBytes()
                  .then((data) => ByteData.view(data.buffer)),
            );
            await loader.load();
            for (final family in [
              'monospace',
              'Roboto_medium',
              'Ahem',
              'serif',
            ]) {
              final alternate = FontLoader(family);
              alternate.addFont(
                File(font)
                    .readAsBytes()
                    .then((data) => ByteData.view(data.buffer)),
              );
              await alternate.load();
            }
            final icons = FontLoader('MaterialIcons');
            icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
            await icons.load();
          });
        }
        final reader = Reader();
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: reader),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> capture(String name) async {
          if (font != null) {
            await tester.runAsync(() async {
              final box =
                  boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary;
              final image = await box.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await Directory('build/screens').create(recursive: true);
              await File('build/screens/$name-$wide.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
        }

        await capture('home');
        final headline = find.text('一台旧电脑，也能跑起个人全文搜索');
        await tester.longPress(headline);
        await tester.pumpAndSettle();
        expect(find.text('复制文章'), findsOneWidget);
        await capture('actions');
        await tester.tapAt(const Offset(8, 20));
        await tester.pumpAndSettle();
        await tester.tap(find.text('一台旧电脑，也能跑起个人全文搜索'));
        await tester.pumpAndSettle();
        await capture('reader');
        final messenger = tester.binding.defaultBinaryMessenger;
        String? copied;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        });
        await tester.tap(find.byTooltip('复制文章'));
        await tester.pumpAndSettle();
        expect(copied, contains('一台旧电脑，也能跑起个人全文搜索'));
        expect(copied, contains('https://example.org/reader'));
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        await tester.tap(find.byTooltip('阅读排版'));
        await tester.pumpAndSettle();
        expect(
          find.text(paragraphs(reader.stories.first.summary).first),
          findsWidgets,
        );
        await tester.tap(find.text('窄行'));
        await tester.pumpAndSettle();
        await capture('typography');
        await tester.tapAt(const Offset(8, 20));
        await tester.pumpAndSettle();
        expect(find.text('窄行'), findsNothing);
        await tester.tap(find.byTooltip('追问 Agent'));
        await tester.pumpAndSettle();
        await capture('article');
        final composer = find.byType(TextField).last;
        await tester.enterText(composer, '这篇报道\n还有哪些来源？');
        tester.view.viewInsets = const FakeViewPadding(bottom: 315);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(find.byTooltip('发送')).dy,
          lessThan(tester.view.physicalSize.height - 315),
        );
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        {
          await tester.tap(find.byTooltip('返回文章'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('初筛').first);
        await tester.pumpAndSettle();
        await capture('feed');
        await tester.tap(find.text('一台旧电脑，也能跑起个人全文搜索').first);
        await tester.pumpAndSettle();
        await capture('news-reader');
        expect(find.text('读取全文'), findsOneWidget);
        expect(find.text('翻译成中文'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('筛选'));
        await tester.pumpAndSettle();
        await capture('news');
        await tester.tap(find.text('来源').first);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '工程');
        await tester.pumpAndSettle();
        await capture('search');
        await tester.tapAt(const Offset(10, 15));
        await tester.pumpAndSettle();
        await tester.tap(find.text('机会').first);
        await tester.pumpAndSettle();
        await capture('opps');
        await tester.tap(
          find
              .descendant(
                of: find.byType(EditionBar),
                matching: find.byType(TextButton),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(CalendarDatePicker), findsOneWidget);
        await capture('date');
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('批量管理'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('全选'));
        await tester.pumpAndSettle();
        await capture('manage-opps');
        await tester.tap(find.text('删除机会'));
        await tester.pumpAndSettle();
        expect(find.text('撤销'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text('撤销'), findsNothing);
        await tester.tap(find.text('给离线阅读器加上跨文档搜索'));
        await tester.pumpAndSettle();
        expect(find.text('暂无'), findsNothing);
        expect(find.text('核心判断'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        reader.remoteAgent = 'gpt-6.3-astra';
        await tester.tap(find.text('对话').first);
        await tester.pumpAndSettle();
        final input = find.byType(TextField).last;
        await tester.enterText(input, '保留我的草稿');
        await tester.pumpAndSettle();
        await capture('composer');
        expect(find.byTooltip('命令审批'), findsOneWidget);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('选择模型'));
        await tester.pumpAndSettle();
        expect(find.text('gpt-6.3-astra'), findsWidgets);
        await tester.tap(find.text('模型设置'));
        await tester.pumpAndSettle();
        expect(find.text('研究与对话'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('保留我的草稿'), findsOneWidget);
        final start = tester.getTopLeft(input).dy;
        tester.view.viewInsets = const FakeViewPadding(bottom: 1);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(input).dy, closeTo(start, 1));
        tester.view.viewInsets = const FakeViewPadding(bottom: 316);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(find.byTooltip('发送')).dy,
          lessThan(tester.view.physicalSize.height - 316),
        );
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(find.text('保留我的草稿'), findsOneWidget);
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(reader.refreshes, 1);
        reader.remoteAgent = 'changed-on-another-device';
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(find.text('API Key'), findsNothing);
        expect(find.text('研究与对话'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await capture('settings');
        Future<void> openSettingsPage(String label, String page) async {
          await tester.tap(find.text(label));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 65));
          final view = find.byKey(ValueKey(page));
          final start = tester.getTopLeft(view).dx;
          await tester.pumpAndSettle();
          expect(start, greaterThan(tester.getTopLeft(view).dx));
        }

        await openSettingsPage('模型设置', 'models');
        await tester.pumpAndSettle();
        expect(find.text(reader.remoteAgent), findsOneWidget);
        reader.remoteAgent = '';
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(find.text('初筛/翻译模型'), findsOneWidget);
        expect(find.text('研究与对话'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        for (final field in tester.widgetList<TextField>(
          find.byType(TextField),
        )) {
          expect(field.controller?.text, isEmpty);
        }
        await capture('models');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await openSettingsPage('主机管理', 'hosts');
        await tester.pumpAndSettle();
        expect(find.text('https://radar.example.org'), findsOneWidget);
        expect(find.text('扫码连接'), findsOneWidget);
        expect(find.text('粘贴邀请'), findsOneWidget);
        await capture('hosts');
        final before = reader.homeRequests;
        reader.reconnectGate = Completer<void>();
        await tester.tap(find.text('重新连接').first);
        await tester.pump();
        expect(find.text('连接中…'), findsWidgets);
        expect(find.text('已连接'), findsNothing);
        reader.reconnectGate!.complete();
        await tester.pumpAndSettle();
        expect(reader.homeRequests, before + 1);
        expect(find.text('访问令牌'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.text('手动连接'));
        await tester.pumpAndSettle();
        expect(find.text('访问令牌'), findsOneWidget);
        await capture('manual');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('关于我'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '我在关注独立开发');
        await tester.pumpAndSettle();
        await capture('profile');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text('已保存到当前主机'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('模型设置'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('初筛/翻译模型'));
        await tester.pumpAndSettle();
        await capture('triage-provider');
        await tester.tap(find.text('选择服务商'));
        await tester.pumpAndSettle();
        await capture('providers');
        await tester.tap(find.text('通义千问'));
        await tester.pumpAndSettle();
        expect(
          find.text('https://dashscope.aliyuncs.com/compatible-mode/v1'),
          findsOneWidget,
        );

        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('运行统计'));
        await tester.pumpAndSettle();
        await capture('report');
        await tester.tap(find.byTooltip('前一天'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('选日'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('回今天'));
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.byTooltip('下一页')),
          alignment: 0.45,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('2 / 3'), findsOneWidget);
        await capture('stats');
        await tester.tap(find.byTooltip('仅看最近异常'));
        await tester.pumpAndSettle();
        expect(find.text('1 / 1'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('模型设置'));
        await tester.pumpAndSettle();
        for (final role in ['初筛/翻译模型', '研究与对话']) {
          await tester.tap(find.text(role));
          await tester.pumpAndSettle();
          if (role == '研究与对话') {
            await tester.tap(find.text('Agent 接入方式'));
            await tester.pumpAndSettle();
            await capture('agent-engines');
            await tester.tap(find.text('Codex Plus'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.text('选择模型').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('model-a').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('完成'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Codex Plus'), findsOneWidget);
        await capture('dual-model');
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(find.text('model-a'), findsNWidgets(2));
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('主机管理'));
        await tester.pumpAndSettle();
        expect(find.text('模型设置尚未保存'), findsOneWidget);
        await tester.tap(find.text('返回'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('暖米'));
        await tester.tap(find.byTooltip('暖米'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).last, const Offset(0, 400));
        await tester.pumpAndSettle();
        await capture('sand');
        await tester.tap(find.byTooltip('炭黑'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await capture('dark');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }
}
