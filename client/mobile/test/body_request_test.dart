import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yourradar/services/mobile_api_client.dart';

void main() {
  Future<String> bodyAfter(int seconds) async {
    late http.Request received;
    final client = MobileApiClient(
      httpClient: MockClient((request) async {
        received = request;
        await Future<void>.delayed(Duration(seconds: seconds));
        return http.Response('{"id":7,"content":"article"}', 200);
      }),
    );
    final article = await client.fetchNewsBody(
      baseUrl: 'https://example.org',
      token: 'test',
      groupId: 7,
    );
    expectSync(received.method, 'POST');
    expectSync(received.url.path, '/v1/news/7/fetch-body');
    return article.content;
  }

  testWidgets('a slow article can arrive after the old 30 second deadline', (
    tester,
  ) async {
    final result = expectLater(bodyAfter(45), completion('article'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 45));
    await result;
  });
  testWidgets('article deadline is distinct from a host connection error', (
    tester,
  ) async {
    final result = expectLater(
      bodyAfter(125),
      throwsA(
        isA<MobileApiException>().having(
          (e) => e.message,
          'message',
          contains('等待主机返回正文超时'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 120));
    await result;
    await tester.pump(const Duration(seconds: 5));
  });
}
