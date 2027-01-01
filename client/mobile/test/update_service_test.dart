import 'package:yourradar/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yourradar/main.dart';
import 'package:yourradar/models/mobile_models.dart';
import 'package:yourradar/screens/update_sheet.dart';
import 'package:yourradar/services/mobile_controller.dart';
import 'package:yourradar/services/update_service.dart';

class _TestMobileController extends MobileController {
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
  Future<void> refreshHome() async {}

  @override
  Future<void> ensureNewsLoaded() async {}

  @override
  Future<List<String>> savedHosts() async => [config.baseUrl];

  @override
  MobilePayload get homePayload => MobilePayload.fromJson({
    'date': '2026-12-29',
    'brief': '测试简报',
    'stories': [
      {
        'id': 1,
        'category': '测试',
        'title': '测试重点标题',
        'why': '用于更新组件验证。',
      },
    ],
  });

  @override
  List<MobileStory> get stories => homePayload.stories;
}

void main() {
  test('Beta falls back to Rovin Atom entries on GitHub throttling', () async {
    SharedPreferences.setMockInitialValues({});
    final urls = <String>[];
    final ctrl = UpdateController(
      currentVersionOverride: '0.1.0-beta',
      httpClient: MockClient((request) async {
        urls.add(request.url.toString());
        if (request.url.host == 'api.github.com') {
          return http.Response('', 403, headers: {'x-ratelimit-remaining': '0'});
        }
        return http.Response(
          '<feed><entry>\n<id>tag:github.com,2008:Repository/1516462854/v0.1.1-beta</id>'
          '<link href="https://example.org/evil.apk"/></entry>'
          '<entry><id>tag:github.com,2008:Repository/1/v9.0.0</id></entry></feed>',
          200,
        );
      }),
    );
    final result = await ctrl.checkForUpdates(manual: true);
    expect(urls, [githubReleasesApi, '$githubReleasesPage.atom']);
    expect(result.status, UpdateStatus.updateAvailable);
    expect(result.effectiveDownloadUrl, '$githubReleasesPage/tag/v0.1.1-beta');
    expect((await ctrl.checkForUpdates()).latestVersion, '0.1.1-beta');
    expect(urls.length, 2);
    ctrl.dispose();
  });

  test('invalid feed preserves API error and throttling', () async {
    SharedPreferences.setMockInitialValues({});
    var calls = 0;
    final ctrl = UpdateController(
      currentVersionOverride: '0.1.0-beta',
      httpClient: MockClient((request) async {
        calls++;
        return request.url.host == 'api.github.com'
            ? http.Response('', 429)
            : http.Response('<html>no releases</html>', 200);
      }),
    );
    expect((await ctrl.checkForUpdates(manual: true)).status, UpdateStatus.error);
    expect((await ctrl.checkForUpdates(manual: true)).status, UpdateStatus.error);
    expect(calls, 2);
    ctrl.dispose();
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('compareSemver follows SemVer 2.0.0 precedence', () {
    expect(compareSemver('1.7.1', '1.7.0'), 1);
    expect(compareSemver('v1.7.0+12', '1.7.0'), 0);
    expect(compareSemver('1.7.0', '1.7.0-beta.1'), 1);
    expect(compareSemver('1.7.0-beta.1', '1.7.0'), -1);
    expect(compareSemver('1.7.0-beta.2', '1.7.0-beta.1'), 1);
    expect(compareSemver('1.7.0-beta.10', '1.7.0-beta.2'), 1);
    expect(compareSemver('1.7.1-beta.1', '1.7.0'), 1);
    expect(compareSemver('v1.8.0-rc.1', 'v1.8.0-beta.9'), 1);
    expect(isPrereleaseVersion('1.7.0-beta.1'), isTrue);
    expect(isPrereleaseVersion('1.7.0+12'), isFalse);
  });

  test('selectLatestRelease keeps only formal releases for stable builds', () {
    final releases = [
      const GitHubReleaseItem(
        tagName: 'v1.9.0',
        draft: true,
        htmlUrl: 'https://github.com/artist123487654/Rovin/releases/tag/v1.9.0',
      ),
      const GitHubReleaseItem(
        tagName: 'v1.8.0-beta.1',
        prerelease: true,
        htmlUrl:
            'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0-beta.1',
      ),
      const GitHubReleaseItem(
        tagName: 'v1.7.1',
        htmlUrl: 'https://github.com/artist123487654/Rovin/releases/tag/v1.7.1',
      ),
      const GitHubReleaseItem(
        tagName: 'v1.7.2',
        htmlUrl: 'https://github.com/artist123487654/Rovin/releases/tag/v1.7.2',
      ),
      const GitHubReleaseItem(tagName: 'not-semver'),
    ];

    expect(selectLatestRelease(releases, '1.7.0')?.tagName, 'v1.7.2');
    expect(
      selectLatestRelease(releases, '1.8.0-beta.0')?.tagName,
      'v1.8.0-beta.1',
    );
  });

  test('trusted URL validation blocks non-official or unsafe links', () {
    expect(
      isTrustedReleaseUrl(
        'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
      ),
      isTrue,
    );
    expect(
      isTrustedReleaseUrl(
        'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0.apk',
      ),
      isTrue,
    );
    expect(
      isTrustedReleaseUrl(
        'https://objects.githubusercontent.com/github-production-release-asset/rovin.apk',
      ),
      isTrue,
    );
    expect(
      isTrustedReleaseUrl(
        'http://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
      ),
      isFalse,
    );
    expect(
      isTrustedReleaseUrl(
        'https://github.com/someoneelse/Rovin/releases/tag/v1.8.0',
      ),
      isFalse,
    );
    expect(isTrustedReleaseUrl('https://evil.example/rovin.apk'), isFalse);
    expect(isTrustedReleaseUrl('javascript:alert(1)'), isFalse);
    expect(isTrustedReleaseUrl('file:///sdcard/rovin.apk'), isFalse);

    final rel = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': 'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
      'assets': [
        {
          'name': 'rovin-evil.apk',
          'browser_download_url': 'https://evil.example/rovin-evil.apk',
        },
        {
          'name': 'Rovin-v1.8.0-android-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/Rovin-v1.8.0-android-release.apk',
        },
      ],
    });
    expect(
      pickDownloadUrl(rel),
      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/Rovin-v1.8.0-android-release.apk',
    );
  });

  test('pickDownloadUrl prefers universal APK and falls back to release page for multi-ABI splits', () {
    const releasePage =
        'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0';

    // Multi-ABI splits only -> do NOT pick first APK; open Release page.
    final splitsOnly = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': releasePage,
      'assets': [
        {
          'name': 'rovin-v1.8.0-armeabi-v7a-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-armeabi-v7a-release.apk',
        },
        {
          'name': 'rovin-v1.8.0-arm64-v8a-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-arm64-v8a-release.apk',
        },
        {
          'name': 'rovin-v1.8.0-x86_64-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-x86_64-release.apk',
        },
      ],
    });
    expect(pickDownloadUrl(splitsOnly), releasePage);

    // Multi-ABI splits + explicit universal APK -> prefer universal APK.
    final splitsWithUniversal = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': releasePage,
      'assets': [
        {
          'name': 'rovin-v1.8.0-armeabi-v7a-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-armeabi-v7a-release.apk',
        },
        {
          'name': 'rovin-v1.8.0-universal-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-universal-release.apk',
        },
        {
          'name': 'rovin-v1.8.0-arm64-v8a-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-arm64-v8a-release.apk',
        },
      ],
    });
    expect(
      pickDownloadUrl(splitsWithUniversal),
      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-universal-release.apk',
    );

    // Multi-ABI splits + single generic release APK -> pick generic APK.
    final splitsWithGeneric = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': releasePage,
      'assets': [
        {
          'name': 'rovin-v1.8.0-arm64-v8a.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-arm64-v8a.apk',
        },
        {
          'name': 'rovin-v1.8.0-release.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
        },
      ],
    });
    expect(
      pickDownloadUrl(splitsWithGeneric),
      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
    );

    // Single ABI-specific APK -> open Release page to avoid wrong architecture.
    final singleAbiOnly = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': releasePage,
      'assets': [
        {
          'name': 'rovin-v1.8.0-x86_64.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-x86_64.apk',
        },
      ],
    });
    expect(pickDownloadUrl(singleAbiOnly), releasePage);

    // Multiple ambiguous generic APKs -> open Release page.
    final ambiguousGeneric = GitHubReleaseItem.fromJson({
      'tag_name': 'v1.8.0',
      'html_url': releasePage,
      'assets': [
        {
          'name': 'rovin-v1.8.0-play.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-play.apk',
        },
        {
          'name': 'rovin-v1.8.0-foss.apk',
          'browser_download_url':
              'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-foss.apk',
        },
      ],
    });
    expect(pickDownloadUrl(ambiguousGeneric), releasePage);
  });

  test('throttling, rate limit, ignored versions, 404, and offline resilience', () async {
    SharedPreferences.setMockInitialValues({});
    var currentTime = DateTime.utc(2026, 12, 29, 10, 0, 0);
    var calls = 0;
    var mode = 'update';

    final client = MockClient((req) async {
      calls++;
      expect(req.url.toString(), githubReleasesApi);
      expect(req.headers['Accept'], 'application/vnd.github+json');
      if (mode == 'offline') {
        throw const SocketException('Failed host lookup: api.github.com');
      }
      if (mode == '404') {
        return http.Response('{"message":"Not Found"}', 404);
      }
      if (mode == '429') {
        return http.Response('rate limit', 429, headers: {'retry-after': '120'});
      }
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'tag_name': 'v1.8.0',
              'name': 'Rovin 1.8.0',
              'body': '- 优化阅读排版\n- 改进同步稳定性',
              'html_url':
                  'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
              'published_at': '2026-12-29T08:00:00Z',
              'draft': false,
              'prerelease': false,
              'assets': [
                {
                  'name': 'rovin-v1.8.0-release.apk',
                  'browser_download_url':
                      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
                },
              ],
            },
          ]),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final ctrl = UpdateController(
      httpClient: client,
      now: () => currentTime,
      currentVersionOverride: '1.7.0',
      autoCheckInterval: const Duration(hours: 6),
    );

    // 1. First auto-check hits GitHub and discovers v1.8.0.
    final r1 = await ctrl.checkForUpdates(manual: false);
    expect(calls, 1);
    expect(r1.status, UpdateStatus.updateAvailable);
    expect(r1.latestVersion, '1.8.0');
    expect(ctrl.hasUnignoredUpdate, isTrue);

    // 2. Second auto-check within 6h is throttled (no HTTP call).
    currentTime = currentTime.add(const Duration(hours: 2));
    final r2 = await ctrl.checkForUpdates(manual: false);
    expect(calls, 1);
    expect(r2.status, UpdateStatus.updateAvailable);

    // 3. Ignoring v1.8.0 suppresses auto-check, but manual check still surfaces it.
    await ctrl.ignoreVersion('1.8.0');
    expect(ctrl.hasUnignoredUpdate, isFalse);
    currentTime = currentTime.add(const Duration(hours: 7));
    final r3 = await ctrl.checkForUpdates(manual: false);
    expect(calls, 2);
    expect(r3.status, UpdateStatus.ignored);
    expect(ctrl.hasUnignoredUpdate, isFalse);

    final r4 = await ctrl.checkForUpdates(manual: true);
    expect(calls, 3);
    expect(r4.status, UpdateStatus.updateAvailable);

    // 4. Offline error never throws and reports offline cleanly.
    mode = 'offline';
    final r5 = await ctrl.checkForUpdates(manual: true);
    expect(r5.status, UpdateStatus.offline);

    // 5. HTTP 404 reports calm up-to-date.
    mode = '404';
    final r6 = await ctrl.checkForUpdates(manual: true);
    expect(r6.status, UpdateStatus.upToDate);
    expect(r6.noPublicRelease, isTrue);

    // 6. HTTP 429 records backoff and blocks immediate subsequent calls.
    mode = '429';
    final r7 = await ctrl.checkForUpdates(manual: true);
    expect(r7.status, UpdateStatus.error);
    final prevCalls = calls;
    final r8 = await ctrl.checkForUpdates(manual: true);
    expect(calls, prevCalls);
    expect(r8.status, UpdateStatus.error);

    ctrl.dispose();
  });

  test('upgrading app version clears stale cached update', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode([
          {
            'tag_name': 'v1.7.0',
            'html_url':
                'https://github.com/artist123487654/Rovin/releases/tag/v1.7.0',
          },
        ]),
        200,
      ),
    );

    final oldCtrl = UpdateController(
      httpClient: client,
      currentVersionOverride: '1.6.2',
    );
    await oldCtrl.checkForUpdates(manual: false);
    expect(oldCtrl.hasUnignoredUpdate, isTrue);
    oldCtrl.dispose();

    // After upgrading to 1.7.0, cached v1.7.0 update is reconciled to upToDate.
    final newCtrl = UpdateController(
      httpClient: client,
      currentVersionOverride: '1.7.0',
    );
    await newCtrl.ensureInitialized();
    expect(newCtrl.hasUnignoredUpdate, isFalse);
    expect(newCtrl.result?.status, UpdateStatus.upToDate);
    newCtrl.dispose();
  });

  test('openExternalUpdate rejects untrusted URL and launches trusted URL', () async {
    SharedPreferences.setMockInitialValues({});
    final ctrl = UpdateController(
      httpClient: MockClient((_) async => http.Response('[]', 200)),
      currentVersionOverride: '1.7.0',
    );
    final opened = <Uri>[];
    expect(
      await ctrl.openExternalUpdate(
        'https://evil.example/payload.apk',
        launcher: (u) async {
          opened.add(u);
          return true;
        },
      ),
      isFalse,
    );
    expect(opened, isEmpty);

    expect(
      await ctrl.openExternalUpdate(
        'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
        launcher: (u) async {
          opened.add(u);
          return true;
        },
      ),
      isTrue,
    );
    expect(opened.single.host, 'github.com');
    ctrl.dispose();
  });

  test('resolves installed version via vault MethodChannel when available', () async {
    SharedPreferences.setMockInitialValues({});
    const ch = MethodChannel('test/version_vault');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async {
          if (call.method == 'appVersion') return '1.7.0+12';
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, null),
    );
    final ctrl = UpdateController(
      httpClient: MockClient((_) async => http.Response('[]', 200)),
      channel: ch,
    );
    await ctrl.ensureInitialized();
    expect(ctrl.currentVersion, '1.7.0');
    ctrl.dispose();
  });

  testWidgets('banner, settings manual check, sheet and ignore workflow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'tag_name': 'v1.8.0',
              'name': 'Rovin v1.8.0',
              'body': '新增自动检查更新与离线容错。',
              'html_url':
                  'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
              'published_at': '2026-12-29T09:00:00Z',
              'assets': [
                {
                  'name': 'rovin-v1.8.0-release.apk',
                  'browser_download_url':
                      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
                },
              ],
            },
          ]),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final updateCtrl = UpdateController(
      httpClient: client,
      currentVersionOverride: '1.7.0',
    );
    final mobileCtrl = _TestMobileController();

    await tester.pumpWidget(
      YourRadarApp(initialLanguage: AppLanguage.zh,
        mobileController: mobileCtrl,
        updateController: updateCtrl,
      ),
    );
    await tester.pumpAndSettle();

    // Restrained banner appears after startup auto-check.
    expect(find.text('发现新版本 v1.8.0'), findsOneWidget);

    // Dismissing banner hides it without ignoring the version.
    await tester.tap(find.byTooltip('暂不提示'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v1.8.0'), findsNothing);
    expect(updateCtrl.hasUnignoredUpdate, isTrue);

    // Settings tab shows update entry with status.
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('版本更新'), findsOneWidget);
    expect(find.text('有新版'), findsOneWidget);

    // Tapping opens restrained update sheet with notes and safe actions.
    await tester.tap(find.text('版本更新'));
    await tester.pumpAndSettle();
    expect(find.text('新增自动检查更新与离线容错。'), findsOneWidget);
    expect(find.text('前往下载'), findsOneWidget);
    expect(find.text('发布页'), findsOneWidget);

    // Ignoring hides the badge and updates Settings row.
    await tester.tap(find.text('忽略此版本'));
    await tester.pumpAndSettle();
    expect(updateCtrl.hasUnignoredUpdate, isFalse);
    expect(find.text('有新版'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    updateCtrl.dispose();
    mobileCtrl.dispose();
  });

  testWidgets('manual check in Settings reports offline calmly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((_) async {
      throw TimeoutException('request timed out');
    });
    final updateCtrl = UpdateController(
      httpClient: client,
      currentVersionOverride: '1.7.0',
      autoCheckEnabled: false,
    );
    final mobileCtrl = _TestMobileController();

    await tester.pumpWidget(
      YourRadarApp(initialLanguage: AppLanguage.zh,
        mobileController: mobileCtrl,
        updateController: updateCtrl,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('版本更新'));
    await tester.pumpAndSettle();
    expect(find.text('网络不可用，未能检查更新'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    updateCtrl.dispose();
    mobileCtrl.dispose();
  });

  testWidgets('update sheet launches trusted download url via external launcher', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'tag_name': 'v1.8.0',
              'body': '正式版发布',
              'html_url':
                  'https://github.com/artist123487654/Rovin/releases/tag/v1.8.0',
              'assets': [
                {
                  'name': 'rovin-v1.8.0-release.apk',
                  'browser_download_url':
                      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
                },
              ],
            },
          ]),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final updateCtrl = UpdateController(
      httpClient: client,
      currentVersionOverride: '1.7.0',
    );
    await updateCtrl.checkForUpdates(manual: true);

    final launched = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder:
              (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed:
                        () => showUpdateSheet(
                          ctx,
                          updateCtrl,
                          launcher: (uri) async {
                            launched.add(uri);
                            return true;
                          },
                        ),
                    child: const Text('open'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前往下载'));
    await tester.pumpAndSettle();
    expect(
      launched.single.toString(),
      'https://github.com/artist123487654/Rovin/releases/download/v1.8.0/rovin-v1.8.0-release.apk',
    );

    await tester.pumpWidget(const SizedBox());
    updateCtrl.dispose();
  });
}
