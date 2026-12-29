import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/apple/apple_schedule_screen.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/grab/grab_screen.dart';
import 'package:courselens/ui/schedule/schedule_settings_sheet.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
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

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'iOS 前台亮屏轮询';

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

class _FakeLiveActivityBridge implements LiveActivityBridge {
  _FakeLiveActivityBridge({
    this.supported = true,
    LiveActivityStatus? initialStatus,
    this.onBeforeEndAll,
    this.endAllDelay,
  }) : status = initialStatus ??
            LiveActivityStatus(
              supported: supported,
              activitiesEnabled: supported,
              courseActivityActive: false,
              grabActivityActive: false,
            );

  final bool supported;
  LiveActivityStatus status;
  CourseLiveActivityResult? nextCourseResult;
  final void Function()? onBeforeEndAll;
  final Duration? endAllDelay;

  int getStatusCount = 0;
  int endCourseCount = 0;
  int endAllCount = 0;
  final List<String> eventLog = <String>[];
  final List<GlanceSnapshot> courseSnapshots = <GlanceSnapshot>[];
  final List<GrabLiveActivityPayload> grabPayloads = <GrabLiveActivityPayload>[];
  final List<
      ({
        String? finalSummary,
        String? outcomeCode,
        String? outcomeLabel,
        bool keepBriefly,
      })> endGrabCalls = <({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly,
  })>[];

  @override
  bool get isSupported => supported;

  @override
  Future<LiveActivityStatus> getStatus() async {
    getStatusCount++;
    eventLog.add('getStatus');
    return status;
  }

  @override
  Future<CourseLiveActivityResult> startOrUpdateCourseActivity(
    GlanceSnapshot snapshot,
  ) async {
    eventLog.add('startOrUpdateCourse:start');
    courseSnapshots.add(snapshot);
    final result = nextCourseResult ??
        const CourseLiveActivityResult(
          active: true,
          phase: 'upcoming',
          courseName: '编译原理与实践',
          reason: '',
        );
    status = status.copyWith(
      courseActivityActive: result.active,
      activitiesEnabled: result.reason == 'activities_disabled'
          ? false
          : (result.active ? true : status.activitiesEnabled),
    );
    eventLog.add('startOrUpdateCourse:done');
    return result;
  }

  @override
  Future<bool> endCourseActivity() async {
    endCourseCount++;
    eventLog.add('endCourse');
    status = status.copyWith(courseActivityActive: false);
    return true;
  }

  @override
  Future<bool> startOrUpdateGrabActivity(
    GrabLiveActivityPayload payload,
  ) async {
    eventLog.add('startOrUpdateGrab');
    grabPayloads.add(payload);
    final active = status.activitiesEnabled;
    status = status.copyWith(grabActivityActive: active);
    return active;
  }

  @override
  Future<bool> endGrabActivity({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly = false,
  }) async {
    eventLog.add('endGrab:$keepBriefly');
    endGrabCalls.add((
      finalSummary: finalSummary,
      outcomeCode: outcomeCode,
      outcomeLabel: outcomeLabel,
      keepBriefly: keepBriefly,
    ));
    status = status.copyWith(grabActivityActive: false);
    return true;
  }

  @override
  Future<bool> endAllActivities() async {
    eventLog.add('endAll:start');
    onBeforeEndAll?.call();
    if (endAllDelay != null) {
      await Future<void>.delayed(endAllDelay!);
    }
    endAllCount++;
    status = status.copyWith(
      courseActivityActive: false,
      grabActivityActive: false,
    );
    eventLog.add('endAll:done');
    return true;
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

  Future<AppController> buildController({
    required LiveActivityBridge liveActivityBridge,
    Map<String, Object> initialPrefs = const <String, Object>{},
    SecureStore? secureStore,
    bool resetPrefs = true,
    http.Client? workerHttpClient,
    DateTime? now,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) async {
    if (resetPrefs) {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cl.onboarding_completed': true,
        ...initialPrefs,
      });
    }
    final prefs = PreferencesStore(await SharedPreferences.getInstance());
    final controller = AppController(
      preferences: prefs,
      secureStore: secureStore ?? InMemorySecureStore(),
      notifications: _NoopNotificationService(),
      residency: _NoopResidencyService(),
      liveActivityBridge: liveActivityBridge,
      assetBundle: inMemoryBundle,
      workerHttpClient: workerHttpClient,
      nowProvider: () => now ?? DateTime.utc(2025, 9, 1, 1, 0),
      grabCourseEnabled: grabCourseEnabled,
    );
    await controller.bootstrap();
    return controller;
  }

