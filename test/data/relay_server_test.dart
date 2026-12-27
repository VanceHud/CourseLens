import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/data/http/io_http_engine.dart';
import 'package:courselens/data/webview/web_session_bridge_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:shared_preferences/shared_preferences.dart';

import '../../tools/relay_server.dart';

void main() {
  group('CourseLensRelayServer + RelayHttpEngine + IoHttpEngine', () {
    late io.HttpServer fakeSchool;
    late int schoolPort;
    late int redirectPort;
    late CourseLensRelayServer relay;
    late int relayPort;

    setUp(() async {
      fakeSchool = await io.HttpServer.bind('127.0.0.1', 0);
      schoolPort = fakeSchool.port;
      fakeSchool.listen((req) async {
        final res = req.response;
        if (req.uri.path == '/approved-redirect') {
          res.statusCode = 302;
          res.headers.set('Location', 'http://127.0.0.1:$redirectPort/receipt');
          await res.close();
          return;
        }
        if (req.uri.path == '/cas/login') {
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'CASTGC=TGT-1; Path=/cas; HttpOnly',
          );
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'CASPRIVACY=1; Path=/cas',
          );
          res.statusCode = 302;
          res.headers.set(
            io.HttpHeaders.locationHeader,
            'http://127.0.0.1:$schoolPort/jwglxt/ticket',
          );
          await res.close();
          return;
        }
        if (req.uri.path == '/jwglxt/ticket') {
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'JSESSIONID=JW-OK; Path=/jwglxt; HttpOnly',
          );
          res.statusCode = 200;
          res.write('WELCOME:${req.headers.value(io.HttpHeaders.cookieHeader) ?? ''}');
          await res.close();
          return;
        }
        if (req.uri.path == '/evil-redirect') {
          res.statusCode = 302;
          res.headers.set(
            io.HttpHeaders.locationHeader,
            'https://phishing.example.com/steal',
          );
          await res.close();
          return;
        }
        if (req.uri.path == '/jwglxt/echo-headers') {
          final bodyBytes = await req.fold<List<int>>(
            <int>[],
            (acc, chunk) => acc..addAll(chunk),
          );
          res.statusCode = 200;
          res.headers.contentType = io.ContentType.json;
          res.write(
            jsonEncode(<String, Object?>{
              'method': req.method,
              'userAgent': req.headers.value(io.HttpHeaders.userAgentHeader),
              'contentType':
                  req.headers.value(io.HttpHeaders.contentTypeHeader),
              'cookie': req.headers.value(io.HttpHeaders.cookieHeader),
              'cacheControl':
                  req.headers.value(io.HttpHeaders.cacheControlHeader),
              'pragma': req.headers.value(io.HttpHeaders.pragmaHeader),
              'bodyLen': bodyBytes.length,
            }),
          );
          await res.close();
          return;
        }
        if (req.uri.path == '/jwglxt/post-slogin') {
          final bodyBytes = await req.fold<List<int>>(
            <int>[],
            (acc, chunk) => acc..addAll(chunk),
          );
          expect(req.method, equals('POST'));
          expect(
            req.headers.value(io.HttpHeaders.contentTypeHeader),
            contains('application/x-www-form-urlencoded'),
          );
          expect(bodyBytes, isNotEmpty);
          res.statusCode = 302;
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'JSESSIONID=authed_jw; Path=/jwglxt; HttpOnly',
          );
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'rememberMe=deleteMe; Path=/jwglxt; HttpOnly',
          );
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'OLD_TMP=gone; Path=/; Max-Age=0',
          );
          res.headers.set(
            io.HttpHeaders.locationHeader,
            'http://127.0.0.1:$schoolPort/jwglxt/echo-headers',
          );
          await res.close();
          return;
        }
        if (req.uri.path == '/dual-cookie-hop0') {
          res.statusCode = 302;
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'JSESSIONID=root_sid; Path=/; HttpOnly',
          );
          res.headers.set(
            io.HttpHeaders.locationHeader,
            'http://127.0.0.1:$schoolPort/jwglxt/dual-cookie-hop1',
          );
          await res.close();
          return;
        }
        if (req.uri.path == '/jwglxt/dual-cookie-hop1') {
          res.statusCode = 302;
          res.headers.add(
            io.HttpHeaders.setCookieHeader,
            'JSESSIONID=jw_sid; Path=/jwglxt; HttpOnly',
          );
          res.headers.set(
            io.HttpHeaders.locationHeader,
            'http://127.0.0.1:$schoolPort/jwglxt/echo-headers',
          );
          await res.close();
          return;
        }
        res.statusCode = 404;
        await res.close();
      });

      relay = CourseLensRelayServer(allowPrivateLoopbackForTest: true);
      relayPort = await relay.start(port: 0);
    });

    tearDown(() async {
      await relay.stop();
      await fakeSchool.close(force: true);
    });

    test('Allowed cross-origin hops omit the first request credentials', () async {
      final destination = await io.HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => destination.close(force: true));
      redirectPort = destination.port;
      destination.listen((request) async {
        request.response.write(jsonEncode({
          'cookie': request.headers.value('cookie'),
          'authorization': request.headers.value('authorization'),
        }));
        await request.response.close();
      });
      HttpPolicySnapshot policy() => HttpPolicySnapshot(
            allowedHosts: [
              'http://127.0.0.1:$schoolPort',
              'http://127.0.0.1:$redirectPort',
            ],
            requireSecure: false,
            relayBaseUrl: 'http://127.0.0.1:$relayPort',
          );
      for (final engine in [
        IoHttpEngine(policyProvider: policy),
        RelayHttpEngine(policyProvider: policy),
      ]) {
        final response = await engine.execute(HttpRequest(
          method: HttpMethod.get,
          url: 'http://127.0.0.1:$schoolPort/approved-redirect',
          headers: const {
            'Cookie': 'JSESSIONID=fixture',
            'Authorization': 'Bearer fixture',
          },
        ));
        expect(response.status, 200);
        expect(jsonDecode(utf8.decode(response.body)), {
          'cookie': null,
          'authorization': null,
        });
      }
    });

    test('RelayHttpEngine preserves multi-hop Set-Cookie and blocks off-whitelist redirects', () async {
      final rawRelay = RelayHttpEngine(
        policyProvider: () => HttpPolicySnapshot(
          allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
          requireSecure: false,
          relayBaseUrl: 'http://127.0.0.1:$relayPort',
        ),
      );
      final guarded = HostGuardedHttpEngine(
        rawRelay,
        allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
        requireSecure: false,
      );

      final ok = await guarded.execute(
        HttpRequest(
          method: HttpMethod.get,
          url: 'http://127.0.0.1:$schoolPort/cas/login',
        ),
      );
      expect(ok.status, equals(200));
      expect(
        ok.finalUrl,
        equals('http://127.0.0.1:$schoolPort/jwglxt/ticket'),
      );
      final cookieNames = ok.cookies.map((c) => c.name).toSet();
      expect(
        cookieNames,
        containsAll(<String>['CASTGC', 'CASPRIVACY', 'JSESSIONID']),
      );

      await expectLater(
        guarded.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/evil-redirect',
          ),
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.UNTRUSTED_URL,
          ),
        ),
      );
    });

    test('Production RelayServer strictly blocks SSRF to loopback and RFC1918', () async {
      final strictRelay = CourseLensRelayServer(); // allowPrivateLoopbackForTest = false
      final strictPort = await strictRelay.start(port: 0);
      try {
        final engine = RelayHttpEngine(
          policyProvider: () => HttpPolicySnapshot(
            relayBaseUrl: 'http://127.0.0.1:$strictPort',
            requireSecure: false,
          ),
        );
        for (final target in <String>[
          'http://127.0.0.1:$schoolPort/jwglxt/ticket',
          'http://localhost:$schoolPort/',
          'http://10.0.0.1/',
          'http://192.168.1.1/',
          'http://169.254.169.254/latest/meta-data/',
        ]) {
          await expectLater(
            engine.execute(HttpRequest(method: HttpMethod.get, url: target)),
            throwsA(
              isA<AcademicException>().having(
                (e) => e.status,
                'status',
                AcademicStatus.UNTRUSTED_URL,
              ),
            ),
          );
        }
      } finally {
        await strictRelay.stop();
      }
    });

    test('IoHttpEngine reports the configured maxRedirects in the redirect-limit error', () async {
      final ioEngine = IoHttpEngine(
        policyProvider: () => HttpPolicySnapshot(
          allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
          requireSecure: false,
        ),
        maxRedirects: 0,
      );

      await expectLater(
        ioEngine.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/cas/login',
          ),
        ),
        throwsA(
          isA<AcademicException>()
              .having(
                (e) => e.status,
                'status',
                AcademicStatus.NETWORK_RETRYABLE,
              )
              .having(
                (e) => e.message,
                'message',
                '重定向次数超过上限（0 次）',
              ),
        ),
      );
    });

    test('IoHttpEngine enforces hop-by-hop HostPolicy and preserves multi-Set-Cookie', () async {
      final ioEngine = HostGuardedHttpEngine(
        IoHttpEngine(
          policyProvider: () => HttpPolicySnapshot(
            allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
            requireSecure: false,
          ),
        ),
        allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
        requireSecure: false,
      );

      final ok = await ioEngine.execute(
        HttpRequest(
          method: HttpMethod.get,
          url: 'http://127.0.0.1:$schoolPort/cas/login',
        ),
      );
      expect(ok.status, equals(200));
      expect(
        ok.cookies.map((c) => c.name).toSet(),
        containsAll(<String>['CASTGC', 'CASPRIVACY', 'JSESSIONID']),
      );

      await expectLater(
        ioEngine.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/evil-redirect',
          ),
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.UNTRUSTED_URL,
          ),
        ),
      );
    });

    test('GET /health and RelayHttpEngine.checkHealth / probeHealth verify relay status and CORS', () async {
      final relayEngine = RelayHttpEngine(
        policyProvider: () => HttpPolicySnapshot(
          relayBaseUrl: 'http://127.0.0.1:$relayPort/v1/forward/',
          requireSecure: false,
        ),
      );

      expect(await relayEngine.checkHealth(), isTrue);
      final probed = await relayEngine.probeHealth();
      expect(probed.ok, isTrue);
      expect(probed.statusCode, equals(200));
      expect(probed.service, equals('courselens-relay'));
      expect(probed.endpoint, equals('http://127.0.0.1:$relayPort/health'));

      // Verify CORS headers on GET /health directly
      final rawClient = io.HttpClient();
      try {
        final req = await rawClient.getUrl(
          Uri.parse('http://127.0.0.1:$relayPort/health'),
        );
        final res = await req.close();
        expect(res.statusCode, equals(200));
        expect(
          res.headers.value('access-control-allow-origin'),
          equals('*'),
        );
        final body = jsonDecode(await utf8.decoder.bind(res).join())
            as Map<String, dynamic>;
        expect(body, equals(const {'ok': true, 'service': 'courselens-relay'}));
      } finally {
        rawClient.close(force: true);
      }

      // Empty or unreachable relay returns false cleanly without throwing
      expect(await RelayHttpEngine.checkUrl(''), isFalse);
      expect(
        await RelayHttpEngine.checkUrl(
          'http://127.0.0.1:1',
          timeout: const Duration(milliseconds: 250),
        ),
        isFalse,
      );
    });

    test('IoHttpEngine and RelayServer use desktop Chrome UA, strip POST->GET Content-Type, and handle hop cookies without clobbering', () async {
      final engines = <String, HttpEngine>{
        'io': IoHttpEngine(
          policyProvider: () => HttpPolicySnapshot(
            allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
            requireSecure: false,
          ),
        ),
        'relay': RelayHttpEngine(
          policyProvider: () => HttpPolicySnapshot(
            allowedHosts: <String>['http://127.0.0.1:$schoolPort'],
            requireSecure: false,
            relayBaseUrl: 'http://127.0.0.1:$relayPort',
          ),
        ),
      };

      for (final entry in engines.entries) {
        final label = entry.key;
        final engine = entry.value;

        // 1. Single-hop preserves path-distinct duplicate JSESSIONID order & sends Chrome UA
        final single = await engine.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/jwglxt/echo-headers',
            headers: const {
              'Cookie': 'JSESSIONID=authed_jw; route=r1; JSESSIONID=unauth_root',
            },
          ),
        );
        final singleEcho =
            jsonDecode(utf8.decode(single.body)) as Map<String, dynamic>;
        expect(
          singleEcho['cookie'],
          equals('JSESSIONID=authed_jw; route=r1; JSESSIONID=unauth_root'),
          reason: '$label must not clobber duplicate JSESSIONIDs on hop 0',
        );
        final ua = singleEcho['userAgent'] as String? ?? '';
        expect(ua, contains('Chrome/'), reason: '$label must send Chrome UA');
        expect(ua, isNot(contains('CourseLens-Relay')));

        // 2. POST -> 302 -> GET strips Content-Type, rotates JSESSIONID, and deletes Max-Age=0 + deleteMe
        final postRedirect = await engine.execute(
          HttpRequest(
            method: HttpMethod.post,
            url: 'http://127.0.0.1:$schoolPort/jwglxt/post-slogin',
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Cookie':
                  'JSESSIONID=pre_jw; route=r1; rememberMe=old_tok; OLD_TMP=1; JSESSIONID=unauth_root',
            },
            body: Uint8List.fromList(utf8.encode('yhm=2024000001&mm=enc')),
          ),
        );
        final postEcho =
            jsonDecode(utf8.decode(postRedirect.body)) as Map<String, dynamic>;
        expect(postEcho['method'], equals('GET'));
        expect(
          postEcho['contentType'],
          isNull,
          reason: '$label must strip Content-Type on 302 POST->GET',
        );
        expect(postEcho['bodyLen'], equals(0));
        expect(
          postEcho['cookie'],
          equals('JSESSIONID=authed_jw; route=r1'),
          reason: '$label must apply rotated JSESSIONID and delete deleteMe/Max-Age=0',
        );

        // 3. Multi-hop setting Path=/ then Path=/jwglxt JSESSIONID preserves both with /jwglxt first
        final dualHop = await engine.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/dual-cookie-hop0',
            headers: const {'Cookie': 'route=r1'},
          ),
        );
        final dualEcho =
            jsonDecode(utf8.decode(dualHop.body)) as Map<String, dynamic>;
        expect(
          dualEcho['cookie'],
          equals('JSESSIONID=jw_sid; JSESSIONID=root_sid; route=r1'),
          reason: '$label must sort /jwglxt before / without clobbering',
        );
        expect(
          dualHop.cookies.map((c) => '${c.path}:${c.name}=${c.value}').toList(),
          equals(const <String>[
            '/:JSESSIONID=root_sid',
            '/jwglxt:JSESSIONID=jw_sid',
          ]),
        );

        // 4. HttpCacheScope.runBypassingCache propagates Cache-Control & Pragma: no-cache
        final normalCacheRes = await engine.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'http://127.0.0.1:$schoolPort/jwglxt/echo-headers',
          ),
        );
        final normalCacheEcho =
            jsonDecode(utf8.decode(normalCacheRes.body)) as Map<String, dynamic>;
        expect(normalCacheEcho['cacheControl'], isNull);
        expect(normalCacheEcho['pragma'], isNull);

        final bypassCacheRes = await HttpCacheScope.runBypassingCache(
          () => engine.execute(
            HttpRequest(
              method: HttpMethod.get,
              url: 'http://127.0.0.1:$schoolPort/jwglxt/echo-headers',
            ),
          ),
        );
        final bypassCacheEcho =
            jsonDecode(utf8.decode(bypassCacheRes.body)) as Map<String, dynamic>;
        expect(
          bypassCacheEcho['cacheControl'],
          equals('no-cache'),
          reason: '$label must send Cache-Control: no-cache when bypassing cache',
        );
        expect(
          bypassCacheEcho['pragma'],
          equals('no-cache'),
          reason: '$label must send Pragma: no-cache when bypassing cache',
        );
      }
    });
  });

  group('WebSessionNavigationGuard (QUST institutional domain & about:blank)', () {
    const qustHosts = <String>[
      'jwglxt.qust.edu.cn',
      'jwglxt2.qust.edu.cn',
    ];
    const qustBase = 'https://jwglxt.qust.edu.cn/jwglxt';

    test('allows about:blank and *.qust.edu.cn while blocking cross-school .edu.cn and untrusted hosts', () {
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'about:blank',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isTrue,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://jwglxt.qust.edu.cn/jwglxt/xtgl/login_slogin.html',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isTrue,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://sso.qust.edu.cn/cas/login',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isTrue,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://qust.edu.cn/',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isTrue,
      );

      // Plaintext HTTP blocked when requireSecure is true
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'http://sso.qust.edu.cn/cas/login',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      // Cross-institution .edu.cn MUST be blocked (public suffix is edu.cn, not registrable root!)
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://jwglxt.ouc.edu.cn/jwglxt',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://evilqust.edu.cn/',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://qust.edu.cn.evil.com/',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'https://jwglxt.qust.edu.cn@evil.com/',
          allowedHosts: qustHosts,
          requireSecure: true,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'javascript:alert(1)',
          allowedHosts: qustHosts,
          requireSecure: false,
          academicBaseUrl: qustBase,
        ),
        isFalse,
      );
      // IPv4 literal never wildcards to sibling IPs
      expect(
        WebSessionNavigationGuard.isNavigationAllowed(
          targetUrl: 'http://127.0.0.2:8080/',
          allowedHosts: const <String>['http://127.0.0.1:8080'],
          requireSecure: false,
        ),
        isFalse,
      );
    });
  });

  group('Data Runtime & PreferencesStore Adapters', () {
    test('GbkTextDecoder decodes GBK and UTF-8 Chinese academic text', () {
      const decoder = GbkTextDecoder();
      // "高等数学" in GBK: B8 DF B5 C8 CA FD D1 A7
      final gbkBytes = Uint8List.fromList(
        const <int>[0xB8, 0xDF, 0xB5, 0xC8, 0xCA, 0xFD, 0xD1, 0xA7],
      );
      expect(decoder.decode(gbkBytes, 'GBK'), equals('高等数学'));
      expect(decoder.decode(gbkBytes, 'gb2312'), equals('高等数学'));
    });

    test('QUST primary and secondary templates target native jwglxt without CAS', () {
      expect(
        AccountProfile.qustTemplate.academicBaseUrl,
        equals('https://jwglxt.qust.edu.cn/jwglxt'),
      );
      expect(AccountProfile.qustTemplate.casBaseUrl, isEmpty);
      expect(AccountProfile.qustTemplate.systemId, equals('ZF'));
      expect(AccountProfile.qustTemplate.requireSecure, isTrue);

      expect(
        AccountProfile.qustSecondaryTemplate.academicBaseUrl,
        equals('https://jwglxt2.qust.edu.cn/jwglxt'),
      );
      expect(AccountProfile.qustSecondaryTemplate.casBaseUrl, isEmpty);
      expect(AccountProfile.qustSecondaryTemplate.systemId, equals('ZF'));
      expect(AccountProfile.qustSecondaryTemplate.requireSecure, isTrue);
    });

    test('PreferencesStore computes smart Monday defaults and isolates per-term SemesterStart', () async {
      expect(
        PreferencesStore.defaultSemesterStartForTerm('2026-2027-1'),
        equals(SemesterStart(2026, 8, 31)),
      );
      expect(
        PreferencesStore.defaultSemesterStartForTerm('2025-2026-1'),
        equals(SemesterStart(2025, 9, 1)),
      );
      expect(
        PreferencesStore.defaultSemesterStartForTerm('2024-2025-1'),
        equals(SemesterStart(2024, 9, 2)),
      );
      expect(
        PreferencesStore.defaultSemesterStartForTerm('2025-2026-2'),
        equals(SemesterStart(2026, 2, 23)),
      );
      expect(
        PreferencesStore.defaultSemesterStartForTerm(
          '',
          now: DateTime(2026, 11, 15),
        ),
        equals(SemesterStart(2026, 8, 31)),
      );

      SharedPreferences.setMockInitialValues(const <String, Object>{
        'cl.semester_start': '2026-2-23', // Legacy Spring 2026 global value
      });
      final store = await PreferencesStore.open();

      // Legacy Spring value does NOT contaminate Autumn 2026-2027-1
      expect(
        store.loadSemesterStartForTerm('2026-2027-1'),
        equals(SemesterStart(2026, 8, 31)),
      );
      // Legacy global getter still returns stored global value
      expect(store.loadSemesterStart(), equals(SemesterStart(2026, 2, 23)));

      // Per-term saves stay isolated across semesters
      await store.saveSemesterStartForTerm(
        '2025-2026-2',
        SemesterStart(2026, 3, 2),
      );
      await store.saveSemesterStartForTerm(
        '2026-2027-1',
        SemesterStart(2026, 9, 7),
      );
      expect(
        store.loadSemesterStartForTerm('2025-2026-2'),
        equals(SemesterStart(2026, 3, 2)),
      );
      expect(
        store.loadSemesterStartForTerm('2026-2027-1'),
        equals(SemesterStart(2026, 9, 7)),
      );
      expect(store.loadSemesterStart(), equals(SemesterStart(2026, 9, 7)));
    });

    test('PreferencesStore persists accounts, custom courses, and grab queue without secrets', () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final store = await PreferencesStore.open();
      final qust = AccountProfile.qustTemplate.copyWith(
        accountKey: '20250001',
        studentName: '林知遥',
      );
      await store.saveAccounts(<AccountProfile>[qust]);
      expect(store.loadAccounts().single.studentName, equals('林知遥'));

      await store.saveCustomCourses('demo', const <CustomCourseItem>[
        CustomCourseItem(
          id: 'c1',
          name: '算法竞赛训练',
          teacher: '陈老师',
          location: '实验楼402',
          day: 5,
          startPeriod: 7,
          endPeriod: 8,
          weeksText: '1-12周(双)',
        ),
      ]);
      final entry = store.loadCustomCourses('demo').single.toIcsEntry();
      expect(entry.weeks, equals(const <int>[2, 4, 6, 8, 10, 12]));
    });

    test('PreferencesStore.resolveDefaultRelayUrl uses same-origin on deployed Web and loopback default locally', () async {
      expect(
        PreferencesStore.resolveDefaultRelayUrl(
          baseUri: Uri.parse('https://course.example.com/'),
        ),
        equals('https://course.example.com'),
      );
      expect(
        PreferencesStore.resolveDefaultRelayUrl(
          baseUri: Uri.parse('https://course.example.com/schedule?week=12#today'),
        ),
        equals('https://course.example.com'),
      );
      expect(
        PreferencesStore.resolveDefaultRelayUrl(
          baseUri: Uri.parse('http://course-intranet.example.edu.cn:8080/index.html'),
        ),
        equals('http://course-intranet.example.edu.cn:8080'),
      );

      // Loopback & non-HTTP(S) origins keep local dev relay default
      for (final localUri in <String>[
        'http://localhost:5173/',
        'http://dev.localhost:8080/',
        'http://127.0.0.1:8080/',
        'http://[::1]:8080/',
        'file:///opt/CourseLens/',
      ]) {
        expect(
          PreferencesStore.resolveDefaultRelayUrl(baseUri: Uri.parse(localUri)),
          equals(PreferencesStore.defaultRelayUrl),
          reason: 'Expected loopback/native URI $localUri to use defaultRelayUrl',
        );
      }

      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final store = await PreferencesStore.open();
      expect(store.relayBaseUrl, equals(PreferencesStore.defaultRelayUrl));

      await store.setRelayBaseUrl('  https://custom-relay.example.com  ');
      expect(store.relayBaseUrl, equals('https://custom-relay.example.com'));

      await store.setRelayBaseUrl('   ');
      expect(store.relayBaseUrl, equals(PreferencesStore.defaultRelayUrl));
    });
  });

  group('Cloudflare Worker (relay/cloudflare_worker.js) unified static + relay routing', () {
    test('routes /health, /v1/forward, and static ASSETS while preserving standalone 404 fallback', () async {
      const script = r'''
import worker from './relay/cloudflare_worker.js';
import assert from 'node:assert/strict';

// 1. Standalone mode (no env.ASSETS): /health -> 200, unknown GET -> 404
{
  const healthRes = await worker.fetch(new Request('https://course.example.com/health'), {});
  assert.equal(healthRes.status, 200);
  assert.equal(healthRes.headers.get('access-control-allow-origin'), 'https://course.example.com');
  assert.deepEqual(await healthRes.json(), { ok: true, service: 'courselens-relay' });

  const headHealth = await worker.fetch(new Request('https://course.example.com/health', { method: 'HEAD' }), {});
  assert.equal(headHealth.status, 200);
  assert.equal(await headHealth.text(), '');

  const optRes = await worker.fetch(new Request('https://course.example.com/v1/forward', { method: 'OPTIONS' }), {});
  assert.equal(optRes.status, 204);

  const rootNoAssets = await worker.fetch(new Request('https://course.example.com/'), {});
  assert.equal(rootNoAssets.status, 404);
}

// 2. Unified Worker + Static Assets mode (env.ASSETS present)
{
  const fetchedPaths = [];
  const env = {
    ASSETS: {
      async fetch(req) {
        const u = new URL(req.url);
        fetchedPaths.push(`${req.method}:${u.pathname}`);
        return new Response(req.method === 'HEAD' ? null : `ASSET:${u.pathname}`, {
          status: 200,
          headers: { 'content-type': u.pathname.endsWith('.wasm') ? 'application/wasm' : 'text/html' },
        });
      },
    },
  };

  const indexRes = await worker.fetch(new Request('https://course.example.com/'), env);
  assert.equal(indexRes.status, 200);
  assert.equal(await indexRes.text(), 'ASSET:/');

  const wasmRes = await worker.fetch(new Request('https://course.example.com/main.dart.wasm'), env);
  assert.equal(wasmRes.status, 200);
  assert.equal(wasmRes.headers.get('content-type'), 'application/wasm');
  assert.equal(await wasmRes.text(), 'ASSET:/main.dart.wasm');

  const headRes = await worker.fetch(new Request('https://course.example.com/index.html', { method: 'HEAD' }), env);
  assert.equal(headRes.status, 200);
  assert.deepEqual(fetchedPaths, ['GET:/', 'GET:/main.dart.wasm', 'HEAD:/index.html']);

  // /v1/* unknown routes MUST NOT fall through to SPA ASSETS
  const unknownApi = await worker.fetch(new Request('https://course.example.com/v1/unknown'), env);
  assert.equal(unknownApi.status, 404);

  // SSRF protection on POST /v1/forward remains intact
  const ssrfRes = await worker.fetch(
    new Request('https://course.example.com/v1/forward', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ method: 'GET', url: 'http://127.0.0.1:8080/admin' }),
    }),
    { ...env, ALLOWED_HOSTS: "http://127.0.0.1:8080" },
  );
  assert.equal(ssrfRes.status, 403);
  const ssrfJson = await ssrfRes.json();
  assert.equal(ssrfJson.status, 'UNTRUSTED_URL');
}
console.log('WORKER_TEST_OK');
''';
      final result = await io.Process.run(
        'node',
        <String>['--input-type=module', '-e', script],
        workingDirectory: io.Directory.current.path,
      );
      expect(
        result.exitCode,
        equals(0),
        reason: 'Node worker test failed:\nstdout: ${result.stdout}\nstderr: ${result.stderr}',
      );
      expect(result.stdout.toString(), contains('WORKER_TEST_OK'));
    });
  });

  group('Same-host HTTPS -> 302 HTTP reverse-proxy auto-upgrade (QUST Nginx->Tomcat:80)', () {
    test('IoHttpEngine and RelayServer auto-upgrade same-host http:// Location under requireSecure: true while blocking cross-host http://', () async {
      final recordedHops = <({String method, String url, Map<String, String> headers})>[];
      final stubUpstream = _StubIoHttpClient((method, uri, reqHeaders, body) {
        recordedHops.add((method: method, url: uri.toString(), headers: reqHeaders));
        if (uri.toString() ==
            'https://jwglxt.example.edu.cn/jwglxt/xtgl/login_slogin.html?time=1') {
          return _StubIoResponse(
            statusCode: 302,
            headers: <String, List<String>>{
              'location': <String>[
                'http://jwglxt.example.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs&_t=2#main',
              ],
              'set-cookie': <String>[
                'JSESSIONID=authed_jw; Path=/jwglxt; Secure; HttpOnly',
              ],
            },
            bodyBytes: Uint8List(0),
          );
        }
        if (uri.toString() ==
            'https://jwglxt.example.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs&_t=2#main') {
          return _StubIoResponse(
            statusCode: 200,
            headers: const <String, List<String>>{
              'content-type': <String>['text/html; charset=utf-8'],
            },
            bodyBytes: Uint8List.fromList(
              utf8.encode('MENU:${reqHeaders["cookie"] ?? ""}'),
            ),
          );
        }
        if (uri.toString() == 'https://jwglxt.example.edu.cn/cross-host-downgrade') {
          return _StubIoResponse(
            statusCode: 302,
            headers: const <String, List<String>>{
              'location': <String>[
                'http://jwglxt2.example.edu.cn/jwglxt/xtgl/index_initMenu.html',
              ],
            },
            bodyBytes: Uint8List(0),
          );
        }
        return _StubIoResponse(
          statusCode: 404,
          headers: const <String, List<String>>{},
          bodyBytes: Uint8List(0),
        );
      });

      const allowed = <String>[
        'jwglxt.example.edu.cn',
        'jwglxt2.example.edu.cn',
      ];
      final stubRelay = CourseLensRelayServer(
        allowPrivateLoopbackForTest: true,
        upstreamClient: stubUpstream,
      );
      final stubRelayPort = await stubRelay.start(port: 0);

      try {
        final engines = <String, HttpEngine>{
          'io': HostGuardedHttpEngine(
            IoHttpEngine(
              client: stubUpstream,
              policyProvider: () => const HttpPolicySnapshot(
                allowedHosts: allowed,
                requireSecure: true,
              ),
            ),
            allowedHosts: allowed,
            requireSecure: true,
          ),
          'relay': HostGuardedHttpEngine(
            RelayHttpEngine(
              policyProvider: () => HttpPolicySnapshot(
                allowedHosts: allowed,
                requireSecure: true,
                relayBaseUrl: 'http://127.0.0.1:$stubRelayPort',
              ),
            ),
            allowedHosts: allowed,
            requireSecure: true,
          ),
        };

        for (final entry in engines.entries) {
          recordedHops.clear();
          final res = await entry.value.execute(
            HttpRequest(
              method: HttpMethod.post,
              url: 'https://jwglxt.example.edu.cn/jwglxt/xtgl/login_slogin.html?time=1',
              headers: const {
                'Content-Type': 'application/x-www-form-urlencoded',
                'Cookie': 'JSESSIONID=pre_jw; route=r1',
              },
              body: Uint8List.fromList(utf8.encode('yhm=2024000001&mm=enc')),
            ),
          );

          expect(res.status, equals(200), reason: entry.key);
          expect(
            res.finalUrl,
            equals(
              'https://jwglxt.example.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs&_t=2#main',
            ),
            reason: entry.key,
          );
          expect(
            utf8.decode(res.body),
            equals('MENU:JSESSIONID=authed_jw; route=r1'),
            reason:
                '${entry.key} must upgrade to https:// so Secure JSESSIONID is transmitted',
          );
          expect(recordedHops, hasLength(2), reason: entry.key);
          expect(recordedHops[1].method, equals('GET'));
          expect(recordedHops[1].url, startsWith('https://jwglxt.example.edu.cn/'));
          expect(recordedHops[1].headers.containsKey('content-type'), isFalse);

          // Cross-host http:// redirect MUST still be blocked when requireSecure: true
          await expectLater(
            entry.value.execute(
              HttpRequest(
                method: HttpMethod.get,
                url: 'https://jwglxt.example.edu.cn/cross-host-downgrade',
              ),
            ),
            throwsA(
              isA<AcademicException>().having(
                (AcademicException e) => e.status,
                'status',
                AcademicStatus.UNTRUSTED_URL,
              ),
            ),
            reason: '${entry.key} must block cross-host http:// downgrade',
          );
        }
      } finally {
        await stubRelay.stop();
      }
    });

    test('WebSessionNavigationGuard.sameHostHttpsUpgradeUrl upgrades only same-host default-port http://', () {
      const refs = <String>[
        'https://jwglxt.qust.edu.cn/jwglxt/xtgl/login_slogin.html',
        'https://jwglxt2.qust.edu.cn/jwglxt',
      ];
      expect(
        WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
          'http://jwglxt.qust.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs',
          refs,
        ),
        equals(
          'https://jwglxt.qust.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs',
        ),
      );
      expect(
        WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
          'http://jwglxt2.qust.edu.cn:80/jwglxt/xtgl/login_slogin.html',
          refs,
        ),
        equals('https://jwglxt2.qust.edu.cn/jwglxt/xtgl/login_slogin.html'),
      );
      // Cross-host http:// (not in reference https hosts) returns null
      expect(
        WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
          'http://sso.qust.edu.cn/cas/login',
          refs,
        ),
        isNull,
      );
      // Non-default port http://:8080 returns null
      expect(
        WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
          'http://jwglxt.qust.edu.cn:8080/jwglxt/',
          refs,
        ),
        isNull,
      );
      // Already https:// returns null (no redundant cancel/reload loop)
      expect(
        WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
          'https://jwglxt.qust.edu.cn/jwglxt/xtgl/index_initMenu.html',
          refs,
        ),
        isNull,
      );
    });
  });

  group('Stateless /cli-auth Web Credential Bridge (Dart RelayServer + Cloudflare Worker)', () {
    const expectedCsp =
        "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
        "connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; "
        "frame-ancestors 'none'";

    bool isInsideForm(dom.Element el, String formId) {
      dom.Element? cur = el.parent;
      while (cur != null) {
        if (cur.localName == 'form' && cur.id == formId) return true;
        cur = cur.parent;
      }
      return false;
    }

    test('Dart CourseLensRelayServer serves GET/HEAD /cli-auth and /cli-auth/ with strict CSP and autofill-safe DOM contract', () async {
      final relay = CourseLensRelayServer();
      final port = await relay.start(port: 0);
      final client = io.HttpClient();

      try {
        for (final path in <String>[
          '/cli-auth',
          '/cli-auth/',
          '/cli-auth?url=https%3A%2F%2Fjwglxt2.qust.edu.cn%2Fjwglxt&relay=1',
        ]) {
          final getReq = await client.getUrl(
            Uri.parse('http://127.0.0.1:$port$path'),
          );
          final getRes = await getReq.close();
          final getBody = await utf8.decoder.bind(getRes).join();
          expect(getRes.statusCode, equals(200), reason: 'GET $path');
          expect(
            getRes.headers.value('content-type'),
            equals('text/html; charset=utf-8'),
          );
          expect(getRes.headers.value('cache-control'), equals('no-store'));
          expect(
            getRes.headers.value('referrer-policy'),
            equals('no-referrer'),
          );
          expect(getRes.headers.value('x-frame-options'), equals('DENY'));
          final csp = getRes.headers.value('content-security-policy') ?? '';
          expect(csp, equals(expectedCsp));
          expect(csp, contains("connect-src 'self'"));
          expect(csp, contains("form-action 'none'"));
          expect(getBody, equals(CourseLensRelayServer.cliAuthHtml));
          expect(
            getBody,
            equals(io.File('relay/cli_auth.html').readAsStringSync()),
          );

          final headReq = await client.openUrl(
            'HEAD',
            Uri.parse('http://127.0.0.1:$port$path'),
          );
          final headRes = await headReq.close();
          final headBody = await utf8.decoder.bind(headRes).join();
          expect(headRes.statusCode, equals(200), reason: 'HEAD $path');
          expect(headBody, isEmpty, reason: 'HEAD $path must have empty body');
          expect(
            headRes.headers.value('content-security-policy'),
            equals(expectedCsp),
          );
          expect(headRes.headers.value('cache-control'), equals('no-store'));
          expect(
            headRes.headers.value('referrer-policy'),
            equals('no-referrer'),
          );
          expect(headRes.headers.value('x-frame-options'), equals('DENY'));
        }

        // HEAD /health returns 200 empty body; POST /cli-auth returns 404
        final headHealth = await (await client.openUrl(
          'HEAD',
          Uri.parse('http://127.0.0.1:$port/health'),
        )).close();
        expect(headHealth.statusCode, equals(200));
        expect(await utf8.decoder.bind(headHealth).join(), isEmpty);

        final postCliAuth = await (await client.postUrl(
          Uri.parse('http://127.0.0.1:$port/cli-auth'),
        )).close();
        await postCliAuth.drain<void>();
        expect(postCliAuth.statusCode, equals(404));

        // Parse HTML DOM and verify Autofill-Safe Contract & Zero Storage APIs
        const html = CourseLensRelayServer.cliAuthHtml;
        for (final forbidden in <String>[
          'localStorage',
          'sessionStorage',
          'indexedDB',
          'document.cookie',
        ]) {
          expect(
            html.contains(forbidden),
            isFalse,
            reason: '/cli-auth must never reference $forbidden',
          );
        }

        final doc = html_parser.parse(html);
        for (final requiredId in <String>[
          'portal-url',
          'portal-system',
          'cas-url',
          'include-relay',
          'login-form',
          'username',
          'password',
          'login-submit',
          'auth-status',
          'auth-result',
          'cli-session-meta',
          'cli-cookie-json',
          'cli-import-cmd',
          'copy-json-btn',
          'copy-cmd-btn',
        ]) {
          expect(
            doc.getElementById(requiredId),
            isNotNull,
            reason: 'Missing required DOM element #$requiredId',
          );
        }

        // Portal configuration controls MUST sit OUTSIDE <form id="login-form">
        final portalUrl = doc.getElementById('portal-url')!;
        expect(portalUrl.attributes['type'], equals('url'));
        expect(portalUrl.attributes['autocomplete'], equals('off'));
        expect(
          portalUrl.attributes['placeholder'],
          equals('https://jwglxt.example.edu.cn/jwglxt'),
        );
        expect(portalUrl.attributes.containsKey('name'), isFalse);
        expect(isInsideForm(portalUrl, 'login-form'), isFalse);

        expect(portalUrl.attributes.containsKey('readonly'), isTrue);
        expect(doc.querySelectorAll('[data-preset-url]'), isEmpty);

        final portalSystem = doc.getElementById('portal-system')!;
        expect(portalSystem.localName, equals('select'));
        expect(portalSystem.attributes['autocomplete'], equals('off'));
        expect(isInsideForm(portalSystem, 'login-form'), isFalse);
        expect(
          portalSystem
              .querySelectorAll('option')
              .map((o) => o.attributes['value'])
              .toList(),
          equals(<String?>['auto', 'ZF', 'QZ']),
        );

        final casUrl = doc.getElementById('cas-url')!;
        expect(casUrl.attributes['type'], equals('url'));
        expect(casUrl.attributes['autocomplete'], equals('off'));
        expect(isInsideForm(casUrl, 'login-form'), isFalse);

        final includeRelay = doc.getElementById('include-relay')!;
        expect(includeRelay.attributes['type'], equals('checkbox'));
        expect(isInsideForm(includeRelay, 'login-form'), isFalse);

        // <form id="login-form" autocomplete="on"> contains ONLY #username, #password, #login-submit
        final loginForm = doc.getElementById('login-form')!;
        expect(loginForm.localName, equals('form'));
        expect(loginForm.attributes['autocomplete'], equals('on'));
        final formControls = loginForm
            .querySelectorAll('input, select, textarea, button')
            .map((e) => e.id)
            .toList();
        expect(
          formControls,
          equals(<String>['username', 'password', 'login-submit']),
        );

        final username = doc.getElementById('username')!;
        expect(username.attributes['name'], equals('username'));
        expect(username.attributes['type'], equals('text'));
        expect(username.attributes['autocomplete'], equals('username'));
        expect(username.attributes.containsKey('required'), isTrue);

        final password = doc.getElementById('password')!;
        expect(password.attributes['name'], equals('password'));
        expect(password.attributes['type'], equals('password'));
        expect(password.attributes['autocomplete'], equals('current-password'));
        expect(password.attributes.containsKey('required'), isTrue);

        final submit = doc.getElementById('login-submit')!;
        expect(submit.attributes['type'], equals('submit'));

        expect(
          doc.getElementById('auth-status')!.attributes['data-state'],
          equals('idle'),
        );
        expect(
          doc.getElementById('auth-result')!.attributes.containsKey('hidden'),
          isTrue,
        );
        expect(
          doc.getElementById('copy-json-btn')!.attributes['type'],
          equals('button'),
        );
        expect(
          doc.getElementById('copy-cmd-btn')!.attributes['type'],
          equals('button'),
        );
      } finally {
        client.close(force: true);
        await relay.stop();
      }
    });

    test('Cloudflare Worker serves /cli-auth worker-first with byte-for-byte parity, wrangler.jsonc routes, and E2E Node vm login over qust-native.fixtures.json', () async {
      // 1. Verify wrangler.jsonc run_worker_first includes /cli-auth and /cli-auth/
      final wranglerRaw = await io.File('wrangler.jsonc').readAsString();
      final wranglerJsonText = wranglerRaw
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      final wranglerConfig =
          jsonDecode(wranglerJsonText) as Map<String, dynamic>;
      final assetsConfig = wranglerConfig['assets'] as Map<String, dynamic>;
      expect(
        assetsConfig['run_worker_first'],
        equals(const <String>['/health', '/cli-auth', '/cli-auth/', '/v1/*']),
      );

      // 2. Verify Cloudflare Worker /cli-auth + E2E client JS in Node vm
      const nodeScript = r'''
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import vm from 'node:vm';
import worker from './relay/cloudflare_worker.js';

const EXPECTED_CSP =
  "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'";

// A. Verify GET & HEAD /cli-auth and /cli-auth/ in standalone AND ASSETS modes
let assetsCalled = false;
const envWithAssets = {
  ASSETS: {
    async fetch() {
      assetsCalled = true;
      return new Response('SPA_FALLBACK', { status: 200 });
    },
  },
};

let workerHtml = '';
for (const env of [{}, envWithAssets]) {
  for (const path of ['/cli-auth', '/cli-auth/']) {
    const getRes = await worker.fetch(new Request(`https://relay.example.edu.cn${path}`), env);
    assert.equal(getRes.status, 200);
    assert.equal(getRes.headers.get('content-type'), 'text/html; charset=utf-8');
    assert.equal(getRes.headers.get('cache-control'), 'no-store');
    assert.equal(getRes.headers.get('referrer-policy'), 'no-referrer');
    assert.equal(getRes.headers.get('x-frame-options'), 'DENY');
    assert.equal(getRes.headers.get('content-security-policy'), EXPECTED_CSP);
    const body = await getRes.text();
    if (!workerHtml) workerHtml = body;
    assert.equal(body, workerHtml);

    const headRes = await worker.fetch(
      new Request(`https://relay.example.edu.cn${path}`, { method: 'HEAD' }),
      env,
    );
    assert.equal(headRes.status, 200);
    assert.equal(headRes.headers.get('content-security-policy'), EXPECTED_CSP);
    assert.equal(await headRes.text(), '');
  }
}
assert.equal(assetsCalled, false, '/cli-auth must never fall through to env.ASSETS');

const postCliRes = await worker.fetch(
  new Request('https://relay.example.edu.cn/cli-auth', { method: 'POST' }),
  envWithAssets,
);
assert.equal(postCliRes.status, 404);

// B. Verify byte-for-byte HTML parity of both generated constants with relay/cli_auth.html
const sourceHtml = fs.readFileSync('relay/cli_auth.html', 'utf8');
assert.equal(workerHtml, sourceHtml, 'Worker /cli-auth HTML must match relay/cli_auth.html byte-for-byte');
const dartGeneratedSrc = fs.readFileSync('tools/cli_auth_html.g.dart', 'utf8');
const dartHtmlMatch = /const String cliAuthHtml = r\x27\x27\x27([\s\S]*?)\x27\x27\x27;/.exec(dartGeneratedSrc);
assert.ok(dartHtmlMatch, 'tools/cli_auth_html.g.dart must define cliAuthHtml');
assert.equal(dartHtmlMatch[1], sourceHtml, 'Dart /cli-auth HTML must match relay/cli_auth.html byte-for-byte');

async function createDomHarness(initialHref, portalUrl, casUrl = '') {
  const config = portalUrl ? {
    CLI_AUTH_PORTAL_URL: portalUrl,
    CLI_AUTH_CAS_URL: casUrl,
    ALLOWED_HOSTS: [portalUrl, casUrl].filter(Boolean).map(url => new URL(url).origin).join(','),
  } : {};
  const page = await worker.fetch(new Request(initialHref), config);
  const scriptMatch = /<script>([\s\S]*?)<\/script>/.exec(await page.text());
  assert.ok(scriptMatch);
  const clientScript = scriptMatch[1];
  function makeElement(tag, id, attrs = {}) {
    const attrMap = new Map(Object.entries(attrs));
    const listeners = new Map();
    const children = [];
    const el = {
      tagName: tag.toUpperCase(),
      id: id || '',
      value: attrs.value || '',
      checked: Boolean(attrs.checked),
      disabled: 'disabled' in attrs,
      hidden: 'hidden' in attrs,
      open: false,
      className: attrs.class || '',
      dataset: {},
      children,
      get firstChild() {
        return children.length > 0 ? children[0] : null;
      },
      appendChild(child) {
        children.push(child);
        return child;
      },
      removeChild(child) {
        const idx = children.indexOf(child);
        if (idx >= 0) children.splice(idx, 1);
        return child;
      },
      setAttribute(k, v) {
        const key = String(k);
        const val = String(v);
        attrMap.set(key, val);
        if (key === 'hidden') this.hidden = true;
        if (key === 'disabled') this.disabled = true;
        if (key.startsWith('data-')) {
          this.dataset[key.slice(5)] = val;
        }
      },
      getAttribute(k) {
        return attrMap.has(k) ? attrMap.get(k) : null;
      },
      removeAttribute(k) {
        attrMap.delete(k);
        if (k === 'hidden') this.hidden = false;
        if (k === 'disabled') this.disabled = false;
      },
      addEventListener(type, fn) {
        if (!listeners.has(type)) listeners.set(type, []);
        listeners.get(type).push(fn);
      },
      dispatchEvent(type, eventObj = {}) {
        const fns = listeners.get(type) || [];
        for (const fn of fns) {
          fn(eventObj);
        }
      },
    };
    if (attrs['data-state']) {
      el.dataset.state = attrs['data-state'];
    }
    Object.defineProperty(el, 'textContent', {
      get() {
        if (children.length > 0) {
          return children.map((c) => c.textContent).join(' | ');
        }
        return this._text || '';
      },
      set(v) {
        children.length = 0;
        this._text = String(v == null ? '' : v);
      },
    });
    return el;
  }

  const byId = new Map([
    ['portal-url', makeElement('input', 'portal-url')],
    ['portal-system', makeElement('select', 'portal-system', { value: 'auto' })],
    ['cas-details', makeElement('details', 'cas-details')],
    ['cas-url', makeElement('input', 'cas-url')],
    ['include-relay', makeElement('input', 'include-relay')],
    ['captcha-box', makeElement('div', 'captcha-box', { hidden: '' })],
    ['captcha-img', makeElement('img', 'captcha-img')],
    ['captcha-code', makeElement('input', 'captcha-code', { disabled: '' })],
    ['login-form', makeElement('form', 'login-form', { hidden: '' })],
    ['username', makeElement('input', 'username')],
    ['password', makeElement('input', 'password')],
    ['login-submit', makeElement('button', 'login-submit', { disabled: '' })],
    ['auth-status', makeElement('div', 'auth-status', { 'data-state': 'idle' })],
    ['auth-result', makeElement('div', 'auth-result', { hidden: '' })],
    ['cli-session-meta', makeElement('div', 'cli-session-meta')],
    ['cli-cookie-json', makeElement('pre', 'cli-cookie-json')],
    ['cli-import-cmd', makeElement('pre', 'cli-import-cmd')],
    ['copy-json-btn', makeElement('button', 'copy-json-btn')],
    ['copy-cmd-btn', makeElement('button', 'copy-cmd-btn')],
  ]);

  const loc = new URL(initialHref);
  const windowObj = {
    location: {
      href: loc.href,
      origin: loc.origin,
      search: loc.search,
    },
  };
  const document = {
    getElementById(id) {
      return byId.get(id) || null;
    },
    createElement(tag) {
      return makeElement(tag, '');
    },
  };

  const sandbox = {
    window: windowObj,
    document,
    navigator: { clipboard: { writeText: async () => {} } },
    crypto: crypto.webcrypto,
    URL,
    URLSearchParams,
    TextEncoder,
    TextDecoder,
    Uint8Array,
    Map,
    Set,
    Date,
    Math,
    JSON,
    Number,
    String,
    Boolean,
    Array,
    Object,
    RegExp,
    Error,
    Promise,
    BigInt,
    parseInt,
    btoa: (s) => Buffer.from(s, 'binary').toString('base64'),
    atob: (s) => Buffer.from(s, 'base64').toString('binary'),
    setTimeout,
    clearTimeout,
    fetch: async (relUrl, init = {}) => {
      const fullUrl = new URL(relUrl, loc.origin).toString();
      return worker.fetch(new Request(fullUrl, init), config);
    },
  };
  vm.runInNewContext(clientScript, sandbox);
  return { byId, windowObj };
}

// C. E2E Flow 1: Real qust-native.fixtures.json routed through cloudflare_worker.js /v1/forward
const fixtures = JSON.parse(fs.readFileSync('assets/fixtures/qust-native.fixtures.json', 'utf8'));
const realFetch = globalThis.fetch;
const disabled = await createDomHarness('https://relay.example.edu.cn/cli-auth?url=https://jw.example.edu.cn');
assert.equal(disabled.byId.get('login-form').hidden, true);
assert.equal(disabled.byId.get('login-submit').disabled, true);

try {
  let capturedPostForm = null;
  globalThis.fetch = async (input, init = {}) => {
    const urlStr = typeof input === 'string' ? input : input.url;
    const u = new URL(urlStr);
    const method = (init.method || 'GET').toUpperCase();
    const cookieHdr = init.headers instanceof Headers ? (init.headers.get('cookie') || '') : '';

    if (method === 'GET' && u.pathname === '/jwglxt/xtgl/login_slogin.html') {
      return new Response(fixtures[0].body, {
        status: 200,
        headers: [
          ['Content-Type', 'text/html; charset=utf-8'],
          ['Set-Cookie', 'JSESSIONID=pre_login_sid; Path=/jwglxt; Secure; HttpOnly'],
          ['Set-Cookie', 'route=node2; Path=/; Secure'],
        ],
      });
    }
    if (method === 'GET' && u.pathname === '/jwglxt/xtgl/login_getPublicKey.html') {
      assert.ok(cookieHdr.includes('JSESSIONID=pre_login_sid'), 'Must carry pre-login JSESSIONID');
      assert.ok(cookieHdr.includes('route=node2'), 'Must carry route cookie');
      return new Response(fixtures[1].body, {
        status: 200,
        headers: { 'Content-Type': 'application/json; charset=utf-8' },
      });
    }
    if (method === 'POST' && u.pathname === '/jwglxt/xtgl/login_slogin.html') {
      const rawBody = Buffer.from(init.body).toString('utf8');
      assert.ok(!rawBody.includes('V@ultS3cr3t!2026'), 'Plaintext password must never hit the wire');
      capturedPostForm = new URLSearchParams(rawBody);
      return new Response('', {
        status: 302,
        headers: [
          ['Location', 'http://jwglxt2.qust.edu.cn/jwglxt/xtgl/index_initMenu.html'],
          ['Set-Cookie', 'JSESSIONID=authed_qust_sid; Path=/jwglxt; Secure; HttpOnly'],
          ['Set-Cookie', 'rememberMe=deleteMe; Path=/jwglxt; HttpOnly'],
          ['Set-Cookie', 'TMP_TOKEN=expired; Path=/jwglxt; Max-Age=0'],
        ],
      });
    }
    if (method === 'GET' && u.pathname === '/jwglxt/xtgl/index_initMenu.html') {
      assert.equal(u.protocol, 'https:', 'Same-host http redirect must upgrade to https');
      assert.ok(cookieHdr.includes('JSESSIONID=authed_qust_sid'));
      assert.ok(!cookieHdr.includes('pre_login_sid'));
      assert.ok(!cookieHdr.includes('deleteMe'));
      return new Response(fixtures[2].body, {
        status: 200,
        headers: { 'Content-Type': 'text/html; charset=utf-8' },
      });
    }
    if (method === 'GET' && u.pathname === '/jwglxt') {
      assert.ok(cookieHdr.includes('JSESSIONID=authed_qust_sid'));
      return new Response(fixtures[3].body, {
        status: 200,
        headers: { 'Content-Type': 'text/html; charset=utf-8' },
      });
    }
    return new Response('Not Found', { status: 404 });
  };

  const dom1 = await createDomHarness(
    'https://relay.example.edu.cn/cli-auth?url=https://other.example.edu.cn&cas=https://other.example.edu.cn&relay=1',
    'https://jwglxt2.qust.edu.cn/jwglxt',
  );
  assert.equal(dom1.byId.get('portal-url').value, 'https://jwglxt2.qust.edu.cn/jwglxt');
  assert.equal(dom1.byId.get('cas-url').value, '');
  assert.equal(dom1.byId.get('include-relay').checked, true);

  dom1.byId.get('username').value = '20250000';
  dom1.byId.get('password').value = 'V@ultS3cr3t!2026';
  dom1.byId.get('password').setAttribute('value', 'V@ultS3cr3t!2026');

  let defaultPrevented = false;
  dom1.byId.get('login-form').dispatchEvent('submit', {
    preventDefault() {
      defaultPrevented = true;
    },
  });
  assert.equal(defaultPrevented, true);
  // Password MUST be synchronously wiped from DOM immediately on submit!
  assert.equal(dom1.byId.get('password').value, '');
  assert.equal(dom1.byId.get('password').getAttribute('value'), '');
  assert.equal(dom1.byId.get('auth-status').getAttribute('data-state'), 'working');

  await dom1.windowObj.__courselensLastRun;

  assert.equal(dom1.byId.get('password').value, '');
  assert.equal(dom1.byId.get('auth-status').getAttribute('data-state'), 'authenticated', dom1.byId.get('auth-status').textContent);
  assert.equal(dom1.byId.get('auth-result').hidden, false);
  assert.ok(capturedPostForm);
  assert.equal(capturedPostForm.get('yhm'), '20250000');
  assert.equal(Buffer.from(capturedPostForm.get('mm'), 'base64').length, 128);

  const exportedCookies = JSON.parse(dom1.byId.get('cli-cookie-json').textContent);
  assert.deepEqual(exportedCookies, { JSESSIONID: 'authed_qust_sid', route: 'node2' });
  assert.ok(dom1.byId.get('cli-session-meta').textContent.includes('演示同学'));
  assert.equal(
    dom1.byId.get('cli-import-cmd').textContent,
    "courselens auth import-cookie --url 'https://jwglxt2.qust.edu.cn/jwglxt' --user '20250000' --system ZF --cookie-stdin --relay 'https://relay.example.edu.cn'",
  );

  // Unchecking #include-relay updates #cli-import-cmd dynamically without re-submitting credentials
  dom1.byId.get('include-relay').checked = false;
  dom1.byId.get('include-relay').dispatchEvent('change');
  assert.equal(
    dom1.byId.get('cli-import-cmd').textContent,
    "courselens auth import-cookie --url 'https://jwglxt2.qust.edu.cn/jwglxt' --user '20250000' --system ZF --cookie-stdin",
  );

  // D. E2E Flow 2: Cryptographic RSA PKCS#1 v1.5 privateDecrypt round-trip + error state verification
  const { publicKey, privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 1024 });
  const jwk = publicKey.export({ format: 'jwk' });
  // Prepend 0x00 sign byte to modulus just like Java BigInteger.toByteArray() on的正方教务
  const modWithSignByte = Buffer.concat([Buffer.from([0x00]), Buffer.from(jwk.n, 'base64url')]).toString('base64');
  const expB64 = Buffer.from(jwk.e, 'base64url').toString('base64');

  let decryptedPassword = '';
  globalThis.fetch = async (input, init = {}) => {
    const urlStr = typeof input === 'string' ? input : input.url;
    const u = new URL(urlStr);
    const method = (init.method || 'GET').toUpperCase();
    if (method === 'GET' && u.pathname === '/jwglxt/xtgl/login_slogin.html') {
      return new Response(fixtures[0].body, {
        status: 200,
        headers: [
          ['Content-Type', 'text/html; charset=utf-8'],
          ['Set-Cookie', 'JSESSIONID=rsa_test_sid; Path=/jwglxt; Secure; HttpOnly'],
        ],
      });
    }
    if (method === 'GET' && u.pathname === '/jwglxt/xtgl/login_getPublicKey.html') {
      return new Response(JSON.stringify({ modulus: modWithSignByte, exponent: expB64 }), {
        status: 200,
        headers: { 'Content-Type': 'application/json; charset=utf-8' },
      });
    }
    if (method === 'POST' && u.pathname === '/jwglxt/xtgl/login_slogin.html') {
      const form = new URLSearchParams(Buffer.from(init.body).toString('utf8'));
      const plainBuf = crypto.privateDecrypt(
        { key: privateKey, padding: crypto.constants.RSA_PKCS1_PADDING },
        Buffer.from(form.get('mm'), 'base64'),
      );
      decryptedPassword = plainBuf.toString('utf8');
      return new Response(
        '<html><body><p id="tips">用户名或密码不正确，请重新输入！</p></body></html>',
        { status: 200, headers: { 'Content-Type': 'text/html; charset=utf-8' } },
      );
    }
    return new Response('Not Found', { status: 404 });
  };

  const dom2 = await createDomHarness('https://relay.example.edu.cn/cli-auth', 'https://jwglxt.qust.edu.cn/jwglxt');
  dom2.byId.get('username').value = '20259999';
  dom2.byId.get('password').value = 'P@ssw0rd!中文口令';
  dom2.byId.get('login-form').dispatchEvent('submit', { preventDefault() {} });
  assert.equal(dom2.byId.get('password').value, '');

  await dom2.windowObj.__courselensLastRun;
  assert.equal(decryptedPassword, 'P@ssw0rd!中文口令');
  assert.equal(dom2.byId.get('auth-status').getAttribute('data-state'), 'error');
  assert.ok(dom2.byId.get('auth-status').textContent.includes('用户名或密码不正确'));
  assert.equal(dom2.byId.get('auth-result').hidden, true);
  assert.equal(dom2.byId.get('password').value, '');

  // E. E2E Flow 3: Qingzhi (QZ) LoginToXk scode encoding + session extraction
  let qzSubmittedEncoded = '';
  globalThis.fetch = async (input, init = {}) => {
    const urlStr = typeof input === 'string' ? input : input.url;
    const u = new URL(urlStr);
    const method = (init.method || 'GET').toUpperCase();
    if (method === 'GET' && u.pathname === '/jsxsd/xk/LoginToXk') {
      return new Response(
        '<html><script>var scode = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcd"; var sxh = "12121212121212121212";</script>' +
          '<form action="/jsxsd/xk/LoginToXk"><input name="userPassword" type="password"></form></html>',
        {
          status: 200,
          headers: [
            ['Content-Type', 'text/html; charset=utf-8'],
            ['Set-Cookie', 'JSESSIONID=qz_pre_sid; Path=/jsxsd; Secure; HttpOnly'],
          ],
        },
      );
    }
    if (method === 'POST' && u.pathname === '/jsxsd/xk/LoginToXk') {
      const form = new URLSearchParams(Buffer.from(init.body).toString('utf8'));
      qzSubmittedEncoded = form.get('encoded') || '';
      return new Response(
        '<html><body><div id="Top1_divLoginName">李明同学</div></body></html>',
        {
          status: 200,
          headers: [
            ['Content-Type', 'text/html; charset=utf-8'],
            ['Set-Cookie', 'JSESSIONID=qz_authed_sid; Path=/jsxsd; Secure; HttpOnly'],
          ],
        },
      );
    }
    return new Response('Not Found', { status: 404 });
  };

  const dom3 = await createDomHarness('https://relay.example.edu.cn/cli-auth', 'https://jw.qz-example.edu.cn/jsxsd');
  dom3.byId.get('username').value = '20251111';
  dom3.byId.get('password').value = 'QzPass99';
  dom3.byId.get('login-form').dispatchEvent('submit', { preventDefault() {} });
  assert.equal(dom3.byId.get('password').value, '');
  await dom3.windowObj.__courselensLastRun;

  assert.ok(qzSubmittedEncoded.length > '20251111%%%QzPass99'.length);
  assert.ok(!qzSubmittedEncoded.includes('QzPass99'));
  assert.equal(dom3.byId.get('auth-status').getAttribute('data-state'), 'authenticated');
  assert.deepEqual(JSON.parse(dom3.byId.get('cli-cookie-json').textContent), { JSESSIONID: 'qz_authed_sid' });
  assert.ok(dom3.byId.get('cli-session-meta').textContent.includes('李明'));
  assert.ok(dom3.byId.get('cli-import-cmd').textContent.includes('--system QZ'));

  // F. E2E Flow 4: Configured CAS with ZhengfangRsa hex public key + ticket exchange
  let casSubmittedPassword = '';
  globalThis.fetch = async (input, init = {}) => {
    const urlStr = typeof input === 'string' ? input : input.url;
    const u = new URL(urlStr);
    const method = (init.method || 'GET').toUpperCase();
    if (method === 'GET' && u.hostname === 'sso.cas-example.edu.cn' && u.pathname === '/cas/login') {
      return new Response(
        '<html><body><form id="fm1" action="/cas/login?service=https%3A%2F%2Fjw.cas-example.edu.cn%2Fjwglxt">' +
          '<input type="hidden" name="execution" value="e1s1">' +
          '<input name="username"><input name="password" type="password"></form></body></html>',
        {
          status: 200,
          headers: [
            ['Content-Type', 'text/html; charset=utf-8'],
            ['Set-Cookie', 'CAS_ROUTE=cas1; Path=/cas; Secure; HttpOnly'],
          ],
        },
      );
    }
    if (method === 'GET' && u.hostname === 'sso.cas-example.edu.cn' && u.pathname === '/cas/v2/getPubKey') {
      return new Response(JSON.stringify({ modulus: 'c7f3b9a1d5e70911', exponent: '10001' }), {
        status: 200,
        headers: { 'Content-Type': 'application/json; charset=utf-8' },
      });
    }
    if (method === 'GET' && u.hostname === 'sso.cas-example.edu.cn' && u.pathname === '/cas/v2/getKaptchaStatus') {
      return new Response('false', { status: 200 });
    }
    if (method === 'POST' && u.hostname === 'sso.cas-example.edu.cn' && u.pathname === '/cas/login') {
      const form = new URLSearchParams(Buffer.from(init.body).toString('utf8'));
      casSubmittedPassword = form.get('password') || '';
      return new Response('', {
        status: 302,
        headers: [
          ['Location', 'https://jw.cas-example.edu.cn/jwglxt?ticket=ST-999'],
          ['Set-Cookie', 'CASTGC=TGT-999; Path=/cas; Secure; HttpOnly'],
        ],
      });
    }
    if (method === 'GET' && u.hostname === 'jw.cas-example.edu.cn' && u.searchParams.get('ticket') === 'ST-999') {
      return new Response('', {
        status: 302,
        headers: [
          ['Location', 'https://jw.cas-example.edu.cn/jwglxt/xtgl/index_initMenu.html'],
          ['Set-Cookie', 'JSESSIONID=cas_jw_sid; Path=/jwglxt; Secure; HttpOnly'],
        ],
      });
    }
    if (method === 'GET' && u.hostname === 'jw.cas-example.edu.cn') {
      return new Response(
        '<html><body><h4 class="media-heading">张华 学生</h4><span id="xh_id">20252222</span></body></html>',
        { status: 200, headers: { 'Content-Type': 'text/html; charset=utf-8' } },
      );
    }
    return new Response('Not Found', { status: 404 });
  };

  const dom4 = await createDomHarness(
    'https://relay.example.edu.cn/cli-auth',
    'https://jw.cas-example.edu.cn/jwglxt',
    'https://sso.cas-example.edu.cn',
  );
  assert.equal(dom4.byId.get('cas-url').value, 'https://sso.cas-example.edu.cn');
  assert.equal(dom4.byId.get('cas-details').open, true);
  dom4.byId.get('username').value = '20252222';
  dom4.byId.get('password').value = 'CasSecret!';
  dom4.byId.get('login-form').dispatchEvent('submit', { preventDefault() {} });
  assert.equal(dom4.byId.get('password').value, '');
  await dom4.windowObj.__courselensLastRun;

  assert.match(casSubmittedPassword, /^[0-9a-f ]+$/);
  assert.equal(dom4.byId.get('auth-status').getAttribute('data-state'), 'authenticated');
  assert.deepEqual(JSON.parse(dom4.byId.get('cli-cookie-json').textContent), { JSESSIONID: 'cas_jw_sid' });
  assert.ok(dom4.byId.get('cli-session-meta').textContent.includes('张华'));
} finally {
  globalThis.fetch = realFetch;
}

console.log('CLI_AUTH_WORKER_E2E_OK');
''';

      final result = await io.Process.run(
        'node',
        <String>['--input-type=module', '-e', nodeScript],
        workingDirectory: io.Directory.current.path,
      );
      expect(
        result.exitCode,
        equals(0),
        reason:
            'Node /cli-auth E2E test failed:\nstdout: ${result.stdout}\nstderr: ${result.stderr}',
      );
      expect(result.stdout.toString(), contains('CLI_AUTH_WORKER_E2E_OK'));
    });
  });

  group('SSRF reserved-range parity (Dart relay vs workers/session_gateway/src/net_policy.js)', () {
    List<({String address, bool blocked, String rule})> loadVectors() {
      final fixture = jsonDecode(
        io.File('test/fixtures/ssrf_reserved_ranges.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final vectors = <({String address, bool blocked, String rule})>[];
      for (final range in fixture['blockedRanges'] as List<dynamic>) {
        final r = range as Map<String, dynamic>;
        for (final a in r['samples'] as List<dynamic>) {
          vectors.add((address: a as String, blocked: true, rule: r['cidr'] as String));
        }
      }
      for (final prefix in fixture['embeddedIpv4Prefixes'] as List<dynamic>) {
        final p = prefix as Map<String, dynamic>;
        for (final a in p['blockedSamples'] as List<dynamic>) {
          vectors.add((address: a as String, blocked: true, rule: p['prefix'] as String));
        }
        for (final a in p['allowedSamples'] as List<dynamic>) {
          vectors.add((address: a as String, blocked: false, rule: p['prefix'] as String));
        }
      }
      for (final a in fixture['allowed'] as List<dynamic>) {
        vectors.add((address: a as String, blocked: false, rule: 'public'));
      }
      return vectors;
    }

    test('isPrivateOrLoopbackAddress and JS isPrivateOrLoopbackHost agree on every fixture vector', () async {
      final vectors = loadVectors();
      expect(vectors, isNotEmpty);
      final dartResults = <String, bool>{};
      for (final v in vectors) {
        final blocked = CourseLensRelayServer.isPrivateOrLoopbackAddress(
          io.InternetAddress(v.address),
        );
        expect(blocked, v.blocked, reason: '${v.address} (${v.rule})');
        dartResults[v.address] = blocked;
      }

      const nodeScript = r"""
import fs from 'node:fs';
import { isPrivateOrLoopbackHost } from './workers/session_gateway/src/net_policy.js';
const addresses = JSON.parse(fs.readFileSync(0, 'utf8'));
const out = {};
for (const a of addresses) out[a] = isPrivateOrLoopbackHost(a);
console.log(JSON.stringify(out));
""";
      final proc = await io.Process.start(
        'node',
        <String>['--input-type=module', '-e', nodeScript],
        workingDirectory: io.Directory.current.path,
      );
      proc.stdin.write(jsonEncode(dartResults.keys.toList()));
      await proc.stdin.close();
      final stdout = await proc.stdout.transform(utf8.decoder).join();
      final stderr = await proc.stderr.transform(utf8.decoder).join();
      expect(await proc.exitCode, 0, reason: stderr);
      final jsResults = (jsonDecode(stdout) as Map<String, dynamic>).cast<String, bool>();
      expect(jsResults, equals(dartResults));
    });
  });
}

typedef _StubIoHandler = _StubIoResponse Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  Uint8List body,
);

