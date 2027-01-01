import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yourradar/services/mobile_api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('yourradar/vault');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'private direct scheme never relaxes HTTP bearer restrictions',
    () async {
      expect(
        await MobileApiClient.resolveDirect('100.64.0.2'),
        'tailscale://100.64.0.2:8787',
      );
      expect(
        await MobileApiClient.resolveDirect('100.127.1.2:18787'),
        'tailscale://100.127.1.2:18787',
      );
      for (final bad in [
        '100.63.0.2',
        '100.128.0.1',
        '127.0.0.1',
        '192.168.1.1',
        'a.example.org',
        '100.64.0.2:0',
        'a:65536',
        'a/b',
        'a@b',
      ]) {
        await expectLater(
          MobileApiClient.resolveDirect(bad),
          throwsA(isA<MobileApiException>()),
        );
      }
      expect(
        MobileApiClient.validateBaseUrl('http://100.64.0.2:8787'),
        isNotNull,
      );
      expect(
        MobileApiClient.validateBaseUrl('tailscale://example.com:8787'),
        isNotNull,
      );
    },
  );

  test('direct news and control require VPN, omit tokens and reject redirects and denials', () async {
    String? source;
    messenger.setMockMethodCallHandler(channel, (call) async => source);
    var calls = 0;
    var code = 200;
    final client = MobileApiClient(
      httpClient: MockClient((req) async {
        calls++;
        expect(req.url.host, '100.64.0.2');
        expect(req.url.scheme, 'http');
        expect(req.headers['Authorization'], isNull);
        expect(req.headers['X-Rovin-Direct'], '1');
        expect(req.followRedirects, isFalse);
        return http.Response(
          '{}',
          code,
          headers: {'location': 'https://example.org'},
        );
      }),
    );
    final uri = MobileApiClient.buildMobileUri('tailscale://100.64.0.2:8787');
    final fails = throwsA(isA<MobileApiException>());
    await expectLater(client.sendHost(uri, 'GET', ''), fails);
    source = '100.100.1.1';
    await expectLater(client.sendHost(uri, 'GET', 'old-secret'), fails);
    expect(calls, 0);
    await client.sendHost(uri, 'GET', '');
    await client.sendHost(
      uri.replace(path: '/v1/control/config'),
      'POST',
      '',
      body: '{}',
    );
    for (code in [302, 401, 403]) {
      await expectLater(client.sendHost(uri, 'GET', ''), fails);
    }
    expect(calls, 5);
  });
}
