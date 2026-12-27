import 'dart:convert';
import 'dart:io';

import 'package:courselens/cli/cli_runner.dart';
import 'package:courselens/cli/cli_worker_calendar.dart';
import 'package:courselens/cli/store/cli_session_store.dart';
import 'package:courselens/core/courselens_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _CliResult {
  const _CliResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  Map<String, dynamic> get jsonMap =>
      jsonDecode(stdout.trim()) as Map<String, dynamic>;
}

Future<_CliResult> _runCli(
  List<String> argv, {
  CliSessionStore? store,
  Map<String, String>? env,
  DateTime? now,
  http.Client? workerHttpClient,
}) async {
  final outBuf = StringBuffer();
  final errBuf = StringBuffer();
  final runner = CliRunner(
    out: outBuf,
    err: errBuf,
    sessionStoreOverride: store,
    environment: env ?? const <String, String>{},
    nowProvider: () => now ?? DateTime.utc(2025, 12, 29, 8, 0),
    workerHttpClient: workerHttpClient,
  );
  final code = await runner.run(argv);
  return _CliResult(
    exitCode: code,
    stdout: outBuf.toString(),
    stderr: errBuf.toString(),
  );
}

int _countOccurrences(String source, String pattern) =>
    RegExp(RegExp.escape(pattern)).allMatches(source).length;

