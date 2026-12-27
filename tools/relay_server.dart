import 'dart:async';
import 'dart:convert' hide Base64Codec;
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:courselens/core/courselens_core.dart';

import 'cli_auth_html.g.dart' as generated;

/// CourseLens Web 无状态 HTTP 转发网关（本地 `dart run tools/relay_server.dart`）。
///
/// 安全保证：
/// 1. 零落盘、零日志打印 Cookie 或请求体（口令不留痕）；
/// 2. 每一跳均执行 SSRF 内网地址阻断（环回、RFC1918 私网、链路本地、CGNAT、IPv6 ULA）；
/// 3. 每一跳均执行 `HostPolicy.isAllowed` 学校域名白名单校验；
/// 4. 完整保留多条 `Set-Cookie` 及其产生跳的 URL，供前端内存 `CookieJar` 精确归档。
class CourseLensRelayServer {
  CourseLensRelayServer({
    this.corsOrigin = '*',
    this.allowPrivateLoopbackForTest = false,
    this.cliAuthPortalUrl,
    this.cliAuthCasUrl,
    this.maxRedirects = 12,
    this.timeout = const Duration(seconds: 20),
    io.HttpClient? upstreamClient,
  }) : _client = upstreamClient ?? _createClient(allowPrivateLoopbackForTest);

  final String corsOrigin;
  final bool allowPrivateLoopbackForTest;
  final String? cliAuthPortalUrl;
  final String? cliAuthCasUrl;
  final int maxRedirects;
  final Duration timeout;
  final io.HttpClient _client;
  io.HttpServer? _server;

  int get port => _server?.port ?? 0;

  static const String defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Safari/537.36';

  static const int _maxUpstreamResponseBytes = 16 * 1024 * 1024;

  static const Set<String> _strippedRequestHeaders = <String>{
    'host',
    'content-length',
    'connection',
    'keep-alive',
    'transfer-encoding',
    'te',
    'trailer',
    'upgrade',
    'proxy-authorization',
    'proxy-connection',
    'x-forwarded-for',
    'x-forwarded-host',
    'x-forwarded-proto',
    'x-real-ip',
  };

  static const String cliAuthCsp =
      "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
      "connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; "
      "frame-ancestors 'none'";

  static final Uint8List _cliAuthHtmlBytes = Uint8List.fromList(
    utf8.encode(cliAuthHtml),
  );

  static io.HttpClient _createClient(bool allowPrivateLoopback) {
    final c = io.HttpClient();
    c.connectionTimeout = const Duration(seconds: 15);
    c.autoUncompress = true;
    c.findProxy = null;
    if (!allowPrivateLoopback) {
      c.connectionFactory = (uri, _, _) => _connectPublic(uri);
    }
    return c;
  }

  static Future<io.ConnectionTask<io.Socket>> _connectPublic(Uri uri) async {
    final addresses = await _resolvePublicAddresses(uri.host);
    io.ConnectionTask<io.Socket>? pending;
    io.Socket? connected;
    var cancelled = false;

    Future<io.Socket> connect() async {
      io.SocketException? lastError;
      for (final address in addresses) {
        if (cancelled) break;
        try {
          final task = await io.Socket.startConnect(address, uri.port);
          pending = task;
          if (cancelled) task.cancel();
          final socket = await task.socket;
          connected = socket;
          if (cancelled) {
            socket.destroy();
            break;
          }
          if (!uri.isScheme('https')) return socket;
          try {
            // HttpClient expects a TLS socket from a direct HTTPS factory.
            return await io.SecureSocket.secure(socket, host: uri.host);
          } catch (_) {
            socket.destroy();
            rethrow;
          }
        } on io.SocketException catch (error) {
          lastError = error;
        }
      }
      throw lastError ?? const io.SocketException('连接已取消');
    }

    return io.ConnectionTask.fromSocket(connect(), () {
      cancelled = true;
      pending?.cancel();
      connected?.destroy();
    });
  }

  Future<int> start({Object address = '127.0.0.1', int port = 8787}) async {
    final server = await io.HttpServer.bind(address, port);
    _server = server;
    unawaited(_serve(server));
    return server.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _client.close(force: true);
  }

