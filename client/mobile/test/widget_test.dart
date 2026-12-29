import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/main.dart';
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
        'fetched': 1,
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
  Future<void> refreshHome() async {}
  @override
  Future<void> ensureNewsLoaded() async {}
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
          priority: NewsPriority.high,
        ),
      )
      .toList();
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
      'endpoint': '',
      'engine': 'opencode',
      'hasKey': false,
      'managed': false,
    },
    'profile' => {'text': data['text'] ?? '# 我的偏好'},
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
    await tester.pumpWidget(YourRadarApp(mobileController: reader));
    await tester.pump(const Duration(seconds: 4));
    expect(reader.histories, 0);
    await tester.tap(find.text('对话').last);
    await tester.pumpAndSettle();
    expect(reader.histories, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(reader.histories, 2);
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('127.0.0.1:8787'), findsOneWidget);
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
    await tester.pumpWidget(const YourRadarApp());
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用 Rovin'), findsOneWidget);
    await tester.tap(find.text('连接主机'));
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
            child: YourRadarApp(mobileController: reader),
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
        await tester.tap(find.text('给离线阅读器加上跨文档搜索'));
        await tester.pumpAndSettle();
        expect(find.text('暂无'), findsNothing);
        expect(find.text('核心判断'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('对话').first);
        await tester.pumpAndSettle();
        final input = find.byType(TextField).last;
        await tester.enterText(input, '保留我的草稿');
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
        expect(find.text('Agent 模型'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await capture('settings');
        await tester.tap(find.text('模型设置'));
        await tester.pumpAndSettle();
        expect(find.text(reader.remoteAgent), findsOneWidget);
        reader.remoteAgent = '';
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(find.text('初筛模型'), findsOneWidget);
        expect(find.text('Agent 模型'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(4));
        for (final field in tester.widgetList<TextField>(
          find.byType(TextField),
        )) {
          expect(field.controller?.text, isEmpty);
        }
        await capture('models');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('主机管理'));
        await tester.pumpAndSettle();
        expect(find.text('https://radar.example.org'), findsOneWidget);
        await tester.tap(find.text('添加主机'));
        await tester.pumpAndSettle();
        await capture('hosts');
        await tester.tap(find.text('取消'));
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
        await tester.tap(find.text('选择服务商'));
        await tester.pumpAndSettle();
        await capture('providers');
        await tester.tap(find.text('通义千问'));
        await tester.pumpAndSettle();
        expect(
          find.text('https://dashscope.aliyuncs.com/compatible-mode/v1'),
          findsOneWidget,
        );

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
        await tester.ensureVisible(find.text('OpenCode'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OpenCode'));
        await tester.pumpAndSettle();
        expect(find.text('使用共享 API 连接'), findsOneWidget);
        await tester.tapAt(const Offset(8, 20));
        await tester.pumpAndSettle();
        expect(find.text('使用共享 API 连接'), findsNothing);
        await tester.enterText(find.byType(TextField).at(2), 'model-a');
        await tester.enterText(find.byType(TextField).at(3), 'model-a');
        await tester.pump();
        expect(find.text('模型重复'), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(3), 'model-b');
        await tester.pump();
        await tester.tap(find.text('重点').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置').last);
        await tester.pumpAndSettle();
        expect(find.text('model-a'), findsOneWidget);
        expect(find.text('model-b'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('主机管理'));
        await tester.pumpAndSettle();
        expect(find.text('模型设置尚未保存'), findsOneWidget);
        await tester.tap(find.text('返回'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('切换到夜间模式'));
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
