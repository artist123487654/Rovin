import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/l10n/app_localizations.dart';
import 'package:yourradar/main.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/services/update_service.dart';

class _ThreadChatController extends MobileController {
  String mainThread = 'main';
  final List<Map<String, dynamic>> threadEntries = [
    {'thread': 'main', 'title': '主会话', 'named': 0, 'deleted': null},
    {
      'thread': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      'title': '芯片专题调研',
      'named': 1,
      'deleted': null,
    },
  ];
  final List<Map<String, dynamic>> deletedEntries = [
    {
      'thread': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      'title': '旧草稿会话',
      'named': 1,
      'deleted': 1767000000.0,
    },
  ];
  final Map<String, List<Map<String, dynamic>>> turnsByThread = {
    'main': [
      {
        'id': 1,
        'source': 'user',
        'prompt': '今天有什么值得关注？',
        'status': 'done',
        'reply': '这是主会话的回复。',
        'activity': {
          'started': 1767060000000,
          'elapsed': 12400,
          'model': 'gpt-5.4',
          'tools': {},
          'usage': {
            'promptTokens': 12000,
            'completionTokens': 850,
            'cachedTokens': 9000,
            'totalTokens': 12850,
            'costCny': 0.0123,
          },
        },
      },
    ],
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa': [
      {
        'id': 2,
        'source': 'user',
        'prompt': '梳理芯片供应链变化',
        'status': 'done',
        'reply': '这是芯片专题会话的回复。',
        'activity': {
          'started': 1767063600000,
          'elapsed': 65000,
          'model': 'claude-sonnet',
          'tools': {},
          'usage': {
            'promptTokens': 1500,
            'completionTokens': 500,
            'cachedTokens': 8000,
            'separateCache': true,
            'totalTokens': 10000,
            'costCny': null,
          },
        },
      },
    ],
  };

  final List<Map<String, dynamic>> threadActions = [];
  final List<Map<String, dynamic>> sentPayloads = [];
  final List<String> historyThreads = [];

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
  Future<void> ensureNewsLoaded() async {}

  @override
  Future<List<String>> savedHosts() async => [config.baseUrl];

  @override
  MobilePayload get homePayload => MobilePayload.fromJson({
    'date': '2026-12-30',
    'brief': '简报',
    'stories': [],
  });

  Map<String, dynamic> _directoryPayload() => {
    'main': mainThread,
    'threads': threadEntries.map((e) => Map<String, dynamic>.from(e)).toList(),
    'deleted': deletedEntries.map((e) => Map<String, dynamic>.from(e)).toList(),
  };

  @override
  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async {
    if (action == 'config') {
      return {'engine': 'codex', 'agent': 'gpt-5.4'};
    }
    if (action == 'native') {
      return {
        'efforts': {
          'gpt-5.4': ['low', 'medium', 'high'],
        },
      };
    }
    if (action == 'threads') {
      return _directoryPayload();
    }
    if (action == 'thread') {
      threadActions.add(Map<String, dynamic>.from(data));
      final id = (data['thread'] ?? '').toString();
      final op = (data['action'] ?? '').toString();
      if (op == 'rename') {
        final title = (data['title'] ?? '').toString().trim();
        final idx = threadEntries.indexWhere((e) => e['thread'] == id);
        if (idx >= 0) {
          threadEntries[idx] = {
            ...threadEntries[idx],
            'title': title,
            'named': 1,
          };
        } else {
          threadEntries.add({
            'thread': id,
            'title': title,
            'named': 1,
            'deleted': null,
          });
        }
      } else if (op == 'primary') {
        mainThread = id;
      } else if (op == 'delete') {
        final idx = threadEntries.indexWhere((e) => e['thread'] == id);
        if (idx >= 0) {
          final removed = threadEntries.removeAt(idx);
          deletedEntries.insert(0, {...removed, 'deleted': 1767070000.0});
        }
      } else if (op == 'restore') {
        final idx = deletedEntries.indexWhere((e) => e['thread'] == id);
        if (idx >= 0) {
          final restored = deletedEntries.removeAt(idx);
          threadEntries.add({...restored, 'deleted': null});
        }
      } else if (op == 'purge') {
        deletedEntries.removeWhere((e) => e['thread'] == id);
        turnsByThread.remove(id);
      }
      return _directoryPayload();
    }
    if (action == 'history') {
      final tid = (data['thread'] ?? mainThread).toString();
      historyThreads.add(tid);
      return {
        'turns': turnsByThread[tid] ?? const [],
        'approval': {
          'id': 'ignored-approval',
          'title': '执行命令',
          'detail': 'should not be shown',
        },
      };
    }
    if (action == 'send') {
      sentPayloads.add(Map<String, dynamic>.from(data));
      final tid = (data['thread'] ?? mainThread).toString();
      final text = (data['text'] ?? '').toString();
      final list = List<Map<String, dynamic>>.from(
        turnsByThread[tid] ?? const [],
      );
      list.add({
        'id': 100 + sentPayloads.length,
        'source': 'user',
        'prompt': text,
        'status': 'done',
        'reply': '已收到：$text',
        'activity': {'tools': {}},
      });
      turnsByThread[tid] = list;
      if (!threadEntries.any((e) => e['thread'] == tid)) {
        threadEntries.insert(0, {
          'thread': tid,
          'title': text,
          'named': 0,
          'deleted': null,
        });
      }
      return {'turns': list};
    }
    return {};
  }
}