  Future<void> _serve(io.HttpServer server) async {
    await for (final req in server) {
      unawaited(_handleRequest(req));
    }
  }

  void _applyCors(io.HttpResponse res) {
    res.headers
      ..set('Access-Control-Allow-Origin', corsOrigin)
      ..set('Access-Control-Allow-Methods', 'GET, HEAD, POST, OPTIONS')
      ..set('Access-Control-Allow-Headers', 'Content-Type')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Cache-Control', 'no-store');
  }

  Future<void> _handleRequest(io.HttpRequest req) async {
    final res = req.response;

    if ((req.uri.path == '/cli-auth' || req.uri.path == '/cli-auth/') &&
        (req.method == 'GET' || req.method == 'HEAD')) {
      await _writeCliAuth(res, headOnly: req.method == 'HEAD');
      return;
    }

    _applyCors(res);

    if (req.method == 'OPTIONS') {
      res.statusCode = 204;
      await res.close();
      return;
    }

    if (req.uri.path == '/health') {
      if (req.method == 'GET') {
        await _writeJson(res, 200, const {
          'ok': true,
          'service': 'courselens-relay',
        });
        return;
      }
      if (req.method == 'HEAD') {
        res.statusCode = 200;
        res.headers.contentType = io.ContentType.json;
        await res.close();
        return;
      }
      await _writeJson(res, 404, const {'error': 'Not Found'});
      return;
    }

    if (req.method != 'POST' || req.uri.path != '/v1/forward') {
      await _writeJson(res, 404, const {'error': 'Not Found'});
      return;
    }

    try {
      final rawBytes = await _readBoundedBody(req, maxBytes: 2 * 1024 * 1024);
      final decoded = jsonDecode(utf8.decode(rawBytes));
      if (decoded is! Map) {
        throw const _RelayRejection(400, 'VALIDATION_FAILED', '请求体必须是 JSON 对象');
      }
      final payload = Map<String, dynamic>.from(decoded);
      final forwarded = await _forward(payload);
      await _writeJson(res, 200, forwarded);
    } on _RelayRejection catch (rejection) {
      await _writeJson(res, rejection.httpStatus, {
        'status': rejection.code,
        'error': rejection.message,
      });
    } catch (error) {
      await _writeJson(res, 502, {
        'status': 'NETWORK_ERROR',
        'error': '上游教务请求失败：$error',
      });
    }
  }

