import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetBundle extends AssetBundle {
  _MemAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) throw FlutterError('Asset not found: $key');
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) throw FlutterError('Asset not found: $key');
    return utf8.decode(bytes);
  }
}

class _NoopResidency implements ResidencyService {
  @override
  String get capabilityDescription => 'merge sync test residency';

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

class _NoopNotifications extends NotificationService {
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

http.Response _jsonUtf8(Object payload, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(payload)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final assetBundle = _MemAssetBundle(<String, Uint8List>{
    'assets/fixtures/demo.fixtures.json':
        File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
  });

  group('CloudGrabSnapshot.mergeLocalAndCloudTasks (pure unit tests)', () {
    test(
      'updates matched Math task from local config while preserving cloud-only Physics task verbatim',
      () {
        const cloudMath = CloudGrabTaskView(
          id: 'task-MATH101-S1',
          taskId: 'grab:task-MATH101-S1',
          name: '高等数学（01班）',
          mode: 'IMMEDIATE',
          enabled: true,
          lastRunAt: '2026-03-18T08:00:00.000Z',
          lastSummary: '等待下一拍',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'task-MATH101-S1-S1-1',
              courseCode: 'MATH101',
              courseName: '高等数学（01班）',
              teachingClassId: 'S1',
              outcome: 'NO_CAPACITY',
              attempts: 2,
            ),
          ],
        );

        const cloudPhysics = CloudGrabTaskView(
          id: 'task-PHYS201-P1',
          taskId: 'grab:task-PHYS201-P1',
          name: '大学物理（云端独有）',
          mode: 'SCHEDULED',
          startAtEpochSeconds: 1800012345,
          requireExactMatch: true,
          enabled: false,
          lastRunAt: '2026-03-18T07:45:00.000Z',
          lastSummary: '定时等待中',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'task-PHYS201-P1-P1-1',
              courseCode: 'PHYS201',
              courseName: '大学物理（云端独有）',
              teachingClassId: 'P1',
              resolvedSectionId: 'resolved-p1',
              scopeId: 'scope-2026',
              teacher: '张教授',
              timeSlot: '周三 3-4节',
              priority: 2,
              outcome: 'NO_CAPACITY',
              attempts: 5,
              confirmations: 1,
              lastMessage: '暂无余量',
              updatedAt: '2026-03-18T07:45:00.000Z',
            ),
          ],
        );

        final editedLocalMath = GrabTask(
          id: 'task-MATH101-S1',
          name: '高等数学（01班）',
          mode: GrabMode.SCHEDULED,
          startAtEpochSeconds: 1800099999,
          enabled: true,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'scope-2026',
              courseId: 'MATH101',
              teachingClassId: 'S1',
              teacher: '李教授',
              timeSlot: '周一 1-2节',
            ),
          ],
        );

        final result = CloudGrabSnapshot.mergeLocalAndCloudTasks(
          localTasks: <GrabTask>[editedLocalMath],
          cloudTasks: const <CloudGrabTaskView>[cloudMath, cloudPhysics],
        );

        expect(result.totalCount, 2);
        expect(result.updatedCount, 1);
        expect(result.addedCount, 0);
        expect(result.preservedCloudOnlyCount, 1);

        final mergedMath = result.tasksPayload[0];
        expect(mergedMath['id'], 'task-MATH101-S1');
        expect(mergedMath['mode'], 'SCHEDULED');
        expect(mergedMath['startAtEpochSeconds'], 1800099999);
        expect(mergedMath['lastSummary'], '等待下一拍');

        final mergedPhysics = result.tasksPayload[1];
        expect(mergedPhysics['id'], 'task-PHYS201-P1');
        expect(mergedPhysics['name'], '大学物理（云端独有）');
        expect(mergedPhysics['mode'], 'SCHEDULED');
        expect(mergedPhysics['startAtEpochSeconds'], 1800012345);
        expect(mergedPhysics['requireExactMatch'], isTrue);
        expect(mergedPhysics['enabled'], isFalse);
        expect(mergedPhysics['lastSummary'], '定时等待中');
        expect(
          mergedPhysics['lastRunAtMs'],
          DateTime.parse('2026-03-18T07:45:00.000Z').millisecondsSinceEpoch,
        );