class _StubIoHttpClient implements io.HttpClient {
  _StubIoHttpClient(this._handler);
  final _StubIoHandler _handler;

  @override
  Future<io.HttpClientRequest> openUrl(String method, Uri url) async =>
      _StubIoRequest(method, url, _handler);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubIoRequest implements io.HttpClientRequest {
  _StubIoRequest(this._method, this._uri, this._handler);
  final String _method;
  final Uri _uri;
  final _StubIoHandler _handler;
  final _StubIoHeaders _headers = _StubIoHeaders();
  final BytesBuilder _body = BytesBuilder(copy: false);

  @override
  bool followRedirects = false;

  @override
  bool persistentConnection = true;

  @override
  int contentLength = -1;

  @override
  io.HttpHeaders get headers => _headers;

  @override
  void add(List<int> data) => _body.add(data);

  @override
  Future<io.HttpClientResponse> close() async {
    final flat = <String, String>{};
    _headers.forEach((name, values) {
      if (values.isNotEmpty) flat[name] = values.join(', ');
    });
    return _handler(_method, _uri, flat, _body.takeBytes());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubIoResponse extends Stream<List<int>>
    implements io.HttpClientResponse {
  _StubIoResponse({
    required this.statusCode,
    required Map<String, List<String>> headers,
    required Uint8List bodyBytes,
  })  : _headers = _StubIoHeaders.fromMap(headers),
        _bodyBytes = bodyBytes;

  @override
  final int statusCode;
  final _StubIoHeaders _headers;
  final Uint8List _bodyBytes;

  @override
  io.HttpHeaders get headers => _headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final stream = _bodyBytes.isEmpty
        ? const Stream<List<int>>.empty()
        : Stream<List<int>>.value(_bodyBytes);
    return stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubIoHeaders implements io.HttpHeaders {
  _StubIoHeaders();

  factory _StubIoHeaders.fromMap(Map<String, List<String>> map) {
    final h = _StubIoHeaders();
    map.forEach((k, v) {
      h._values[k.toLowerCase()] = List<String>.from(v);
    });
    return h;
  }

  final Map<String, List<String>> _values = <String, List<String>>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = <String>[value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    (_values[name.toLowerCase()] ??= <String>[]).add(value.toString());
  }

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach((k, v) => action(k, List<String>.from(v)));
  }

  @override
  String? value(String name) {
    final list = _values[name.toLowerCase()];
    if (list == null || list.isEmpty) return null;
    return list.first;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
