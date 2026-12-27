import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('WorkerSessionHttpEngine & AcademicClient Worker Mode', () {
    test('normalizeWorkerBaseUrl enforces HTTPS on public hosts and allows loopback HTTP', () {
      expect(
        WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'https://courselens-session.example.workers.dev/',
        ),
        equals('https://courselens-session.example.workers.dev'),
      );
      expect(
        WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'https://courselens-session.example.workers.dev/v1/proxy',
        ),
        equals('https://courselens-session.example.workers.dev'),
      );
      expect(
        WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'http://127.0.0.1:8788/health',
        ),
        equals('http://127.0.0.1:8788'),
      );
      expect(
        WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'http://localhost:8788/',
        ),
        equals('http://localhost:8788'),
      );

      // Redline #5: Refuse plaintext HTTP to non-loopback Worker gateway
      expect(
        () => WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'http://insecure-worker.example.com',
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.UNTRUSTED_URL,
          ),
        ),
      );

      // Refuse embedded userInfo and non-http(s) schemes
      for (final malicious in const <String>[
        'https://worker.example.workers.dev@evil.example.com',
        'javascript:alert(1)',
        'ftp://worker.example.workers.dev',
      ]) {
        expect(
          () => WorkerSessionHttpEngine.normalizeWorkerBaseUrl(malicious),
          throwsA(
            isA<AcademicException>().having(
              (e) => e.status,
              'status',
              AcademicStatus.UNTRUSTED_URL,
            ),
          ),
        );
      }
    });

    test('probeUrl distinguishes stateful session gateway from stateless Web relay', () async {
      final statefulClient = MockClient((req) async {
        expect(req.url.toString(), 'https://session.example.workers.dev/health');
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'service': 'courselens-session-gateway',
            'mode': 'stateful-session',
            'version': 1,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final okStatus = await WorkerSessionHttpEngine.probeUrl(
        'https://session.example.workers.dev',
        client: statefulClient,
      );
      expect(okStatus.ok, isTrue);
      expect(okStatus.service, equals('courselens-session-gateway'));

      final statelessRelayClient = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'service': 'courselens-relay',
            'version': 1,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final wrongService = await WorkerSessionHttpEngine.probeUrl(
        'https://relay.example.workers.dev',
        client: statelessRelayClient,
      );
      expect(wrongService.ok, isFalse);
      expect(wrongService.message, contains('无状态'));
    });

    test('fetchRemoteSession authenticates with Bearer API Key and maps 401 errors', () async {
      final client = MockClient((req) async {
        final auth = req.headers['authorization'] ?? '';
        if (auth != 'Bearer cl_live_key_123') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': false,
              'status': 'INVALID_API_KEY',
              'error': 'Invalid API key',
            }),
            401,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, Object?>{
              'ok': true,
              'authenticated': true,
              'systemId': 'zf',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'casBaseUrl': '',
              'username': '2024000001',
              'identity': <String, String>{
                'name': '测试同学',
                'studentId': '2024000001',
                'department': '示例工程学院',
                'className': '示例241',
              },
            }),
          ),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final info = await WorkerSessionHttpEngine.fetchRemoteSession(
        workerBaseUrl: 'https://session.example.workers.dev',
        apiKey: 'cl_live_key_123',
        client: client,
      );
      expect(info.authenticated, isTrue);
      expect(info.system, equals(AcademicSystem.ZF));
      expect(info.baseUrl, equals('https://jwglxt.qust.edu.cn/jwglxt'));
      expect(info.identity.name, equals('测试同学'));
      expect(info.identity.studentId, equals('2024000001'));
      expect(info.keepaliveMode, equals('lazy'));
      expect(info.keepaliveIntervalSec, equals(0));

      await expectLater(
        WorkerSessionHttpEngine.fetchRemoteSession(
          workerBaseUrl: 'https://session.example.workers.dev',
          apiKey: 'wrong_key',
          client: client,
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.INVALID_CREDENTIALS,
          ),
        ),
      );
    });

    test('WorkerRemoteSessionInfo.fromJson parses systemId into AcademicSystem with AUTO fallback', () {
      AcademicSystem parse(String? raw) => WorkerRemoteSessionInfo.fromJson(
            <String, dynamic>{'systemId': ?raw},
          ).system;

      expect(parse('ZF'), AcademicSystem.ZF);
      expect(parse('zf_old'), AcademicSystem.ZF_OLD);
      expect(parse(' QZ '), AcademicSystem.QZ);
      expect(parse('QZ_OLD'), AcademicSystem.QZ_OLD);
      expect(parse(null), AcademicSystem.AUTO);
      expect(parse(''), AcademicSystem.AUTO);
      expect(parse('unknown'), AcademicSystem.AUTO);
    });

    test('execute strips Cookie/Set-Cookie, sends Bearer key, and enforces Redlines #3 and #4', () async {
      Map<String, Object?>? capturedProxyPayload;
      String? capturedAuthHeader;

      final mockClient = MockClient((req) async {
        capturedAuthHeader = req.headers['authorization'];
        final body = jsonDecode(req.body) as Map<String, Object?>;
        capturedProxyPayload = body;
        final targetUrl = body['url'] as String;

        if (targetUrl.contains('timeout-post')) {
          throw TimeoutException('upstream read timeout');
        }
        if (targetUrl.contains('ssrf-blocked')) {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': false,
              'status': 'UNTRUSTED_URL',
              'error': 'Target host is outside portal whitelist',
            }),
            403,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }

        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'status': 200,
            'finalUrl': targetUrl,
            'headers': <String, List<String>>{
              'content-type': <String>['application/json; charset=utf-8'],
              'set-cookie': <String>['JSESSIONID=SHOULD_BE_STRIPPED; HttpOnly'],
            },
            'bodyBase64': base64Encode(utf8.encode('{"kbList":[]}')),
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final rawEngine = WorkerSessionHttpEngine(
        workerBaseUrlProvider: () => 'https://session.example.workers.dev',
        apiKeyProvider: () => 'cl_secret_abc',
        client: mockClient,
      );
      final guarded = HostGuardedHttpEngine(
        rawEngine,
        allowedHosts: const <String>['jwglxt.qust.edu.cn'],
        requireSecure: true,
      );

      final resp = await guarded.execute(
        HttpRequest(
          method: HttpMethod.post,
          url: 'https://jwglxt.qust.edu.cn/jwglxt/kbcx/xskbcx_cxXsgrkb.html',
          headers: const <String, String>{
            'Cookie': 'JSESSIONID=LEAK_ATTEMPT',
            'Authorization': 'Basic bGVhaw==',
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: Uint8List.fromList(utf8.encode('xnm=2026&xqm=3')),
        ),
      );

      expect(capturedAuthHeader, equals('Bearer cl_secret_abc'));
      final forwardedHeaders =
          capturedProxyPayload!['headers'] as Map<String, Object?>;
      expect(forwardedHeaders.containsKey('Cookie'), isFalse);
      expect(forwardedHeaders.containsKey('Authorization'), isFalse);
      expect(
        forwardedHeaders['Content-Type'],
        equals('application/x-www-form-urlencoded'),
      );
      expect(resp.status, equals(200));
      expect(resp.cookies, isEmpty);
      expect(
        resp.headers.keys.any((k) => k.toLowerCase() == 'set-cookie'),
        isFalse,
      );
      expect(utf8.decode(resp.body), equals('{"kbList":[]}'));

      // Redline #3: POST timeout maps to RESULT_UNKNOWN (never retried automatically)
      await expectLater(
        guarded.execute(
          HttpRequest(
            method: HttpMethod.post,
            url: 'https://jwglxt.qust.edu.cn/jwglxt/timeout-post',
            body: Uint8List.fromList(utf8.encode('do_jxb_id=1')),
          ),
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.RESULT_UNKNOWN,
          ),
        ),
      );

      // Redline #4 (Worker side): 403 UNTRUSTED_URL maps to UNTRUSTED_URL
      await expectLater(
        guarded.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'https://jwglxt.qust.edu.cn/jwglxt/ssrf-blocked',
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

      // Redline #4 (Client side): HostGuardedHttpEngine blocks off-whitelist host locally
      await expectLater(
        guarded.execute(
          HttpRequest(
            method: HttpMethod.get,
            url: 'https://phishing.example.com/steal',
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

    test('AcademicClient stores Worker API Key in SecureStore and restores zero-cookie worker session', () async {
      final secureStore = InMemorySecureStore();
      final mockClient = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, Object?>;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'status': 200,
            'finalUrl': body['url'],
            'headers': <String, List<String>>{
              'content-type': <String>['text/html; charset=utf-8'],
            },
            'bodyBase64': base64Encode(
              utf8.encode('<input id="xh_id" value="2024000001"/>'),
            ),
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      AcademicClient buildClient() => AcademicClient(
            engine: WorkerSessionHttpEngine(
              workerBaseUrlProvider: () =>
                  'https://session.example.workers.dev',
              apiKeyProvider: () => 'cl_vault_key_999',
              client: mockClient,
            ),
            decoder: const GbkTextDecoder(),
            secureStore: secureStore,
            clock: () => 1800000000,
            random: PlatformSecureRandom(),
          );

      final writer = buildClient();
      await writer.saveWorkerApiKey('qust', '2024000001', 'cl_vault_key_999');
      await writer.bindRemoteManagedSession(
        schoolId: 'qust',
        accountKey: '2024000001',
        academicBaseUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
        username: '2024000001',
      );
      await writer.persistSession(
        const SavedAccount(
          schoolId: 'qust',
          accountKey: '2024000001',
          protocol: 'worker',
          baseUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
          workerUrl: 'https://session.example.workers.dev',
          username: '2024000001',
          systemId: 'zf',
        ),
      );

      // Simulate cold restart with fresh AcademicClient sharing SecureStore
      final reader = buildClient();
      final restored = await reader.restoreSavedSessions();
      expect(restored, hasLength(1));
      expect(restored.single.protocol, equals('worker'));
      expect(
        restored.single.workerUrl,
        equals('https://session.example.workers.dev'),
      );
      expect(
        await reader.loadWorkerApiKey('qust', '2024000001'),
        equals('cl_vault_key_999'),
      );
      expect(
        await reader.activeSessionBaseUrl('qust', '2024000001'),
        equals('https://jwglxt.qust.edu.cn/jwglxt'),
      );

      // Sign-out clears API key from SecureStore
      await reader.signOut('qust', '2024000001');
      expect(await reader.hasWorkerApiKey('qust', '2024000001'), isFalse);
    });

    test('SavedWorkerGateway + PreferencesStore persist multiple gateways with masked hints and isolated Web opt-in keys', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();

      final urlA = 'https://gateway-a.example.workers.dev';
      final urlB = 'https://gateway-b.example.workers.dev';
      final gwA = SavedWorkerGateway(
        id: SavedWorkerGateway.deriveId(urlA),
        workerUrl: urlA,
        label: '主网关',
        schoolName: '青岛科技大学',
        accountKey: '2024000001',
        keyHint: SavedWorkerGateway.maskApiKeyHint('cl_secret_key_9f2a'),
        updatedAtEpochMs: 1700000001,
      );
      final gwB = SavedWorkerGateway(
        id: SavedWorkerGateway.deriveId(urlB),
        workerUrl: urlB,
        label: '备用网关',
        keyHint: SavedWorkerGateway.maskApiKeyHint('cl_secret_key_77bc'),
        updatedAtEpochMs: 1700000002,
      );

      expect(gwA.keyHint, equals('••••9f2a'));
      expect(gwB.keyHint, equals('••••77bc'));
      expect(gwA.id, isNot(equals(gwB.id)));

      await prefs.saveWorkerGateways(<SavedWorkerGateway>[gwB, gwA]);

      final loaded = prefs.loadWorkerGateways();
      expect(loaded, hasLength(2));
      expect(loaded.first.workerUrl, equals(urlB));
      expect(loaded.first.label, equals('备用网关'));
      expect(loaded.last.workerUrl, equals(urlA));

      // Web opt-in Worker API key vault isolation
      expect(prefs.webRememberWorkerApiKey, isFalse);
      await prefs.setWebRememberWorkerApiKey(true);
      expect(prefs.webRememberWorkerApiKey, isTrue);
      await prefs.putWebOptInWorkerApiKey(gwA.id, 'cl_secret_key_9f2a');
      await prefs.putWebOptInWorkerApiKey(gwB.id, 'cl_secret_key_77bc');
      expect(
        prefs.getWebOptInWorkerApiKey(gwA.id),
        equals('cl_secret_key_9f2a'),
      );

      await prefs.saveWorkerGateways(<SavedWorkerGateway>[gwB]);
      await prefs.deleteWebOptInWorkerApiKey(gwA.id);
      expect(prefs.loadWorkerGateways().single.id, equals(gwB.id));
      expect(prefs.getWebOptInWorkerApiKey(gwA.id), isNull);
      expect(
        prefs.getWebOptInWorkerApiKey(gwB.id),
        equals('cl_secret_key_77bc'),
      );

      await prefs.purgeAllWebOptInWorkerApiKeys();
      expect(prefs.getWebOptInWorkerApiKey(gwB.id), isNull);
    });

    test('Cloud tasks, grab, cookies, webhook, and monitor enforce Redlines #2 (zero write before confirm) and #3 (RESULT_UNKNOWN on timeout)', () async {
      final seenRequests = <String>[];
      final mockClient = MockClient((req) async {
        seenRequests.add('${req.method} ${req.url.path}');
        if (req.url.path == '/v1/tasks' && req.method == 'GET') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'lazyKeepaliveActive': true,
              'hasPasswordAuth': true,
              'grabRunning': false,
              'webhookConfigured': true,
              'activeTaskCount': 0,
              'nextAlarmAt': null,
              'tasks': <Map<String, Object?>>[
                <String, Object?>{
                  'taskId': 'monitor:grades',
                  'type': 'MONITOR_GRADES',
                  'title': '成绩变动定时检测',
                  'enabled': false,
                  'status': 'DISABLED',
                  'intervalSec': 1800,
                  'lastSummary': '未开启（默认关闭）',
                },
                <String, Object?>{
                  'taskId': 'monitor:exams',
                  'type': 'MONITOR_EXAMS',
                  'title': '考场安排定时检测',
                  'enabled': false,
                  'status': 'DISABLED',
                  'intervalSec': 3600,
                  'lastSummary': '未开启（默认关闭）',
                },
                <String, Object?>{
                  'taskId': 'session:keepalive',
                  'type': 'SESSION_KEEPALIVE',
                  'title': '纯 Cookie 会话主动心跳',
                  'enabled': false,
                  'status': 'DISABLED',
                  'intervalSec': 900,
                  'lastSummary': '未开启（默认按需懒保活）',
                },
              ],
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/tasks/monitor%3Agrades' &&
            req.method == 'PATCH') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'taskId': 'monitor:grades',
              'type': 'MONITOR_GRADES',
              'title': '成绩变动定时检测',
              'enabled': body['enabled'] == true,
              'status': body['enabled'] == true ? 'SCHEDULED' : 'DISABLED',
              'intervalSec': body['intervalSec'] ?? 1800,
              'metrics': <String, Object?>{
                'totalRuns': 1,
                'trackedItemCount': 12,
                'changeCount': 1,
              },
              'recentChanges': <Map<String, Object?>>[
                <String, Object?>{
                  'changeType': 'ADDED',
                  'courseName': '编译原理',
                  'score': '95',
                  'gpa': '4.50',
                },
              ],
              'logs': <Map<String, Object?>>[
                <String, Object?>{
                  'at': '2026-11-16T00:00:00Z',
                  'status': 'CHANGED',
                  'message': '检测到 1 门新出分课程',
                },
              ],
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/grab/start' && req.method == 'POST') {
          throw TimeoutException('simulated network timeout after POST');
        }
        if (req.url.path == '/v1/session/cookies' && req.method == 'POST') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'authenticated': true,
              'alive': true,
              'injectedCookieCount': 2,
              'systemId': 'ZF',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'username': '2024000001',
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/webhook' && req.method == 'PUT') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'configured': true,
              'enabled': true,
              'provider': 'feishu',
              'resolvedProvider': 'feishu',
              'maskedUrl': 'https://open.feishu.cn/••••hook',
              'hasSecret': true,
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      const workerUrl = 'https://session.example.workers.dev';
      const apiKey = 'cl_live_key_123';

      // 1. Default OFF scheduled tasks + lazyKeepaliveActive
      final listSnap = await WorkerSessionHttpEngine.fetchCloudTasks(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );
      expect(listSnap.lazyKeepaliveActive, isTrue);
      expect(listSnap.nextAlarmAt, isNull);
      expect(listSnap.tasks, hasLength(3));
      expect(listSnap.tasks.every((t) => !t.enabled), isTrue);

      // 2. Patch task & inspect detail
      final patched = await WorkerSessionHttpEngine.patchCloudTask(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        taskId: 'monitor:grades',
        patch: const <String, Object?>{'enabled': true, 'intervalSec': 900},
        client: mockClient,
      );
      expect(patched.enabled, isTrue);
      expect(patched.intervalSec, equals(900));
      expect(patched.recentChanges.single.courseName, equals('编译原理'));
      expect(patched.logs.single.status, equals('CHANGED'));

      // 3. Redline #2: startCloudGrab, stepCloudGrab, and runCloudTask(grab:*) MUST refuse before network I/O when confirmed == false
      final countBeforeUnconfirmed = seenRequests.length;
      await expectLater(
        WorkerSessionHttpEngine.startCloudGrab(
          workerBaseUrl: workerUrl,
          apiKey: apiKey,
          confirmed: false,
          client: mockClient,
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.VALIDATION_FAILED,
          ),
        ),
      );
      await expectLater(
        WorkerSessionHttpEngine.stepCloudGrab(
          workerBaseUrl: workerUrl,
          apiKey: apiKey,
          confirmed: false,
          client: mockClient,
        ),
        throwsA(isA<AcademicException>()),
      );
      await expectLater(
        WorkerSessionHttpEngine.runCloudTask(
          workerBaseUrl: workerUrl,
          apiKey: apiKey,
          taskId: 'grab:task-1',
          confirmed: false,
          client: mockClient,
        ),
        throwsA(isA<AcademicException>()),
      );
      expect(seenRequests.length, equals(countBeforeUnconfirmed));

      // 4. Redline #3: confirmed grab start timeout maps to RESULT_UNKNOWN
      await expectLater(
        WorkerSessionHttpEngine.startCloudGrab(
          workerBaseUrl: workerUrl,
          apiKey: apiKey,
          confirmed: true,
          client: mockClient,
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.RESULT_UNKNOWN,
          ),
        ),
      );

      // 5. Dynamic cookie push & Webhook save
      final cookieInfo = await WorkerSessionHttpEngine.pushSessionCookies(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        cookies: const <String, String>{'JSESSIONID': 'abc', 'route': 'r1'},
        portalUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
        client: mockClient,
      );
      expect(cookieInfo.injectedCookieCount, equals(2));

      final webhook = await WorkerSessionHttpEngine.saveWebhookConfig(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        payload: const <String, Object?>{
          'enabled': true,
          'url': 'https://open.feishu.cn/open-apis/bot/v2/hook/secret',
          'provider': 'feishu',
          'secret': 'hmac-sec',
        },
        client: mockClient,
      );
      expect(webhook.configured, isTrue);
      expect(webhook.hasSecret, isTrue);
      expect(webhook.maskedUrl, contains('••••'));
    });

    test('HttpCacheScope.runBypassingCache propagates bypassCache without leaking headers, and /v1/cache APIs parse stats & clear', () async {
      expect(
        WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
          'https://session.example.workers.dev/v1/cache',
        ),
        equals('https://session.example.workers.dev'),
      );

      final capturedProxyBodies = <Map<String, Object?>>[];
      final capturedProxyHeaders = <Map<String, String>>[];
      final seenControlCalls = <String>[];

      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/proxy' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, Object?>;
          capturedProxyBodies.add(body);
          capturedProxyHeaders.add(Map<String, String>.from(req.headers));
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'status': 200,
              'finalUrl': body['url'],
              'headers': const <String, List<String>>{
                'content-type': <String>['application/json'],
              },
              'bodyBase64': base64Encode(utf8.encode('{"kbList":[]}')),
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/cache' && req.method == 'GET') {
          seenControlCalls.add('GET ${req.url.path}');
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'enabled': true,
              'stats': const <String, Object?>{
                'entryCount': 3,
                'totalBytes': 4096,
                'hits': 12,
                'l1Hits': 9,
                'l2Hits': 3,
                'misses': 4,
                'bypasses': 1,
                'evictions': 0,
              },
              'categories': const <Map<String, Object?>>[
                <String, Object?>{
                  'category': 'schedule',
                  'ttlSec': 1800,
                  'activeEntries': 1,
                  'bytes': 2048,
                },
                <String, Object?>{
                  'category': 'grades',
                  'ttlSec': 300,
                  'activeEntries': 2,
                  'bytes': 2048,
                },
              ],
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/cache' && req.method == 'DELETE') {
          final query = req.url.query.isEmpty ? '' : '?${req.url.query}';
          seenControlCalls.add('DELETE ${req.url.path}$query');
          final isGrades = req.url.queryParameters['category'] == 'grades';
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'clearedCount': isGrades ? 2 : 3,
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      const workerUrl = 'https://session.example.workers.dev';
      const apiKey = 'cl_cache_test_key';
      final engine = WorkerSessionHttpEngine(
        workerBaseUrlProvider: () => workerUrl,
        apiKeyProvider: () => apiKey,
        client: mockClient,
      );

      final request = HttpRequest(
        method: HttpMethod.post,
        url: 'https://jwglxt.qust.edu.cn/jwglxt/kbcx/xskbcx_cxXsgrkb.html',
        headers: const <String, String>{
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: Uint8List.fromList(utf8.encode('xnm=2026&xqm=3')),
      );

      // 1. Normal call omits bypassCache and X-CourseLens-Cache header
      expect(HttpCacheScope.isBypassCache, isFalse);
      await engine.execute(request);
      expect(capturedProxyBodies, hasLength(1));
      expect(capturedProxyBodies.last.containsKey('bypassCache'), isFalse);
      expect(
        capturedProxyHeaders.last.keys
            .any((k) => k.toLowerCase() == 'x-courselens-cache'),
        isFalse,
      );

      // 2. Scoped bypass call sets bypassCache: true + X-CourseLens-Cache: bypass without leaking into upstream headers
      await HttpCacheScope.runBypassingCache(() async {
        expect(HttpCacheScope.isBypassCache, isTrue);
        await engine.execute(request);
      });
      expect(HttpCacheScope.isBypassCache, isFalse);
      expect(capturedProxyBodies, hasLength(2));
      expect(capturedProxyBodies.last['bypassCache'], isTrue);
      expect(
        capturedProxyHeaders.last['X-CourseLens-Cache'] ??
            capturedProxyHeaders.last['x-courselens-cache'],
        equals('bypass'),
      );
      final forwardedHeaders =
          capturedProxyBodies.last['headers'] as Map<String, Object?>;
      expect(
        forwardedHeaders.keys
            .any((k) => k.toLowerCase().contains('courselens')),
        isFalse,
      );

      // 3. GET /v1/cache & DELETE /v1/cache
      final stats = await WorkerSessionHttpEngine.fetchCacheStats(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );
      expect(stats.enabled, isTrue);
      expect(stats.entryCount, equals(3));
      expect(stats.totalBytes, equals(4096));
      expect(stats.formattedSize, equals('4.0 KB'));
      expect(stats.hits, equals(12));
      expect(stats.l1Hits, equals(9));
      expect(stats.l2Hits, equals(3));
      expect(stats.misses, equals(4));
      expect(stats.bypasses, equals(1));
      expect(stats.categories, hasLength(2));
      expect(stats.categories.first.category, equals('schedule'));
      expect(stats.categories.first.ttlSec, equals(1800));

      final clearedGrades = await WorkerSessionHttpEngine.clearRemoteCache(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        category: 'grades',
        client: mockClient,
      );
      expect(clearedGrades, equals(2));

      final clearedAll = await WorkerSessionHttpEngine.clearRemoteCache(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );
      expect(clearedAll, equals(3));
      expect(
        seenControlCalls,
        equals(const <String>[
          'GET /v1/cache',
          'DELETE /v1/cache?category=grades',
          'DELETE /v1/cache',
        ]),
      );
    });

    test('WebCAL endpoints normalize base URL, authenticate with Bearer key, upload sanitized payload, and handle clear/errors', () async {
      for (final suffix in const <String>[
        '/v1/calendar',
        '/v1/calendar/config',
        '/v1/calendar/token/rotate',
        '/v1/calendar/snapshot',
      ]) {
        expect(
          WorkerSessionHttpEngine.normalizeWorkerBaseUrl(
            'https://session.example.workers.dev$suffix',
          ),
          equals('https://session.example.workers.dev'),
        );
      }

      final seenCalls = <String>[];
      Map<String, Object?>? uploadedBody;

      final mockClient = MockClient((req) async {
        seenCalls.add('${req.method} ${req.url.path}');
        if (req.headers['authorization'] != 'Bearer cl_cal_key') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': false,
              'status': 'INVALID_API_KEY',
              'error': 'Unauthorized',
            }),
            401,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/calendar/config' && req.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'ok': true,
                'enabled': true,
                'hasToken': true,
                'tokenHint': '••••9a2b',
                'hasSnapshot': true,
                'snapshotUpdatedAt': '2026-09-01T08:00:00Z',
                'classCount': 1,
                'examCount': 1,
                'mergedMonitorExamCount': 2,
                'calendarName': 'CourseLens 课表',
                'termId': '2026-2027-1',
                'etag': '"v1"',
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.url.path == '/v1/calendar/token/rotate' &&
            req.method == 'POST') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'ok': true,
                'enabled': true,
                'token': 'cal_readonly_tok_9a2b',
                'tokenHint': '••••9a2b',
                'feedPath': '/cal/cal_readonly_tok_9a2b/all.ics',
                'urls': const <String, String>{
                  'all':
                      'https://session.example.workers.dev/cal/cal_readonly_tok_9a2b/all.ics',
                  'classes':
                      'https://session.example.workers.dev/cal/cal_readonly_tok_9a2b/classes.ics',
                  'exams':
                      'https://session.example.workers.dev/cal/cal_readonly_tok_9a2b/exams.ics',
                },
                'webcalUrls': const <String, String>{
                  'all':
                      'webcal://session.example.workers.dev/cal/cal_readonly_tok_9a2b/all.ics',
                  'classes':
                      'webcal://session.example.workers.dev/cal/cal_readonly_tok_9a2b/classes.ics',
                  'exams':
                      'webcal://session.example.workers.dev/cal/cal_readonly_tok_9a2b/exams.ics',
                },
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.url.path == '/v1/calendar/snapshot' && req.method == 'PUT') {
          uploadedBody = jsonDecode(req.body) as Map<String, Object?>;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'ok': true,
                'classCount': (uploadedBody!['entries'] as List<Object?>).length,
                'examCount': (uploadedBody!['exams'] as List<Object?>).length,
                'mergedMonitorExamCount': 1,
                'updatedAt': '2026-09-01T08:05:00Z',
                'etag': '"v2"',
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.url.path == '/v1/calendar' && req.method == 'DELETE') {
          return http.Response(
            jsonEncode(<String, Object?>{'ok': true, 'cleared': true}),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      const workerUrl = 'https://session.example.workers.dev';
      const apiKey = 'cl_cal_key';

      final cfg = await WorkerSessionHttpEngine.fetchCalendarConfig(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );
      expect(cfg.enabled, isTrue);
      expect(cfg.tokenHint, equals('••••9a2b'));
      expect(cfg.mergedMonitorExamCount, equals(2));

      final rotated = await WorkerSessionHttpEngine.rotateCalendarToken(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );
      expect(rotated.token, equals('cal_readonly_tok_9a2b'));
      expect(rotated.urls.all, contains('/all.ics'));
      expect(rotated.webcalUrls.exams, startsWith('webcal://'));

      final payload = CalendarSyncPayload(
        calendarName: 'CourseLens 课表',
        termId: '2026-2027-1',
        semesterStart: SemesterStart(2026, 8, 31),
        totalWeeks: 20,
        defaultAlarmMinutes: 15,
        periodTimes: IcsExport.defaultPeriodTimes,
        entries: <IcsEntry>[
          IcsEntry(
            name: '数据结构',
            teacher: '教师六',
            location: '一教 101',
            day: 1,
            startPeriod: 1,
            endPeriod: 2,
            weeks: const <int>[1, 2, 3],
            weeksText: '1-3周',
          ),
        ],
        exams: const <ExamEntry>[
          ExamEntry(
            name: '数据结构',
            examName: '期末考试',
            termId: '2026-2027-1',
            time: '2026-12-20 09:00-11:00',
            examDate: '2026-12-20',
            startTime: '09:00',
            endTime: '11:00',
            campus: '崂山校区',
            location: '弘毅楼 C201',
            seat: '12',
          ),
        ],
      );
      final syncRes = await WorkerSessionHttpEngine.syncCalendarSnapshot(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        payload: payload,
        client: mockClient,
      );
      expect(syncRes.classCount, equals(1));
      expect(syncRes.examCount, equals(1));
      expect(syncRes.mergedMonitorExamCount, equals(1));
      expect(syncRes.etag, equals('"v2"'));
      expect(uploadedBody, isNotNull);
      expect(uploadedBody!['schemaVersion'], equals(1));
      expect(uploadedBody!['semesterStart'], equals('2026-08-31'));
      for (final forbidden in const <String>[
        'studentId',
        'username',
        'password',
        'cookies',
        'identity',
      ]) {
        expect(uploadedBody!.containsKey(forbidden), isFalse);
      }

      await WorkerSessionHttpEngine.clearCalendarFeed(
        workerBaseUrl: workerUrl,
        apiKey: apiKey,
        client: mockClient,
      );

      expect(
        seenCalls,
        equals(const <String>[
          'GET /v1/calendar/config',
          'POST /v1/calendar/token/rotate',
          'PUT /v1/calendar/snapshot',
          'DELETE /v1/calendar',
        ]),
      );

      // Auth failure maps cleanly to INVALID_CREDENTIALS
      await expectLater(
        WorkerSessionHttpEngine.fetchCalendarConfig(
          workerBaseUrl: workerUrl,
          apiKey: 'wrong_key',
          client: mockClient,
        ),
        throwsA(
          isA<AcademicException>().having(
            (e) => e.status,
            'status',
            AcademicStatus.INVALID_CREDENTIALS,
          ),
        ),
      );
    });
  });
}
