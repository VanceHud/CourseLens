import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/settings/cloud_tasks_sheet.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryAssetBundle extends AssetBundle {
  _InMemoryAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return utf8.decode(bytes);
  }
}

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '测试沙盒常驻服务';

  @override
  bool get supportsDesktopTray => false;

  @override
  bool get supportsLaunchAtStartup => false;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {}

  @override
  Future<bool> setCloseToTray(bool enabled) async => true;

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => true;

  @override
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  }) async {}

  @override
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {}

  @override
  Future<void> clearGlanceSnapshot() async {}

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> quitApp() async {}

  @override
  Future<void> dispose() async {}
}

class _NoopNotificationService extends NotificationService {
  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<int> syncCourseReminders(List<CourseReminder> reminders) async => 0;

  @override
  Future<void> clearCourseReminders() async {}

  @override
  Future<void> notifyGrabOutcome({
    required String title,
    required String body,
  }) async {}
}

class _FlakySecureStore implements SecureStore {
  final InMemorySecureStore _inner = InMemorySecureStore();
  bool failWrites = false;

  @override
  Future<void> put(String key, Uint8List value) async {
    if (failWrites) throw const SecureStoreException('keychain unavailable');
    await _inner.put(key, value);
  }

  @override
  Future<Uint8List?> get(String key) => _inner.get(key);

  @override
  Future<void> delete(String key) async {
    if (failWrites) throw const SecureStoreException('keychain unavailable');
    await _inner.delete(key);
  }
}

http.Response _jsonUtf8(Object payload, {int status = 200}) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

