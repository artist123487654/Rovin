import 'package:yourradar/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/main.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/services/update_service.dart';
import 'package:yourradar/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _ChatStateController extends MobileController {
  List<Map<String, dynamic>> remoteTurns = [];
  int homeRefreshes = 0;
  int historyCalls = 0;
  Map<String, dynamic>? approval, decision, sent;
  final List<String> sentTexts = [];

  @override
  bool get bootstrapped => true;

  @override
  bool get isConfigured => true;

  @override
  String get token => 'fixture';

  @override
  MobileServerConfig get config =>
      const MobileServerConfig(baseUrl: 'http://127.0.0.1:8787');

  @override
  Future<void> refreshHome() async {
    homeRefreshes++;
  }

  @override
  Future<void> ensureNewsLoaded() async {}

  @override
  Future<List<String>> savedHosts() async => [config.baseUrl];

  @override
  MobilePayload get homePayload => MobilePayload.fromJson({
    'date': '2026-12-29',
    'brief': '简报',
    'stories': [],
  });

  @override
  Future<Map<String, dynamic>> callHost(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async {
    if (action == 'history') {
      historyCalls++;
      return {'turns': remoteTurns, 'approval': approval};
    }
    if (action == 'approval') {
      decision = data;
      approval = null;
      return {'ok': true};
    }
    if (action == 'config') {
      return {'engine': 'codex', 'agent': 'test-model'};
    }
    if (action == 'native') {
      return {
        'efforts': {
          'test-model': ['low', 'xhigh'],
        },
      };
    }
    if (action == 'send') {
      sent = data;
      final text = (data['text'] ?? '').toString();
      sentTexts.add(text);
      remoteTurns = [
        ...remoteTurns,
        {
          'id': remoteTurns.length + 1,
          'source': 'user',
          'prompt': text,
          'status': 'queued',
          'reply': '',
          'activity': {'tools': []},
        },
      ];
      return {'turns': remoteTurns};
    }
    return {};
  }
}

UpdateController _silentUpdateController() => UpdateController(
  httpClient: MockClient((_) async => http.Response('[]', 200)),
  currentVersionOverride: '1.7.0',
  autoCheckEnabled: false,
);

