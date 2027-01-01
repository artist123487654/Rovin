import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/mobile_models.dart';

class MobileApiException implements Exception {
  const MobileApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class MobileApiClient {
  MobileApiClient({http.Client? httpClient}) : _injectedClient = httpClient;

  final http.Client? _injectedClient;
  String acceptLanguage = 'en-US';

  http.Client? _pool;
  http.Client get transport => _injectedClient ?? (_pool ??= _createClient());

  static http.Client _createClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 30)
      ..findProxy = (uri) =>
          uri.host.endsWith('.ts.net') || isLoopbackHost(uri.host)
          ? 'DIRECT'
          : HttpClient.findProxyFromEnvironment(uri);
    return IOClient(io);
  }

  void close() {
    _pool?.close();
    _pool = null;
  }

  static const Duration requestTimeout = Duration(seconds: 15);
  static const int _maxSameOriginRedirects = 2;

  static bool _tailIP(String value) {
    final ip = InternetAddress.tryParse(value);
    if (ip == null ||
        ip.type != InternetAddressType.IPv4 ||
        ip.address != value) {
      return false;
    }
    final bytes = ip.rawAddress;
    return bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127;
  }

  static Future<String> _vpnAddress() async {
    final source = await const MethodChannel('yourradar/vault')
        .invokeMethod<String>('vpnAddress');
    if (source == null || !_tailIP(source)) {
      throw const MobileApiException('请在手机上连接 Tailscale 后重试');
    }
    return source;
  }

  /// Pin MagicDNS to one IPv4 address. A reconnect never follows a changed DNS record.
  static Future<String> resolveDirect(String input) async {
    const invalid = MobileApiException(
      '请输入 Tailscale IPv4 或 MagicDNS 主机名，可带端口',
    );
    final match = RegExp(r'^(?:http://)?([a-z0-9.-]+)(?::([0-9]{1,5}))?/?$')
        .firstMatch(input.trim().toLowerCase());
    if (match == null) throw invalid;
    final host = match[1]!.replaceFirst(RegExp(r'\.$'), '');
    final port = int.parse(match[2] ?? '8787');
    if (port < 1 || port > 65535) throw invalid;
    var ip = host;
    if (!_tailIP(host)) {
      if (RegExp(r'^[0-9.]+$').hasMatch(host) ||
          (host.contains('.') && !host.endsWith('.ts.net')) ||
          !host
              .split('.')
              .every(
                (part) =>
                    RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$')
                        .hasMatch(part),
              )) {
        throw invalid;
      }
      await _vpnAddress();
      try {
        final addresses = await InternetAddress.lookup(
          host,
          type: InternetAddressType.IPv4,
        ).timeout(const Duration(seconds: 6));
        ip = addresses.map((a) => a.address).toSet().single;
        if (!_tailIP(ip)) throw invalid;
      } catch (_) {
        throw const MobileApiException('找不到这台主机，请检查 MagicDNS 或改用 Tailscale IP');
      }
    }
    return 'tailscale://$ip:$port';
  }

  static bool isDirect(String url) => url.startsWith('tailscale://');

  Future<http.Response> sendHost(
    Uri uri,
    String method,
    String token, {
    String? body,
    Duration timeout = requestTimeout,
  }) async {
    final direct = uri.scheme == 'tailscale';
    http.Client? bound;
    try {
      if (direct) {
        if (!_tailIP(uri.host) || !uri.hasPort || token.isNotEmpty) {
          throw const MobileApiException('直连只支持 Tailscale 地址，无需令牌');
        }
        final source = await _vpnAddress();
        if (_injectedClient == null) {
          final io = HttpClient()
            ..findProxy = ((_) => 'DIRECT')
            ..connectionTimeout = const Duration(seconds: 6)
            ..connectionFactory = (target, _, _) => Socket.startConnect(
              InternetAddress(target.host),
              target.port,
              sourceAddress: InternetAddress(source),
            );
          bound = IOClient(io);
        }
      }
      final request =
          http.Request(method, direct ? uri.replace(scheme: 'http') : uri)
            ..followRedirects = false
            ..maxRedirects = 0
            ..headers['Accept'] = 'application/json'
      ..headers['Accept-Language'] = acceptLanguage;
      if (direct) {
        request.headers['X-Rovin-Direct'] = '1';
        request.headers['Host'] = uri.authority;
      } else {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = body;
      }
      final streamed = await (bound ?? transport)
          .send(request)
          .timeout(timeout);
      final response = await http.Response.fromStream(streamed)
          .timeout(timeout);
      if (direct &&
          (response.statusCode == 401 || response.statusCode == 403)) {
        throw const MobileApiException('直连未获授权，请检查两台设备是否属于同一 Tailscale 账号');
      }
      if (direct && response.statusCode >= 300 && response.statusCode < 400) {
        throw const MobileApiException('直连不接受重定向');
      }
      return response;
    } on MobileApiException {
      rethrow;
    } catch (_) {
      if (direct) {
        throw const MobileApiException('直连失败，请检查 Tailscale、主机直连开关和端口');
      }
      rethrow;
    } finally {
      bound?.close();
    }
  }

  /// Returns null when [rawUrl] is a valid HTTPS or loopback-only HTTP base URL,
  /// otherwise returns a human-readable Chinese error message.
  static String? validateBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '请输入情报服务地址';
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '服务地址格式无效，请输入完整的 https://... 或本机回环 http://127.0.0.1:...';
    }
    if (uri.userInfo.isNotEmpty) {
      return '服务地址不允许包含用户名或密码';
    }
    if (uri.hasQuery || uri.hasFragment) {
      return '服务地址不需要包含查询参数或锚点';
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'tailscale' &&
        isDirect(trimmed) &&
        _tailIP(uri.host) &&
        uri.hasPort &&
        uri.port > 0 &&
        uri.port <= 65535 &&
        uri.path.isEmpty) {
      return null;
    }
    if (scheme == 'https') {
      return null;
    }
    if (scheme == 'http') {
      if (isLoopbackHost(uri.host)) return null;
      return '出于安全限制，仅允许 HTTPS 或本机回环 HTTP（127.0.0.1 / localhost / ::1）';
    }
    return '仅支持 https:// 或本机回环 http:// 协议';
  }

  static bool isLoopbackHost(String host) {
    var h = host.trim().toLowerCase();
    if (h.startsWith('[') && h.endsWith(']')) {
      h = h.substring(1, h.length - 1);
    }
    if (h == 'localhost' || h == '::1') return true;
    final ip = InternetAddress.tryParse(h);
    if (ip == null) return false;
    return ip.isLoopback;
  }

  static bool isSafeExternalUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'https' || scheme == 'http';
  }

  static int _effectivePort(Uri uri) {
    if (uri.hasPort && uri.port > 0) return uri.port;
    return uri.scheme.toLowerCase() == 'https' ? 443 : 80;
  }

  static bool isSameOrigin(Uri a, Uri b) {
    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        _effectivePort(a) == _effectivePort(b);
  }

  /// Normalizes the user-entered base URL and strips trailing `/v1/mobile` or `/v1/news`.
  static Uri _normalizeBase(String baseUrl) {
    final err = validateBaseUrl(baseUrl);
    if (err != null) {
      throw MobileApiException(err);
    }
    final parsed = Uri.parse(baseUrl.trim());
    var path = parsed.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    for (final suffix in const ['/v1/mobile', '/v1/news']) {
      if (path.endsWith(suffix)) {
        path = path.substring(0, path.length - suffix.length);
        break;
      }
    }
    return parsed.replace(path: path, query: null, fragment: null);
  }

  /// Normalizes the user-entered base URL and appends `/v1/mobile` and optional `?date=YYYY-MM-DD`.
  static Uri buildMobileUri(String baseUrl, {String? date}) {
    final base = _normalizeBase(baseUrl);
    final fullPath = '${base.path}/v1/mobile';
    Map<String, String>? query;
    if (date != null && date.trim().isNotEmpty) {
      final cleanDate = date.trim();
      if (parseYmd(cleanDate) == null) {
        throw const MobileApiException('日期格式无效，应为 YYYY-MM-DD');
      }
      query = {'date': cleanDate};
    }
    return base.replace(path: fullPath, queryParameters: query);
  }

  static Uri buildNewsListUri(
    String baseUrl, {
    NewsScope scope = NewsScope.keep,
    String q = '',
    String? date,
    String source = '',
    NewsPriority? priority,
    int limit = 30,
    int offset = 0,
  }) {
    final base = _normalizeBase(baseUrl);
    final query = <String, String>{
      'scope': scope.apiValue,
      'limit': limit.clamp(1, 100).toString(),
      'offset': offset < 0 ? '0' : offset.toString(),
    };
    final cleanQ = q.trim();
    if (cleanQ.isNotEmpty) query['q'] = cleanQ;
    final cleanSource = source.trim();
    if (cleanSource.isNotEmpty) query['source'] = cleanSource;
    if (priority != null) query['priority'] = priority.apiValue;
    if (date != null && date.trim().isNotEmpty) {
      final cleanDate = date.trim();
      if (parseYmd(cleanDate) == null) {
        throw const MobileApiException('日期格式无效，应为 YYYY-MM-DD');
      }
      query['date'] = cleanDate;
    }
    return base.replace(path: '${base.path}/v1/news', queryParameters: query);
  }

  static Uri buildNewsDetailUri(String baseUrl, int groupId) {
    if (groupId <= 0) {
      throw const MobileApiException('新闻编号无效');
    }
    final base = _normalizeBase(baseUrl);
    return base.replace(path: '${base.path}/v1/news/$groupId');
  }

  Future<MobilePayload> fetchMobile({
    required String baseUrl,
    required String token,
    String? date,
  }) async {
    final uri = buildMobileUri(baseUrl, date: date);
    final decoded = await _getJson(
      uri,
      token: token,
      notFoundMessage: '未找到情报接口 /v1/mobile（HTTP 404）',
    );
    if (decoded['stats'] is! Map ||
        decoded['stories'] is! List ||
        decoded['date'] is! String) {
      throw const MobileApiException('此地址没有返回 Rovin 情报，请检查主机地址');
    }
    return MobilePayload.fromJson(decoded);
  }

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
    final uri = buildNewsListUri(
      baseUrl,
      scope: scope,
      q: q,
      date: date,
      source: source,
      priority: priority,
      limit: limit,
      offset: offset,
    );
    final decoded = await _getJson(
      uri,
      token: token,
      notFoundMessage: '服务端暂未提供 /v1/news 接口（HTTP 404）',
    );
    return MobileNewsPage.fromJson(decoded);
  }

  Future<MobileNewsDetail> fetchNewsDetail({
    required String baseUrl,
    required String token,
    required int groupId,
  }) async {
    final uri = buildNewsDetailUri(baseUrl, groupId);
    final decoded = await _getJson(
      uri,
      token: token,
      notFoundMessage: '未找到该条新闻详情（HTTP 404）',
    );
    return MobileNewsDetail.fromJson(decoded);
  }

  Future<MobileNewsDetail> fetchNewsBody({
    required String baseUrl,
    required String token,
    required int groupId,
  }) async {
    final base = buildNewsDetailUri(baseUrl, groupId);
    final uri = base.replace(path: '${base.path}/fetch-body');
    final decoded = await _requestJson(
      uri,
      method: 'POST',
      token: token,
      notFoundMessage: '未找到该条新闻（HTTP 404）',
      timeout: const Duration(seconds: 120),
      timeoutMessage: '等待主机返回正文超时，请稍后重新打开文章或查看原文。',
    );
    return MobileNewsDetail.fromJson(decoded);
  }

  Future<MobileNewsDetail> translateNews({
    required String baseUrl,
    required String token,
    required int groupId,
    String? target,
  }) async {
    final base = buildNewsDetailUri(baseUrl, groupId);
    final uri = base.replace(path: '${base.path}/translate',
      queryParameters: target == null ? null : {'target': target});
    final decoded = await _requestJson(
      uri,
      method: 'POST',
      token: token,
      notFoundMessage: '未找到该条新闻（HTTP 404）',
      timeout: const Duration(seconds: 95),
    );
    return MobileNewsDetail.fromJson(decoded);
  }

  Future<Map<String, dynamic>> _getJson(
    Uri initialUri, {
    required String token,
    required String notFoundMessage,
  }) => _requestJson(
    initialUri,
    method: 'GET',
    token: token,
    notFoundMessage: notFoundMessage,
  );

  Future<Map<String, dynamic>> _requestJson(
    Uri initialUri, {
    required String method,
    required String token,
    required String notFoundMessage,
    Duration timeout = requestTimeout,
    String timeoutMessage = '连接情报服务超时，请检查网络或服务状态',
  }) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty && initialUri.scheme != 'tailscale') {
      throw const MobileApiException('请先配置访问令牌');
    }
    if (cleanToken.contains('\r') || cleanToken.contains('\n')) {
      throw const MobileApiException('访问令牌包含非法换行字符');
    }

    final shared =
        initialUri.host.endsWith('.ts.net') && initialUri.port == 8743;
    const unavailable = '无法连接电脑上的 Rovin，请确认电脑已开启手机共享，且两端已连接 Tailscale。';

    try {
      var currentUri = initialUri;
      for (var hop = 0; hop <= _maxSameOriginRedirects; hop++) {
        final response = await sendHost(
          currentUri,
          method,
          cleanToken,
          timeout: timeout,
        );
        final code = response.statusCode;
        if (code == 301 ||
            code == 302 ||
            code == 303 ||
            code == 307 ||
            code == 308) {
          final loc = response.headers['location']?.trim() ?? '';
          if (loc.isEmpty) {
            throw MobileApiException(
              '服务返回跳转但缺少目标地址（HTTP $code）',
              statusCode: code,
            );
          }
          final nextUri = currentUri.resolve(loc);
          if (!isSameOrigin(currentUri, nextUri)) {
            throw MobileApiException(
              '已拦截跨站或不安全跳转（${nextUri.scheme}://${nextUri.host}），防止令牌泄露',
              statusCode: code,
            );
          }
          final nextErr = validateBaseUrl(
            nextUri.replace(path: '', query: null, fragment: null).toString(),
          );
          if (nextErr != null) {
            throw MobileApiException('已拦截不安全跳转：$nextErr', statusCode: code);
          }
          if (hop == _maxSameOriginRedirects) {
            throw MobileApiException('服务跳转次数过多（HTTP $code）', statusCode: code);
          }
          currentUri = nextUri;
          continue;
        }

        if (code == 401 || code == 403) {
          throw MobileApiException('访问令牌无效或未授权（HTTP $code）', statusCode: code);
        }
        if (code == 404) {
          throw MobileApiException(notFoundMessage, statusCode: 404);
        }
        if (code == 400) {
          final bodyText = utf8.decode(
            response.bodyBytes,
            allowMalformed: true,
          );
          try {
            final errObj = jsonDecode(bodyText);
            if (errObj is Map<String, dynamic> &&
                errObj['error'] == 'search_required') {
              throw const MobileApiException(
                '检索全库时请先输入关键词或选择日期/来源',
                statusCode: 400,
              );
            }
          } on MobileApiException {
            rethrow;
          } catch (_) {}
          throw const MobileApiException('请求参数无效（HTTP 400）', statusCode: 400);
        }
        if (code < 200 || code >= 300) {
          final bodyText = utf8.decode(
            response.bodyBytes,
            allowMalformed: true,
          );
          try {
            final errObj = jsonDecode(bodyText);
            if (errObj is Map<String, dynamic> &&
                errObj['message'] is String &&
                (errObj['message'] as String).trim().isNotEmpty) {
              throw MobileApiException(
                (errObj['message'] as String).trim(),
                statusCode: code,
              );
            }
          } on MobileApiException {
            rethrow;
          } catch (_) {}
          throw MobileApiException('情报服务返回异常（HTTP $code）', statusCode: code);
        }

        final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
        final decoded = jsonDecode(bodyText);
        if (decoded is! Map<String, dynamic>) {
          throw const MobileApiException('情报服务返回的数据结构无效');
        }
        return decoded;
      }
      throw const MobileApiException('请求未能完成');
    } on MobileApiException {
      rethrow;
    } on TimeoutException {
      throw MobileApiException(
        shared && method == 'GET'
            ? '主机响应超时，请检查电脑上的手机共享和 Tailscale 连接。'
            : timeoutMessage,
      );
    } on SocketException {
      if (shared) throw const MobileApiException(unavailable);
      throw const MobileApiException('无法连接到情报服务，请检查地址与网络');
    } on HandshakeException {
      throw const MobileApiException('HTTPS 证书校验失败，请检查服务证书');
    } on FormatException {
      throw const MobileApiException('无法解析情报服务返回的 JSON 数据');
    } catch (_) {
      throw const MobileApiException('拉取情报失败，请稍后重试');
    }
  }
}