http.Response _proxyJsonPayload(String targetUrl, Object innerPayload) =>
    _jsonUtf8(<String, Object?>{
      'ok': true,
      'status': 200,
      'finalUrl': targetUrl,
      'headers': const <String, List<String>>{
        'content-type': <String>['application/json; charset=utf-8'],
      },
      'bodyBase64': base64Encode(utf8.encode(jsonEncode(innerPayload))),
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final inMemoryBundle = _InMemoryAssetBundle(<String, Uint8List>{
    'assets/fixtures/demo.fixtures.json':
        File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
  });

  const primaryUrl = 'https://courselens-main.example.workers.dev';
  const primaryKey = 'clwk_primary_secret_token_9f2a';
  const backupUrl = 'https://courselens-backup.example.workers.dev';
  const backupKey = 'clwk_backup_secret_token_4b8c';

  group('Stateful Worker Multi-Gateway & Cloud Tasks UI', () {
    test(
      'AppController saves multiple Worker gateways with masked hints, preserves keys across signOut/demo, and purges on clearAllLocalData',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final sp = await SharedPreferences.getInstance();
        final prefs = PreferencesStore(sp);
        final secureStore = InMemorySecureStore();

        final workerClient = MockClient((req) async {
          if (req.headers['authorization'] != 'Bearer $primaryKey') {
            return _jsonUtf8(
              <String, Object?>{'ok': false, 'status': 'INVALID_API_KEY'},
              status: 401,
            );
          }
          final path = req.url.path;
          if (path == '/v1/session') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'authenticated': true,
              'alive': true,
              'systemId': 'ZF',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'casBaseUrl': '',
              'username': '2024000001',
              'identity': const <String, String>{
                'name': '测试同学',
                'studentId': '2024000001',
                'department': '信息科学技术学院',
                'className': '计科241',
              },
            });
          }
          if (path == '/v1/proxy' && req.method == 'POST') {
            final body = jsonDecode(req.body) as Map<String, Object?>;
            final targetUrl = body['url'] as String? ?? '';
            return _proxyJsonPayload(
              targetUrl,
              const <String, Object?>{
                'kbList': <Object?>[],
                'sjkList': <Object?>[],
                'items': <Object?>[],
              },
            );
          }
          if (path == '/v1/tasks') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'lazyKeepaliveActive': true,
              'grabRunning': false,
              'grabStopped': false,
              'grabStopReason': '',
              'webhookConfigured': false,
              'nextAlarmAt': null,
              'activeTaskCount': 0,
              'tasks': const <Object?>[],
            });
          }
          if (path == '/v1/grab') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': false,
              'stopped': false,
              'stopReason': '',
              'pollIntervalSec': 2,
              'scavengeIntervalSec': 10,
              'maxAttemptsPerTarget': 120,
              'totalTicks': 0,
              'taskCount': 0,
              'tasks': const <Object?>[],
              'logs': const <Object?>[],
            });
          }
          if (path == '/v1/webhook') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'webhook': const <String, Object?>{
                'configured': false,
                'enabled': false,
                'provider': 'auto',
                'resolvedProvider': 'generic',
                'maskedUrl': '',
                'hasSecret': false,
              },
            });
          }
          if (path == '/v1/monitor') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'grades': const <String, Object?>{
                'taskId': 'monitor:grades',
                'enabled': false,
                'intervalSec': 1800,
              },
              'exams': const <String, Object?>{
                'taskId': 'monitor:exams',
                'enabled': false,
                'intervalSec': 3600,
              },
            });
          }
          return http.Response('Not Found', 404);
        });

        final controller = AppController(
          preferences: prefs,
          secureStore: secureStore,
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => DateTime.utc(2026, 3, 1, 8, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        // 1. Offline pre-save two Worker gateways
        final savedPrimary = await controller.saveWorkerGatewayConfig(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
          label: '主力云端网关',
        );
        final savedBackup = await controller.saveWorkerGatewayConfig(
          workerUrl: backupUrl,
          apiKey: backupKey,
          label: '备用节点',
        );

        expect(savedPrimary, isNotNull);
        expect(savedBackup, isNotNull);
        expect(controller.savedWorkerGateways.length, equals(2));
        expect(savedPrimary!.keyHint, equals('••••9f2a'));
        expect(savedBackup!.keyHint, equals('••••4b8c'));

        // Plaintext API keys never land in SharedPreferences metadata JSON
        final rawPrefsJson = sp.getString('cl.worker_gateways') ?? '';
        expect(rawPrefsJson, isNotEmpty);
        expect(rawPrefsJson, isNot(contains(primaryKey)));
        expect(rawPrefsJson, isNot(contains(backupKey)));

        // 2. One-click connect using saved Worker profile (zero manual API key re-entry)
        final connected = await controller.connectSavedWorkerGateway(savedPrimary);
        expect(connected, isTrue, reason: controller.lastError);
        expect(controller.isDemoMode, isFalse);
        expect(controller.isWorkerSessionActive, isTrue);
        expect(controller.activeWorkerUrl, equals(primaryUrl));

        // 3. Sign out of active session -> returns to Demo mode while preserving saved gateways & keys
        await controller.signOutCurrentAccount();
        expect(controller.isDemoMode, isTrue);
        expect(controller.isWorkerSessionActive, isFalse);
        expect(controller.savedWorkerGateways.length, equals(2));
        expect(
          await controller.loadSavedWorkerApiKey(primaryUrl),
          equals(primaryKey),
        );
        expect(
          await controller.loadSavedWorkerApiKey(backupUrl),
          equals(backupKey),
        );

        // 4. Reconnect 1-click again after sign-out
        final reconnected = await controller.connectSavedWorkerGateway(
          controller.savedWorkerGateways.firstWhere(
            (g) => g.workerUrl == primaryUrl,
          ),
        );
        expect(reconnected, isTrue);
        expect(controller.isWorkerSessionActive, isTrue);

        // 5. Full wipe purges saved Worker gateways and SecureStore keys
        await controller.clearAllLocalData();
        expect(controller.savedWorkerGateways, isEmpty);
        expect(await controller.loadSavedWorkerApiKey(primaryUrl), isNull);
        expect(await controller.loadSavedWorkerApiKey(backupUrl), isNull);
      },
    );

    test(
      'AppController reports secure-store failures instead of claiming Worker keys were saved or wiped',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = PreferencesStore(await SharedPreferences.getInstance());
        final secureStore = _FlakySecureStore();
        final controller = AppController(
          preferences: prefs,
          secureStore: secureStore,
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: inMemoryBundle,
          nowProvider: () => DateTime.utc(2026, 3, 1, 8, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        // Vault write fails: no key hint, warning surfaced, no one-tap reconnect
        secureStore.failWrites = true;
        final lost = await controller.saveWorkerGatewayConfig(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
        );
        expect(lost, isNotNull);
        expect(lost!.keyHint, isEmpty);
        expect(controller.hasSavedKeyHintForUrl(primaryUrl), isFalse);
        expect(controller.lastError, contains('API Key 未能写入本机安全存储'));

        // Success path unchanged
        secureStore.failWrites = false;
        final saved = await controller.saveWorkerGatewayConfig(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
        );
        expect(saved!.keyHint, equals('••••9f2a'));
        expect(controller.lastError, isNull);
        expect(controller.statusMessage, contains('（API Key ••••9f2a）'));
        await controller.saveWorkerGatewayConfig(
          workerUrl: backupUrl,
          apiKey: backupKey,
        );

        // Rotating an existing gateway key while vault write fails keeps old hint and reports it honestly
        secureStore.failWrites = true;
        final rotated = await controller.saveWorkerGatewayConfig(
          workerUrl: primaryUrl,
          apiKey: 'cl_rotated_new_key_xxxx',
        );
        expect(rotated, isNotNull);
        expect(rotated!.keyHint, equals('••••9f2a'));
        expect(controller.lastError, contains('仍保留旧密钥 ••••9f2a'));

        // Vault delete fails on gateway removal: metadata removed, failure reported
        await controller.removeWorkerGateway(saved.id);
        expect(
          controller.savedWorkerGateways.map((g) => g.workerUrl),
          isNot(contains(primaryUrl)),
        );
        expect(controller.lastError, contains('未能从本机安全存储删除其 API Key'));
        expect(controller.statusMessage, equals(controller.lastError));

        // Full wipe with failing deletes: state reset, but no false confirmation
        await controller.clearAllLocalData();
        expect(controller.savedWorkerGateways, isEmpty);
        expect(controller.isDemoMode, isTrue);
        expect(controller.statusMessage, isNot(contains('已彻底清除')));
        expect(controller.lastError, contains('部分凭据未能清除'));
        expect(controller.lastError, contains('Worker API Key'));
        expect(await controller.loadSavedWorkerApiKey(backupUrl), backupKey);

        // Retrying once the store recovers reports a full wipe
        secureStore.failWrites = false;
        await controller.clearAllLocalData();
        expect(controller.statusMessage, startsWith('已彻底清除'));
        expect(await controller.loadSavedWorkerApiKey(backupUrl), isNull);
      },
    );

    test(
      'AppController warns when the automatic gateway save after a successful Worker login cannot store the key',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = PreferencesStore(await SharedPreferences.getInstance());
        final secureStore = _FlakySecureStore();
        final workerClient = MockClient((req) async {
          if (req.headers['authorization'] != 'Bearer $primaryKey') {
            return _jsonUtf8(<String, Object?>{'ok': false}, status: 401);
          }
          final path = req.url.path;
          if (path == '/v1/session') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'authenticated': true,
              'alive': true,
              'systemId': 'ZF',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'casBaseUrl': '',
              'username': '2024000001',
              'identity': const <String, String>{
                'name': '测试同学',
                'studentId': '2024000001',
              },
            });
          }
          if (path == '/v1/proxy' && req.method == 'POST') {
            final body = jsonDecode(req.body) as Map<String, Object?>;
            return _proxyJsonPayload(
              body['url'] as String? ?? '',
              const <String, Object?>{
                'kbList': <Object?>[],
                'sjkList': <Object?>[],
                'items': <Object?>[],
              },
            );
          }
          return http.Response('Not Found: $path', 404);
        });
        final controller = AppController(
          preferences: prefs,
          secureStore: secureStore,
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => DateTime.utc(2026, 3, 1, 8, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        secureStore.failWrites = true;
        final connected = await controller.loginWithWorkerApiKey(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
          label: '主力云端网关',
        );
        expect(connected, isTrue);
        await pumpEventQueue();
        expect(controller.isDemoMode, isFalse);
        expect(controller.lastError, contains('API Key 未能写入本机安全存储'));
        expect(controller.statusMessage, controller.lastError);
        expect(controller.hasSavedKeyHintForUrl(primaryUrl), isFalse);
        expect(await controller.loadSavedWorkerApiKey(primaryUrl), isNull);

        // Successful automatic save stays silent
        secureStore.failWrites = false;
        final reconnected = await controller.loginWithWorkerApiKey(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
          label: '主力云端网关',
        );
        expect(reconnected, isTrue);
        await pumpEventQueue();
        expect(controller.lastError, isNull);
        expect(controller.statusMessage, isNot(contains('API Key 未能写入')));
        expect(controller.hasSavedKeyHintForUrl(primaryUrl), isTrue);
        expect(await controller.loadSavedWorkerApiKey(primaryUrl), primaryKey);
      },
    );

    testWidgets(
      'CloudTasksSheet & CloudTaskDetailSheet render default-OFF switches, lazy keepalive banner, confirmation-gated cloud grab, and task logs',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1080, 1400);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final sp = await SharedPreferences.getInstance();
        final prefs = PreferencesStore(sp);
        final secureStore = InMemorySecureStore();

        var gradesMonitorEnabled = false;
        var grabRunning = false;
        var startGrabPostCount = 0;

        Map<String, Object?> buildGradesSummary() => <String, Object?>{
              'taskId': 'monitor:grades',
              'type': 'MONITOR_GRADES',
              'title': '成绩变动定时检测',
              'subtitle': '检测新出分与成绩修订并可选推送 Webhook',
              'enabled': gradesMonitorEnabled,
              'status': gradesMonitorEnabled ? 'RUNNING' : 'DISABLED',
              'mode': 'PERIODIC',
              'intervalSec': 1800,
              'lastRunAt': '2026-03-01T08:00:00Z',
              'nextWakeAt':
                  gradesMonitorEnabled ? '2026-03-01T08:30:00Z' : null,
              'lastSummary': gradesMonitorEnabled
                  ? '已检出 1 门新出分'
                  : '默认关闭（零后台唤醒）',
              'trackedItemCount': 14,
              'changeCount': 1,
              'requiresWriteConfirmToRun': false,
            };

        Map<String, Object?> buildGradesDetail() => <String, Object?>{
              ...buildGradesSummary(),
              'metrics': <String, Object?>{
                'totalRuns': 2,
                'trackedItemCount': 14,
                'changeCount': 1,
                'baselineInitialized': true,
                'lastDurationMs': 215,
                'lastError': '',
              },
              'recentChanges': const <Map<String, Object?>>[
                <String, Object?>{
                  'changeType': 'ADDED',
                  'courseName': '数据结构与算法',
                  'score': '95',
                  'gpa': '4.50',
                  'detectedAt': '2026-03-01T08:00:00Z',
                },
              ],
              'logs': const <Map<String, Object?>>[
                <String, Object?>{
                  'at': '2026-03-01T08:00:00Z',
                  'status': 'CHANGED',
                  'message': '检测到新增成绩：数据结构与算法 (95)',
                  'durationMs': 215,
                },
              ],
            };

        final grabTaskMap = <String, Object?>{
          'id': 'os-task',
          'taskId': 'grab:os-task',
          'name': '操作系统',
          'mode': 'IMMEDIATE',
          'enabled': true,
          'done': false,
          'requireExactMatch': true,
          'lastSummary': '排队待命（余量监控中）',
          'targets': const <Map<String, Object?>>[
            <String, Object?>{
              'id': 't1',
              'courseCode': 'CS301',
              'courseName': '操作系统',
              'teachingClassId': 'JXB01',
              'teacher': '王教授',
              'priority': 1,
              'outcome': 'PENDING',
              'attempts': 0,
              'confirmations': 0,
              'lastMessage': '待推进',
            },
          ],
        };

        final workerClient = MockClient((req) async {
          if (req.headers['authorization'] != 'Bearer $primaryKey') {
            return _jsonUtf8(<String, Object?>{'ok': false}, status: 401);
          }
          final p = req.url.path;
          if (p == '/v1/session') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'authenticated': true,
              'alive': true,
              'systemId': 'ZF',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'casBaseUrl': '',
              'username': '2024000001',
              'identity': const <String, String>{
                'name': '测试同学',
                'studentId': '2024000001',
              },
            });
          }
          if (p == '/v1/proxy') {
            final body = jsonDecode(req.body) as Map<String, Object?>;
            return _proxyJsonPayload(
              body['url'] as String? ?? '',
              const <String, Object?>{
                'kbList': <Object?>[],
                'sjkList': <Object?>[],
                'items': <Object?>[],
              },
            );
          }
          if (p == '/v1/tasks' && req.method == 'GET') {
            final activeCount =
                (gradesMonitorEnabled ? 1 : 0) + (grabRunning ? 1 : 0);
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'lazyKeepaliveActive': true,
              'grabRunning': grabRunning,
              'grabStopped': false,
              'grabStopReason': '',
              'webhookConfigured': false,
              'nextAlarmAt':
                  activeCount > 0 ? '2026-03-01T08:30:00Z' : null,
              'activeTaskCount': activeCount,
              'tasks': <Map<String, Object?>>[
                buildGradesSummary(),
                const <String, Object?>{
                  'taskId': 'monitor:exams',
                  'type': 'MONITOR_EXAMS',
                  'title': '考场安排定时检测',
                  'subtitle': '检测新增考试时间与考场座位变更',
                  'enabled': false,
                  'status': 'DISABLED',
                  'mode': 'PERIODIC',
                  'intervalSec': 3600,
                  'lastSummary': '默认关闭',
                },
                const <String, Object?>{
                  'taskId': 'session:keepalive',
                  'type': 'SESSION_KEEPALIVE',
                  'title': '纯 Cookie 会话主动心跳',
                  'subtitle': '仅用于无云端密码的扫码/SSO 会话续命',
                  'enabled': false,
                  'status': 'DISABLED',
                  'mode': 'PERIODIC',
                  'intervalSec': 900,
                  'lastSummary': '默认关闭',
                },
                <String, Object?>{
                  'taskId': 'grab:os-task',
                  'type': 'GRAB_COURSE',
                  'title': '操作系统',
                  'subtitle': 'CS301 · JXB01',
                  'enabled': true,
                  'status': grabRunning ? 'RUNNING' : 'QUEUED',
                  'mode': 'IMMEDIATE',
                  'intervalSec': 2,
                  'lastSummary': '排队待命（余量监控中）',
                  'trackedItemCount': 1,
                  'requiresWriteConfirmToRun': true,
                },
              ],
            });
          }
          if (p == '/v1/tasks/monitor%3Agrades' || p == '/v1/tasks/monitor:grades') {
            if (req.method == 'PATCH') {
              final patch = jsonDecode(req.body) as Map<String, Object?>;
              if (patch['enabled'] is bool) {
                gradesMonitorEnabled = patch['enabled'] as bool;
              }
            }
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              ...buildGradesDetail(),
            });
          }
          if (p == '/v1/grab' && req.method == 'GET') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': grabRunning,
              'stopped': false,
              'stopReason': '',
              'pollIntervalSec': 2,
              'scavengeIntervalSec': 10,
              'maxAttemptsPerTarget': 120,
              'totalTicks': grabRunning ? 1 : 0,
              'taskCount': 1,
              'tasks': <Map<String, Object?>>[grabTaskMap],
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/grab/start' && req.method == 'POST') {
            startGrabPostCount += 1;
            final body = jsonDecode(req.body) as Map<String, Object?>;
            expect(body['confirmed'], isTrue);
            grabRunning = true;
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': true,
              'stopped': false,
              'stopReason': '',
              'pollIntervalSec': 2,
              'scavengeIntervalSec': 10,
              'maxAttemptsPerTarget': 120,
              'totalTicks': 1,
              'taskCount': 1,
              'tasks': <Map<String, Object?>>[grabTaskMap],
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/webhook') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'webhook': const <String, Object?>{
                'configured': false,
                'enabled': false,
                'provider': 'auto',
                'resolvedProvider': 'generic',
                'maskedUrl': '',
                'hasSecret': false,
              },
            });
          }
          if (p == '/v1/monitor') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'grades': <String, Object?>{
                'taskId': 'monitor:grades',
                'enabled': gradesMonitorEnabled,
                'intervalSec': 1800,
              },
              'exams': const <String, Object?>{
                'taskId': 'monitor:exams',
                'enabled': false,
                'intervalSec': 3600,
              },
            });
          }
          return http.Response('Not Found: $p', 404);
        });

        final controller = AppController(
          preferences: prefs,
          secureStore: secureStore,
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => DateTime.utc(2026, 3, 1, 8, 5),
          grabCourseEnabled: true,
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        final connected = await controller.loginWithWorkerApiKey(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
          label: '主力云端网关',
        );
        expect(connected, isTrue);
        await controller.refreshWorkerCloudState();

        await tester.pumpWidget(
          ChangeNotifierProvider<AppController>.value(
            value: controller,
            child: MaterialApp(
              theme: CourseLensTheme.light(),
              home: const Scaffold(
                body: CloudTasksSheet(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify default-OFF scheduled tasks & lazy keep-alive reassurance
        expect(find.text('云端任务列表'), findsOneWidget);
        expect(
          find.textContaining('随业务请求自动重登续期，不受定时开关影响'),
          findsOneWidget,
        );
        expect(find.text('零后台唤醒'), findsOneWidget);
        expect(find.text('未排期（0 后台唤醒消耗）'), findsOneWidget);
        expect(find.text('成绩变动定时检测'), findsOneWidget);
        expect(find.text('考场安排定时检测'), findsOneWidget);
        expect(find.text('纯 Cookie 会话主动心跳'), findsOneWidget);
        expect(find.text('默认关闭'), findsNWidgets(3));

        // 2. Toggle grades monitor switch ON
        final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
        expect(switches.length, greaterThanOrEqualTo(3));
        expect(switches[0].value, isFalse);
        expect(switches[1].value, isFalse);
        expect(switches[2].value, isFalse);

        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();
        expect(gradesMonitorEnabled, isTrue);
        expect(find.text('1 项启用中'), findsOneWidget);

        // 3. Security Redline #2: Starting cloud grab shows confirmation modal BEFORE sending POST
        await tester.ensureVisible(find.text('启动云端抢课'));
        await tester.tap(find.text('启动云端抢课'));
        await tester.pumpAndSettle();
        expect(find.text('确认启动云端无人值守抢课？'), findsOneWidget);
        expect(startGrabPostCount, equals(0));

        // Cancel -> zero POST packets sent
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(startGrabPostCount, equals(0));

        // Confirm -> sends POST /v1/grab/start with confirmed: true
        await tester.tap(find.text('启动云端抢课'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认启动云端抢课'));
        await tester.pumpAndSettle();
        expect(startGrabPostCount, equals(1));
        expect(find.text('云端轮询中'), findsOneWidget);

        // 4. Open CloudTaskDetailSheet for `monitor:grades` and verify metrics, recent changes & logs
        await tester.ensureVisible(find.text('任务详情').first);
        await tester.tap(find.text('任务详情').first);
        await tester.pumpAndSettle();

        expect(find.text('任务 ID：monitor:grades'), findsOneWidget);
        expect(find.text('运行指标与调度排期'), findsOneWidget);
        expect(find.textContaining('数据结构与算法'), findsWidgets);
        expect(
          find.text('检测到新增成绩：数据结构与算法 (95)'),
          findsOneWidget,
        );
      },
    );

    test(
      'auto-relogin propagates RESULT_UNKNOWN from the retried action after a Worker session refresh (Redline #3)',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final sp = await SharedPreferences.getInstance();
        final prefs = PreferencesStore(sp);
        final secureStore = InMemorySecureStore();

        const sessionPayload = <String, Object?>{
          'ok': true,
          'authenticated': true,
          'alive': true,
          'systemId': 'ZF',
          'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
          'casBaseUrl': '',
          'username': '2024000001',
          'identity': <String, String>{
            'name': '测试同学',
            'studentId': '2024000001',
          },
        };
        var refreshCount = 0;
        final workerClient = MockClient((req) async {
          final path = req.url.path;
          if (path == '/v1/session') return _jsonUtf8(sessionPayload);
          if (path == '/v1/session/refresh') {
            refreshCount++;
            return _jsonUtf8(sessionPayload);
          }
          if (path == '/v1/proxy' && req.method == 'POST') {
            final body = jsonDecode(req.body) as Map<String, Object?>;
            return _proxyJsonPayload(
              body['url'] as String? ?? '',
              const <String, Object?>{
                'kbList': <Object?>[],
                'sjkList': <Object?>[],
                'items': <Object?>[],
              },
            );
          }
          return http.Response('Not Found', 404);
        });

        final controller = AppController(
          preferences: prefs,
          secureStore: secureStore,
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => DateTime.utc(2026, 3, 1, 8, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();
        final connected = await controller.loginWithWorkerApiKey(
          workerUrl: primaryUrl,
          apiKey: primaryKey,
        );
        expect(connected, isTrue, reason: controller.lastError);

        Matcher throwsStatus(AcademicStatus status) => throwsA(
              isA<AcademicException>()
                  .having((e) => e.status, 'status', status),
            );

        var attempts = 0;
        await expectLater(
          controller.runWithAutoReloginForTesting<void>((_) async {
            attempts++;
            if (attempts == 1) {
              throw const AcademicException(
                AcademicStatus.SESSION_EXPIRED,
                'session expired',
              );
            }
            throw const AcademicException(
              AcademicStatus.RESULT_UNKNOWN,
              'select POST outcome unknown',
            );
          }),
          throwsStatus(AcademicStatus.RESULT_UNKNOWN),
        );
        expect(attempts, equals(2));
        expect(refreshCount, equals(1));
        expect(controller.sessionExpired, isFalse);

        attempts = 0;
        await expectLater(
          controller.runWithAutoReloginForTesting<void>((_) async {
            attempts++;
            throw const AcademicException(
              AcademicStatus.SESSION_EXPIRED,
              'session expired',
            );
          }),
          throwsStatus(AcademicStatus.SESSION_EXPIRED),
        );
        expect(attempts, equals(2));
        expect(refreshCount, equals(2));
        expect(controller.sessionExpired, isTrue);
      },
    );
  });
}