  Future<Map<String, Object?>> _forward(Map<String, dynamic> payload) async {
    final methodName = (payload['method']?.toString() ?? 'GET').toUpperCase();
    if (methodName != 'GET' && methodName != 'POST') {
      throw const _RelayRejection(400, 'UNTRUSTED_URL', '仅支持 GET / POST 方法');
    }
    final initialUrl = payload['url']?.toString() ?? '';
    final followRedirects = payload['followRedirects'] != false;
    final bypassCache = payload['bypassCache'] == true;
    final requireSecure = payload['requireSecure'] == true;
    final allowedHosts = (payload['allowedHosts'] is List)
        ? (payload['allowedHosts'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    final reqHeaders = <String, String>{};
    if (payload['headers'] is Map) {
      for (final entry in (payload['headers'] as Map).entries) {
        reqHeaders[entry.key.toString()] = entry.value?.toString() ?? '';
      }
    }

    final bodyB64 = payload['bodyBase64']?.toString() ?? '';
    Uint8List? currentBody;
    if (bodyB64.isNotEmpty) {
      currentBody = Base64Codec.decode(bodyB64);
      if (currentBody == null) {
        throw const _RelayRejection(
          400,
          'VALIDATION_FAILED',
          'bodyBase64 不是合法的 Base64 编码',
        );
      }
    }

    if (allowedHosts.isNotEmpty &&
        !HostPolicy.isAllowed(initialUrl, allowedHosts, requireSecure)) {
      throw _RelayRejection(403, 'UNTRUSTED_URL', '目标域名不在学校白名单内：$initialUrl');
    }

    final initialUri = Uri.tryParse(initialUrl);
    final initialOrigin = initialUri != null &&
            (initialUri.isScheme('http') || initialUri.isScheme('https'))
        ? initialUri.origin
        : '';

    final startedWithPost = methodName == 'POST';
    var currentUrl = initialUrl;
    var currentMethod = methodName;
    var convertedPostToGet = false;
    final hopJar = CookieJar(
      clock: () => DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    final hopTombstones = <StoredCookie>[];
    final hopCookies = <Map<String, String>>[];

    for (var hop = 0; hop <= maxRedirects; hop++) {
      final uri = Uri.tryParse(currentUrl);
      if (uri == null ||
          (!uri.isScheme('http') && !uri.isScheme('https')) ||
          (requireSecure && !uri.isScheme('https')) ||
          uri.userInfo.isNotEmpty) {
        throw _RelayRejection(
          403,
          'UNTRUSTED_URL',
          '拒绝非法或含凭据的目标地址：$currentUrl',
        );
      }

      await _enforceSsrfGuard(uri.host);

      final sameOrigin = uri.origin == initialOrigin;
      var requestTransmitted = hop > 0 && startedWithPost;
      late final io.HttpClientResponse upstreamRes;
      late final Uint8List bodyBytes;

      try {
        final upstreamReq =
            await _client.openUrl(currentMethod, uri).timeout(timeout);
        upstreamReq.followRedirects = false;

        String? initialCookie;
        var hasUa = false;
        var hasCacheControl = false;
        var hasPragma = false;
        for (final entry in reqHeaders.entries) {
          final lower = entry.key.toLowerCase();
          if (lower == 'cookie') {
            if (sameOrigin) initialCookie = entry.value;
            continue;
          }
          if (_strippedRequestHeaders.contains(lower) ||
              lower.startsWith('cf-')) {
            continue;
          }
          if (convertedPostToGet && lower == 'content-type') continue;
          if (!sameOrigin &&
              const {'authorization', 'origin', 'referer'}.contains(lower)) {
            continue;
          }
          if (lower == 'user-agent') hasUa = true;
          if (lower == 'cache-control') hasCacheControl = true;
          if (lower == 'pragma') hasPragma = true;
          upstreamReq.headers.set(entry.key, entry.value);
        }
        if (!hasUa) {
          upstreamReq.headers.set(
            io.HttpHeaders.userAgentHeader,
            defaultUserAgent,
          );
        }
        if (bypassCache) {
          if (!hasCacheControl) {
            upstreamReq.headers.set(
              io.HttpHeaders.cacheControlHeader,
              'no-cache',
            );
          }
          if (!hasPragma) {
            upstreamReq.headers.set(io.HttpHeaders.pragmaHeader, 'no-cache');
          }
        }

        final parsedHop = Urls.parseUrl(currentUrl);
        final activeHopCookies = parsedHop == null
            ? const <StoredCookie>[]
            : await hopJar.loadForParsedUrl(parsedHop);
        final deletedNames = parsedHop == null
            ? const <String>{}
            : _deletedNamesForUrl(hopTombstones, parsedHop);
        final mergedCookie = _mergeCookies(
          initialCookie,
          activeHopCookies,
          deletedNames: deletedNames,
        );
        if (mergedCookie.isNotEmpty) {
          upstreamReq.headers.set(io.HttpHeaders.cookieHeader, mergedCookie);
        }

        if (currentBody != null && currentBody.isNotEmpty) {
          upstreamReq.contentLength = currentBody.length;
          upstreamReq.add(currentBody);
        }
        if (startedWithPost) {
          requestTransmitted = true;
        }

        upstreamRes = await upstreamReq.close().timeout(timeout);
        final bodyBuilder = BytesBuilder(copy: false);
        var totalBytes = 0;
        await for (final chunk in upstreamRes.timeout(timeout)) {
          totalBytes += chunk.length;
          if (totalBytes > _maxUpstreamResponseBytes) {
            throw const _RelayRejection(
              502,
              'NETWORK_ERROR',
              '上游教务响应体超过 16MB 安全上限',
            );
          }
          bodyBuilder.add(chunk);
        }
        bodyBytes = bodyBuilder.takeBytes();
      } on _RelayRejection {
        rethrow;
      } on TimeoutException {
        if (requestTransmitted) {
          throw const _RelayRejection(
            504,
            'RESULT_UNKNOWN',
            '上游 POST 请求超时，执行结果未知，已中止自动重试',
          );
        }
        throw const _RelayRejection(502, 'NETWORK_ERROR', '请求上游教务服务器超时');
      } on io.SocketException catch (error) {
        if (requestTransmitted) {
          throw _RelayRejection(
            504,
            'RESULT_UNKNOWN',
            '上游 POST 请求传输中断，执行结果未知：${error.message}',
          );
        }
        rethrow;
      } on io.HttpException catch (error) {
        if (requestTransmitted) {
          throw _RelayRejection(
            504,
            'RESULT_UNKNOWN',
            '上游 POST 请求协议中断，执行结果未知：${error.message}',
          );
        }
        rethrow;
      }

      final headerMap = <String, List<String>>{};
      upstreamRes.headers.forEach((name, values) {
        headerMap[name] = List<String>.from(values);
      });

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (parsedHopFromUrl(currentUrl) case final parsedHop?) {
        final parsedHopList = <StoredCookie>[];
        for (final entry in headerMap.entries) {
          if (entry.key.toLowerCase() == 'set-cookie') {
            for (final line in entry.value) {
              hopCookies.add({'url': currentUrl, 'setCookie': line});
              final c = SetCookie.parse(line, parsedHop, now);
              if (c != null) parsedHopList.add(c);
            }
          }
        }
        if (parsedHopList.isNotEmpty) {
          _recordHopTombstones(hopTombstones, parsedHopList, now);
          await hopJar.save(parsedHop, parsedHopList);
        }
      }

      final status = upstreamRes.statusCode;
      final isRedirect = status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308;
      final location = _firstHeader(headerMap, 'location');

      if (!followRedirects || !isRedirect || location == null) {
        return <String, Object?>{
          'status': status,
          'finalUrl': currentUrl,
          'headers': headerMap,
          'bodyBase64': Base64Codec.encode(bodyBytes),
          'hopCookies': hopCookies,
        };
      }

      if (hop == maxRedirects) {
        if (startedWithPost) {
          throw const _RelayRejection(
            504,
            'RESULT_UNKNOWN',
            'POST 请求重定向次数超过上限（12 次），执行结果未知',
          );
        }
        throw const _RelayRejection(502, 'NETWORK_ERROR', '重定向次数超过上限（12 次）');
      }

      final nextUrl = upgradeSameHostHttpRedirect(
        currentUrl,
        Urls.resolve(currentUrl, location),
      );
      final nextUri = Uri.tryParse(nextUrl);
      var blocked = false;
      if (allowedHosts.isNotEmpty &&
          !HostPolicy.isAllowed(nextUrl, allowedHosts, requireSecure)) {
        blocked = true;
      } else if (nextUri == null ||
          (!nextUri.isScheme('http') && !nextUri.isScheme('https')) ||
          (requireSecure && !nextUri.isScheme('https')) ||
          nextUri.userInfo.isNotEmpty ||
          ((status == 307 || status == 308) &&
              currentMethod == 'POST' &&
              nextUri.origin != uri.origin)) {
        blocked = true;
      } else {
        try {
          await _enforceSsrfGuard(nextUri.host);
        } on _RelayRejection {
          blocked = true;
        }
      }

      if (blocked) {
        final blockedHeaders = <String, List<String>>{
          ...headerMap,
          HostGuardedHttpEngine.blockedRedirectHeader: <String>[nextUrl],
        };
        return <String, Object?>{
          'status': status,
          'finalUrl': currentUrl,
          'headers': blockedHeaders,
          'bodyBase64': Base64Codec.encode(bodyBytes),
          'hopCookies': hopCookies,
        };
      }

      if (status == 301 || status == 302 || status == 303) {
        if (currentMethod == 'POST') {
          convertedPostToGet = true;
        }
        currentMethod = 'GET';
        currentBody = null;
      }
      currentUrl = nextUrl;
    }

    throw const _RelayRejection(502, 'NETWORK_ERROR', '重定向异常中断');
  }

  static ParsedUrl? parsedHopFromUrl(String url) => Urls.parseUrl(url);

  Future<void> _enforceSsrfGuard(String host) async {
    if (allowPrivateLoopbackForTest) return;
    await _resolvePublicAddresses(host);
  }

  static Future<List<io.InternetAddress>> _resolvePublicAddresses(
    String host,
  ) async {
    var clean = host.startsWith('[') && host.endsWith(']')
        ? host.substring(1, host.length - 1)
        : host;
    clean = clean.replaceFirst(RegExp(r'\.+$'), '');
    if (clean.isEmpty) {
      throw _RelayRejection(403, 'UNTRUSTED_URL', 'SSRF 防护：拒绝空主机名 $host');
    }
    final lower = clean.toLowerCase();
    if (lower == 'localhost' ||
        lower.endsWith('.localhost') ||
        lower.endsWith('.local') ||
        lower.endsWith('.internal')) {
      throw _RelayRejection(403, 'UNTRUSTED_URL', 'SSRF 防护：禁止访问环回或本地域名 $host');
    }
    final literal = io.InternetAddress.tryParse(clean);
    if (literal != null) {
      if (isPrivateOrLoopbackAddress(literal)) {
        throw _RelayRejection(
          403,
          'UNTRUSTED_URL',
          'SSRF 防护：禁止访问内网或环回地址 $host',
        );
      }
      return [literal];
    }
    final resolved = await io.InternetAddress.lookup(
      clean,
    ).timeout(const Duration(seconds: 5));
    if (resolved.isEmpty) {
      throw const _RelayRejection(403, 'UNTRUSTED_URL', '无法解析安全的目标地址');
    }
    for (final addr in resolved) {
      if (isPrivateOrLoopbackAddress(addr)) {
        throw _RelayRejection(
          403,
          'UNTRUSTED_URL',
          'SSRF 防护：域名 $host 解析到了内网或环回地址',
        );
      }
    }
    return resolved;
  }

  static bool isPrivateOrLoopbackAddress(io.InternetAddress addr) {
    if (addr.isLoopback || addr.isLinkLocal || addr.isMulticast) return true;
    final raw = addr.rawAddress;
    if (addr.type == io.InternetAddressType.IPv4 && raw.length == 4) {
      final a = raw[0];
      final b = raw[1];
      final c = raw[2];
      if (a == 0 || a == 10 || a == 127) return true;
      if (a == 169 && b == 254) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 192 && b == 168) return true;
      if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT
      if (a == 192 && b == 0 && (c == 0 || c == 2)) return true;
      if (a == 198 && (b == 18 || b == 19)) return true;
      if (a == 198 && b == 51 && c == 100) return true;
      if (a == 203 && b == 0 && c == 113) return true;
      if (a >= 224) return true;
      return false;
    }
    if (addr.type == io.InternetAddressType.IPv6 && raw.length == 16) {
      // Mirrors isPrivateOrLoopbackHost in workers/session_gateway/src/net_policy.js;
      // ranges are pinned by test/fixtures/ssrf_reserved_ranges.json.
      final w = List<int>.generate(
        8,
        (i) => (raw[2 * i] << 8) | raw[2 * i + 1],
      );
      bool zeroWords(int from, int to) =>
          w.sublist(from, to).every((x) => x == 0);
      bool embeddedV4(int hi, int lo) => isPrivateOrLoopbackAddress(
            io.InternetAddress.fromRawAddress(
              Uint8List.fromList(<int>[hi >> 8, hi & 0xFF, lo >> 8, lo & 0xFF]),
              type: io.InternetAddressType.IPv4,
            ),
          );
      // ::/128 unspecified, ::1/128 loopback
      if (zeroWords(0, 7) && (w[7] == 0 || w[7] == 1)) return true;
      // ::/96 IPv4-compatible, ::ffff:0:0/96 IPv4-mapped
      if (zeroWords(0, 5) && (w[5] == 0 || w[5] == 0xFFFF)) {
        return embeddedV4(w[6], w[7]);
      }
      // ::ffff:0:0:0/96 IPv4-translated (RFC 2765)
      if (zeroWords(0, 4) && w[4] == 0xFFFF && w[5] == 0) {
        return embeddedV4(w[6], w[7]);
      }
      // 64:ff9b::/96 NAT64 well-known (RFC 6052)
      if (w[0] == 0x0064 && w[1] == 0xFF9B && zeroWords(2, 6)) {
        return embeddedV4(w[6], w[7]);
      }
      // 64:ff9b:1::/48 NAT64 local-use private translation (RFC 8215)
      if (w[0] == 0x0064 && w[1] == 0xFF9B && w[2] == 1) return true;
      // 2002::/16 6to4
      if (w[0] == 0x2002 && embeddedV4(w[1], w[2])) return true;
      // 100::/64 discard-only (RFC 6666)
      if (w[0] == 0x0100 && zeroWords(1, 4)) return true;
      // 2001:db8::/32 documentation (RFC 3849)
      if (w[0] == 0x2001 && w[1] == 0x0DB8) return true;
      // fc00::/7 unique local
      if ((w[0] & 0xFE00) == 0xFC00) return true;
      // fe80::/10 link-local
      if ((w[0] & 0xFFC0) == 0xFE80) return true;
      // fec0::/10 deprecated site-local (RFC 3879)
      if ((w[0] & 0xFFC0) == 0xFEC0) return true;
      // ff00::/8 multicast
      if ((w[0] & 0xFF00) == 0xFF00) return true;
    }
    return false;
  }

  static Future<Uint8List> _readBoundedBody(
    io.HttpRequest req, {
    required int maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in req) {
      total += chunk.length;
      if (total > maxBytes) {
        throw const _RelayRejection(413, 'NETWORK_ERROR', '请求体超过 2MB 限制');
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> _writeCliAuth(
    io.HttpResponse res, {
    required bool headOnly,
  }) async {
    res.statusCode = 200;
    res.headers
      ..set(io.HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8')
      ..set(io.HttpHeaders.cacheControlHeader, 'no-store')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('X-Frame-Options', 'DENY')
      ..set('Content-Security-Policy', cliAuthCsp);
    if (!headOnly) {
      final portal = cliAuthPortalUrl;
      final cas = cliAuthCasUrl;
      if (portal == null) {
        res.contentLength = _cliAuthHtmlBytes.length;
        res.add(_cliAuthHtmlBytes);
      } else {
        final config = jsonEncode({
          'portalUrl': portal,
          'casUrl': cas,
        }).replaceAll('<', r'\u003c');
        final bytes = utf8.encode(
          cliAuthHtml.replaceFirst(
            '/* COURSELENS_BRIDGE_CONFIG */ null',
            config,
          ),
        );
        res.contentLength = bytes.length;
        res.add(bytes);
      }
    }
    await res.close();
  }

  static Future<void> _writeJson(
    io.HttpResponse res,
    int status,
    Map<String, Object?> body,
  ) async {
    res.statusCode = status;
    res.headers.contentType = io.ContentType.json;
    res.add(utf8.encode(jsonEncode(body)));
    await res.close();
  }

  static String _mergeCookies(
    String? initial,
    List<StoredCookie> activeHopCookies, {
    Set<String> deletedNames = const <String>{},
  }) {
    final initialPairs = <(String, String)>[];
    if (initial != null && initial.trim().isNotEmpty) {
      for (final seg in initial.split(';')) {
        final eq = seg.indexOf('=');
        if (eq <= 0) continue;
        final k = seg.substring(0, eq).trim();
        final v = seg.substring(eq + 1).trim();
        if (k.isEmpty || _isDeleteSentinelValue(v)) continue;
        initialPairs.add((k, v));
      }
    }

    final activeHopNames = activeHopCookies.map((c) => c.name).toSet();
    final out = <String>[
      for (final c in activeHopCookies) '${c.name}=${c.value}',
      for (final (k, v) in initialPairs)
        if (!activeHopNames.contains(k) && !deletedNames.contains(k)) '$k=$v',
    ];
    return out.join('; ');
  }

  static void _recordHopTombstones(
    List<StoredCookie> tombstones,
    List<StoredCookie> incoming,
    int nowEpochSeconds,
  ) {
    for (final c in incoming) {
      tombstones.removeWhere(
        (t) => t.name == c.name && t.domain == c.domain && t.path == c.path,
      );
      if (_isDeletedOrExpired(c, nowEpochSeconds)) {
        tombstones.add(c);
      }
    }
  }

  static Set<String> _deletedNamesForUrl(
    List<StoredCookie> tombstones,
    ParsedUrl url,
  ) {
    final out = <String>{};
    for (final c in tombstones) {
      if (_cookieMatchesUrl(c, url)) {
        out.add(c.name);
      }
    }
    return out;
  }

  static bool _cookieMatchesUrl(StoredCookie cookie, ParsedUrl url) {
    if (cookie.hostOnly) {
      if (url.host != cookie.domain) return false;
    } else if (!SetCookie.domainMatch(url.host, cookie.domain)) {
      return false;
    }
    if (cookie.secure && !url.isSecure) return false;
    return SetCookie.pathMatch(url.path, cookie.path);
  }

  static bool _isDeleteSentinelValue(String value) =>
      value.trim().toLowerCase() == 'deleteme';

  static bool _isDeletedOrExpired(StoredCookie c, int nowEpochSeconds) =>
      (c.expiresAtEpochSeconds != null &&
          c.expiresAtEpochSeconds! <= nowEpochSeconds) ||
      _isDeleteSentinelValue(c.value);

  static final RegExp _httpAuthoritySplit = RegExp(
    r'^[Hh][Tt][Tt][Pp]://([^/?#]+)(.*)$',
  );

  /// 修复反代（Nginx TLS -> Tomcat:80 未配 `proxy_redirect`）在同主机上返回明文
  /// `http://` `Location` 的场景。
  static String upgradeSameHostHttpRedirect(
    String currentUrl,
    String resolvedNextUrl,
  ) {
    final src = Urls.parseUrl(currentUrl);
    final dst = Urls.parseUrl(resolvedNextUrl);
    if (src == null || dst == null) return resolvedNextUrl;
    if (src.userInfo != null || dst.userInfo != null) return resolvedNextUrl;
    final srcDefaultHttps = src.scheme.toLowerCase() == 'https' &&
        (!src.hasExplicitPort || src.port == 443);
    final dstDefaultHttp = dst.scheme.toLowerCase() == 'http' &&
        (!dst.hasExplicitPort || dst.port == 80);
    if (!srcDefaultHttps || !dstDefaultHttp || dst.host != src.host) {
      return resolvedNextUrl;
    }

    final match = _httpAuthoritySplit.firstMatch(resolvedNextUrl.trim());
    if (match == null) return resolvedNextUrl;
    final rawSuffix = match.group(2) ?? '';
    final normalizedSuffix = rawSuffix.isEmpty
        ? '/'
        : (rawSuffix.startsWith('/') ? rawSuffix : '/$rawSuffix');
    final formattedHost = dst.host.contains(':') ? '[${dst.host}]' : dst.host;
    return 'https://$formattedHost$normalizedSuffix';
  }

  static String? _firstHeader(Map<String, List<String>> headers, String lower) {
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == lower && e.value.isNotEmpty) {
        return e.value.first;
      }
    }
    return null;
  }

  static const String cliAuthHtml = generated.cliAuthHtml;
}

class _RelayRejection implements Exception {
  const _RelayRejection(this.httpStatus, this.code, this.message);
  final int httpStatus;
  final String code;
  final String message;
}

Future<void> main(List<String> args) async {
  var port = 8787;
  var cors = '*';
  for (final arg in args) {
    if (arg.startsWith('--port=')) {
      port = int.tryParse(arg.substring('--port='.length)) ?? 8787;
    } else if (arg.startsWith('--cors=')) {
      cors = arg.substring('--cors='.length);
    }
  }
  final relay = CourseLensRelayServer(
    corsOrigin: cors,
    cliAuthPortalUrl: io.Platform.environment['CLI_AUTH_PORTAL_URL'],
    cliAuthCasUrl: io.Platform.environment['CLI_AUTH_CAS_URL'],
  );
  final boundPort = await relay.start(port: port);
  io.stdout.writeln(
    'CourseLens Stateless Web Relay listening on http://127.0.0.1:$boundPort/v1/forward',
  );
}