void main() {
  testWidgets('denial, expired requests and per-chat review', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = _ChatStateController()
      ..approval = {'id': 'old', 'title': '执行命令', 'detail': 'change settings'};
    final updates = _silentUpdateController();
    await tester.pumpWidget(
      YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('对话').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看待审批操作'));
    await tester.pumpAndSettle();
    controller.approval = {'id': 'new', 'title': '修改文件', 'detail': 'different'};
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('允许一次'));
    await tester.pumpAndSettle();
    expect(controller.decision, isNull);
    await tester.tap(find.text('查看待审批操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();
    expect(controller.decision, {'thread': 'main', 'id': 'new', 'allow': false});
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('命令审批'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动拒绝'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'test');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(controller.sent?['review'], false);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    updates.dispose();
  });

  testWidgets(
    'long chat follows the latest turn, forwards effort, shows approval and requests review',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatStateController()
        ..remoteTurns = List.generate(
          45,
          (i) => {
            'id': i,
            'source': 'user',
            'prompt': 'question $i',
            'status': 'done',
            'reply': 'answer $i',
          },
        )
        ..approval = {
          'id': 'a1',
          'title': '执行命令',
          'detail': 'sample operation',
        };
      final updates = _silentUpdateController();
      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();
      expect(find.text('answer 44').hitTestable(), findsOneWidget);
      expect(find.text('test-model'), findsOneWidget);
      expect(find.byTooltip('命令审批'), findsOneWidget);
      expect(find.text('查看待审批操作'), findsOneWidget);
      await tester.tap(find.text('查看待审批操作'));
      await tester.pumpAndSettle();
      expect(find.text('sample operation'), findsOneWidget);
      await tester.tap(find.text('允许一次'));
      await tester.pumpAndSettle();
      expect(controller.decision, {'thread': 'main', 'id': 'a1', 'allow': true});
      expect(find.text('查看待审批操作'), findsNothing);
      await tester.tap(find.byTooltip('思考强度'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('xhigh'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'next turn');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(controller.sent?['review'], true);
      expect(controller.sent?['effort'], 'xhigh');
      expect(controller.decision?['id'], 'a1');
      expect(find.text('next turn').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'interrupted turn displays alert badge, fallback text, converged tools and allows follow-up',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatStateController()
        ..remoteTurns = [
          {
            'id': 1,
            'source': 'user',
            'prompt': '帮我整理今天的重点并发布',
            'status': 'interrupted',
            'reply': '',
            'activity': {
              'tools': [
                {'id': 't1', 'title': 'radar publish', 'status': 'done'},
                {'id': 't2', 'title': 'radar fetch', 'status': 'running'},
              ],
            },
          },
        ];
      final updates = _silentUpdateController();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();

      // Shows interrupted status badge & accurate empty fallback (not "本轮已结束").
      expect(find.text('已中断'), findsOneWidget);
      expect(find.text('任务已中断'), findsOneWidget);
      expect(find.text('本轮已结束'), findsNothing);
      expect(find.text('停止'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      final badgeText = tester.widget<Text>(find.text('已中断'));
      expect(badgeText.style?.color, AppPalette.paper.coral);
      final bodyText = tester.widget<Text>(find.text('任务已中断'));
      expect(bodyText.style?.color, AppPalette.paper.coral);

      // Tool activity cue converges stale running tool to interrupted.
      final cueFinder = find.text('调用了 2 次工具 · 已完成 1 项 · 1 项已中断');
      expect(cueFinder, findsOneWidget);
      await tester.tap(cueFinder);
      await tester.pumpAndSettle();
      expect(find.text('radar publish'), findsOneWidget);
      expect(find.text('完成'), findsOneWidget);
      expect(find.text('radar fetch'), findsOneWidget);
      expect(find.text('进行中'), findsNothing);

      // Composer remains active and can send a follow-up message.
      await tester.enterText(find.byType(TextField).last, '继续刚才的分析');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(controller.sentTexts, ['继续刚才的分析']);
      expect(controller.sent?['review'], true);
      expect(find.text('等待中'), findsOneWidget);
      expect(find.text('等待执行…'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'running -> interrupted transition converges spinner, refreshes home once, and stops idle polling',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatStateController()
        ..remoteTurns = [
          {
            'id': 10,
            'source': 'user',
            'prompt': '开始分析',
            'status': 'running',
            'reply': '',
            'activity': {'tools': []},
          },
        ];
      final updates = _silentUpdateController();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('停止'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final refreshesBefore = controller.homeRefreshes;

      // Transition turn to interrupted on next poll.
      controller.remoteTurns = [
        {
          'id': 10,
          'source': 'user',
          'prompt': '开始分析',
          'status': 'interrupted',
          'reply': '进程重启导致中断',
          'activity': {'tools': []},
        },
      ];
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(find.text('停止'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('已中断'), findsOneWidget);
      expect(find.text('进程重启导致中断'), findsOneWidget);
      expect(controller.homeRefreshes, refreshesBefore + 1);

      // Another poll with same interrupted turn does NOT refresh home again.
      await tester.pump(const Duration(seconds: 2));
      expect(controller.homeRefreshes, refreshesBefore + 1);

      // Switching away from Chat tab stops background polling once converged.
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final pollsAfterLeave = controller.historyCalls;
      await tester.pump(const Duration(seconds: 6));
      expect(controller.historyCalls, pollsAfterLeave);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'real backend Map activity.tools with summary converges cleanly on interrupted turn',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatStateController()
        ..remoteTurns = [
          {
            'id': 20,
            'source': 'user',
            'prompt': '检查今日来源并发布',
            'status': 'interrupted',
            'reply': '',
            'activity': {
              'started': 1767000000000,
              'tools': {
                'call-1': {
                  'id': 'call-1',
                  'name': 'radar publish',
                  'summary': '发布 2 篇今日重点',
                  'status': 'done',
                },
                'call-2': {
                  'id': 'call-2',
                  'name': 'radar fetch',
                  'summary': '拉取增量 RSS 订阅',
                  'status': 'running',
                },
                'call-3': {
                  'id': 'call-3',
                  'name': 'radar brief',
                  'summary': '',
                  'status': 'pending',
                },
              },
            },
          },
        ];
      final updates = _silentUpdateController();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();

      final cue = find.text('调用了 3 次工具 · 已完成 1 项 · 2 项已中断');
      expect(cue, findsOneWidget);
      await tester.tap(cue);
      await tester.pumpAndSettle();

      expect(find.text('发布 2 篇今日重点'), findsOneWidget);
      expect(find.text('拉取增量 RSS 订阅'), findsOneWidget);
      expect(find.text('radar brief'), findsOneWidget);
      expect(find.text('进行中'), findsNothing);
      expect(find.text('等待中'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );

  testWidgets(
    'stop button shows for queued user turn but stays hidden for non-user queued turns',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _ChatStateController()
        ..remoteTurns = [
          {
            'id': 30,
            'source': 'radar',
            'prompt': '初筛候选达标',
            'status': 'queued',
            'reply': '',
            'activity': {'tools': {}},
          },
        ];
      final updates = _silentUpdateController();

      await tester.pumpWidget(
        YourRadarApp(initialLanguage: AppLanguage.zh, mobileController: controller, updateController: updates),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('对话').last);
      await tester.pumpAndSettle();

      expect(find.text('等待中'), findsOneWidget);
      expect(find.text('停止'), findsNothing);

      // Once a user turn is queued, stop button appears.
      await tester.enterText(find.byType(TextField).last, '用户手动提问');
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(find.text('停止'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      controller.dispose();
    },
  );
}