UpdateController _silentUpdates() => UpdateController(
  httpClient: MockClient((_) async => http.Response('[]', 200)),
  currentVersionOverride: '1.7.0',
  autoCheckEnabled: false,
);

void main() {
  test('ChatTurnUsage parses standard, separateCache, and legacy payloads', () {
    final standard = ChatTurnUsage.tryParse({
      'promptTokens': 12000,
      'completionTokens': 850,
      'cachedTokens': 9000,
      'totalTokens': 12850,
      'costCny': 0.0123,
    })!;
    expect(standard.inputTokens, 12000);
    expect(standard.outputTokens, 850);
    expect(standard.cacheHitTokens, 9000);
    expect(standard.cacheMissTokens, 3000);
    expect(standard.effectiveTotalTokens, 12850);

    final separate = ChatTurnUsage.tryParse({
      'promptTokens': 1500,
      'completionTokens': 500,
      'cachedTokens': 8000,
      'separateCache': true,
      'totalTokens': 10000,
    })!;
    expect(separate.inputTokens, 9500);
    expect(separate.cacheHitTokens, 8000);
    expect(separate.cacheMissTokens, 1500);
    expect(separate.outputTokens, 500);

    final legacy = ChatTurnUsage.tryParse({
      'promptTokens': 400,
      'completionTokens': 100,
    })!;
    expect(legacy.effectiveTotalTokens, 500);
    expect(legacy.cacheHitTokens, 0);
    expect(legacy.cacheMissTokens, 400);

    expect(ChatTurnUsage.tryParse({'promptTokens': 0}), isNull);
    expect(formatCompactTokens(12850), '12.8k');
    expect(formatElapsedMs(12400), '12秒');
    expect(formatElapsedMs(65000, english: true), '1m 5s');
  });

  testWidgets(
    'usage breakdown expands input/output/cache hit/miss and ignores legacy costs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ThreadChatController();
      final updates = _silentUpdates();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();

      // Approval entry and pending requests are visible in the active chat.
      expect(find.byTooltip('命令审批'), findsOneWidget);
      expect(find.text('查看待审批操作'), findsOneWidget);

      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.byTooltip('复制消息'));
      await tester.pump();
      expect(copied, '今天有什么值得关注？');
      await tester.tap(find.byTooltip('复制回复'));
      await tester.pump();
      expect(copied, '这是主会话的回复。');
      // Summary row shows elapsed, model, compact tokens.
      expect(find.text('耗时 12秒'), findsOneWidget);
      expect(find.text('12.8k tokens'), findsOneWidget);
      expect(find.text('命中缓存'), findsNothing);

      // Expand usage details.
      await tester.tap(find.text('12.8k tokens'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final panel = find
          .ancestor(of: find.text('命中缓存'), matching: find.byType(AnimatedSize))
          .first;
      final partial = tester.getSize(panel).height;
      await tester.pumpAndSettle();
      expect(partial, greaterThan(0));
      expect(partial, lessThan(tester.getSize(panel).height));
      expect(find.text('总消耗'), findsOneWidget);
      expect(find.text('12,850 tokens'), findsOneWidget);
      expect(find.text('输入'), findsOneWidget);
      expect(find.text('12,000'), findsOneWidget);
      expect(find.text('输出'), findsOneWidget);
      expect(find.text('850'), findsOneWidget);
      expect(find.text('命中缓存'), findsOneWidget);
      expect(find.text('9,000'), findsOneWidget);
      expect(find.text('未命中缓存'), findsOneWidget);
      expect(find.text('3,000'), findsOneWidget);
      expect(find.text('估算费用'), findsNothing);
      expect(find.text('¥0.0123'), findsNothing);

      // Switch to separateCache thread with null costCny.
      await tester.tap(find.byTooltip('历史会话'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('芯片专题调研'));
      await tester.pumpAndSettle();

      expect(find.text('这是芯片专题会话的回复。'), findsOneWidget);
      expect(find.text('耗时 1分5秒'), findsOneWidget);
      expect(find.text('10.0k tokens'), findsOneWidget);

      await tester.tap(find.text('10.0k tokens'));
      await tester.pumpAndSettle();
      expect(find.text('9,500'), findsOneWidget);
      expect(find.text('8,000'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
      expect(find.text('暂无估算'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'thread management supports create, switch, rename, set primary, delete, restore, and purge',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ThreadChatController();
      final updates = _silentUpdates();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();
      expect(find.text('主会话'), findsOneWidget);

      // Create new thread and send a message (must pass 32-hex thread id & review: true).
      await tester.tap(find.byTooltip('新建会话'));
      await tester.pumpAndSettle();
      expect(find.text('新会话'), findsOneWidget);
      expect(find.text('今天想读点什么？'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '新建会话测试消息');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();

      expect(controller.sentPayloads.length, 1);
      final newThreadId = controller.sentPayloads.first['thread'] as String;
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(newThreadId), isTrue);
      expect(controller.sentPayloads.first['review'], true);
      expect(find.text('已收到：新建会话测试消息'), findsOneWidget);

      // Rename current thread via header options.
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重命名'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '改名后的专题');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(
        controller.threadActions.any(
          (a) =>
              a['thread'] == newThreadId &&
              a['action'] == 'rename' &&
              a['title'] == '改名后的专题',
        ),
        isTrue,
      );
      expect(find.text('改名后的专题'), findsOneWidget);

      // Set current thread as primary.
      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设为主会话'));
      await tester.pumpAndSettle();
      expect(controller.mainThread, newThreadId);

      // Switch to 芯片专题调研 and delete it, then undo restore.
      await tester.tap(find.byTooltip('历史会话'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('芯片专题调研'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('会话操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除会话'));
      await tester.pumpAndSettle();
      expect(
        controller.threadActions.any(
          (a) =>
              a['thread'] == 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' &&
              a['action'] == 'delete',
        ),
        isTrue,
      );
      expect(find.text('撤销'), findsOneWidget);
      expect(
        tester
            .getRect(find.text('撤销'))
            .overlaps(tester.getRect(find.byTooltip('发送'))),
        isFalse,
      );
      await tester.enterText(find.byType(TextField).last, '未发送的草稿');
      await tester.pump();
      expect(
        find.byIcon(Icons.arrow_upward_rounded).hitTestable(),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsNothing);
      // Should automatically fall back to main thread.
      expect(find.text('改名后的专题'), findsOneWidget);

      // Open threads sheet -> expand recently deleted -> permanently purge 旧草稿会话.
      await tester.tap(find.byTooltip('历史会话'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('最近删除 · 2'));
      await tester.pumpAndSettle();
      expect(find.text('旧草稿会话'), findsOneWidget);
      await tester.tap(find.byTooltip('永久删除').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('永久删除'));
      await tester.pumpAndSettle();
      expect(
        controller.threadActions.any(
          (a) =>
              a['thread'] == 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' &&
              a['action'] == 'purge',
        ),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'narrow 320px English chat thread header & usage breakdown have zero overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);

      final controller = _ThreadChatController();
      final updates = _silentUpdates();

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

      await tester.tap(find.text('Chat').last);
      await tester.pumpAndSettle();

      expect(find.text('Main Chat'), findsOneWidget);
      expect(find.text('12.8k tokens'), findsOneWidget);
      await tester.tap(find.text('12.8k tokens'));
      await tester.pumpAndSettle();
      expect(find.text('Cache hit'), findsOneWidget);
      expect(find.text('Cache miss'), findsOneWidget);
      expect(find.text('Est. cost'), findsNothing);

      await tester.tap(find.byTooltip('Chat history'));
      await tester.pumpAndSettle();
      expect(find.text('Chats'), findsOneWidget);
      expect(find.text('New chat'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );
}
