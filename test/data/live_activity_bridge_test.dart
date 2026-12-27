import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final monday0900 = CivilDate.epochSecondsAt(
    2026,
    9,
    7,
    9,
    0,
    utcOffsetSeconds: GlanceSnapshot.defaultUtcOffsetSeconds,
  );

  GlanceSnapshot buildSampleSnapshot() => GlanceSnapshotBuilder.build(
        nowEpochSec: monday0900,
        semesterStart: SemesterStart(2026, 8, 31),
        totalWeeks: 20,
        periodTimes: IcsExport.defaultPeriodTimes,
        entries: <IcsEntry>[
          IcsEntry(
            name: '操作系统',
            teacher: '王教授',
            location: '弘毅楼 A201',
            day: 1,
            startPeriod: 3,
            endPeriod: 4,
            weeks: const <int>[1, 2],
            weeksText: '1-2周',
          ),
        ],
        exams: const <ExamEntry>[],
        mode: GlanceSnapshot.modeLive,
        schoolLabel: '青岛科技大学',
        termId: '2026-2027-1',
      );

  const sampleGrabPayload = GrabLiveActivityPayload(
    schoolLabel: '青岛科技大学',
    isDemo: false,
    running: true,
    modeLabel: '满员捡漏',
    targetCourseName: '深度学习与大模型系统',
    targetSectionName: '大模型系统实验班',
    attemptCount: 3,
    activeCount: 1,
    outcomeCode: 'NO_CAPACITY',
    outcomeLabel: '暂无余量',
    nextAttemptEpochSec: 1788742810.0,
    summary: '第 3 次尝试 · 暂无余量，等待下一拍',
  );

  group('LiveActivityBridge models & channel contract', () {
    test('exposes exact MethodChannel name and serializes models accurately', () {
      expect(LiveActivityBridge.channelName, equals('courselens/live_activity'));
      expect(
        LiveActivityBridge.defaultChannel.name,
        equals('courselens/live_activity'),
      );

      final status = LiveActivityStatus.fromMap(<Object?, Object?>{
        'supported': true,
        'activitiesEnabled': true,
        'courseActivityActive': true,
        'grabActivityActive': false,
      });
      expect(status.supported, isTrue);
      expect(status.activitiesEnabled, isTrue);
      expect(status.courseActivityActive, isTrue);
      expect(status.grabActivityActive, isFalse);
      expect(status.hasAnyActive, isTrue);
      expect(status.copyWith(courseActivityActive: false).hasAnyActive, isFalse);
      expect(LiveActivityStatus.fromMap(status.toMap()), equals(status));
      expect(status.hashCode, equals(LiveActivityStatus.fromMap(status.toMap()).hashCode));

      final courseResult = CourseLiveActivityResult.fromMap(<Object?, Object?>{
        'active': true,
        'phase': 'upcoming',
        'courseName': '操作系统',
        'reason': '',
      });
      expect(courseResult.active, isTrue);
      expect(courseResult.phase, equals('upcoming'));
      expect(courseResult.courseName, equals('操作系统'));
      expect(
        CourseLiveActivityResult.fromMap(courseResult.toMap()),
        equals(courseResult),
      );

      final grabMap = sampleGrabPayload.toChannelMap();
      expect(
        grabMap.keys.toSet(),
        equals(const <String>{
          'schoolLabel',
          'isDemo',
          'running',
          'modeLabel',
          'targetCourseName',
          'targetSectionName',
          'attemptCount',
          'activeCount',
          'outcomeCode',
          'outcomeLabel',
          'nextAttemptEpochSec',
          'summary',
        }),
      );
      expect(grabMap['schoolLabel'], equals('青岛科技大学'));
      expect(grabMap['modeLabel'], equals('满员捡漏'));
      expect(grabMap['attemptCount'], equals(3));
      expect(grabMap['nextAttemptEpochSec'], equals(1788742810.0));
      for (final forbidden in const <String>[
        'studentId',
        'username',
        'password',
        'cookies',
        'apiKey',
      ]) {
        expect(grabMap.containsKey(forbidden), isFalse);
      }
    });

    test('Web and stub bridge files contain zero dart:io imports', () {
      for (final path in const <String>[
        'lib/data/glance/live_activity_bridge.dart',
        'lib/data/glance/live_activity_bridge_web.dart',
        'lib/data/glance/live_activity_bridge_stub.dart',
      ]) {
        final content = File(path).readAsStringSync();
        expect(
          content.contains('dart:io'),
          isFalse,
          reason: '$path must not import dart:io for Web Wasm/JS compatibility',
        );
      }
    });
  });

  group('LiveActivityBridge (iOS MethodChannel & non-iOS no-op)', () {
    test('iOS bridge invokes all 6 MethodChannel operations and parses both Map and bool grab responses', () async {
      const channel = MethodChannel('courselens/live_activity_test');
      final recordedCalls = <MethodCall>[];
      var grabReturnsMap = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        recordedCalls.add(call);
        return switch (call.method) {
          'getStatus' => <String, Object>{
              'supported': true,
              'activitiesEnabled': true,
              'courseActivityActive': true,
              'grabActivityActive': false,
            },
          'startOrUpdateCourseActivity' => <String, Object>{
              'active': true,
              'phase': 'upcoming',
              'courseName': '操作系统',
              'reason': '',
            },
          'endCourseActivity' => true,
          'startOrUpdateGrabActivity' =>
            grabReturnsMap ? <String, Object>{'active': true} : true,
          'endGrabActivity' => true,
          'endAllActivities' => true,
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final bridge = createPlatformLiveActivityBridge(
        channel: channel,
        isIosOverride: () => true,
      );
      expect(bridge.isSupported, isTrue);

      final status = await bridge.getStatus();
      expect(status.supported, isTrue);
      expect(status.activitiesEnabled, isTrue);
      expect(status.courseActivityActive, isTrue);
      expect(status.grabActivityActive, isFalse);

      final snapshot = buildSampleSnapshot();
      final courseRes = await bridge.startOrUpdateCourseActivity(snapshot);
      expect(courseRes.active, isTrue);
      expect(courseRes.phase, equals('upcoming'));
      expect(courseRes.courseName, equals('操作系统'));

      expect(await bridge.endCourseActivity(), isTrue);

      // Swift returns {"active": Bool}
      expect(await bridge.startOrUpdateGrabActivity(sampleGrabPayload), isTrue);
      // Also accepts raw bool response
      grabReturnsMap = false;
      expect(await bridge.startOrUpdateGrabActivity(sampleGrabPayload), isTrue);

      expect(
        await bridge.endGrabActivity(
          finalSummary: '已成功抢入 深度学习与大模型系统',
          outcomeCode: 'SUCCEEDED',
          outcomeLabel: '已抢入',
          keepBriefly: true,
        ),
        isTrue,
      );
      expect(await bridge.endAllActivities(), isTrue);

      expect(
        recordedCalls.map((c) => c.method).toList(),
        equals(const <String>[
          'getStatus',
          'startOrUpdateCourseActivity',
          'endCourseActivity',
          'startOrUpdateGrabActivity',
          'startOrUpdateGrabActivity',
          'endGrabActivity',
          'endAllActivities',
        ]),
      );

      final courseArgs =
          Map<String, Object?>.from(recordedCalls[1].arguments as Map);
      expect(courseArgs.keys.toSet(), equals(const <String>{'snapshotJson'}));
      final decodedSnapMap =
          jsonDecode(courseArgs['snapshotJson'] as String) as Map<String, dynamic>;
      expect(decodedSnapMap['schemaVersion'], equals(1));
      expect(decodedSnapMap.containsKey('studentId'), isFalse);
      expect(
        GlanceSnapshot.fromJsonString(courseArgs['snapshotJson'] as String),
        equals(snapshot),
      );

      final grabArgs =
          Map<String, Object?>.from(recordedCalls[3].arguments as Map);
      expect(grabArgs, equals(sampleGrabPayload.toChannelMap()));

      final endGrabArgs =
          Map<String, Object?>.from(recordedCalls[5].arguments as Map);
      expect(
        endGrabArgs,
        equals(const <String, Object?>{
          'finalSummary': '已成功抢入 深度学习与大模型系统',
          'outcomeCode': 'SUCCEEDED',
          'outcomeLabel': '已抢入',
          'keepBriefly': true,
        }),
      );
    });

    test('iOS bridge swallows MissingPluginException and PlatformException safely', () async {
      const missingChannel = MethodChannel('courselens/live_activity_missing');
      final missingBridge = createPlatformLiveActivityBridge(
        channel: missingChannel,
        isIosOverride: () => true,
      );
      expect(await missingBridge.getStatus(), equals(LiveActivityStatus.unsupported));
      expect(
        (await missingBridge.startOrUpdateCourseActivity(buildSampleSnapshot()))
            .active,
        isFalse,
      );
      expect(await missingBridge.endCourseActivity(), isFalse);
      expect(
        await missingBridge.startOrUpdateGrabActivity(sampleGrabPayload),
        isFalse,
      );
      expect(await missingBridge.endGrabActivity(keepBriefly: true), isFalse);
      expect(await missingBridge.endAllActivities(), isFalse);

      const errChannel = MethodChannel('courselens/live_activity_err');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(errChannel, (MethodCall _) async {
        throw PlatformException(code: 'activities_disabled', message: 'disabled');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(errChannel, null));

      final errBridge = createPlatformLiveActivityBridge(
        channel: errChannel,
        isIosOverride: () => true,
      );
      expect(await errBridge.getStatus(), equals(LiveActivityStatus.unsupported));
      final errCourse =
          await errBridge.startOrUpdateCourseActivity(buildSampleSnapshot());
      expect(errCourse.active, isFalse);
      expect(errCourse.reason, equals('activities_disabled'));
      expect(await errBridge.endCourseActivity(), isFalse);
      expect(
        await errBridge.startOrUpdateGrabActivity(sampleGrabPayload),
        isFalse,
      );
      expect(await errBridge.endGrabActivity(), isFalse);
      expect(await errBridge.endAllActivities(), isFalse);
    });

    test('non-iOS bridge and default FLUTTER_TEST bridge are safe no-ops', () async {
      const channel = MethodChannel('courselens/live_activity_noop');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final bridge = createPlatformLiveActivityBridge(
        channel: channel,
        isIosOverride: () => false,
      );
      expect(bridge.isSupported, isFalse);
      expect(await bridge.getStatus(), equals(LiveActivityStatus.unsupported));
      expect(
        await bridge.startOrUpdateCourseActivity(buildSampleSnapshot()),
        equals(CourseLiveActivityResult.unsupported),
      );
      expect(await bridge.endCourseActivity(), isFalse);
      expect(
        await bridge.startOrUpdateGrabActivity(sampleGrabPayload),
        isFalse,
      );
      expect(await bridge.endGrabActivity(), isFalse);
      expect(await bridge.endAllActivities(), isFalse);
      expect(calls, isEmpty);

      final defaultBridge = createPlatformLiveActivityBridge();
      expect(defaultBridge.isSupported, isFalse);
      expect(
        await defaultBridge.getStatus(),
        equals(LiveActivityStatus.unsupported),
      );
    });
  });
}