void main() {
  group('1. Enhanced schedule --ics (exams, VALARM reminders & event counts)', () {
    test('exports classes + exams + VALARM by default and reports counts in JSON & Markdown', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cl_ics_v2_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final icsJsonPath = '${tmpDir.path}/week2_default.ics';
      final jsonRes = await _runCli(<String>[
        '--demo',
        'schedule',
        '--week',
        '2',
        '--ics',
        icsJsonPath,
        '--json',
      ]);
      expect(jsonRes.exitCode, equals(0), reason: jsonRes.stderr);
      expect(jsonRes.jsonMap['icsPath'], equals(icsJsonPath));
      final exportMeta =
          jsonRes.jsonMap['icsExport'] as Map<String, dynamic>;
      expect(exportMeta['path'], equals(icsJsonPath));
      expect(exportMeta['includeExams'], isTrue);
      expect(exportMeta['includeAlarms'], isTrue);
      expect(exportMeta['classAlarmLeadMinutes'], equals(15));
      expect(exportMeta['classEventCount'], equals(4));
      expect(exportMeta['examEventCount'], equals(2));
      expect(exportMeta['totalEventCount'], equals(6));

      final icsContent = File(icsJsonPath).readAsStringSync();
      expect(_countOccurrences(icsContent, 'BEGIN:VEVENT'), equals(6));
      expect(icsContent, contains('SUMMARY:高等数学'));
      expect(icsContent, contains('SUMMARY:【考试】高等数学'));
      expect(icsContent, contains('SUMMARY:【考试】程序设计'));
      expect(icsContent, contains('BEGIN:VALARM'));
      expect(icsContent, contains('TRIGGER:-PT15M'));
      expect(icsContent, contains('TRIGGER:-P1D'));
      expect(icsContent, contains('TRIGGER:-PT1H'));

      final icsMdPath = '${tmpDir.path}/week2_md.ics';
      final mdRes = await _runCli(<String>[
        '--demo',
        'schedule',
        '--week',
        '2',
        '--ics',
        icsMdPath,
      ]);
      expect(mdRes.exitCode, equals(0), reason: mdRes.stderr);
      expect(mdRes.stdout, contains(icsMdPath));
      expect(mdRes.stdout, contains('课程日程 4 条'));
      expect(mdRes.stdout, contains('考试日程 2 场'));
      expect(mdRes.stdout, contains('共 6 条'));
      expect(mdRes.stdout, contains('课前 15m'));
    });

    test('supports --no-exams, --no-alarms, and custom --include-exams --alarms --lead', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cl_ics_flags_');
      addTearDown(() => tmpDir.delete(recursive: true));

      // --no-exams
      final noExamsFile = '${tmpDir.path}/no_exams.ics';
      final noExamsRes = await _runCli(<String>[
        '--demo',
        'schedule',
        '--week',
        '2',
        '--ics',
        noExamsFile,
        '--no-exams',
        '--json',
      ]);
      expect(noExamsRes.exitCode, equals(0), reason: noExamsRes.stderr);
      final noExamsMeta =
          noExamsRes.jsonMap['icsExport'] as Map<String, dynamic>;
      expect(noExamsMeta['includeExams'], isFalse);
      expect(noExamsMeta['includeAlarms'], isTrue);
      expect(noExamsMeta['classEventCount'], equals(4));
      expect(noExamsMeta['examEventCount'], equals(0));
      expect(noExamsMeta['totalEventCount'], equals(4));

      final noExamsContent = File(noExamsFile).readAsStringSync();
      expect(_countOccurrences(noExamsContent, 'BEGIN:VEVENT'), equals(4));
      expect(noExamsContent, isNot(contains('【考试】')));
      expect(noExamsContent, contains('BEGIN:VALARM'));
      expect(noExamsContent, contains('TRIGGER:-PT15M'));

      // --no-alarms
      final noAlarmsFile = '${tmpDir.path}/no_alarms.ics';
      final noAlarmsRes = await _runCli(<String>[
        '--demo',
        'schedule',
        '--week',
        '2',
        '--ics',
        noAlarmsFile,
        '--no-alarms',
        '--json',
      ]);
      expect(noAlarmsRes.exitCode, equals(0), reason: noAlarmsRes.stderr);
      final noAlarmsMeta =
          noAlarmsRes.jsonMap['icsExport'] as Map<String, dynamic>;
      expect(noAlarmsMeta['includeExams'], isTrue);
      expect(noAlarmsMeta['includeAlarms'], isFalse);
      expect(noAlarmsMeta['classAlarmLeadMinutes'], equals(0));
      expect(noAlarmsMeta['classEventCount'], equals(4));
      expect(noAlarmsMeta['examEventCount'], equals(2));

      final noAlarmsContent = File(noAlarmsFile).readAsStringSync();
      expect(_countOccurrences(noAlarmsContent, 'BEGIN:VEVENT'), equals(6));
      expect(noAlarmsContent, contains('【考试】高等数学'));
      expect(noAlarmsContent, isNot(contains('BEGIN:VALARM')));

      // Explicit --include-exams --alarms --lead 30
      final customLeadFile = '${tmpDir.path}/lead30.ics';
      final leadRes = await _runCli(<String>[
        '--demo',
        'schedule',
        '--week',
        '1',
        '--ics',
        customLeadFile,
        '--include-exams',
        '--alarms',
        '--lead',
        '30',
        '--json',
      ]);
      expect(leadRes.exitCode, equals(0), reason: leadRes.stderr);
      final leadMeta = leadRes.jsonMap['icsExport'] as Map<String, dynamic>;
      expect(leadMeta['classAlarmLeadMinutes'], equals(30));
      expect(leadMeta['examEventCount'], equals(2));

      final leadContent = File(customLeadFile).readAsStringSync();
      expect(leadContent, contains('TRIGGER:-PT30M'));
      expect(leadContent, contains('TRIGGER:-P1D'));
      expect(leadContent, contains('TRIGGER:-PT1H'));
    });

    test('rejects conflicting or out-of-range schedule ICS flags', () async {
      for (final badArgs in <List<String>>[
        <String>['--demo', 'schedule', '--ics', '/tmp/a.ics', '--include-exams', '--no-exams', '--json'],
        <String>['--demo', 'schedule', '--ics', '/tmp/a.ics', '--alarms', '--no-alarms', '--json'],
        <String>['--demo', 'schedule', '--ics', '/tmp/a.ics', '--no-alarms', '--lead', '15', '--json'],
        <String>['--demo', 'schedule', '--ics', '/tmp/a.ics', '--lead', '121', '--json'],
        <String>['--demo', 'schedule', '--ics', '/tmp/a.ics', '--lead', '-1', '--json'],
      ]) {
        final res = await _runCli(badArgs);
        expect(res.exitCode, equals(1), reason: 'Expected failure for $badArgs');
        expect(res.jsonMap['code'], equals('INVALID_ARGS'));
      }
    });
  });

  group('2. courselens worker calendar subcommand family (WebCAL)', () {
    const masterApiKey = 'cl_sk_master_secret_must_never_leak_9876543210';
    const workerUrl = 'https://courselens-cal.example.workers.dev';
    const workerEnv = <String, String>{
      CliCredentialStore.envWorkerUrl: workerUrl,
      CliCredentialStore.envApiKey: masterApiKey,
    };

    ({
      MockClient client,
      List<Map<String, dynamic>> uploadedSnapshots,
      List<String> methodPaths,
    }) buildCalendarMockWorker() {
      var enabled = false;
      var tokenVersion = 0;
      var tokenHint = '';
      Map<String, dynamic>? savedSnapshot;
      String? snapshotUpdatedAt;
      var etag = '';
      const mergedMonitorExamCount = 1;
      final uploadedSnapshots = <Map<String, dynamic>>[];
      final methodPaths = <String>[];

      http.Response jsonResponse(Object body, {int status = 200}) =>
          http.Response.bytes(
            utf8.encode(jsonEncode(body)),
            status,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );

      final client = MockClient((req) async {
        methodPaths.add('${req.method} ${req.url.path}');
        if (req.headers['authorization'] != 'Bearer $masterApiKey') {
          return jsonResponse(<String, Object?>{
            'ok': false,
            'status': 'UNAUTHORIZED',
            'error': 'API Key 无效',
          }, status: 401);
        }

        final path = req.url.path;

        if (path == '/v1/session' && req.method == 'GET') {
          return jsonResponse(<String, Object?>{
            'ok': true,
            'authenticated': true,
            'alive': true,
            'systemId': 'ZF',
            'baseUrl': 'https://jwglxt.example.edu.cn/jwglxt',
            'casBaseUrl': '',
            'username': '20250000',
            'identity': <String, String>{
              'name': '测试同学',
              'studentId': '20250000',
            },
          });
        }

        if (path == '/v1/proxy' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final targetUrl = body['url'] as String;
          if (targetUrl.contains('xskbcx_cxXsgrkb.html')) {
            final kbJson = jsonEncode(<String, Object?>{
              'xsxx': <String, String>{'XH': '20250000', 'XM': '测试同学'},
              'kbList': <Map<String, String>>[
                <String, String>{
                  'kcmc': '编译原理',
                  'xm': '周维',
                  'cdmc': '信息楼305',
                  'xqj': '2',
                  'jcs': '3-4',
                  'zcd': '1-16周',
                },
                <String, String>{
                  'kcmc': '操作系统',
                  'xm': '林峰',
                  'cdmc': '智算中心201',
                  'xqj': '4',
                  'jcs': '1-2',
                  'zcd': '1-16周(双)',
                },
              ],
              'sjkList': const <Object>[],
            });
            return jsonResponse(<String, Object?>{
              'ok': true,
              'status': 200,
              'finalUrl': targetUrl,
              'headers': <String, List<String>>{
                'content-type': <String>['application/json; charset=utf-8'],
              },
              'bodyBase64': base64Encode(utf8.encode(kbJson)),
            });
          }
          if (targetUrl.contains('kscx_cxXsksxxIndex.html') ||
              targetUrl.contains('kwgl/kscx')) {
            final examJson = jsonEncode(<String, Object?>{
              'items': <Map<String, String>>[
                <String, String>{
                  'kcmc': '编译原理',
                  'ksmc': '期末考试',
                  'kssj': '2026-01-12(09:00-11:00)',
                  'xqmc': '崂山校区',
                  'cdmc': '弘毅楼B305',
                  'zwh': '18',
                  'xnm': '2025',
                  'xqm': '3',
                },
              ],
            });
            return jsonResponse(<String, Object?>{
              'ok': true,
              'status': 200,
              'finalUrl': targetUrl,
              'headers': <String, List<String>>{
                'content-type': <String>['application/json; charset=utf-8'],
              },
              'bodyBase64': base64Encode(utf8.encode(examJson)),
            });
          }
          // Non-critical optional endpoints (catalog / campus bell schedule) return 404 to test fallback
          return jsonResponse(<String, Object?>{
            'ok': true,
            'status': 404,
            'finalUrl': targetUrl,
            'headers': <String, List<String>>{
              'content-type': <String>['text/plain'],
            },
            'bodyBase64': base64Encode(utf8.encode('Not Found')),
          });
        }

        if (path == '/v1/calendar/config' && req.method == 'GET') {
          final entries = (savedSnapshot?['entries'] as List?) ?? const <Object?>[];
          final exams = (savedSnapshot?['exams'] as List?) ?? const <Object?>[];
          return jsonResponse(<String, Object?>{
            'ok': true,
            'enabled': enabled,
            'hasToken': enabled,
            'tokenHint': tokenHint,
            'hasSnapshot': savedSnapshot != null,
            'snapshotUpdatedAt': snapshotUpdatedAt,
            'classCount': entries.length,
            'examCount': exams.length,
            'mergedMonitorExamCount': savedSnapshot != null ? mergedMonitorExamCount : 0,
            'calendarName': savedSnapshot?['calendarName'] ?? 'CourseLens 课表',
            'termId': savedSnapshot?['termId'] ?? '',
            'etag': etag,
          });
        }

        if (path == '/v1/calendar/token/rotate' && req.method == 'POST') {
          tokenVersion += 1;
          enabled = true;
          final hex = tokenVersion.toString().padLeft(64, 'a');
          final token = 'cl_cal_$hex';
          tokenHint = 'cl_cal_${hex.substring(0, 4)}...${hex.substring(hex.length - 4)}';
          final feedPath = '/v1/calendar/$token.ics';
          final allUrl = '$workerUrl$feedPath';
          return jsonResponse(<String, Object?>{
            'ok': true,
            'enabled': true,
            'token': token,
            'tokenHint': tokenHint,
            'feedPath': feedPath,
            'urls': <String, String>{
              'all': allUrl,
              'classes': '$allUrl?include=classes',
              'exams': '$allUrl?include=exams',
            },
            'webcalUrls': <String, String>{
              'all': allUrl.replaceFirst('https://', 'webcal://'),
              'classes': '${allUrl.replaceFirst('https://', 'webcal://')}?include=classes',
              'exams': '${allUrl.replaceFirst('https://', 'webcal://')}?include=exams',
            },
          });
        }

        if (path == '/v1/calendar/snapshot' && req.method == 'PUT') {
          final snap = Map<String, dynamic>.from(
            jsonDecode(req.body) as Map<dynamic, dynamic>,
          );
          uploadedSnapshots.add(snap);
          savedSnapshot = snap;
          snapshotUpdatedAt = '2025-12-29T08:05:00.000Z';
          etag = '"etag-snap-${uploadedSnapshots.length}"';
          final entries = (snap['entries'] as List?) ?? const <Object?>[];
          final exams = (snap['exams'] as List?) ?? const <Object?>[];
          return jsonResponse(<String, Object?>{
            'ok': true,
            'classCount': entries.length,
            'examCount': exams.length,
            'mergedMonitorExamCount': mergedMonitorExamCount,
            'updatedAt': snapshotUpdatedAt,
            'etag': etag,
          });
        }

        if (path == '/v1/calendar' && req.method == 'DELETE') {
          enabled = false;
          tokenHint = '';
          savedSnapshot = null;
          snapshotUpdatedAt = null;
          etag = '';
          return jsonResponse(<String, Object?>{
            'ok': true,
            'cleared': true,
          });
        }

        return jsonResponse(<String, Object?>{
          'ok': false,
          'status': 'NOT_FOUND',
          'error': 'Not Found: $path',
        }, status: 404);
      });

      return (
        client: client,
        uploadedSnapshots: uploadedSnapshots,
        methodPaths: methodPaths,
      );
    }

    test('end-to-end status -> enable -> rotate -> sync -> status -> disable (JSON & Markdown)', () async {
      final mock = buildCalendarMockWorker();

      // 1. Default `worker calendar` (omitting `status`) queries GET /v1/calendar/config
      final initialStatus = await _runCli(
        <String>['worker', 'calendar', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(initialStatus.exitCode, equals(0), reason: initialStatus.stderr);
      expect(initialStatus.jsonMap['enabled'], isFalse);
      expect(initialStatus.jsonMap['hasSnapshot'], isFalse);
      expect(initialStatus.jsonMap['classCount'], equals(0));
      expect(initialStatus.stdout, isNot(contains(masterApiKey)));

      // 2. `worker calendar enable` -> POST /v1/calendar/token/rotate (Markdown + JSON)
      final enableMd = await _runCli(
        <String>['worker', 'calendar', 'enable'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(enableMd.exitCode, equals(0), reason: enableMd.stderr);
      expect(enableMd.stdout, contains('webcal://courselens-cal.example.workers.dev/v1/calendar/cl_cal_'));
      expect(enableMd.stdout, contains('https://courselens-cal.example.workers.dev/v1/calendar/cl_cal_'));
      expect(enableMd.stdout, contains('?include=classes'));
      expect(enableMd.stdout, contains('?include=exams'));
      expect(enableMd.stdout, contains('COURSELENS_API_KEY'));
      expect(enableMd.stdout, contains('仅此一次'));
      expect(enableMd.stdout, isNot(contains(masterApiKey)));

      // 3. `worker calendar rotate --json` -> POST /v1/calendar/token/rotate (new token)
      final rotateJson = await _runCli(
        <String>['worker', 'calendar', 'rotate', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(rotateJson.exitCode, equals(0), reason: rotateJson.stderr);
      expect(rotateJson.jsonMap['action'], equals('rotate'));
      expect(rotateJson.jsonMap['enabled'], isTrue);
      final token = rotateJson.jsonMap['token'] as String;
      expect(token, startsWith('cl_cal_'));
      expect(token, endsWith('2'));
      final urls = rotateJson.jsonMap['urls'] as Map<String, dynamic>;
      final webcalUrls = rotateJson.jsonMap['webcalUrls'] as Map<String, dynamic>;
      expect(urls['all'], contains(token));
      expect(urls['classes'], endsWith('?include=classes'));
      expect(urls['exams'], endsWith('?include=exams'));
      expect(webcalUrls['all'], startsWith('webcal://'));
      expect(webcalUrls['classes'], endsWith('?include=classes'));
      expect(webcalUrls['exams'], endsWith('?include=exams'));
      expect(rotateJson.jsonMap['securityNote'], contains('COURSELENS_API_KEY'));
      expect(rotateJson.stdout, isNot(contains(masterApiKey)));

      // 4. `worker calendar sync --lead 25 --name "我的主课表" --json` -> fetches schedule+exams & PUT /v1/calendar/snapshot
      final syncRes = await _runCli(
        <String>[
          'worker',
          'calendar',
          'sync',
          '--term',
          '2025-2026-1',
          '--lead',
          '25',
          '--name',
          '我的主课表',
          '--json',
        ],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(syncRes.exitCode, equals(0), reason: syncRes.stderr);
      expect(syncRes.jsonMap['ok'], isTrue);
      expect(syncRes.jsonMap['calendarName'], equals('我的主课表'));
      expect(syncRes.jsonMap['termId'], equals('2025-2026-1'));
      expect(syncRes.jsonMap['semesterStart'], equals('2025-09-01'));
      expect(syncRes.jsonMap['defaultAlarmsEnabled'], isTrue);
      expect(syncRes.jsonMap['defaultAlarmMinutes'], equals(25));
      expect(syncRes.jsonMap['alarmsEnabled'], isTrue);
      expect(syncRes.jsonMap['classCount'], equals(2));
      expect(syncRes.jsonMap['examCount'], equals(1));
      expect(syncRes.jsonMap['mergedMonitorExamCount'], equals(1));
      expect(syncRes.jsonMap['etag'], equals('"etag-snap-1"'));
      expect(syncRes.stdout, isNot(contains(masterApiKey)));

      // Inspect uploaded CalendarSyncPayload JSON for schema compliance & zero PII
      expect(mock.uploadedSnapshots, hasLength(1));
      final uploaded = mock.uploadedSnapshots.single;
      expect(uploaded['schemaVersion'], equals(1));
      expect(uploaded['calendarName'], equals('我的主课表'));
      expect(uploaded['termId'], equals('2025-2026-1'));
      expect(uploaded['semesterStart'], equals('2025-09-01'));
      expect(uploaded['defaultAlarmsEnabled'], isTrue);
      expect(uploaded['defaultAlarmMinutes'], equals(25));
      expect((uploaded['periodTimes'] as List), isNotEmpty);
      expect((uploaded['entries'] as List), hasLength(2));
      expect((uploaded['exams'] as List), hasLength(1));

      final uploadedRaw = jsonEncode(uploaded);
      for (final forbidden in const <String>[
        '"studentId"',
        '"username"',
        '"password"',
        '"apiKey"',
        '"cookie"',
        '"cookies"',
        '"token"',
        '20250000',
        masterApiKey,
      ]) {
        expect(
          uploadedRaw,
          isNot(contains(forbidden)),
          reason: 'CalendarSyncPayload must never contain PII/secret $forbidden',
        );
      }

      // 5. `worker calendar sync --no-alarms --no-exams` (Markdown)
      final syncNoAlarms = await _runCli(
        <String>['worker', 'calendar', 'sync', '--no-alarms', '--no-exams'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(syncNoAlarms.exitCode, equals(0), reason: syncNoAlarms.stderr);
      expect(syncNoAlarms.stdout, contains('课程 2 门'));
      expect(syncNoAlarms.stdout, contains('快照考试 0 场'));
      expect(syncNoAlarms.stdout, contains('defaultAlarmsEnabled=false'));
      expect(mock.uploadedSnapshots.last['defaultAlarmsEnabled'], isFalse);
      expect(mock.uploadedSnapshots.last['defaultAlarmMinutes'], equals(15));
      expect((mock.uploadedSnapshots.last['exams'] as List), isEmpty);

      // 6. `worker calendar status` (Markdown) reports all metadata fields
      final statusMd = await _runCli(
        <String>['worker', 'calendar', 'status'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(statusMd.exitCode, equals(0), reason: statusMd.stderr);
      expect(statusMd.stdout, contains('已启用 (ENABLED)'));
      expect(statusMd.stdout, contains('cl_cal_aaaa...aaa2'));
      expect(statusMd.stdout, contains('2025-12-29T08:05:00.000Z'));
      expect(statusMd.stdout, contains('课程 2 门'));
      expect(statusMd.stdout, contains('云端巡检合并考试 1 场'));
      expect(statusMd.stdout, contains('"etag-snap-2"'));
      expect(statusMd.stdout, isNot(contains(masterApiKey)));

      // 6b. `worker calendar sync --no-alarms --json` & `--lead 0 --json`
      final syncNoAlarmsJson = await _runCli(
        <String>['worker', 'calendar', 'sync', '--no-alarms', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(syncNoAlarmsJson.exitCode, equals(0), reason: syncNoAlarmsJson.stderr);
      expect(syncNoAlarmsJson.jsonMap['defaultAlarmsEnabled'], isFalse);
      expect(syncNoAlarmsJson.jsonMap['alarmsEnabled'], isFalse);
      expect(syncNoAlarmsJson.jsonMap['defaultAlarmMinutes'], equals(15));
      expect(mock.uploadedSnapshots.last['defaultAlarmsEnabled'], isFalse);

      final syncLeadZeroJson = await _runCli(
        <String>['worker', 'calendar', 'sync', '--lead', '0', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(syncLeadZeroJson.exitCode, equals(0), reason: syncLeadZeroJson.stderr);
      expect(syncLeadZeroJson.jsonMap['defaultAlarmsEnabled'], isTrue);
      expect(syncLeadZeroJson.jsonMap['alarmsEnabled'], isTrue);
      expect(syncLeadZeroJson.jsonMap['defaultAlarmMinutes'], equals(0));
      expect(mock.uploadedSnapshots.last['defaultAlarmsEnabled'], isTrue);
      expect(mock.uploadedSnapshots.last['defaultAlarmMinutes'], equals(0));

      // 7. `worker calendar disable` -> DELETE /v1/calendar
      final disableRes = await _runCli(
        <String>['worker', 'calendar', 'disable', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(disableRes.exitCode, equals(0), reason: disableRes.stderr);
      expect(disableRes.jsonMap['ok'], isTrue);
      expect(disableRes.jsonMap['cleared'], isTrue);
      expect(disableRes.jsonMap['enabled'], isFalse);

      final afterDisable = await _runCli(
        <String>['worker', 'calendar', 'status', '--json'],
        env: workerEnv,
        workerHttpClient: mock.client,
      );
      expect(afterDisable.exitCode, equals(0));
      expect(afterDisable.jsonMap['enabled'], isFalse);
      expect(afterDisable.jsonMap['hasSnapshot'], isFalse);
      expect(afterDisable.jsonMap['classCount'], equals(0));
      expect(afterDisable.jsonMap['etag'], isEmpty);
    });

    test('help worker calendar, security redlines, --demo rejection, and redirect blocking', () async {
      // Dedicated help topic (Markdown & JSON)
      final helpMd = await _runCli(<String>['help', 'worker', 'calendar']);
      expect(helpMd.exitCode, equals(0));
      expect(helpMd.stdout, contains('GET /v1/calendar/config'));
      expect(helpMd.stdout, contains('POST /v1/calendar/token/rotate'));
      expect(helpMd.stdout, contains('PUT /v1/calendar/snapshot'));
      expect(helpMd.stdout, contains('DELETE /v1/calendar'));
      expect(helpMd.stdout, contains('--no-alarms'));
      expect(helpMd.stdout, contains('--lead'));

      final helpFlag = await _runCli(<String>['worker', 'calendar', '--help', '--json']);
      expect(helpFlag.exitCode, equals(0));
      expect(helpFlag.jsonMap['topic'], equals('worker calendar'));
      expect((helpFlag.jsonMap['subcommands'] as List), hasLength(5));

      // Top-level --help includes worker calendar & schedule exam/alarm flags
      final rootHelp = await _runCli(<String>['--help']);
      expect(rootHelp.exitCode, equals(0));
      expect(rootHelp.stdout, contains('worker calendar'));
      expect(rootHelp.stdout, contains('--include-exams'));
      expect(rootHelp.stdout, contains('--no-alarms'));

      // Security redlines: refuse --api-key, --password, --secret anywhere on argv
      for (final badArgs in <List<String>>[
        <String>['worker', 'calendar', 'status', '--api-key', 'leak', '--json'],
        <String>['worker', 'calendar', 'sync', '--password=leak', '--json'],
        <String>['worker', 'calendar', 'enable', '--secret', 'leak', '--json'],
      ]) {
        final res = await _runCli(badArgs);
        expect(res.exitCode, equals(1));
        expect(res.jsonMap['code'], equals('SECURITY_REFUSED'));
      }

      // --demo mode rejected for worker calendar commands
      final demoCal = await _runCli(<String>['--demo', 'worker', 'calendar', 'status', '--json']);
      expect(demoCal.exitCode, equals(1));
      expect(demoCal.jsonMap['code'], equals('INVALID_ARGS'));

      // Redirect response on Worker calendar control API is blocked (never leaks Bearer API Key)
      final redirectClient = MockClient(
        (_) async => http.Response(
          '',
          302,
          headers: const <String, String>{'location': 'https://evil.example.com/steal'},
        ),
      );
      final redirectRes = await _runCli(
        <String>['worker', 'calendar', 'status', '--json'],
        env: workerEnv,
        workerHttpClient: redirectClient,
      );
      expect(redirectRes.exitCode, equals(1));
      expect(redirectRes.jsonMap['code'], equals('UNTRUSTED_URL'));

      // Base URL normalization strips /v1/calendar* and enforces HTTPS for non-loopback
      expect(
        CliWorkerCalendarClient.normalizeBaseUrl('$workerUrl/v1/calendar/config/'),
        equals(workerUrl),
      );
      expect(
        CliWorkerCalendarClient.normalizeBaseUrl('http://127.0.0.1:8788/v1/calendar'),
        equals('http://127.0.0.1:8788'),
      );
      expect(
        () => CliWorkerCalendarClient.normalizeBaseUrl('http://public.example.com/v1/calendar'),
        throwsA(isA<AcademicException>()),
      );
    });
  });
}
