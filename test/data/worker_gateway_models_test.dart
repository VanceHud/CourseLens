import 'package:courselens/data/courselens_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Worker gateway model JSON parsing', () {
    test('well-typed payload parses fields, defaults and nested lists', () {
      final detail = CloudTaskDetail.fromJson(<String, dynamic>{
        'taskId': ' grab:t1 ',
        'type': 'GRAB_COURSE',
        'title': ' 抢课 ',
        'enabled': true,
        'intervalSec': 30,
        'lastRunAt': ' 2026-01-01T00:00:00Z ',
        'metrics': <String, dynamic>{'totalRuns': 3, 'lastDurationMs': 12.7},
        'targets': <Object?>[
          <String, dynamic>{
            'id': 'a',
            'courseCode': ' C1 ',
            'teachingClassId': 'X',
          },
          'not-a-map',
          null,
        ],
        'logs': <Object?>[
          <String, dynamic>{'atMs': 5, 'message': ' ok '},
        ],
      });

      expect(detail.taskId, 'grab:t1');
      expect(detail.title, '抢课');
      expect(detail.status, 'DISABLED');
      expect(detail.intervalSec, 30);
      expect(detail.summary.lastRunAt, ' 2026-01-01T00:00:00Z ');
      expect(detail.summary.startAtEpochSeconds, isNull);
      expect(detail.metrics.totalRuns, 3);
      expect(detail.metrics.lastDurationMs, 12);
      expect(detail.targets, hasLength(1));
      expect(detail.targets.single.courseCode, 'C1');
      expect(detail.targets.single.priority, 1);
      expect(detail.targets.single.outcome, 'PENDING');
      expect(detail.logs.single.status, 'INFO');
      expect(detail.logs.single.message, 'ok');
      expect(detail.recentChanges, isEmpty);
      expect(
        () => detail.targets.add(detail.targets.single),
        throwsUnsupportedError,
      );
      expect(
        () => detail.recentChanges.add(detail.recentChanges.first),
        throwsA(anything),
      );
    });

    test('defaults that depend on other fields are preserved', () {
      final grab = CloudGrabTaskView.fromJson(<String, dynamic>{'id': ' q1 '});
      expect(grab.taskId, 'grab:q1');
      expect(grab.name, 'q1');
      expect(grab.mode, 'IMMEDIATE');

      final exams = WorkerSingleMonitorView.fromJson(<String, dynamic>{
        'kind': 'exams',
      });
      expect(exams.taskId, 'monitor:exams');
      expect(exams.intervalSec, 3600);
      expect(exams.lastSummary, '未开启（默认关闭）');

      final snapshot = CloudGrabSnapshot.fromJson(<String, dynamic>{
        'tasks': <Object?>[
          <String, dynamic>{'id': 'a'},
          <String, dynamic>{'id': 'b'},
        ],
      });
      expect(snapshot.taskCount, 2);
      expect(snapshot.pollIntervalSec, 2);
      expect(snapshot.scavengeIntervalSec, 10);
    });

    test('non-string scalars and numeric strings no longer throw', () {
      final change = WorkerMonitorChangeItem.fromJson(<String, dynamic>{
        'courseName': 101,
        'score': 95,
        'gpa': 4.5,
        'credit': true,
        'detectedAt': 1700000000,
        'term': <String, dynamic>{'bad': 'shape'},
      });
      expect(change.courseName, '101');
      expect(change.score, '95');
      expect(change.gpa, '4.5');
      expect(change.credit, 'true');
      expect(change.detectedAt, '1700000000');
      expect(change.term, '');

      final target = CloudGrabTargetView.fromJson(<String, dynamic>{
        'id': 7,
        'priority': ' 3 ',
        'attempts': 'n/a',
        'confirmations': 'NaN',
      });
      expect(target.id, '7');
      expect(target.priority, 3);
      expect(target.attempts, 0);
      expect(target.confirmations, 0);
    });

    test('WebCAL calendar models parse, copyWith, index, and handle malformed scalars safely', () {
      final cfg = CloudCalendarConfig.fromJson(<String, dynamic>{
        'ok': true,
        'enabled': true,
        'hasToken': true,
        'tokenHint': ' ••••8f1a ',
        'hasSnapshot': true,
        'snapshotUpdatedAt': '2026-09-01T08:00:00Z',
        'classCount': '18',
        'examCount': 4,
        'mergedMonitorExamCount': '2',
        'calendarName': ' CourseLens 课表 ',
        'termId': ' 2026-2027-1 ',
        'etag': '"abc123"',
      });
      expect(cfg.ok, isTrue);
      expect(cfg.enabled, isTrue);
      expect(cfg.hasToken, isTrue);
      expect(cfg.tokenHint, '••••8f1a');
      expect(cfg.hasSnapshot, isTrue);
      expect(cfg.snapshotUpdatedAt, '2026-09-01T08:00:00Z');
      expect(cfg.classCount, 18);
      expect(cfg.examCount, 4);
      expect(cfg.mergedMonitorExamCount, 2);
      expect(cfg.calendarName, 'CourseLens 课表');
      expect(cfg.termId, '2026-2027-1');
      expect(cfg.etag, '"abc123"');

      final cleared = cfg.copyWith(
        enabled: false,
        clearSnapshotUpdatedAt: true,
        classCount: 0,
      );
      expect(cleared.enabled, isFalse);
      expect(cleared.snapshotUpdatedAt, isNull);
      expect(cleared.classCount, 0);
      expect(cleared.termId, '2026-2027-1');

      final rotated = CloudCalendarRotateResult.fromJson(<String, dynamic>{
        'ok': true,
        'enabled': true,
        'token': 'cal_tok_secret_123',
        'tokenHint': '••••_123',
        'feedPath': '/cal/cal_tok_secret_123/all.ics',
        'urls': <String, dynamic>{
          'all': 'https://gw.example.workers.dev/cal/cal_tok_secret_123/all.ics',
          'classes':
              'https://gw.example.workers.dev/cal/cal_tok_secret_123/classes.ics',
          'exams':
              'https://gw.example.workers.dev/cal/cal_tok_secret_123/exams.ics',
        },
        'webcalUrls': <String, dynamic>{
          'all':
              'webcal://gw.example.workers.dev/cal/cal_tok_secret_123/all.ics',
          'classes':
              'webcal://gw.example.workers.dev/cal/cal_tok_secret_123/classes.ics',
          'exams':
              'webcal://gw.example.workers.dev/cal/cal_tok_secret_123/exams.ics',
        },
      });
      expect(rotated.enabled, isTrue);
      expect(rotated.token, 'cal_tok_secret_123');
      expect(rotated.tokenHint, '••••_123');
      expect(rotated.urls.isNotEmpty, isTrue);
      expect(rotated.urls['all'], rotated.urls.all);
      expect(rotated.urls['classes'], rotated.urls.classes);
      expect(rotated.urls['exams'], rotated.urls.exams);
      expect(rotated.urls['unknown'], isNull);
      expect(rotated.webcalUrls.all, startsWith('webcal://'));

      final sync = CloudCalendarSyncResult.fromJson(<String, dynamic>{
        'ok': true,
        'classCount': 12.0,
        'examCount': '3',
        'mergedMonitorExamCount': 'bad',
        'updatedAt': '2026-09-02T10:00:00Z',
        'etag': '"etag-2"',
      });
      expect(sync.ok, isTrue);
      expect(sync.classCount, 12);
      expect(sync.examCount, 3);
      expect(sync.mergedMonitorExamCount, 0);
      expect(sync.updatedAt, '2026-09-02T10:00:00Z');
      expect(sync.etag, '"etag-2"');

      // Missing/malformed fields fall back safely without throwing
      final fallbackCfg = CloudCalendarConfig.fromJson(<String, dynamic>{});
      expect(fallbackCfg.enabled, isFalse);
      expect(fallbackCfg.calendarName, 'CourseLens 课表');
      final fallbackRotate = CloudCalendarRotateResult.fromJson(
        <String, dynamic>{'urls': 'not-a-map', 'webcalUrls': 42},
      );
      expect(fallbackRotate.urls.isEmpty, isTrue);
      expect(fallbackRotate.webcalUrls.isEmpty, isTrue);
    });
  });
}
