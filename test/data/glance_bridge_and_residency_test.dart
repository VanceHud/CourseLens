import 'dart:convert';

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

  GlanceSnapshot buildSampleSnapshot({
    int classCount = 2,
    bool grabRunning = false,
    int grabActiveCount = 0,
    String grabSummary = '',
    bool includeExam = true,
    bool includeTomorrow = false,
    String coursePrefix = '课程',
    String roomPrefix = '一教',
  }) {
    final entries = <IcsEntry>[
      for (var i = 0; i < classCount; i++)
        IcsEntry(
          name: '$coursePrefix${i + 1}',
          teacher: '教师${i + 1}',
          location: '$roomPrefix ${101 + i}',
          day: 1,
          startPeriod: (i % 10) + 1,
          endPeriod: (i % 10) + 1,
          weeks: const <int>[1, 2],
          weeksText: '1-2周',
        ),
      if (includeTomorrow)
        IcsEntry(
          name: '明日概率论',
          teacher: '李老师',
          location: '二教 204',
          day: 2,
          startPeriod: 1,
          endPeriod: 2,
          weeks: const <int>[1, 2],
          weeksText: '1-2周',
        ),
    ];
    final exams = includeExam
        ? const <ExamEntry>[
            ExamEntry(
              name: '数据结构期末',
              examName: '期末考试',
              termId: '2026-2027-1',
              time: '2026-09-10 09:00-11:00',
              examDate: '2026-09-10',
              startTime: '09:00',
              endTime: '11:00',
              campus: '崂山校区',
              location: '弘毅楼 C301',
              seat: '18',
            ),
          ]
        : const <ExamEntry>[];

    return GlanceSnapshotBuilder.build(
      nowEpochSec: monday0900,
      semesterStart: SemesterStart(2026, 8, 31),
      totalWeeks: 20,
      periodTimes: IcsExport.defaultPeriodTimes,
      entries: entries,
      exams: exams,
      mode: GlanceSnapshot.modeLive,
      schoolLabel: '青岛科技大学',
      termId: '2026-2027-1',
      grabStatus: GlanceGrabStatus(
        running: grabRunning,
        activeCount: grabActiveCount,
        summary: grabSummary,
      ),
    );
  }

  group('GlanceBridge (macOS MethodChannel & non-macOS no-op)', () {
    test('macOS bridge invokes MethodChannel lifecycle and dispatches Swift->Dart callbacks', () async {
      const channel = MethodChannel('courselens/macos_menubar_test');
      final recordedCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        recordedCalls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });

      final bridge = createPlatformGlanceBridge(
        channel: channel,
        isMacOsOverride: () => true,
      );
      expect(bridge.isSupported, isTrue);
      expect(bridge.ownsMacOsMenuBar, isTrue);

      final openedTabs = <String>[];
      var refreshCount = 0;
      final toggledValues = <bool>[];
      var quitCount = 0;

      await bridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
        onOpenWindow: openedTabs.add,
        onRefreshRequested: () async => refreshCount++,
        onToggleShowLiveTitle: (enabled) async => toggledValues.add(enabled),
        onQuitRequested: () async => quitCount++,
      );

      final snapshot = buildSampleSnapshot();
      await bridge.updateSnapshot(
        snapshot,
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await bridge.setPreferences(
        showLiveTitle: false,
        isDark: true,
        liquidGlassEnabled: false,
      );
      await bridge.clearSnapshot();

      expect(
        recordedCalls.map((c) => c.method).toList(),
        equals(const <String>[
          'initialize',
          'updateSnapshot',
          'setPreferences',
          'clearSnapshot',
        ]),
      );

      final initArgs =
          Map<String, Object?>.from(recordedCalls[0].arguments as Map);
      expect(initArgs['showLiveTitle'], isTrue);
      expect(initArgs['isDark'], isFalse);
      expect(initArgs['liquidGlassEnabled'], isTrue);

      final updateArgs =
          Map<String, Object?>.from(recordedCalls[1].arguments as Map);
      final decodedJson = updateArgs['snapshotJson'] as String;
      final decodedMap = jsonDecode(decodedJson) as Map<String, dynamic>;
      expect(decodedMap['schemaVersion'], equals(1));
      expect(decodedMap['mode'], equals('live'));
      expect(decodedMap.containsKey('studentId'), isFalse);
      expect(decodedMap.containsKey('password'), isFalse);
      final parsedBack = GlanceSnapshot.fromJsonString(decodedJson);
      expect(parsedBack, equals(snapshot));

      final prefArgs =
          Map<String, Object?>.from(recordedCalls[2].arguments as Map);
      expect(prefArgs['showLiveTitle'], isFalse);
      expect(prefArgs['isDark'], isTrue);
      expect(prefArgs['liquidGlassEnabled'], isFalse);

      // Simulate Swift -> Dart callbacks
      const codec = StandardMethodCodec();
      Future<void> simulateNative(String method, [Object? args]) async {
        final encoded = codec.encodeMethodCall(MethodCall(method, args));
        await messenger.handlePlatformMessage(
          channel.name,
          encoded,
          (ByteData? _) {},
        );
      }

      await simulateNative('onOpenWindow', <String, Object>{'tab': 'exams'});
      await simulateNative('onOpenWindow', <String, Object>{});
      await simulateNative('onRefreshRequested');
      await simulateNative(
        'onToggleShowLiveTitle',
        <String, Object>{'enabled': false},
      );
      await simulateNative('onQuitRequested');

      expect(openedTabs, equals(const <String>['exams', 'schedule']));
      expect(refreshCount, equals(1));
      expect(toggledValues, equals(const <bool>[false]));
      expect(quitCount, equals(1));

      await bridge.dispose();
      expect(recordedCalls.last.method, equals('dispose'));
    });

    test('macOS bridge swallows MissingPluginException and PlatformException cleanly', () async {
      const missingChannel = MethodChannel('courselens/macos_menubar_missing');
      final missingBridge = createPlatformGlanceBridge(
        channel: missingChannel,
        isMacOsOverride: () => true,
      );
      await missingBridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await missingBridge.updateSnapshot(
        buildSampleSnapshot(),
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await missingBridge.setPreferences(
        showLiveTitle: false,
        isDark: true,
        liquidGlassEnabled: false,
      );
      await missingBridge.clearSnapshot();
      await missingBridge.dispose();

      const errorChannel = MethodChannel('courselens/macos_menubar_err');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(errorChannel, (MethodCall _) async {
        throw PlatformException(code: 'ERR', message: 'native error');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(errorChannel, null));

      final errorBridge = createPlatformGlanceBridge(
        channel: errorChannel,
        isMacOsOverride: () => true,
      );
      await errorBridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await errorBridge.clearSnapshot();
      await errorBridge.dispose();
    });

    test('non-macOS bridge is a safe no-op and does not own macOS menu bar', () async {
      const channel = MethodChannel('courselens/macos_menubar_noop');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final bridge = createPlatformGlanceBridge(
        channel: channel,
        isMacOsOverride: () => false,
      );
      expect(bridge.isSupported, isFalse);
      expect(bridge.ownsMacOsMenuBar, isFalse);

      await bridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await bridge.updateSnapshot(
        buildSampleSnapshot(),
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await bridge.clearSnapshot();
      await bridge.dispose();

      expect(calls, isEmpty);

      // Default bridge under FLUTTER_TEST stays safely disabled so FakeAsync widget tests never deadlock
      final defaultTestBridge = createPlatformGlanceBridge();
      expect(defaultTestBridge.isSupported, isFalse);
      expect(defaultTestBridge.ownsMacOsMenuBar, isFalse);
      await defaultTestBridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await defaultTestBridge.dispose();
    });
  });

  group('GlanceBridge.parseDeepLinkTab', () {
    test('parses all valid tabs, normalizes casing, and tolerates trailing slash or extra query params', () {
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=schedule'),
        equals('schedule'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=exams'),
        equals('exams'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=grab'),
        equals('grab'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=settings'),
        equals('settings'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=courses'),
        equals('courses'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=ai'),
        equals('ai'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('  COURSELENS://OPEN/?tab=EXAMS&src=widget  '),
        equals('exams'),
      );
    });

    test('falls back to schedule for missing, empty, or unknown tab on courselens://open', () {
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open'),
        equals('schedule'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open/'),
        equals('schedule'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab='),
        equals('schedule'),
      );
      expect(
        GlanceBridge.parseDeepLinkTab('courselens://open?tab=unknown_tab'),
        equals('schedule'),
      );
    });

    test('rejects null, empty, arbitrary non-courselens schemes, unknown hosts, and unexpected paths', () {
      for (final invalid in const <String?>[
        null,
        '',
        '   ',
        'https://courselens.app/open?tab=exams',
        'http://open?tab=schedule',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'otherapp://open?tab=exams',
        'courselens://',
        'courselens://evil?tab=settings',
        'courselens://open/extra?tab=exams',
        'http://[::1',
      ]) {
        expect(
          GlanceBridge.parseDeepLinkTab(invalid),
          isNull,
          reason: 'Expected null for unrecognized deep link: $invalid',
        );
      }
    });
  });

  group('GlanceBridge (mobile iOS/Android MethodChannel & deep links)', () {
    test('exposes expected MethodChannel names for macOS and mobile', () {
      expect(
        GlanceBridge.macOsMenuBarChannel.name,
        equals('courselens/macos_menubar'),
      );
      expect(
        GlanceBridge.mobileGlanceChannel.name,
        equals('courselens/glance'),
      );
    });

    test('mobile bridge uses courselens/glance channel, resolves cold-start getInitialDeepLink, pushes snapshots, and routes warm onDeepLink', () async {
      const macChannel = MethodChannel('courselens/macos_menubar_unused_mobile');
      const mobileChannel = MethodChannel('courselens/glance_mobile_test');
      final macCalls = <MethodCall>[];
      final mobileCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      messenger.setMockMethodCallHandler(macChannel, (MethodCall call) async {
        macCalls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(mobileChannel, (MethodCall call) async {
        mobileCalls.add(call);
        if (call.method == 'getInitialDeepLink') {
          return 'courselens://open?tab=exams';
        }
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(macChannel, null);
        messenger.setMockMethodCallHandler(mobileChannel, null);
      });

      final bridge = createPlatformGlanceBridge(
        channel: macChannel,
        mobileChannel: mobileChannel,
        isMobileOverride: () => true,
      );
      expect(bridge.isSupported, isTrue);
      expect(bridge.ownsMacOsMenuBar, isFalse);

      final openedTabs = <String>[];
      await bridge.initialize(
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: true,
        onOpenWindow: openedTabs.add,
      );

      // Cold-start initial deep link dispatched immediately on initialize()
      expect(openedTabs, equals(const <String>['exams']));

      final snapshot = buildSampleSnapshot();
      await bridge.updateSnapshot(
        snapshot,
        showLiveTitle: true,
        isDark: true,
        liquidGlassEnabled: false,
      );
      // setPreferences is macOS-only and must not emit an unimplemented mobile call
      await bridge.setPreferences(
        showLiveTitle: false,
        isDark: false,
        liquidGlassEnabled: true,
      );
      await bridge.clearSnapshot();

      expect(macCalls, isEmpty);
      expect(
        mobileCalls.map((c) => c.method).toList(),
        equals(const <String>[
          'getInitialDeepLink',
          'updateSnapshot',
          'clearSnapshot',
        ]),
      );

      final updateArgs =
          Map<String, Object?>.from(mobileCalls[1].arguments as Map);
      expect(
        updateArgs.keys.toSet(),
        equals(const <String>{'snapshotJson', 'isDark'}),
      );
      expect(updateArgs['isDark'], isTrue);
      final decodedJson = updateArgs['snapshotJson'] as String;
      final decodedMap = jsonDecode(decodedJson) as Map<String, dynamic>;
      expect(decodedMap['schemaVersion'], equals(1));
      expect(decodedMap['mode'], equals('live'));
      expect(decodedMap.containsKey('studentId'), isFalse);
      expect(decodedMap.containsKey('password'), isFalse);
      expect(GlanceSnapshot.fromJsonString(decodedJson), equals(snapshot));
      expect(mobileCalls[2].arguments, isNull);

      // Simulate warm-start Native -> Dart onDeepLink callbacks
      const codec = StandardMethodCodec();
      Future<Object?> simulateMobile(String method, [Object? args]) async {
        Object? reply;
        final encoded = codec.encodeMethodCall(MethodCall(method, args));
        await messenger.handlePlatformMessage(
          mobileChannel.name,
          encoded,
          (ByteData? data) {
            if (data != null) {
              reply = codec.decodeEnvelope(data);
            }
          },
        );
        return reply;
      }

      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://open?tab=courses'},
        ),
        isTrue,
      );
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://open?tab=ai'},
        ),
        isTrue,
      );
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://open?tab=grab'},
        ),
        isTrue,
      );
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://open?tab=settings'},
        ),
        isTrue,
      );
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://open?tab=unknown'},
        ),
        isTrue,
      );
      // Arbitrary non-courselens URLs must be rejected
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'https://evil.example/open?tab=settings'},
        ),
        isFalse,
      );
      expect(
        await simulateMobile(
          'onDeepLink',
          <String, Object>{'url': 'courselens://evil?tab=settings'},
        ),
        isFalse,
      );

      expect(
        openedTabs,
        equals(const <String>[
          'exams',
          'courses',
          'ai',
          'grab',
          'settings',
          'schedule',
        ]),
      );

      await bridge.dispose();
      // Mobile dispose does not invoke unimplemented native dispose method
      expect(mobileCalls.map((c) => c.method).toList(), hasLength(3));
      // Post-dispose calls are safe no-ops
      await bridge.updateSnapshot(
        snapshot,
        showLiveTitle: true,
        isDark: false,
        liquidGlassEnabled: false,
      );
      await bridge.clearSnapshot();
      expect(mobileCalls, hasLength(3));
    });

    test('mobile bridge ignores empty/invalid initial deep link and swallows MissingPluginException/PlatformException', () async {
      const invalidInitChannel =
          MethodChannel('courselens/glance_mobile_invalid_init');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        invalidInitChannel,
        (MethodCall call) async {
          if (call.method == 'getInitialDeepLink') {
            return 'https://evil.example/open?tab=settings';
          }
          return null;
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(invalidInitChannel, null),
      );

      final opened = <String>[];
      final invalidBridge = createPlatformGlanceBridge(
        mobileChannel: invalidInitChannel,
        isMobileOverride: () => true,
      );
      await invalidBridge.initialize(
        showLiveTitle: false,
        isDark: false,
        liquidGlassEnabled: false,
        onOpenWindow: opened.add,
      );
      expect(opened, isEmpty);
      await invalidBridge.dispose();

      // MissingPluginException
      const missingChannel = MethodChannel('courselens/glance_mobile_missing');
      final missingBridge = createPlatformGlanceBridge(
        mobileChannel: missingChannel,
        isMobileOverride: () => true,
      );
      await missingBridge.initialize(
        showLiveTitle: false,
        isDark: false,
        liquidGlassEnabled: false,
        onOpenWindow: opened.add,
      );
      await missingBridge.updateSnapshot(
        buildSampleSnapshot(),
        showLiveTitle: false,
        isDark: true,
        liquidGlassEnabled: false,
      );
      await missingBridge.clearSnapshot();
      await missingBridge.dispose();
      expect(opened, isEmpty);

      // PlatformException
      const errChannel = MethodChannel('courselens/glance_mobile_err');
      messenger.setMockMethodCallHandler(errChannel, (MethodCall _) async {
        throw PlatformException(code: 'ERR', message: 'mobile widget failure');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(errChannel, null));

      final errBridge = createPlatformGlanceBridge(
        mobileChannel: errChannel,
        isMobileOverride: () => true,
      );
      await errBridge.initialize(
        showLiveTitle: false,
        isDark: false,
        liquidGlassEnabled: false,
        onOpenWindow: opened.add,
      );
      await errBridge.updateSnapshot(
        buildSampleSnapshot(),
        showLiveTitle: false,
        isDark: false,
        liquidGlassEnabled: false,
      );
      await errBridge.clearSnapshot();
      expect(await errBridge.getDiagnostics(), isNull);
      await errBridge.dispose();
      expect(opened, isEmpty);
    });

    test('mobile bridge parses getDiagnostics payload and returns null on macOS or non-Map reply', () async {
      const mobileDiagChannel =
          MethodChannel('courselens/glance_mobile_diag_test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Object? nextReply = <String, Object?>{
        'storageChannel': 'keychain',
        'appGroupId': '',
        'accessibleAppGroups': <String>[],
        'keychainAccessGroup': 'TEAM123456.dev.courselens.courselens.glance',
        'hasSnapshot': true,
        'widgetExtensionFound': true,
        'hasEmbeddedProvisioningProfile': true,
      };
      messenger.setMockMethodCallHandler(
        mobileDiagChannel,
        (MethodCall call) async {
          if (call.method == 'getDiagnostics') {
            return nextReply;
          }
          return null;
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(mobileDiagChannel, null),
      );

      final mobileBridge = createPlatformGlanceBridge(
        mobileChannel: mobileDiagChannel,
        isMobileOverride: () => true,
      );
      final keychainDiag = await mobileBridge.getDiagnostics();
      expect(keychainDiag, isNotNull);
      expect(keychainDiag!.storageChannel, equals('keychain'));
      expect(
        keychainDiag.keychainAccessGroup,
        equals('TEAM123456.dev.courselens.courselens.glance'),
      );
      expect(keychainDiag.hasSnapshot, isTrue);
      expect(keychainDiag.hasCrossProcessChannel, isTrue);
      expect(keychainDiag.isSyncedForWidgets, isTrue);
      expect(keychainDiag.widgetExtensionFound, isTrue);

      nextReply = <String, Object?>{
        'storageChannel': 'app_group',
        'appGroupId': 'group.com.custom.cert',
        'accessibleAppGroups': <String>['group.com.custom.cert'],
        'keychainAccessGroup': '',
        'hasSnapshot': true,
        'widgetExtensionFound': true,
        'hasEmbeddedProvisioningProfile': true,
      };
      final appGroupDiag = await mobileBridge.getDiagnostics();
      expect(appGroupDiag, isNotNull);
      expect(appGroupDiag!.storageChannel, equals('app_group'));
      expect(appGroupDiag.appGroupId, equals('group.com.custom.cert'));
      expect(
        appGroupDiag.accessibleAppGroups,
        equals(const <String>['group.com.custom.cert']),
      );
      expect(appGroupDiag.hasCrossProcessChannel, isTrue);
      expect(appGroupDiag.isSyncedForWidgets, isTrue);

      nextReply = <String, Object?>{
        'storageChannel': 'local_only',
        'hasSnapshot': true,
        'widgetExtensionFound': true,
      };
      final localOnlyDiag = await mobileBridge.getDiagnostics();
      expect(localOnlyDiag, isNotNull);
      expect(localOnlyDiag!.hasCrossProcessChannel, isFalse);
      expect(localOnlyDiag.isSyncedForWidgets, isFalse);

      nextReply = true; // non-Map reply degrades safely to null
      expect(await mobileBridge.getDiagnostics(), isNull);
      await mobileBridge.dispose();
      // Post-dispose returns null
      nextReply = <String, Object?>{'storageChannel': 'app_group'};
      expect(await mobileBridge.getDiagnostics(), isNull);

      // macOS bridge returns null without touching mobile channel
      final macBridge = createPlatformGlanceBridge(
        mobileChannel: mobileDiagChannel,
        isMacOsOverride: () => true,
      );
      expect(await macBridge.getDiagnostics(), isNull);
      await macBridge.dispose();
    });
  });

  group('buildWindowsTrayPresentation', () {
    test('builds idle/grab presentation for null and empty snapshots', () {
      final idle = buildWindowsTrayPresentation(
        snapshot: null,
        nowEpochSec: monday0900,
      );
      expect(idle.tooltip, contains('CourseLens'));
      expect(idle.items.any((i) => i.key == 'open_grab'), isTrue);
      expect(idle.items.any((i) => i.key == 'show_window'), isTrue);
      expect(idle.items.any((i) => i.key == 'quit_app'), isTrue);

      final emptyGrab = buildWindowsTrayPresentation(
        snapshot: GlanceSnapshot.empty(
          generatedAtEpochSec: monday0900,
          grabStatus: const GlanceGrabStatus(
            running: true,
            activeCount: 2,
            summary: '轮询 2 门志愿',
          ),
        ),
        nowEpochSec: monday0900,
      );
      expect(emptyGrab.tooltip, contains('抢课运行中'));
      expect(emptyGrab.tooltip, contains('轮询 2 门志愿'));
    });

    test('renders ongoing class, nearest exam, grab prefix, and dynamic menu keys', () {
      final snap = buildSampleSnapshot(
        classCount: 2,
        grabRunning: true,
        grabActiveCount: 3,
        grabSummary: '监控 3 门志愿',
      );
      // 08:20 Asia/Shanghai is inside period 1 (08:00-08:45)
      final at0820 = CivilDate.epochSecondsAt(
        2026,
        9,
        7,
        8,
        20,
        utcOffsetSeconds: GlanceSnapshot.defaultUtcOffsetSeconds,
      );
      final pres = buildWindowsTrayPresentation(
        snapshot: snap,
        nowEpochSec: at0820,
      );

      expect(pres.tooltip, startsWith('⚡ 抢课(3) · 上课中：课程1 @ 一教 101（剩25分）'));
      expect(pres.tooltip, contains('考试：数据结构期末（3天后）'));
      expect(pres.tooltip.length, lessThanOrEqualTo(120));

      expect(pres.items.first.disabled, isTrue);
      expect(pres.items.first.label, contains('第 2 周'));
      expect(pres.items.first.label, contains('上课中：课程1'));

      final class0 = pres.items.firstWhere((e) => e.key == 'open_schedule_0');
      expect(class0.label, startsWith('▶ 08:00 课程1'));
      expect(class0.label, contains('（上课中）'));
      expect(pres.items.any((e) => e.key == 'open_schedule_1'), isTrue);

      final examItem = pres.items.firstWhere((e) => e.key == 'open_exams');
      expect(examItem.label, contains('数据结构期末'));
      expect(examItem.label, contains('3天后'));

      final grabItem = pres.items.firstWhere((e) => e.key == 'open_grab');
      expect(grabItem.label, contains('⚡ 抢课运行中：监控 3 门志愿'));
    });

    test('renders upcoming, finished, and empty-today with tomorrow preview', () {
      final snap = buildSampleSnapshot(classCount: 2, includeExam: false);

      // 07:30 -> upcoming period 1
      final at0730 = CivilDate.epochSecondsAt(
        2026,
        9,
        7,
        7,
        30,
        utcOffsetSeconds: GlanceSnapshot.defaultUtcOffsetSeconds,
      );
      final upcoming = buildWindowsTrayPresentation(
        snapshot: snap,
        nowEpochSec: at0730,
      );
      expect(upcoming.tooltip, contains('下节：08:00 课程1'));
      expect(upcoming.items.any((e) => e.key == 'open_exams'), isFalse);

      // 23:00 -> finished
      final at2300 = CivilDate.epochSecondsAt(
        2026,
        9,
        7,
        23,
        0,
        utcOffsetSeconds: GlanceSnapshot.defaultUtcOffsetSeconds,
      );
      final finished = buildWindowsTrayPresentation(
        snapshot: snap,
        nowEpochSec: at2300,
      );
      expect(finished.tooltip, contains('今日 2 节课已结束'));
      final doneClass =
          finished.items.firstWhere((e) => e.key == 'open_schedule_0');
      expect(doneClass.label, startsWith('✓ '));

      // Empty today with tomorrow classes
      final tomorrowOnly = buildSampleSnapshot(
        classCount: 0,
        includeTomorrow: true,
        includeExam: false,
      );
      final emptyToday = buildWindowsTrayPresentation(
        snapshot: tomorrowOnly,
        nowEpochSec: at0730,
      );
      expect(emptyToday.tooltip, contains('今日无课'));
      final tmrItem =
          emptyToday.items.firstWhere((e) => e.key == 'open_schedule_tomorrow');
      expect(tmrItem.label, contains('明日预告：共 1 节课'));
    });

    test('caps visible today classes at 8 with overflow link and truncates long tooltips <= 120 chars', () {
      final busySnap = buildSampleSnapshot(
        classCount: 10,
        coursePrefix: '超长名称的高级分布式计算与机器学习专题研讨课',
        roomPrefix: '青岛科技大学崂山校区弘毅楼多媒体智慧教室',
      );
      final at0820 = CivilDate.epochSecondsAt(
        2026,
        9,
        7,
        8,
        20,
        utcOffsetSeconds: GlanceSnapshot.defaultUtcOffsetSeconds,
      );
      final pres = buildWindowsTrayPresentation(
        snapshot: busySnap,
        nowEpochSec: at0820,
      );

      expect(pres.tooltip.length, lessThanOrEqualTo(120));
      final classKeys = pres.items
          .map((e) => e.key)
          .whereType<String>()
          .where((k) => k.startsWith('open_schedule_') && k != 'open_schedule_more')
          .toList();
      expect(classKeys, hasLength(8));
      final more = pres.items.firstWhere((e) => e.key == 'open_schedule_more');
      expect(more.label, contains('全部 10 节课'));
    });
  });
}
