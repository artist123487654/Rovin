import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yourradar/services/mobile_api_client.dart';

void main() {
  test('sequential home and feed calls share the connection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final ports = <int>{};
    final paths = <String>[];
    server.listen((req) async {
      ports.add(req.connectionInfo!.remotePort);
      paths.add(req.uri.path);
      await req.drain<void>();
      req.response.write(
        req.uri.path == '/v1/mobile'
            ? '{"date":"2026-12-30","stories":[],"stats":{}}'
            : '{"items":[]}',
      );
      await req.response.close();
    });
    final api = MobileApiClient();
    final base = 'http://127.0.0.1:${server.port}';
    try {
      await api.fetchMobile(baseUrl: base, token: 'test');
      await api.fetchNewsList(baseUrl: base, token: 'test');
      expect(paths, ['/v1/mobile', '/v1/news']);
      expect(ports, hasLength(1));
    } finally {
      api.close();
      await server.close(force: true);
    }
  });
}
