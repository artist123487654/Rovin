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
  @override
  Future<MobilePayload> fetchMobile({
    required String baseUrl,
    required String token,
    String? date,
  }) async {
    if (fail) throw Exception('HTTP 502');
    if (baseUrl == a && delay != null) await delay!.future;
    return MobilePayload.fromJson({
      'brief': baseUrl,
      'date': '2026-12-29',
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
    c = MobileController(apiClient: api, store: store);
    await connect(a);
  });
  tearDown(() => c.dispose());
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