        final physTarget =
            (mergedPhysics['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(physTarget['id'], 'task-PHYS201-P1-P1-1');
        expect(physTarget['courseCode'], 'PHYS201');
        expect(physTarget['teachingClassId'], 'P1');
        expect(physTarget['resolvedSectionId'], 'resolved-p1');
        expect(physTarget['scopeId'], 'scope-2026');
        expect(physTarget['teacher'], '张教授');
        expect(physTarget['timeSlot'], '周三 3-4节');
        expect(physTarget['priority'], 2);
        expect(physTarget['outcome'], 'NO_CAPACITY');
        expect(physTarget['attempts'], 5);
        expect(physTarget['confirmations'], 1);
        expect(physTarget['lastMessage'], '暂无余量');
        expect(
          physTarget['updatedAtMs'],
          DateTime.parse('2026-03-18T07:45:00.000Z').millisecondsSinceEpoch,
        );
      },
    );

    test(
      'adds new local Chemistry task while preserving Math update, Physics cloud-only, and protected NEEDS_CONFIRMATION outcome',
      () {
        const cloudMath = CloudGrabTaskView(
          id: 'task-MATH101-S1',
          taskId: 'grab:task-MATH101-S1',
          name: '高等数学',
          mode: 'IMMEDIATE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'task-MATH101-S1-S1-1',
              courseCode: 'MATH101',
              teachingClassId: 'S1',
              outcome: 'NEEDS_CONFIRMATION',
              attempts: 1,
              confirmations: 2,
              lastMessage: '网络超时，待只读核实已选名单',
            ),
          ],
        );
        const cloudPhysics = CloudGrabTaskView(
          id: 'task-PHYS201-P1',
          taskId: 'grab:task-PHYS201-P1',
          name: '大学物理',
          mode: 'SCAVENGE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'task-PHYS201-P1-P1-1',
              courseCode: 'PHYS201',
              teachingClassId: 'P1',
              outcome: 'SUCCEEDED',
              attempts: 3,
            ),
          ],
        );

        final localMath = GrabTask(
          id: 'task-MATH101-S1',
          name: '高等数学',
          mode: GrabMode.SCAVENGE,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'default',
              courseId: 'MATH101',
              teachingClassId: 'S1',
            ),
          ],
        );
        final localChem = GrabTask(
          id: 'task-CHEM301-C1',
          name: '无机化学',
          mode: GrabMode.IMMEDIATE,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'default',
              courseId: 'CHEM301',
              teachingClassId: 'C1',
            ),
          ],
        );

        final result = CloudGrabSnapshot.mergeLocalAndCloudTasks(
          localTasks: <GrabTask>[localMath, localChem],
          cloudTasks: const <CloudGrabTaskView>[cloudMath, cloudPhysics],
        );

        expect(result.totalCount, 3);
        expect(result.updatedCount, 1);
        expect(result.addedCount, 1);
        expect(result.preservedCloudOnlyCount, 1);
        expect(
          result.tasksPayload.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1', 'task-CHEM301-C1', 'task-PHYS201-P1'],
        );

        // Matched Math retains protected NEEDS_CONFIRMATION state (Redline #3)
        final mathTarget =
            (result.tasksPayload[0]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(mathTarget['outcome'], 'NEEDS_CONFIRMATION');
        expect(mathTarget['confirmations'], 2);

        // Cloud-only Physics retains SUCCEEDED state
        final physTarget =
            (result.tasksPayload[2]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(physTarget['outcome'], 'SUCCEEDED');
        expect(physTarget['attempts'], 3);
      },
    );

    test(
      'preserves cloud-only CLI task membership while syncing NEEDS_CONFIRMATION / SUCCEEDED across different task.id targets',
      () {
        const cliMath = CloudGrabTaskView(
          id: 'cli-MATH101',
          taskId: 'grab:cli-MATH101',
          name: 'CLI 高等数学',
          mode: 'IMMEDIATE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'cli-MATH101-S1-1',
              courseCode: 'MATH101',
              teachingClassId: 'S1',
              scopeId: '',
              resolvedSectionId: 'DO_S1',
              outcome: 'NEEDS_CONFIRMATION',
              attempts: 1,
              confirmations: 2,
              lastMessage: '超时待核实',
            ),
          ],
        );
        const cliAlreadyWon = CloudGrabTaskView(
          id: 'cli-CS202',
          taskId: 'grab:cli-CS202',
          name: 'CLI 数据结构',
          mode: 'IMMEDIATE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'cli-CS202-C2-1',
              courseCode: 'CS202',
              teachingClassId: 'C2',
              scopeId: 'auto',
              resolvedSectionId: 'DO_C2',
              outcome: 'SUCCEEDED',
              attempts: 1,
            ),
          ],
        );
        const cloudOnlyPhysics = CloudGrabTaskView(
          id: 'task-PHYS201-P1',
          taskId: 'grab:task-PHYS201-P1',
          name: '大学物理（仅云端）',
          mode: 'SCAVENGE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'p1',
              courseCode: 'PHYS201',
              teachingClassId: 'P1',
              scopeId: 'ROUND_1',
              outcome: 'NO_CAPACITY',
              attempts: 3,
            ),
          ],
        );

        final appMath = GrabTask(
          id: 'task-MATH101-S1',
          name: '高等数学（01班）',
          mode: GrabMode.SCHEDULED,
          startAtEpochSeconds: 1800055555,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'ROUND_1',
              courseId: 'MATH101',
              teachingClassId: 'S1',
            ),
          ],
        );
        final appCs = GrabTask(
          id: 'task-CS202-C2',
          name: '数据结构（02班）',
          mode: GrabMode.IMMEDIATE,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'ROUND_1',
              courseId: 'CS202',
              teachingClassId: 'C2',
            ),
          ],
        );

        final result = CloudGrabSnapshot.mergeLocalAndCloudTasks(
          localTasks: <GrabTask>[appMath, appCs],
          cloudTasks: const <CloudGrabTaskView>[
            cliMath,
            cliAlreadyWon,
            cloudOnlyPhysics,
          ],
        );

        // localTasksPayload contains only the 2 App tasks with protected states inherited
        expect(result.localTasksPayload.length, 2);
        expect(
          result.localTasksPayload.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1', 'task-CS202-C2'],
        );

        // tasksPayload retains all cloud-only tasks intact while syncing protected outcomes
        expect(result.totalCount, 5);
        expect(result.preservedCloudOnlyCount, 3);

        final mathTarget =
            (result.tasksPayload[0]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(mathTarget['outcome'], 'NEEDS_CONFIRMATION');
        expect(mathTarget['confirmations'], 2);
        expect(mathTarget['resolvedSectionId'], 'DO_S1');

        final csTarget =
            (result.tasksPayload[1]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(csTarget['outcome'], 'SUCCEEDED');
        expect(csTarget['resolvedSectionId'], 'DO_C2');

        final payload = CloudGrabSnapshot.mergedQueuePayload(merged: result);
        expect(payload['merge'], isTrue);
        expect((payload['localTasks'] as List<Object?>).length, 2);
        expect((payload['tasks'] as List<Object?>).length, 5);
      },
    );

    test(
      'legacy fallback tasks payload never discards SUCCEEDED when an earlier scheduled PENDING Math precedes a later SUCCEEDED Math, and keeps [Math, Physics] backup targets intact',
      () {
        const scheduledPendingMath = CloudGrabTaskView(
          id: 'sched-math',
          taskId: 'grab:sched-math',
          name: '定时高等数学',
          mode: 'SCHEDULED',
          startAtEpochSeconds: 1800099999,
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'sm-1',
              courseCode: 'MATH101',
              teachingClassId: 'S1',
              scopeId: 'ROUND_1',
              outcome: 'PENDING',
            ),
          ],
        );
        const immediateSucceededMath = CloudGrabTaskView(
          id: 'imm-math',
          taskId: 'grab:imm-math',
          name: '立即高等数学',
          mode: 'IMMEDIATE',
          done: true,
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'im-1',
              courseCode: 'MATH101',
              teachingClassId: 'S1',
              scopeId: '',
              resolvedSectionId: 'DO_S1',
              outcome: 'SUCCEEDED',
              attempts: 1,
              lastMessage: '选课成功',
            ),
          ],
        );
        const cliBackupGroup = CloudGrabTaskView(
          id: 'cli-backup',
          taskId: 'grab:cli-backup',
          name: '高数首选+大物备选',
          mode: 'IMMEDIATE',
          targets: <CloudGrabTargetView>[
            CloudGrabTargetView(
              id: 'bk-math',
              courseCode: 'MATH101',
              teachingClassId: 'S1',
              scopeId: 'ROUND_1',
              priority: 1,
              outcome: 'PENDING',
            ),
            CloudGrabTargetView(
              id: 'bk-phys',
              courseCode: 'PHYS201',
              teachingClassId: 'P1',
              scopeId: 'ROUND_1',
              priority: 2,
              outcome: 'PENDING',
            ),
          ],
        );

        final unrelatedLocalChem = GrabTask(
          id: 'task-CHEM301-C1',
          name: '无机化学',
          mode: GrabMode.IMMEDIATE,
          targets: const <GrabTarget>[
            GrabTarget(
              roundId: 'ROUND_1',
              courseId: 'CHEM301',
              teachingClassId: 'C1',
            ),
          ],
        );

        final result = CloudGrabSnapshot.mergeLocalAndCloudTasks(
          localTasks: <GrabTask>[unrelatedLocalChem],
          cloudTasks: const <CloudGrabTaskView>[
            scheduledPendingMath,
            immediateSucceededMath,
            cliBackupGroup,
          ],
        );

        // All 3 cloud tasks remain intact in legacy `tasks` alongside local Chem
        expect(result.totalCount, 4);
        expect(
          result.tasksPayload.map((t) => t['id']).toList(),
          <String>['task-CHEM301-C1', 'sched-math', 'imm-math', 'cli-backup'],
        );

        // Earlier scheduled PENDING Math MUST inherit SUCCEEDED so legacy Worker never re-submits it!
        final schedTarget =
            (result.tasksPayload[1]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(schedTarget['outcome'], 'SUCCEEDED');
        expect(schedTarget['resolvedSectionId'], 'DO_S1');

        // Later immediate SUCCEEDED Math is still SUCCEEDED
        final immTarget =
            (result.tasksPayload[2]['targets'] as List<Object?>).single
                as Map<String, Object?>;
        expect(immTarget['outcome'], 'SUCCEEDED');

        // CLI backup group MUST keep BOTH [Math, Physics] intact, with Math synced to SUCCEEDED
        final backupTargets = (result.tasksPayload[3]['targets'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(backupTargets.length, 2);
        expect(backupTargets[0]['courseCode'], 'MATH101');
        expect(backupTargets[0]['outcome'], 'SUCCEEDED');
        expect(backupTargets[1]['courseCode'], 'PHYS201');
        expect(backupTargets[1]['outcome'], 'PENDING');
      },
    );
  });

  group('AppController cloud grab merge sync & fail-closed abort guards', () {
    test(
      'syncLocalGrabQueueToCloud merges {Math(edited), Chemistry} with cloud {Math, Physics}, preserves empty-local cloud tasks, and aborts on remote fetch failure',
      () async {
        SharedPreferences.setMockInitialValues(const <String, Object>{
          'cl.onboarding_completed': true,
        });
        final prefs = await PreferencesStore.open();

        var cloudTasks = <Map<String, Object?>>[
          <String, Object?>{
            'id': 'task-MATH101-S1',
            'taskId': 'grab:task-MATH101-S1',
            'name': '高等数学（01班）',
            'mode': 'IMMEDIATE',
            'enabled': true,
            'done': false,
            'lastSummary': '排队待命',
            'targets': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'task-MATH101-S1-S1-1',
                'courseCode': 'MATH101',
                'courseName': '高等数学（01班）',
                'teachingClassId': 'S1',
                'outcome': 'PENDING',
              },
            ],
          },
          <String, Object?>{
            'id': 'task-PHYS201-P1',
            'taskId': 'grab:task-PHYS201-P1',
            'name': '大学物理（云端独有）',
            'mode': 'SCAVENGE',
            'enabled': true,
            'done': false,
            'lastSummary': '等待余量释放',
            'targets': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'task-PHYS201-P1-P1-1',
                'courseCode': 'PHYS201',
                'courseName': '大学物理（云端独有）',
                'teachingClassId': 'P1',
                'outcome': 'NO_CAPACITY',
                'attempts': 4,
              },
            ],
          },
        ];

        var failGrabGet = false;
        var putCount = 0;
        var startCount = 0;
        Map<String, Object?>? lastPutBody;
        Map<String, Object?>? lastStartBody;

        final mockClient = MockClient((req) async {
          final p = req.url.path;
          if (p == '/health') {
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'service': 'courselens-session-gateway',
              'mode': 'stateful-session',
            });
          }
          if (p == '/v1/session') {
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'authenticated': true,
              'alive': true,
              'systemId': 'ZF',
              'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
              'casBaseUrl': '',
              'username': '2024000001',
              'identity': <String, String>{
                'name': '云端同学',
                'studentId': '2024000001',
              },
            });
          }
          if (p == '/v1/proxy') {
            final body = jsonDecode(req.body) as Map<String, Object?>;
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'status': 200,
              'finalUrl': body['url'] as String? ?? '',
              'headers': const <String, List<String>>{
                'content-type': <String>['application/json; charset=utf-8'],
              },
              'bodyBase64': base64Encode(
                utf8.encode('{"kbList":[],"sjkList":[],"items":[]}'),
              ),
            });
          }
          if (p == '/v1/tasks') {
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'lazyKeepaliveActive': true,
              'grabRunning': false,
              'grabStopped': false,
              'grabStopReason': '',
              'webhookConfigured': false,
              'activeTaskCount': 0,
              'tasks': <Object?>[],
            });
          }
          if (p == '/v1/webhook') {
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'webhook': <String, Object?>{'configured': false},
            });
          }
          if (p == '/v1/monitor') {
            return _jsonUtf8(const <String, Object?>{'ok': true});
          }
          if (p == '/v1/grab' && req.method == 'GET') {
            if (failGrabGet) {
              return _jsonUtf8(
                const <String, Object?>{
                  'ok': false,
                  'status': 'NETWORK_RETRYABLE',
                  'error': 'Durable Object 暂不可达',
                },
                status: 503,
              );
            }
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': false,
              'stopped': false,
              'stopReason': '',
              'maxAttemptsPerTarget': 80,
              'totalTicks': 3,
              'taskCount': cloudTasks.length,
              'tasks': cloudTasks,
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/grab/queue' && req.method == 'PUT') {
            putCount++;
            lastPutBody = jsonDecode(req.body) as Map<String, Object?>;
            final submitted = (lastPutBody!['tasks'] as List<Object?>)
                .cast<Map<String, Object?>>();
            cloudTasks = submitted
                .map((t) => <String, Object?>{
                      ...t,
                      'taskId': 'grab:${t['id']}',
                      'done': false,
                    })
                .toList();
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': false,
              'stopped': false,
              'stopReason': '',
              'maxAttemptsPerTarget':
                  lastPutBody!['maxAttemptsPerTarget'] ?? 80,
              'totalTicks': 3,
              'taskCount': cloudTasks.length,
              'tasks': cloudTasks,
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/grab/start' && req.method == 'POST') {
            startCount++;
            lastStartBody = jsonDecode(req.body) as Map<String, Object?>;
            final submitted = (lastStartBody!['tasks'] as List<Object?>?)
                ?.cast<Map<String, Object?>>();
            if (submitted != null) {
              cloudTasks = submitted
                  .map((t) => <String, Object?>{
                        ...t,
                        'taskId': 'grab:${t['id']}',
                        'done': false,
                      })
                  .toList();
            }
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': true,
              'stopped': false,
              'stopReason': '',
              'totalTicks': 3,
              'taskCount': cloudTasks.length,
              'tasks': cloudTasks,
              'logs': const <Object?>[],
            });
          }
          return http.Response('Not Found: $p', 404);
        });

        final controller = AppController(
          preferences: prefs,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotifications(),
          residency: _NoopResidency(),
          assetBundle: assetBundle,
          workerHttpClient: mockClient,
          nowProvider: () => DateTime(2026, 3, 18, 9, 30),
          grabCourseEnabled: true,
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        final ok = await controller.loginWithWorkerApiKey(
          workerUrl: 'https://worker.example.workers.dev',
          apiKey: 'cl_merge_test_key',
          label: '合并同步测试网关',
        );
        expect(ok, isTrue);

        // 1. Empty local queue + cloud-only tasks -> never wipes cloud tasks (0 PUTs)
        final emptySync = await controller.syncLocalGrabQueueToCloud();
        expect(emptySync, isNotNull);
        expect(emptySync!.tasks.length, 2);
        expect(putCount, 0);
        expect(controller.statusMessage, contains('保留云端现有 2 项独有任务'));

        // 2. Local has only Math (edited to SCHEDULED + new startAt) -> merge preserves Physics!
        const mathOffer = CourseOffer(id: 'MATH101', name: '高等数学');
        const mathSec = CourseSection(
          id: 'S1',
          courseId: 'MATH101',
          name: '01班',
        );
        await controller.enqueueGrab(
          offer: mathOffer,
          section: mathSec,
          mode: GrabMode.SCHEDULED,
          startAtEpochSeconds: 1800055555,
        );

        final merged1 = await controller.syncLocalGrabQueueToCloud();
        expect(merged1, isNotNull);
        expect(putCount, 1);
        expect(lastPutBody!['merge'], isTrue);
        expect(lastPutBody!['maxAttemptsPerTarget'], 80);

        final sentLocalTasks1 = (lastPutBody!['localTasks'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          sentLocalTasks1.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1'],
        );

        final sentTasks1 = (lastPutBody!['tasks'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          sentTasks1.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1', 'task-PHYS201-P1'],
        );
        expect(sentTasks1[0]['mode'], 'SCHEDULED');
        expect(sentTasks1[0]['startAtEpochSeconds'], 1800055555);
        expect(sentTasks1[1]['name'], '大学物理（云端独有）');
        expect(sentTasks1[1]['mode'], 'SCAVENGE');
        expect(controller.statusMessage, contains('保留 1 项仅云端任务'));

        // 3. Add local Chemistry -> merge sends all three {Math, Chemistry, Physics}
        const chemOffer = CourseOffer(id: 'CHEM301', name: '无机化学');
        const chemSec = CourseSection(
          id: 'C1',
          courseId: 'CHEM301',
          name: '02班',
        );
        await controller.enqueueGrab(
          offer: chemOffer,
          section: chemSec,
          mode: GrabMode.IMMEDIATE,
        );

        final merged2 = await controller.syncLocalGrabQueueToCloud();
        expect(merged2, isNotNull);
        expect(putCount, 2);
        final sentTasks2 = (lastPutBody!['tasks'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          sentTasks2.map((t) => t['id']).toList(),
          <String>[
            'task-MATH101-S1',
            'task-CHEM301-C1',
            'task-PHYS201-P1',
          ],
        );

        // 4. Remote GET failure before sync -> aborts immediately (no PUT!) & surfaces error
        failGrabGet = true;
        final abortedSync = await controller.syncLocalGrabQueueToCloud();
        expect(abortedSync, isNull);
        expect(putCount, 2);
        expect(controller.lastError, contains('合并同步已中止'));
        expect(controller.lastError, contains('防误删云端独有任务'));

        // 5. Remote GET failure before startCloudGrabConfirmed -> aborts immediately (no POST!)
        final abortedStart = await controller.startCloudGrabConfirmed();
        expect(abortedStart, isNull);
        expect(startCount, 0);
        expect(controller.lastError, contains('启动云端抢课已中止'));

        // 6. When GET succeeds again, startCloudGrabConfirmed sends merge: true + localTasks + compatible tasks keeping Physics
        failGrabGet = false;
        final started = await controller.startCloudGrabConfirmed();
        expect(started, isNotNull);
        expect(startCount, 1);
        expect(lastStartBody!['merge'], isTrue);
        final startLocalTasks = (lastStartBody!['localTasks'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          startLocalTasks.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1', 'task-CHEM301-C1'],
        );
        final startSentTasks = (lastStartBody!['tasks'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          startSentTasks.map((t) => t['id']).toList(),
          <String>[
            'task-MATH101-S1',
            'task-CHEM301-C1',
            'task-PHYS201-P1',
          ],
        );
      },
    );
  });
}