  group('AppController Live Activity lifecycle & privacy redline', () {
    test('refreshes status on bootstrap, persists preferences, auto-syncs course activity, and respects activitiesEnabled', () async {
      final fake = _FakeLiveActivityBridge();
      final controller = await buildController(liveActivityBridge: fake);
      addTearDown(controller.dispose);

      expect(controller.supportsLiveActivities, isTrue);
      expect(fake.getStatusCount, equals(1));
      expect(controller.autoStartCourseLiveActivity, isFalse);
      expect(controller.grabLiveActivityEnabled, isTrue);
      expect(fake.courseSnapshots, isEmpty);

      // Manual toggle starts & updates status
      final started = await controller.toggleCourseLiveActivity();
      expect(started.active, isTrue);
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);
      expect(fake.courseSnapshots, hasLength(1));

      // Snapshot mutation auto-updates active course activity
      await controller.upsertCustomCourse(
        const CustomCourseItem(
          id: 'la-custom-1',
          name: '灵动岛测试研讨',
          teacher: '陈老师',
          location: '弘毅楼 202',
          day: 1,
          startPeriod: 5,
          endPeriod: 6,
          weeksText: '1-18周',
        ),
      );
      expect(fake.courseSnapshots, hasLength(2));
      expect(
        fake.courseSnapshots.last.days
            .expand((d) => d.classes)
            .any((c) => c.name == '灵动岛测试研讨'),
        isTrue,
      );

      // Toggle off ends course activity
      final ended = await controller.toggleCourseLiveActivity();
      expect(ended.active, isFalse);
      expect(fake.endCourseCount, equals(1));
      expect(controller.liveActivityStatus.courseActivityActive, isFalse);

      // Enabling autoStart persists and triggers automatic course activity on snapshot update
      await controller.setAutoStartCourseLiveActivity(true);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('cl.ios_auto_course_live_activity'), isTrue);
      expect(controller.autoStartCourseLiveActivity, isTrue);

      await controller.removeCustomCourse('la-custom-1');
      expect(fake.courseSnapshots, hasLength(3));
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);

      // When system disables Live Activities, background snapshot sync skips auto-start cleanly
      fake.status = fake.status.copyWith(
        activitiesEnabled: false,
        courseActivityActive: false,
      );
      await controller.refreshLiveActivityStatus();
      final beforeDisabledSync = fake.courseSnapshots.length;
      await controller.saveScheduleSettings(
        start: SemesterStart(2026, 8, 31),
        weeks: 18,
        periods: IcsExport.defaultPeriodTimes,
      );
      expect(fake.courseSnapshots.length, equals(beforeDisabledSync));
    });

    test('hides Live Activities when OS reports unsupported (e.g. iOS 15)', () async {
      final ios15Bridge = _FakeLiveActivityBridge(
        supported: true,
        initialStatus: LiveActivityStatus.unsupported,
      );
      final controller = await buildController(liveActivityBridge: ios15Bridge);
      addTearDown(controller.dispose);

      expect(ios15Bridge.getStatusCount, equals(1));
      expect(controller.supportsLiveActivities, isFalse);
    });

    test('drives Grab Live Activity across start, step, pause, completion, queue clear, and opt-out switch', () async {
      final fake = _FakeLiveActivityBridge();
      final controller = await buildController(
        liveActivityBridge: fake,
        grabCourseEnabled: true,
      );
      addTearDown(controller.dispose);

      final aiOffer = controller.courseOffers.firstWhere((o) => o.id == 'AI402');
      final sections = await controller.loadSectionsForCourse('AI402');
      await controller.enqueueGrab(
        offer: aiOffer,
        section: sections.first,
        mode: GrabMode.SCAVENGE,
      );

      // 1. Start loop -> pushes initial + 1st step (NO_CAPACITY with future cooldown)
      await controller.startGrabLoop();
      expect(fake.grabPayloads.length, greaterThanOrEqualTo(2));
      final afterFirstStep = fake.grabPayloads.last;
      expect(afterFirstStep.modeLabel, equals('满员捡漏'));
      expect(afterFirstStep.targetCourseName, equals('深度学习与大模型系统'));
      expect(afterFirstStep.targetSectionName, equals('大模型系统实验班'));
      expect(afterFirstStep.attemptCount, equals(1));
      expect(afterFirstStep.activeCount, equals(1));
      expect(afterFirstStep.outcomeCode, equals('NO_CAPACITY'));
      expect(afterFirstStep.outcomeLabel, equals('暂无余量'));
      expect(afterFirstStep.nextAttemptEpochSec, isNotNull);
      expect(controller.liveActivityStatus.grabActivityActive, isTrue);

      // 2. Pause -> ends with keepBriefly: true
      controller.stopGrabLoop();
      await pumpEventQueue();
      expect(fake.endGrabCalls, hasLength(1));
      expect(fake.endGrabCalls.last.keepBriefly, isTrue);
      expect(controller.liveActivityStatus.grabActivityActive, isFalse);

      // 3. Step to completion (SUCCEEDED after cooldown) -> ends with keepBriefly: true & SUCCEEDED
      final futureEpoch = (afterFirstStep.nextAttemptEpochSec!.toInt()) + 2;
      await controller.stepGrabOnce(nowEpochSeconds: futureEpoch);
      expect(fake.endGrabCalls, hasLength(2));
      expect(fake.endGrabCalls.last.keepBriefly, isTrue);
      expect(fake.endGrabCalls.last.outcomeCode, equals('SUCCEEDED'));
      expect(fake.endGrabCalls.last.outcomeLabel, equals('已抢入'));

      // 4. Clear queue -> ends with keepBriefly: false
      await controller.clearGrabQueue();
      expect(fake.endGrabCalls, hasLength(3));
      expect(fake.endGrabCalls.last.keepBriefly, isFalse);

      // 5. Disable grabLiveActivityEnabled -> persists cl.ios_grab_live_activity=false & stops pushing
      await controller.setGrabLiveActivityEnabled(false);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('cl.ios_grab_live_activity'), isFalse);
      final payloadsBeforeDisabledGrab = fake.grabPayloads.length;
      await controller.enqueueGrab(
        offer: aiOffer,
        section: sections.first,
        mode: GrabMode.IMMEDIATE,
      );
      await controller.stepGrabOnce(nowEpochSeconds: futureEpoch + 30);
      expect(fake.grabPayloads.length, equals(payloadsBeforeDisabledGrab));
    });

    test('PRIVACY REDLINE: signOut, clearAllLocalData, and account switch immediately invoke endAllActivities and clear active flags', () async {
      final fake = _FakeLiveActivityBridge();
      final workerClient = MockClient((req) async {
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
              'name': '隐私红线同学',
              'studentId': '2024000001',
            },
          });
        }
        if (p == '/v1/proxy') {
          final body = jsonDecode(req.body) as Map<String, Object?>;
          final targetUrl = body['url'] as String? ?? '';
          return _proxyJsonPayload(targetUrl, const <String, Object?>{
            'kbList': <Object?>[],
            'sjkList': <Object?>[],
          });
        }
        return _jsonUtf8(<String, Object?>{'ok': true});
      });

      final controller = await buildController(
        liveActivityBridge: fake,
        workerHttpClient: workerClient,
        initialPrefs: const <String, Object>{
          'cl.ios_auto_course_live_activity': true,
        },
      );
      addTearDown(controller.dispose);

      // Auto-started during bootstrap because autoStartCourseLiveActivity == true
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);

      // 1. Account switch triggers _resetAcademicSessionState -> endAllActivities
      final endAllBeforeLogin = fake.endAllCount;
      final ok = await controller.loginWithWorkerApiKey(
        workerUrl: 'https://courselens-la.example.workers.dev',
        apiKey: 'clwk_secret_live_activity_test',
      );
      expect(ok, isTrue, reason: controller.lastError);
      await pumpEventQueue();
      expect(fake.endAllCount, greaterThan(endAllBeforeLogin));

      // 2. Sign-out immediately ends all activities AND leaves course/grab inactive even with autoStart=true
      await controller.startOrUpdateCourseLiveActivity();
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);
      final endAllBeforeSignOut = fake.endAllCount;
      await controller.signOutCurrentAccount();
      expect(fake.endAllCount, greaterThan(endAllBeforeSignOut));
      expect(controller.liveActivityStatus.courseActivityActive, isFalse);
      expect(controller.liveActivityStatus.grabActivityActive, isFalse);

      // 3. clearAllLocalData immediately ends all activities and resets active flags + preferences
      await controller.startOrUpdateCourseLiveActivity();
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);
      final endAllBeforeClear = fake.endAllCount;
      await controller.clearAllLocalData();
      expect(fake.endAllCount, greaterThan(endAllBeforeClear));
      expect(controller.liveActivityStatus.courseActivityActive, isFalse);
      expect(controller.liveActivityStatus.grabActivityActive, isFalse);
      expect(controller.autoStartCourseLiveActivity, isFalse);
      expect(controller.grabLiveActivityEnabled, isTrue);
    });

    test('cold-start bootstrap preserves active Course Live Activity (demo & offline cached) and ends all only when falling back from live to demo', () async {
      // 1. Demo cold start with already-active Course Live Activity & autoStart=false
      final demoFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: true,
          grabActivityActive: false,
        ),
      );
      final demoController = await buildController(
        liveActivityBridge: demoFake,
        initialPrefs: const <String, Object>{
          'cl.demo_mode': true,
          'cl.ios_auto_course_live_activity': false,
        },
      );
      addTearDown(demoController.dispose);

      expect(demoFake.endAllCount, equals(0));
      expect(demoFake.endCourseCount, equals(0));
      expect(demoFake.endGrabCalls, isEmpty);
      expect(demoController.liveActivityStatus.courseActivityActive, isTrue);
      expect(demoFake.courseSnapshots, hasLength(1));
      expect(demoFake.courseSnapshots.single.mode, equals(GlanceSnapshot.modeDemo));

      // 2. Offline cached profile cold start preserves active Course Live Activity in-place
      const profile = AccountProfile(
        schoolId: 'qust',
        schoolName: '青岛科技大学',
        accountKey: '2024000001',
        academicBaseUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
        systemId: 'ZF',
      );
      const customCourse = CustomCourseItem(
        id: 'offline-custom-1',
        name: '编译原理研讨课',
        teacher: '李老师',
        location: '弘毅楼 C102',
        day: 1,
        startPeriod: 3,
        endPeriod: 4,
        weeksText: '1-18周',
      );
      SharedPreferences.setMockInitialValues(const <String, Object>{
        'cl.onboarding_completed': true,
      });
      final offlineSeedPrefs =
          PreferencesStore(await SharedPreferences.getInstance());
      await offlineSeedPrefs.saveAccounts(const <AccountProfile>[profile]);
      await offlineSeedPrefs.setActiveCompositeId(profile.compositeId);
      await offlineSeedPrefs.saveCustomCourses(
        profile.compositeId,
        const <CustomCourseItem>[customCourse],
      );
      await offlineSeedPrefs.setDemoMode(false);
      await offlineSeedPrefs.setAutoStartCourseLiveActivity(false);
      final offlineFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: true,
          grabActivityActive: false,
        ),
      );
      final offlineController = await buildController(
        liveActivityBridge: offlineFake,
        resetPrefs: false,
      );
      addTearDown(offlineController.dispose);

      expect(offlineController.isDemoMode, isFalse);
      expect(offlineController.isOfflineReadOnly, isTrue);
      expect(offlineFake.endAllCount, equals(0));
      expect(offlineFake.endCourseCount, equals(0));
      expect(offlineFake.endGrabCalls, isEmpty);
      expect(offlineController.liveActivityStatus.courseActivityActive, isTrue);
      expect(offlineFake.courseSnapshots, hasLength(1));
      expect(offlineFake.courseSnapshots.single.mode, equals(GlanceSnapshot.modeLive));
      expect(offlineFake.courseSnapshots.single.schoolLabel, equals('青岛科技大学'));

      // 3. Real-account mode falling back to demo mode on bootstrap MUST end all activities
      final fallbackFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: true,
          grabActivityActive: true,
        ),
      );
      final fallbackController = await buildController(
        liveActivityBridge: fallbackFake,
        initialPrefs: const <String, Object>{
          'cl.demo_mode': false,
          'cl.ios_auto_course_live_activity': false,
        },
      );
      addTearDown(fallbackController.dispose);

      expect(fallbackController.isDemoMode, isTrue);
      expect(fallbackFake.endAllCount, equals(1));
      expect(fallbackFake.courseSnapshots, isEmpty);
      expect(fallbackController.liveActivityStatus.courseActivityActive, isFalse);
      expect(fallbackController.liveActivityStatus.grabActivityActive, isFalse);

      // 4. Cold-start live session restore (_tryRestoreLiveSession -> _activateAuthenticatedLiveClient)
      //    preserves active Course Live Activity and updates it in-place without calling endAllActivities
      final sharedSecureStore = InMemorySecureStore();
      final workerClient = MockClient((req) async {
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
              'name': '冷启动恢复同学',
              'studentId': '2024000001',
            },
          });
        }
        if (p == '/v1/proxy') {
          final body = jsonDecode(req.body) as Map<String, Object?>;
          final targetUrl = body['url'] as String? ?? '';
          return _proxyJsonPayload(targetUrl, const <String, Object?>{
            'kbList': <Object?>[],
            'sjkList': <Object?>[],
          });
        }
        return _jsonUtf8(<String, Object?>{'ok': true});
      });
      final initialLiveFake = _FakeLiveActivityBridge();
      final firstSession = await buildController(
        liveActivityBridge: initialLiveFake,
        secureStore: sharedSecureStore,
        workerHttpClient: workerClient,
      );
      final ok = await firstSession.loginWithWorkerApiKey(
        workerUrl: 'https://courselens-restore.example.workers.dev',
        apiKey: 'clwk_secret_restore_test',
      );
      expect(ok, isTrue, reason: firstSession.lastError);
      firstSession.dispose();

      final restoredLiveFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: true,
          grabActivityActive: false,
        ),
      );
      final restoredController = await buildController(
        liveActivityBridge: restoredLiveFake,
        secureStore: sharedSecureStore,
        resetPrefs: false,
        workerHttpClient: workerClient,
      );
      addTearDown(restoredController.dispose);

      expect(restoredController.isDemoMode, isFalse);
      expect(restoredController.isWorkerSessionActive, isTrue);
      expect(restoredLiveFake.endAllCount, equals(0));
      expect(restoredLiveFake.endCourseCount, equals(0));
      expect(restoredLiveFake.endGrabCalls, isEmpty);
      expect(restoredController.liveActivityStatus.courseActivityActive, isTrue);
      expect(restoredLiveFake.courseSnapshots, isNotEmpty);
      expect(
        restoredLiveFake.courseSnapshots.last.mode,
        equals(GlanceSnapshot.modeLive),
      );
    });

    test('cold-start bootstrap ends only orphaned grabActivityActive without killing preserved Course Live Activity', () async {
      // Orphaned grab alongside an active Course Live Activity
      final bothFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: true,
          grabActivityActive: true,
        ),
      );
      final bothController = await buildController(
        liveActivityBridge: bothFake,
        initialPrefs: const <String, Object>{
          'cl.demo_mode': true,
          'cl.ios_auto_course_live_activity': false,
        },
      );
      addTearDown(bothController.dispose);

      expect(bothFake.endAllCount, equals(0));
      expect(bothFake.endCourseCount, equals(0));
      expect(bothFake.endGrabCalls, hasLength(1));
      expect(bothFake.endGrabCalls.single.keepBriefly, isFalse);
      expect(bothController.liveActivityStatus.grabActivityActive, isFalse);
      expect(bothController.liveActivityStatus.courseActivityActive, isTrue);
      expect(bothFake.courseSnapshots, hasLength(1));
      expect(
        bothFake.eventLog.indexOf('endGrab:false'),
        lessThan(bothFake.eventLog.indexOf('startOrUpdateCourse:start')),
      );

      // Orphaned grab alone (no course activity active)
      final grabOnlyFake = _FakeLiveActivityBridge(
        initialStatus: const LiveActivityStatus(
          supported: true,
          activitiesEnabled: true,
          courseActivityActive: false,
          grabActivityActive: true,
        ),
      );
      final grabOnlyController = await buildController(
        liveActivityBridge: grabOnlyFake,
        initialPrefs: const <String, Object>{
          'cl.demo_mode': true,
          'cl.ios_auto_course_live_activity': false,
        },
      );
      addTearDown(grabOnlyController.dispose);

      expect(grabOnlyFake.endAllCount, equals(0));
      expect(grabOnlyFake.endCourseCount, equals(0));
      expect(grabOnlyFake.endGrabCalls, hasLength(1));
      expect(grabOnlyFake.endGrabCalls.single.keepBriefly, isFalse);
      expect(grabOnlyController.liveActivityStatus.grabActivityActive, isFalse);
      expect(grabOnlyController.liveActivityStatus.courseActivityActive, isFalse);
      expect(grabOnlyFake.courseSnapshots, isEmpty);
    });

    test('serializes delayed endAllActivities before startOrUpdateCourseActivity on account switch and stops grab loop at top of signOutCurrentAccount', () async {
      late AppController controller;
      bool? grabRunningWhenEndAllCalled;

      final fake = _FakeLiveActivityBridge(
        endAllDelay: const Duration(milliseconds: 25),
        onBeforeEndAll: () {
          grabRunningWhenEndAllCalled = controller.isGrabLoopRunning;
        },
      );
      final workerClient = MockClient((req) async {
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
              'name': '串行测试同学',
              'studentId': '2024000001',
            },
          });
        }
        if (p == '/v1/proxy') {
          final body = jsonDecode(req.body) as Map<String, Object?>;
          final targetUrl = body['url'] as String? ?? '';
          return _proxyJsonPayload(targetUrl, const <String, Object?>{
            'kbList': <Object?>[],
            'sjkList': <Object?>[],
          });
        }
        return _jsonUtf8(<String, Object?>{'ok': true});
      });

      controller = await buildController(
        liveActivityBridge: fake,
        workerHttpClient: workerClient,
        initialPrefs: const <String, Object>{
          'cl.ios_auto_course_live_activity': true,
        },
        grabCourseEnabled: true,
      );
      addTearDown(controller.dispose);

      // Runtime account switch: delayed endAllActivities MUST finish strictly before startOrUpdateCourseActivity
      fake.eventLog.clear();
      final loggedIn = await controller.loginWithWorkerApiKey(
        workerUrl: 'https://courselens-serial.example.workers.dev',
        apiKey: 'clwk_secret_serial_test',
      );
      expect(loggedIn, isTrue, reason: controller.lastError);
      final endAllDoneIdx = fake.eventLog.indexOf('endAll:done');
      final startCourseIdx = fake.eventLog.indexOf('startOrUpdateCourse:start');
      expect(endAllDoneIdx, greaterThanOrEqualTo(0));
      expect(startCourseIdx, greaterThan(endAllDoneIdx));
      expect(controller.liveActivityStatus.courseActivityActive, isTrue);

      // Runtime mode switch to demo ends all activities
      final endAllBeforeDemoSwitch = fake.endAllCount;
      await controller.startDemoMode();
      expect(fake.endAllCount, greaterThan(endAllBeforeDemoSwitch));

      // Active grab loop must be stopped BEFORE signOutCurrentAccount awaits endAllActivities
      final aiOffer = controller.courseOffers.firstWhere((o) => o.id == 'AI402');
      final sections = await controller.loadSectionsForCourse('AI402');
      await controller.enqueueGrab(
        offer: aiOffer,
        section: sections.first,
        mode: GrabMode.SCAVENGE,
      );
      await controller.startGrabLoop();
      expect(controller.isGrabLoopRunning, isTrue);

      grabRunningWhenEndAllCalled = null;
      await controller.signOutCurrentAccount();
      expect(grabRunningWhenEndAllCalled, isFalse);
      expect(controller.isGrabLoopRunning, isFalse);
      expect(controller.liveActivityStatus.courseActivityActive, isFalse);
      expect(controller.liveActivityStatus.grabActivityActive, isFalse);
    });

    test('treats both unsupported and unsupported_os (even with phase empty) as unsupported iOS < 16.2', () async {
      // Legacy/mismatched payload: phase='empty', reason='unsupported_os'
      final legacyFake = _FakeLiveActivityBridge()
        ..nextCourseResult = const CourseLiveActivityResult(
          active: false,
          phase: 'empty',
          reason: 'unsupported_os',
        );
      final legacyController = await buildController(
        liveActivityBridge: legacyFake,
      );
      addTearDown(legacyController.dispose);

      await legacyController.startOrUpdateCourseLiveActivity();
      expect(legacyController.liveActivityStatus.supported, isFalse);
      expect(legacyController.liveActivityStatus.activitiesEnabled, isFalse);
      expect(legacyController.supportsLiveActivities, isFalse);
      expect(legacyController.statusMessage, contains('iOS 16.2'));
      expect(legacyController.statusMessage, isNot(contains('今日已无剩余课程')));

      // Canonical payload: phase='unsupported', reason='unsupported'
      final canonicalFake = _FakeLiveActivityBridge()
        ..nextCourseResult = CourseLiveActivityResult.unsupported;
      final canonicalController = await buildController(
        liveActivityBridge: canonicalFake,
      );
      addTearDown(canonicalController.dispose);

      await canonicalController.startOrUpdateCourseLiveActivity();
      expect(canonicalController.liveActivityStatus.supported, isFalse);
      expect(canonicalController.liveActivityStatus.activitiesEnabled, isFalse);
      expect(canonicalController.supportsLiveActivities, isFalse);
      expect(canonicalController.statusMessage, contains('iOS 16.2'));
      expect(canonicalController.statusMessage, isNot(contains('今日已无剩余课程')));
    });
  });

  group('UI: Settings, Schedule & Grab Live Activity controls', () {
    testWidgets('SettingsScreen hides Live Activity card on non-iOS and renders full controls + Shortcuts guide on iOS', (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(430, 1200);

      // 1. Non-iOS: completely hidden
      final nonIosController = await buildController(
        liveActivityBridge: _FakeLiveActivityBridge(supported: false),
      );
      addTearDown(nonIosController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: nonIosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-live-activity-card')), findsNothing);
      expect(find.text('灵动岛与快捷指令（iOS）'), findsNothing);

      // 2. iOS: full card with status pill, toggle button, 2 switches, and collapsible Shortcuts guide
      final iosFake = _FakeLiveActivityBridge();
      final iosController = await buildController(
        liveActivityBridge: iosFake,
        grabCourseEnabled: true,
      );
      addTearDown(iosController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: iosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const Key('settings-live-activity-card'));
      await tester.scrollUntilVisible(
        card,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(find.text('灵动岛与快捷指令（iOS）'), findsOneWidget);
      expect(find.text('待命'), findsOneWidget);
      expect(find.text('开启今日课表灵动岛'), findsOneWidget);

      // Tap start button -> transitions to 运行中 & 结束课表灵动岛
      final actionBtn = find.byKey(const Key('settings-course-live-activity-btn'));
      await tester.ensureVisible(actionBtn);
      await tester.tap(actionBtn);
      await tester.pumpAndSettle();
      expect(find.text('运行中'), findsOneWidget);
      expect(find.text('结束课表灵动岛'), findsOneWidget);

      // Tap end button -> back to 待命
      await tester.tap(actionBtn);
      await tester.pumpAndSettle();
      expect(find.text('待命'), findsOneWidget);
      expect(find.text('开启今日课表灵动岛'), findsOneWidget);

      // Simulate no remaining classes today -> SnackBar feedback
      iosFake.nextCourseResult = const CourseLiveActivityResult(
        active: false,
        phase: 'finished',
        courseName: '',
        reason: 'no_classes_today',
      );
      await tester.tap(actionBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('今日已无剩余课程'), findsWidgets);

      // Toggle auto-start switch
      final autoSwitchRow =
          find.byKey(const Key('settings-auto-course-live-activity-switch'));
      await tester.ensureVisible(autoSwitchRow);
      await tester.tap(
        find.descendant(of: autoSwitchRow, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(iosController.autoStartCourseLiveActivity, isTrue);

      // Toggle grab progress switch
      final grabSwitchRow =
          find.byKey(const Key('settings-grab-live-activity-switch'));
      await tester.ensureVisible(grabSwitchRow);
      await tester.tap(
        find.descendant(of: grabSwitchRow, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(iosController.grabLiveActivityEnabled, isFalse);

      // Expand Shortcuts guide
      final guideToggle =
          find.byKey(const Key('settings-shortcuts-guide-toggle'));
      await tester.ensureVisible(guideToggle);
      await tester.tap(guideToggle);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-shortcuts-guide-body')),
        findsOneWidget,
      );
      expect(find.textContaining('启动今日课表灵动岛'), findsOneWidget);
      expect(find.textContaining('下一节 ▸'), findsOneWidget);

      // Verify 系统未授权 pill when activitiesEnabled == false
      iosFake.status = iosFake.status.copyWith(activitiesEnabled: false);
      await iosController.refreshLiveActivityStatus();
      await tester.pumpAndSettle();
      expect(find.text('系统未授权'), findsOneWidget);
    });

    testWidgets('ScheduleSettingsSheet and schedule screens show quick Live Activity toggle only on iOS', (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 900);

      final iosFake = _FakeLiveActivityBridge();
      final iosController = await buildController(liveActivityBridge: iosFake);
      addTearDown(iosController.dispose);

      // 1. ScheduleSettingsSheet quick toggle
      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: iosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: ScheduleSettingsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('schedule-sheet-live-activity-row')),
        findsOneWidget,
      );
      expect(find.text('课表灵动岛'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('schedule-sheet-live-activity-switch')),
      );
      await tester.pumpAndSettle();
      expect(iosController.liveActivityStatus.courseActivityActive, isTrue);

      // 2. AppleScheduleScreen & ScheduleScreen toolbar quick toggle
      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: iosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: AppleScheduleScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('apple-schedule-live-activity-toggle')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('apple-schedule-live-activity-toggle')),
      );
      await tester.pumpAndSettle();
      expect(iosController.liveActivityStatus.courseActivityActive, isFalse);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: iosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(reducedEffects: true),
            home: const Scaffold(body: AppleScheduleScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('apple-schedule-live-activity-toggle')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('apple-schedule-live-activity-toggle')),
      );
      await tester.pumpAndSettle();
      expect(iosController.liveActivityStatus.courseActivityActive, isTrue);

      // 3. Non-iOS hides ScheduleSettingsSheet row
      final nonIosController = await buildController(
        liveActivityBridge: _FakeLiveActivityBridge(supported: false),
      );
      addTearDown(nonIosController.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: nonIosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: ScheduleSettingsSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('schedule-sheet-live-activity-row')),
        findsNothing,
      );
    });

    testWidgets('GrabScreen shows compact Live Activity toggle/status pill in residency card only on iOS', (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(430, 900);

      // Non-iOS: hidden
      final nonIosController = await buildController(
        liveActivityBridge: _FakeLiveActivityBridge(supported: false),
      );
      addTearDown(nonIosController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: nonIosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const GrabScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('grab-live-activity-strip')), findsNothing);

      // iOS: visible with status pill and toggle switch
      final iosFake = _FakeLiveActivityBridge();
      final iosController = await buildController(
        liveActivityBridge: iosFake,
        grabCourseEnabled: true,
      );
      addTearDown(iosController.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: iosController,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const GrabScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('grab-live-activity-strip')), findsOneWidget);
      expect(find.text('抢课灵动岛实时进度'), findsOneWidget);
      expect(find.text('已启用'), findsOneWidget);

      await tester.tap(find.byKey(const Key('grab-live-activity-switch')));
      await tester.pumpAndSettle();
      expect(iosController.grabLiveActivityEnabled, isFalse);
      expect(find.text('已关闭'), findsOneWidget);
    });
  });
}
