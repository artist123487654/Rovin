import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/services/mobile_api_client.dart';
import 'package:yourradar/services/mobile_store.dart';
import 'package:yourradar/models/mobile_models.dart';

const a = 'https://a.example', b = 'https://b.example';

class Api extends MobileApiClient {
  Completer<void>? delay;
  bool fail = false;
  String article = '';
  int homeCalls = 0, newsCalls = 0;
  @override
  Future<MobileNewsPage> fetchNewsList({
    required String baseUrl,
    required String token,
    NewsScope scope = NewsScope.keep,
    String q = '',
    String? date,
    String source = '',
    NewsPriority? priority,
    int limit = 30,
    int offset = 0,
  }) async {
    newsCalls++;
    return MobileNewsPage.fromJson({
      'scope': scope.apiValue,
      'total': 1,
      'limit': limit,
      'items': [
        {'id': 1, 'title': 'news', 'priority': 'high'},
      ],
    });
  }

  @override
  Future<MobileNewsDetail> fetchNewsDetail({
    required String baseUrl,
    required String token,
    required int groupId,
  }) async => MobileNewsDetail.fromJson({'id': groupId, 'content': article});

  @override
  Future<MobileNewsDetail> fetchNewsBody({
    required String baseUrl,
    required String token,
    required int groupId,
  }) async => throw const MobileApiException('timeout');

  @override
  Future<MobilePayload> fetchMobile({
    required String baseUrl,
    required String token,
    String? date,
  }) async {
    homeCalls++;
    if (fail) throw Exception('HTTP 502');
    if (baseUrl == a && delay != null) await delay!.future;
    return MobilePayload.fromJson({
      'brief': baseUrl,
      'date': date ?? '2026-12-29',
      'stories': [],
    });
  }
}

class Store extends MobileStore {
  final saving = Completer<void>(), finish = Completer<void>();
  bool pauseSwitch = false;
  final entered = Completer<void>(), release = Completer<void>();
  @override
  Future<void> saveCachedStats(String date, MobileStats stats) async {
    await super.saveCachedStats(date, stats);
    entered.complete();
    await release.future;
  }

  @override
  Future<bool> saveToken(
    String token, {
    required String baseUrl,
    required bool persistToken,
  }) async {
    if (pauseSwitch && baseUrl == b) {
      saving.complete();
      await finish.future;
    }
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Api api;
  late Store store;
  late MobileController c;
  Future<void> connect(String url) async {
    expect(
      (await c.saveConnection(
        baseUrl: url,
        token: 'fixture',
        persistToken: false,
      )).ok,
      true,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api = Api();
    store = Store();
    c = MobileController(
      apiClient: api,
      store: store,
      clock: () => DateTime.utc(2026, 12, 29),
    );
    await connect(a);
  });
  tearDown(() => c.dispose());

  test(
    'tab switches reuse recent results and skip in-flight refreshes',
    () async {
      await c.ensureHomeLoaded();
      expect(api.homeCalls, 1);
      api.delay = Completer<void>();
      final pending = c.refreshHome();
      await c.ensureHomeLoaded();
      expect(api.homeCalls, 2);
      api.delay!.complete();
      await pending;
      await c.ensureNewsLoaded();
      await c.ensureNewsLoaded();
      expect(api.newsCalls, 1);
      expect(
        (await store.loadNews(a))!.items.single.priority,
        NewsPriority.high,
      );
      expect(await store.loadNews(b), isNull);
      await connect(b);
      expect(await store.loadNews(a), isNull);
    },
  );

  test('reopening after timeout picks up a late host result', () async {
    expect((await c.fetchNewsDetail(7)).content, isEmpty);
    await expectLater(c.fetchNewsBody(7), throwsA(isA<MobileApiException>()));
    api.article = 'Available on the host';
    expect((await c.fetchNewsDetail(7)).content, api.article);
  });
  test(
    'refresh starts during B token storage and returns after B ready',
    () async {
      store.pauseSwitch = true;
      final switching = connect(b);
      await store.saving.future;
      api.delay = Completer<void>();
      final old = c.refreshHome();
      store.finish.complete();
      await switching;
      expect(c.homePayload!.brief, b);
      api.delay!.complete();
      await old;
      final state = [
        c.config.baseUrl,
        c.homePayload!.brief,
        (await store.loadLastPayload())!.brief,
      ];
      expect(state, [b, b, b]);
    },
  );
  test('edition changes do not overwrite offline home, stats never replace edition', () async {
    await c.selectEdition('2026-12-28');
    expect(c.homePayload!.date, '2026-12-28');
    expect((await store.loadLastPayload())!.date, '2026-12-29');
    store.release.complete();
    await c.refreshStats('2026-12-27');
    expect(c.homePayload!.date, '2026-12-28');
    await connect(b);
    expect(c.followsToday, isTrue);
    expect(c.homePayload!.brief, b);
  });
  test('a late edition cannot replace a newer one', () async {
    api.delay = Completer<void>();
    final first = c.selectEdition('2026-12-27');
    final pending = api.delay!;
    api.delay = null;
    await c.selectEdition('2026-12-28');
    pending.complete();
    await first;
    expect(c.homePayload!.date, '2026-12-28');
  });
  test('late A network response after B switch', () async {
    api.delay = Completer<void>();
    final old = c.refreshHome();
    await connect(b);
    api.delay!.complete();
    await old;
    expect(c.homePayload!.brief, b);
    expect((await store.loadLastPayload())!.brief, b);
  });
  test('home 502 then retry', () async {
    api.fail = true;
    await c.refreshHome();
    expect(c.homeError, contains('502'));
    api.fail = false;
    await c.refreshHome();
    expect(c.homeError, isNull);
  });
  test('A stats resumes after B switch while cache write suspended', () async {
    final old = c.refreshStats();
    await store.entered.future;
    await connect(b);
    expect(c.homePayload!.brief, b);
    store.release.complete();
    await old;
    final state = [
      c.config.baseUrl,
      c.homePayload!.brief,
      (await store.loadLastPayload())!.brief,
    ];
    expect(state, [b, b, b]);
  });
}
