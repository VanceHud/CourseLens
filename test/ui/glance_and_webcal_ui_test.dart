import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/apple/apple_schedule_screen.dart';
import 'package:courselens/ui/core/theme.dart';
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

class _RecordingGlanceBridge implements GlanceBridge {
  _RecordingGlanceBridge({
    this.macOs = true,
    this.mobile = false,
    this.clearDelay = Duration.zero,
    this.diagnostics,
  });

  final bool macOs;
  final bool mobile;
  final Duration clearDelay;
  GlanceDiagnostics? diagnostics;
  bool initialized = false;
  int clearCount = 0;
  int disposeCount = 0;
  int diagnosticsCount = 0;
  final List<String> eventLog = <String>[];
  final List<GlanceSnapshot> pushedSnapshots = <GlanceSnapshot>[];
  final List<({bool showLiveTitle, bool isDark, bool liquidGlassEnabled})>
      prefUpdates =
      <({bool showLiveTitle, bool isDark, bool liquidGlassEnabled})>[];

  void Function(String tab)? onOpenWindow;
  Future<void> Function()? onRefreshRequested;
  Future<void> Function(bool enabled)? onToggleShowLiveTitle;
  Future<void> Function()? onQuitRequested;

  @override
  bool get isSupported => macOs || mobile;

  @override
  bool get ownsMacOsMenuBar => macOs;

  @override
  Future<void> initialize({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
    void Function(String tab)? onOpenWindow,
    Future<void> Function()? onRefreshRequested,
    Future<void> Function(bool enabled)? onToggleShowLiveTitle,
    Future<void> Function()? onQuitRequested,
  }) async {
    initialized = true;
    this.onOpenWindow = onOpenWindow;
    this.onRefreshRequested = onRefreshRequested;
    this.onToggleShowLiveTitle = onToggleShowLiveTitle;
    this.onQuitRequested = onQuitRequested;
    prefUpdates.add((
      showLiveTitle: showLiveTitle,
      isDark: isDark,
      liquidGlassEnabled: liquidGlassEnabled,
    ));
  }

  @override
  Future<void> updateSnapshot(
    GlanceSnapshot snapshot, {
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {
    eventLog.add('push:start:${snapshot.mode}');
    pushedSnapshots.add(snapshot);
    eventLog.add('push:end:${snapshot.mode}');
  }

  @override
  Future<void> setPreferences({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {
    prefUpdates.add((
      showLiveTitle: showLiveTitle,
      isDark: isDark,
      liquidGlassEnabled: liquidGlassEnabled,
    ));
  }

  @override
  Future<void> clearSnapshot() async {
    eventLog.add('clear:start');
    if (clearDelay > Duration.zero) {
      await Future<void>.delayed(clearDelay);
    }
    clearCount++;
    eventLog.add('clear:end');
  }

  @override
  Future<GlanceDiagnostics?> getDiagnostics() async {
    diagnosticsCount++;
    return diagnostics;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
  }
}

class _RecordingResidencyService implements ResidencyService {
  _RecordingResidencyService({
    this.desktopTray = true,
  });

  final bool desktopTray;
  bool? initializedUseNativeMenuBar;
  void Function(String tab)? onOpenTabRequested;
  int showWindowCount = 0;
  int quitAppCount = 0;
  int clearSnapshotCount = 0;
  final List<GlanceSnapshot> snapshots = <GlanceSnapshot>[];

  @override
  String get capabilityDescription => '测试桌面常驻服务';

  @override
  bool get supportsDesktopTray => desktopTray;

  @override
  bool get supportsLaunchAtStartup => desktopTray;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {
    initializedUseNativeMenuBar = useNativeMenuBar;
    this.onOpenTabRequested = onOpenTabRequested;
  }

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
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {
    snapshots.add(snapshot);
  }

  @override
  Future<void> clearGlanceSnapshot() async {
    clearSnapshotCount++;
  }

  @override
  Future<void> showWindow() async {
    showWindowCount++;
  }

  @override
  Future<void> quitApp() async {
    quitAppCount++;
  }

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

  const workerUrl = 'https://courselens-cal.example.workers.dev';
  const apiKey = 'clwk_master_api_key_9f2a';
  const rotatedToken = 'cal_readonly_secret_tok_77cc';

  MockClient createCalendarWorkerClient({
    required List<String> recordedRequests,
    required List<Map<String, Object?>> uploadedSnapshots,
    bool initiallyEnabled = false,
  }) {
    var calEnabled = initiallyEnabled;
    var hasToken = initiallyEnabled;
    var hasSnapshot = false;
    var classCount = 0;
    var examCount = 0;
    String? snapshotUpdatedAt;

    return MockClient((req) async {
      recordedRequests.add('${req.method} ${req.url.path}');
      if (req.headers['authorization'] != 'Bearer $apiKey') {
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
            'department': '信息科学技术学院',
            'className': '计科241',
          },
        });
      }
      if (p == '/v1/proxy' && req.method == 'POST') {
        final body = jsonDecode(req.body) as Map<String, Object?>;
        final targetUrl = body['url'] as String? ?? '';
        if (targetUrl.contains('xskbcx')) {
          return _proxyJsonPayload(targetUrl, const <String, Object?>{
            'kbList': <Map<String, Object?>>[
              <String, Object?>{
                'kcmc': '操作系统',
                'xm': '王教授',
                'cdmc': '弘毅楼 A201',
                'xqj': '1',
                'jcs': '1-2',
                'zcd': '1-16周',
              },
            ],
            'sjkList': <Object?>[],
          });
        }
        return _proxyJsonPayload(targetUrl, const <String, Object?>{
          'items': <Map<String, Object?>>[
            <String, Object?>{
              'kcmc': '操作系统',
              'kssj': '2026-12-22(09:00-11:00)',
              'cdmc': '弘毅楼 B102',
              'zwh': '09',
              'ksmc': '期末考试',
            },
          ],
        });
      }
      if (p == '/v1/tasks') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'lazyKeepaliveActive': true,
          'grabRunning': false,
          'activeTaskCount': 0,
          'tasks': const <Object?>[],
        });
      }
      if (p == '/v1/grab') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'running': false,
          'taskCount': 0,
          'tasks': const <Object?>[],
          'logs': const <Object?>[],
        });
      }
      if (p == '/v1/webhook') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'webhook': const <String, Object?>{
            'configured': false,
            'enabled': false,
          },
        });
      }
      if (p == '/v1/monitor') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'grades': const <String, Object?>{'enabled': false},
          'exams': const <String, Object?>{'enabled': false},
        });
      }
      if (p == '/v1/cache') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'enabled': true,
          'stats': const <String, Object?>{'entryCount': 0},
          'categories': const <Object?>[],
        });
      }
      if (p == '/v1/calendar/config' && req.method == 'GET') {
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'enabled': calEnabled,
          'hasToken': hasToken,
          'tokenHint': hasToken ? '••••77cc' : '',
          'hasSnapshot': hasSnapshot,
          'snapshotUpdatedAt': snapshotUpdatedAt,
          'classCount': classCount,
          'examCount': examCount,
          'mergedMonitorExamCount': 0,
          'calendarName': 'CourseLens 课表',
          'termId': '2026-2027-1',
          'etag': hasSnapshot ? '"etag-1"' : '',
        });
      }
      if (p == '/v1/calendar/token/rotate' && req.method == 'POST') {
        calEnabled = true;
        hasToken = true;
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'enabled': true,
          'token': rotatedToken,
          'tokenHint': '••••77cc',
          'feedPath': '/cal/$rotatedToken/all.ics',
          'urls': const <String, String>{
            'all': '$workerUrl/cal/$rotatedToken/all.ics',
            'classes': '$workerUrl/cal/$rotatedToken/classes.ics',
            'exams': '$workerUrl/cal/$rotatedToken/exams.ics',
          },
          'webcalUrls': const <String, String>{
            'all': 'webcal://courselens-cal.example.workers.dev/cal/$rotatedToken/all.ics',
            'classes':
                'webcal://courselens-cal.example.workers.dev/cal/$rotatedToken/classes.ics',
            'exams':
                'webcal://courselens-cal.example.workers.dev/cal/$rotatedToken/exams.ics',
          },
        });
      }
      if (p == '/v1/calendar/snapshot' && req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, Object?>;
        uploadedSnapshots.add(body);
        hasSnapshot = true;
        classCount = (body['entries'] as List<Object?>? ?? const <Object?>[]).length;
        examCount = (body['exams'] as List<Object?>? ?? const <Object?>[]).length;
        snapshotUpdatedAt = '2026-09-07T08:30:00Z';
        return _jsonUtf8(<String, Object?>{
          'ok': true,
          'classCount': classCount,
          'examCount': examCount,
          'mergedMonitorExamCount': 1,
          'updatedAt': snapshotUpdatedAt,
          'etag': '"etag-${uploadedSnapshots.length}"',
        });
      }
      if (p == '/v1/calendar' && req.method == 'DELETE') {
        calEnabled = false;
        hasToken = false;
        hasSnapshot = false;
        classCount = 0;
        examCount = 0;
        snapshotUpdatedAt = null;
        return _jsonUtf8(<String, Object?>{'ok': true, 'cleared': true});
      }
      return http.Response('Not Found: $p', 404);
    });
  }

  group('AppController GlanceBridge, Residency & WebCAL integration', () {
    test('wires macOS native menu bar (useNativeMenuBar=true), snapshot updates, callbacks, and clears on signOut/clearAll', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final sp = await SharedPreferences.getInstance();
      final prefs = PreferencesStore(sp);
      final glance = _RecordingGlanceBridge(macOs: true);
      final residency = _RecordingResidencyService();

      final controller = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: residency,
        glanceBridge: glance,
        assetBundle: inMemoryBundle,
        nowProvider: () => DateTime.utc(2025, 9, 1, 1, 0),
        grabCourseEnabled: true,
      );
      addTearDown(controller.dispose);
      await controller.bootstrap();

      // macOS double-icon prevention: ResidencyService told native MenuBar owns icon
      expect(residency.initializedUseNativeMenuBar, isTrue);
      expect(glance.initialized, isTrue);
      expect(glance.pushedSnapshots, isNotEmpty);
      expect(residency.snapshots, isNotEmpty);
      expect(glance.pushedSnapshots.last.mode, equals(GlanceSnapshot.modeDemo));
      expect(controller.showMenuBarLiveTitle, isTrue);

      // Adding a custom course rebuilds & pushes updated GlanceSnapshot
      final countBeforeCustom = glance.pushedSnapshots.length;
      await controller.upsertCustomCourse(
        const CustomCourseItem(
          id: 'custom-1',
          name: '自习研讨',
          teacher: '自修',
          location: '图书馆 302',
          day: 1,
          startPeriod: 3,
          endPeriod: 4,
          weeksText: '1-3周',
        ),
      );
      expect(glance.pushedSnapshots.length, greaterThan(countBeforeCustom));
      expect(
        glance.pushedSnapshots.last.days
            .expand((d) => d.classes)
            .any((c) => c.name == '自习研讨' && c.isCustom),
        isTrue,
      );

      // Theme & menu bar preference updates push setPreferences and persist showMenuBarLiveTitle
      final prefCountBefore = glance.prefUpdates.length;
      await controller.updateThemeMode(ThemeMode.dark);
      await controller.updateShowMenuBarLiveTitle(false);
      expect(controller.showMenuBarLiveTitle, isFalse);
      expect(sp.getBool('cl.show_menubar_live_title'), isFalse);
      expect(glance.prefUpdates.length, greaterThanOrEqualTo(prefCountBefore + 2));
      expect(glance.prefUpdates.last.showLiveTitle, isFalse);
      expect(glance.prefUpdates.last.isDark, isTrue);

      // Swift -> Dart callbacks route tabs, show window, refresh, toggle, and quit
      glance.onOpenWindow?.call('exams');
      await pumpEventQueue();
      expect(residency.showWindowCount, equals(1));
      expect(controller.selectedTabIndex, equals(CourseLensTabs.academic));
      expect(controller.academicHubTabIndex, equals(1));

      glance.onOpenWindow?.call('grab');
      await pumpEventQueue();
      expect(controller.selectedTabIndex, equals(CourseLensTabs.grab));

      glance.onOpenWindow?.call('settings');
      await pumpEventQueue();
      expect(controller.selectedTabIndex, equals(CourseLensTabs.settings));

      glance.onOpenWindow?.call('courses');
      await pumpEventQueue();
      expect(controller.selectedTabIndex, equals(CourseLensTabs.courses));

      glance.onOpenWindow?.call('ai');
      await pumpEventQueue();
      expect(controller.selectedTabIndex, equals(CourseLensTabs.ai));

      glance.onOpenWindow?.call('schedule');
      await pumpEventQueue();
      expect(controller.selectedTabIndex, equals(CourseLensTabs.schedule));

      await glance.onToggleShowLiveTitle?.call(true);
      expect(controller.showMenuBarLiveTitle, isTrue);
      expect(sp.getBool('cl.show_menubar_live_title'), isTrue);

      final beforeRefreshCount = glance.pushedSnapshots.length;
      await glance.onRefreshRequested?.call();
      expect(glance.pushedSnapshots.length, greaterThan(beforeRefreshCount));

      await glance.onQuitRequested?.call();
      expect(residency.quitAppCount, equals(1));

      // Sign-out & clearAll invoke clearSnapshot on both GlanceBridge and ResidencyService
      final clearsBefore = glance.clearCount;
      final residencyClearsBefore = residency.clearSnapshotCount;
      await controller.signOutCurrentAccount();
      expect(glance.clearCount, greaterThan(clearsBefore));
      expect(residency.clearSnapshotCount, greaterThan(residencyClearsBefore));

      await controller.clearAllLocalData();
      expect(glance.clearCount, greaterThan(clearsBefore + 1));
      expect(
        residency.clearSnapshotCount,
        greaterThan(residencyClearsBefore + 1),
      );
    });

    test('WebCAL rotate auto-pushes sanitized snapshot, never writes token to SharedPreferences, auto-syncs on live mutations, and clears on signOut/disable', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final sp = await SharedPreferences.getInstance();
      final prefs = PreferencesStore(sp);
      final recordedRequests = <String>[];
      final uploadedSnapshots = <Map<String, Object?>>[];
      final workerClient = createCalendarWorkerClient(
        recordedRequests: recordedRequests,
        uploadedSnapshots: uploadedSnapshots,
      );

      final controller = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: _RecordingResidencyService(desktopTray: false),
        glanceBridge: _RecordingGlanceBridge(macOs: false),
        assetBundle: inMemoryBundle,
        workerHttpClient: workerClient,
        nowProvider: () => DateTime.utc(2026, 9, 7, 1, 0),
      );
      addTearDown(controller.dispose);
      await controller.bootstrap();

      final connected = await controller.loginWithWorkerApiKey(
        workerUrl: workerUrl,
        apiKey: apiKey,
      );
      expect(connected, isTrue, reason: controller.lastError);
      await pumpEventQueue();
      expect(controller.isWorkerSessionActive, isTrue);

      // Before enabling WebCAL, custom course edit does NOT auto-sync snapshot
      final uploadsBeforeEnable = uploadedSnapshots.length;
      await controller.upsertCustomCourse(
        const CustomCourseItem(
          id: 'pre-enable',
          name: '未启用前自习',
          teacher: '',
          location: '图书馆',
          day: 2,
          startPeriod: 1,
          endPeriod: 2,
          weeksText: '1-2周',
        ),
      );
      await pumpEventQueue();
      expect(uploadedSnapshots.length, equals(uploadsBeforeEnable));

      // Rotate token -> calls POST /v1/calendar/token/rotate + auto PUT /v1/calendar/snapshot
      final rotated = await controller.rotateCloudCalendarToken();
      expect(rotated, isNotNull);
      expect(rotated!.token, equals(rotatedToken));
      expect(controller.lastRotatedCalendarUrls?.webcalUrls.all,
          contains(rotatedToken));
      expect(controller.cloudCalendarConfig?.enabled, isTrue);
      expect(controller.cloudCalendarConfig?.hasSnapshot, isTrue);
      expect(uploadedSnapshots, hasLength(1));

      // Verify sanitized payload contains zero PII fields
      final firstSnap = uploadedSnapshots.first;
      expect(firstSnap['schemaVersion'], equals(1));
      for (final forbidden in const <String>[
        'studentId',
        'username',
        'password',
        'cookies',
        'identity',
      ]) {
        expect(firstSnap.containsKey(forbidden), isFalse);
      }

      // Verify neither WebCAL token nor master API key is stored anywhere in SharedPreferences
      for (final key in sp.getKeys()) {
        final val = sp.get(key)?.toString() ?? '';
        expect(val, isNot(contains(rotatedToken)));
        expect(val, isNot(contains(apiKey)));
      }

      // While enabled, custom course / schedule settings / live refresh auto-sync snapshot
      await controller.upsertCustomCourse(
        const CustomCourseItem(
          id: 'post-enable',
          name: '启用后实验课',
          teacher: '刘老师',
          location: '实验楼 401',
          day: 3,
          startPeriod: 3,
          endPeriod: 4,
          weeksText: '1-3周',
        ),
      );
      await pumpEventQueue();
      expect(uploadedSnapshots.length, greaterThanOrEqualTo(2));

      await controller.saveScheduleSettings(
        start: SemesterStart(2026, 9, 1),
        weeks: 18,
        periods: IcsExport.defaultPeriodTimes,
      );
      await pumpEventQueue();
      expect(uploadedSnapshots.length, greaterThanOrEqualTo(3));

      // Disable clears in-memory rotated URLs and resets enabled=false
      final disabled = await controller.disableCloudCalendar();
      expect(disabled, isTrue);
      expect(controller.lastRotatedCalendarUrls, isNull);
      expect(controller.cloudCalendarConfig?.enabled, isFalse);

      // Re-rotate, then signOut clears lastRotatedCalendarUrls & cloudCalendarConfig
      await controller.rotateCloudCalendarToken();
      expect(controller.lastRotatedCalendarUrls, isNotNull);
      await controller.signOutCurrentAccount();
      expect(controller.lastRotatedCalendarUrls, isNull);
      expect(controller.cloudCalendarConfig, isNull);
    });

    test('wires mobile GlanceBridge (iOS/Android) with cold/warm deep links, no desktop windowManager calls, theme/data snapshot sync, and clear on signOut/clearAll/account switch', () async {
      const mobileChannel =
          MethodChannel('courselens/glance_app_controller_mobile_test');
      final mobileCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? initialDeepLink = 'courselens://open?tab=exams';

      messenger.setMockMethodCallHandler(mobileChannel, (MethodCall call) async {
        mobileCalls.add(call);
        if (call.method == 'getInitialDeepLink') {
          final pending = initialDeepLink;
          initialDeepLink = null;
          return pending;
        }
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(mobileChannel, null),
      );

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final sp = await SharedPreferences.getInstance();
      final prefs = PreferencesStore(sp);
      final residency = _RecordingResidencyService(desktopTray: false);
      final recordedRequests = <String>[];
      final uploadedSnapshots = <Map<String, Object?>>[];
      final workerClient = createCalendarWorkerClient(
        recordedRequests: recordedRequests,
        uploadedSnapshots: uploadedSnapshots,
      );
      final mobileBridge = createPlatformGlanceBridge(
        mobileChannel: mobileChannel,
        isMobileOverride: () => true,
      );

      final controller = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: residency,
        glanceBridge: mobileBridge,
        assetBundle: inMemoryBundle,
        workerHttpClient: workerClient,
        nowProvider: () => DateTime.utc(2026, 9, 7, 1, 0),
        grabCourseEnabled: true,
      );
      addTearDown(controller.dispose);
      await controller.bootstrap();
      await pumpEventQueue();

      // Mobile capability flags: supported=true, ownsMacOsMenuBar=false, never touches desktop showWindow
      expect(controller.supportsGlanceBridge, isTrue);
      expect(controller.supportsMacOsMenuBar, isFalse);
      expect(residency.initializedUseNativeMenuBar, isFalse);
      expect(residency.showWindowCount, equals(0));

      // Cold-start getInitialDeepLink routed straight to Grades hub + Exams sub-tab
      expect(controller.selectedTabIndex, equals(CourseLensTabs.academic));
      expect(controller.academicHubTabIndex, equals(1));

      List<MethodCall> updateCalls() =>
          mobileCalls.where((c) => c.method == 'updateSnapshot').toList();
      List<MethodCall> clearCalls() =>
          mobileCalls.where((c) => c.method == 'clearSnapshot').toList();
      GlanceSnapshot decodeLastSnapshot() {
        final args =
            Map<String, Object?>.from(updateCalls().last.arguments as Map);
        final parsed =
            GlanceSnapshot.fromJsonString(args['snapshotJson'] as String);
        expect(parsed, isNotNull);
        return parsed!;
      }

      expect(updateCalls(), isNotEmpty);
      expect(decodeLastSnapshot().mode, equals(GlanceSnapshot.modeDemo));

      // Warm-start onDeepLink routes all 6 tabs + fallback without calling showWindow
      const codec = StandardMethodCodec();
      Future<void> emitDeepLink(String url) async {
        final encoded = codec.encodeMethodCall(
          MethodCall('onDeepLink', <String, Object>{'url': url}),
        );
        await messenger.handlePlatformMessage(
          mobileChannel.name,
          encoded,
          (ByteData? _) {},
        );
        await pumpEventQueue();
      }

      await emitDeepLink('courselens://open?tab=courses');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.courses));

      await emitDeepLink('courselens://open?tab=ai');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.ai));

      await emitDeepLink('courselens://open?tab=grab');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.grab));

      await emitDeepLink('courselens://open?tab=settings');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.settings));

      await emitDeepLink('courselens://open?tab=exams');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.academic));
      expect(controller.academicHubTabIndex, equals(1));

      await emitDeepLink('courselens://open?tab=unknown_fallback');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.schedule));

      // Non-courselens URL is ignored and does not alter current tab
      await emitDeepLink('https://evil.example/open?tab=settings');
      expect(controller.selectedTabIndex, equals(CourseLensTabs.schedule));
      expect(residency.showWindowCount, equals(0));

      // Theme change pushes updated isDark via mobile updateSnapshot
      final updatesBeforeTheme = updateCalls().length;
      await controller.updateThemeMode(ThemeMode.dark);
      expect(updateCalls().length, greaterThan(updatesBeforeTheme));
      expect(
        Map<String, Object?>.from(updateCalls().last.arguments as Map)['isDark'],
        isTrue,
      );
      await controller.updateThemeMode(ThemeMode.light);
      expect(
        Map<String, Object?>.from(updateCalls().last.arguments as Map)['isDark'],
        isFalse,
      );

      // Schedule settings + custom course upsert/remove push updated snapshots
      await controller.saveScheduleSettings(
        start: SemesterStart(2026, 8, 31),
        weeks: 18,
        periods: IcsExport.defaultPeriodTimes,
      );
      expect(decodeLastSnapshot().semesterStart, equals('2026-08-31'));
      expect(decodeLastSnapshot().totalWeeks, equals(18));

      await controller.upsertCustomCourse(
        const CustomCourseItem(
          id: 'mobile-custom-1',
          name: '移动小组件研讨',
          teacher: '陈老师',
          location: '弘毅楼 C105',
          day: 1,
          startPeriod: 5,
          endPeriod: 6,
          weeksText: '1-18周',
        ),
      );
      expect(
        decodeLastSnapshot()
            .days
            .expand((d) => d.classes)
            .any((c) => c.name == '移动小组件研讨' && c.isCustom),
        isTrue,
      );

      await controller.removeCustomCourse('mobile-custom-1');
      expect(
        decodeLastSnapshot()
            .days
            .expand((d) => d.classes)
            .any((c) => c.name == '移动小组件研讨'),
        isFalse,
      );

      // Grab status running -> stopped pushes updated grabStatus snapshot
      final aiOffer = controller.courseOffers.firstWhere((o) => o.id == 'AI402');
      final sections = await controller.loadSectionsForCourse('AI402');
      await controller.enqueueGrab(
        offer: aiOffer,
        section: sections.first,
        mode: GrabMode.SCAVENGE,
      );
      await controller.startGrabLoop();
      expect(decodeLastSnapshot().grabStatus.running, isTrue);
      controller.stopGrabLoop();
      await pumpEventQueue();
      expect(decodeLastSnapshot().grabStatus.running, isFalse);

      // Switching to a live account clears old snapshot and pushes live snapshot
      final clearsBeforeLogin = clearCalls().length;
      final connected = await controller.loginWithWorkerApiKey(
        workerUrl: workerUrl,
        apiKey: apiKey,
      );
      expect(connected, isTrue, reason: controller.lastError);
      await pumpEventQueue();
      expect(clearCalls().length, greaterThan(clearsBeforeLogin));
      expect(decodeLastSnapshot().mode, equals(GlanceSnapshot.modeLive));

      // Sign-out & clearAllLocalData invoke clearSnapshot on mobile channel
      final clearsBeforeSignOut = clearCalls().length;
      await controller.signOutCurrentAccount();
      await pumpEventQueue();
      expect(clearCalls().length, greaterThan(clearsBeforeSignOut));

      final clearsBeforeClearAll = clearCalls().length;
      await controller.clearAllLocalData();
      await pumpEventQueue();
      expect(clearCalls().length, greaterThan(clearsBeforeClearAll));
      expect(residency.showWindowCount, equals(0));
    });
  });

  group('UI: .ics export dialog & Settings WebCAL / macOS menu bar toggle', () {
    Future<void> verifyScheduleIcsDialog(
      WidgetTester tester, {
      required bool appleGlass,
    }) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 900);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'cl.apple_glass_pref': appleGlass ? 'auto' : 'off',
      });
      final prefs = PreferencesStore(await SharedPreferences.getInstance());
      final exportedContents = <String>[];

      final controller = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: _RecordingResidencyService(desktopTray: false),
        glanceBridge: _RecordingGlanceBridge(macOs: false),
        assetBundle: inMemoryBundle,
        icsExporter: ({
          required String icsContent,
          required String suggestedFileName,
        }) async {
          exportedContents.add(icsContent);
          return '/tmp/$suggestedFileName';
        },
        nowProvider: () => DateTime.utc(2026, 9, 7, 1, 0),
      );
      addTearDown(controller.dispose);
      await controller.bootstrap();

      final preview = controller.previewScheduleIcsExport();
      expect(preview.hasClasses, isTrue);
      expect(preview.hasExams, isTrue);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(reducedEffects: !appleGlass),
            home: const Scaffold(
              body: AppleScheduleScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open dialog & export with default (includeExams=true, includeAlarms=true)
      await tester.tap(find.byTooltip('导出 .ics 日历'));
      await tester.pumpAndSettle();

      expect(find.text('确认导出 .ics 日历文件'), findsOneWidget);
      expect(find.byKey(const Key('ics-include-exams-checkbox')), findsOneWidget);
      expect(
        find.byKey(const Key('ics-include-alarms-checkbox')),
        findsOneWidget,
      );
      expect(find.text('包含考试安排'), findsOneWidget);
      expect(find.text('写入日历提醒（VALARM）'), findsOneWidget);
      expect(
        find.textContaining(
          '${preview.totalEventCount(includeExams: true)} 条日历事件',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('确认导出 .ics'));
      await tester.pumpAndSettle();

      expect(exportedContents, hasLength(1));
      expect(exportedContents.first, contains('SUMMARY:【考试】'));
      expect(exportedContents.first, contains('BEGIN:VALARM'));

      // 2. Re-open dialog, uncheck both exams and alarms, verify count updates & output omits both
      await tester.tap(find.byTooltip('导出 .ics 日历'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ics-include-exams-checkbox')));
      await tester.tap(find.byKey(const Key('ics-include-alarms-checkbox')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          '${preview.totalEventCount(includeExams: false)} 条日历事件',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('确认导出 .ics'));
      await tester.pumpAndSettle();

      expect(exportedContents, hasLength(2));
      expect(exportedContents.last, isNot(contains('SUMMARY:【考试】')));
      expect(exportedContents.last, isNot(contains('BEGIN:VALARM')));
    }

    testWidgets(
      'ScheduleScreen .ics export dialog supports exam & VALARM toggles with accurate counts',
      (WidgetTester tester) => verifyScheduleIcsDialog(
        tester,
        appleGlass: false,
      ),
    );

    testWidgets(
      'AppleScheduleScreen .ics export dialog supports exam & VALARM toggles with accurate counts',
      (WidgetTester tester) => verifyScheduleIcsDialog(
        tester,
        appleGlass: true,
      ),
    );

    testWidgets(
      'SettingsScreen renders WebCAL subscription card (rotate, copy webcal/https, sync, disable) and macOS menu bar live-title toggle',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 1600);

        String? copiedClipboardText;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform,
            (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedClipboardText = args['text'] as String?;
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final sp = await SharedPreferences.getInstance();
        final prefs = PreferencesStore(sp);
        final recordedRequests = <String>[];
        final uploadedSnapshots = <Map<String, Object?>>[];
        final workerClient = createCalendarWorkerClient(
          recordedRequests: recordedRequests,
          uploadedSnapshots: uploadedSnapshots,
        );
        final glance = _RecordingGlanceBridge(macOs: true);

        final controller = AppController(
          preferences: prefs,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotificationService(),
          residency: _RecordingResidencyService(),
          glanceBridge: glance,
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => DateTime.utc(2026, 9, 7, 1, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();
        final connected = await controller.loginWithWorkerApiKey(
          workerUrl: workerUrl,
          apiKey: apiKey,
        );
        expect(connected, isTrue);
        await controller.refreshWorkerCloudState();

        await tester.pumpWidget(
          ChangeNotifierProvider<AppController>.value(
            value: controller,
            child: MaterialApp(
              theme: CourseLensTheme.light(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. WebCAL card visible under Cloud section with security badge
        final webCalCard = find.byKey(const Key('settings-webcal-card'));
        await tester.ensureVisible(webCalCard);
        await tester.pumpAndSettle();
        expect(webCalCard, findsOneWidget);
        expect(find.text('WebCAL 实时日历订阅'), findsOneWidget);
        expect(
          find.textContaining('只读订阅令牌与主 API Key 完全隔离'),
          findsOneWidget,
        );

        // 2. Rotate token -> rotated URLs box appears with 全部 / 仅课程 / 仅考试 copy buttons
        final rotateBtn = find.byKey(const Key('settings-webcal-rotate-btn'));
        await tester.ensureVisible(rotateBtn);
        await tester.tap(rotateBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('settings-webcal-rotated-urls')),
          findsOneWidget,
        );
        expect(find.text('全部'), findsOneWidget);
        expect(find.text('仅课程'), findsOneWidget);
        expect(find.text('仅考试'), findsOneWidget);
        expect(find.text('••••77cc'), findsOneWidget);

        // Copy webcal:// and https:// links
        final copyAllWebcal = find.byKey(const Key('webcal-copy-all-webcal'));
        await tester.ensureVisible(copyAllWebcal);
        await tester.tap(copyAllWebcal);
        await tester.pumpAndSettle();
        expect(
          copiedClipboardText,
          equals(
            'webcal://courselens-cal.example.workers.dev/cal/$rotatedToken/all.ics',
          ),
        );

        final copyExamsHttps = find.byKey(const Key('webcal-copy-exams-https'));
        await tester.ensureVisible(copyExamsHttps);
        await tester.tap(copyExamsHttps);
        await tester.pumpAndSettle();
        expect(
          copiedClipboardText,
          equals('$workerUrl/cal/$rotatedToken/exams.ics'),
        );

        // 3. Manual sync button triggers PUT /v1/calendar/snapshot
        final uploadsBeforeManualSync = uploadedSnapshots.length;
        final syncBtn = find.byKey(const Key('settings-webcal-sync-btn'));
        await tester.ensureVisible(syncBtn);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();
        expect(uploadedSnapshots.length, equals(uploadsBeforeManualSync + 1));

        // 4. Disable button revokes token and hides rotated URLs
        final disableBtn = find.byKey(const Key('settings-webcal-disable-btn'));
        await tester.ensureVisible(disableBtn);
        await tester.tap(disableBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('settings-webcal-rotated-urls')),
          findsNothing,
        );
        expect(controller.cloudCalendarConfig?.enabled, isFalse);

        // 5. macOS menu bar live title toggle renders and persists
        final menuBarToggle =
            find.byKey(const Key('settings-menubar-live-title-toggle'));
        await tester.ensureVisible(menuBarToggle);
        await tester.pumpAndSettle();
        expect(menuBarToggle, findsOneWidget);
        expect(find.text('菜单栏显示当前/下节课文字'), findsOneWidget);
        expect(
          find.text('仅在上课中或课前 2 小时内显示，其余时段保持纯图标'),
          findsOneWidget,
        );

        final toggleSwitch = find.descendant(
          of: menuBarToggle,
          matching: find.byType(Switch),
        );
        expect(tester.widget<Switch>(toggleSwitch).value, isTrue);
        await tester.tap(toggleSwitch);
        await tester.pumpAndSettle();

        expect(controller.showMenuBarLiveTitle, isFalse);
        expect(sp.getBool('cl.show_menubar_live_title'), isFalse);
        expect(glance.prefUpdates.last.showLiveTitle, isFalse);
        // Desktop macOS does not show the mobile widget sync card
        expect(find.byKey(const Key('settings-widget-sync-card')), findsNothing);
      },
    );

    test(
      'cold-start bootstrap preserves existing Glance snapshot while fallback/login/signOut strictly clear in FIFO order before push, and onAppResumed throttles cleanly',
      () async {
        // 1. Cold start in demo mode -> preserves existing snapshot (0 clearSnapshot calls)
        SharedPreferences.setMockInitialValues(<String, Object>{
          'cl.demo_mode': true,
        });
        var now = DateTime.utc(2026, 9, 7, 1, 0);
        final sp1 = await SharedPreferences.getInstance();
        final prefs1 = PreferencesStore(sp1);
        final glance1 = _RecordingGlanceBridge(
          macOs: false,
          mobile: true,
          clearDelay: const Duration(milliseconds: 20),
          diagnostics: const GlanceDiagnostics(
            storageChannel: 'keychain',
            keychainAccessGroup: 'TEAM123456.dev.courselens.courselens.glance',
            hasSnapshot: true,
            widgetExtensionFound: true,
          ),
        );
        final workerClient = createCalendarWorkerClient(
          recordedRequests: <String>[],
          uploadedSnapshots: <Map<String, Object?>>[],
        );

        final controller1 = AppController(
          preferences: prefs1,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotificationService(),
          residency: _RecordingResidencyService(desktopTray: false),
          glanceBridge: glance1,
          assetBundle: inMemoryBundle,
          workerHttpClient: workerClient,
          nowProvider: () => now,
        );
        addTearDown(controller1.dispose);
        await controller1.bootstrap();

        expect(glance1.clearCount, equals(0));
        expect(glance1.pushedSnapshots, isNotEmpty);
        expect(controller1.glanceDiagnostics?.storageChannel, equals('keychain'));

        // onAppResumed within 30s is throttled
        final pushesAfterBootstrap = glance1.pushedSnapshots.length;
        now = now.add(const Duration(seconds: 10));
        await controller1.onAppResumed();
        expect(glance1.pushedSnapshots.length, equals(pushesAfterBootstrap));

        // onAppResumed after >= 30s refreshes snapshot and diagnostics
        now = now.add(const Duration(seconds: 45));
        await controller1.onAppResumed();
        expect(glance1.pushedSnapshots.length, equals(pushesAfterBootstrap + 1));

        // Explicit login clears old demo snapshot BEFORE pushing new live snapshot (FIFO)
        glance1.eventLog.clear();
        final connected = await controller1.loginWithWorkerApiKey(
          workerUrl: workerUrl,
          apiKey: apiKey,
        );
        expect(connected, isTrue, reason: controller1.lastError);
        await pumpEventQueue();

        final clearStartIdx = glance1.eventLog.indexOf('clear:start');
        final clearEndIdx = glance1.eventLog.indexOf('clear:end');
        final livePushStartIdx = glance1.eventLog.indexOf('push:start:live');
        expect(clearStartIdx, greaterThanOrEqualTo(0));
        expect(clearEndIdx, greaterThan(clearStartIdx));
        expect(livePushStartIdx, greaterThan(clearEndIdx));

        // 2. Cold start previously in live mode (cl.demo_mode=false) with no saved session ->
        //    falling back to demo MUST clear stale live snapshot before pushing demo snapshot.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'cl.demo_mode': false,
        });
        final sp2 = await SharedPreferences.getInstance();
        final prefs2 = PreferencesStore(sp2);
        final glance2 = _RecordingGlanceBridge(
          macOs: false,
          mobile: true,
          clearDelay: const Duration(milliseconds: 15),
        );
        final controller2 = AppController(
          preferences: prefs2,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotificationService(),
          residency: _RecordingResidencyService(desktopTray: false),
          glanceBridge: glance2,
          assetBundle: inMemoryBundle,
          nowProvider: () => now,
        );
        addTearDown(controller2.dispose);
        await controller2.bootstrap();

        expect(glance2.clearCount, greaterThanOrEqualTo(1));
        final fbClearEnd = glance2.eventLog.indexOf('clear:end');
        final fbPushStart = glance2.eventLog.indexOf('push:start:demo');
        expect(fbClearEnd, greaterThanOrEqualTo(0));
        expect(fbPushStart, greaterThan(fbClearEnd));
      },
    );

    testWidgets(
      'SettingsScreen renders mobile widget sync diagnostics card and triggers manual sync',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 1600);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = PreferencesStore(await SharedPreferences.getInstance());
        final mobileGlance = _RecordingGlanceBridge(
          macOs: false,
          mobile: true,
          diagnostics: const GlanceDiagnostics(
            storageChannel: 'keychain',
            keychainAccessGroup: 'TEAM999999.dev.courselens.courselens.glance',
            hasSnapshot: true,
            widgetExtensionFound: true,
          ),
        );

        final controller = AppController(
          preferences: prefs,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotificationService(),
          residency: _RecordingResidencyService(desktopTray: false),
          glanceBridge: mobileGlance,
          assetBundle: inMemoryBundle,
          nowProvider: () => DateTime.utc(2026, 9, 7, 1, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        await tester.pumpWidget(
          ChangeNotifierProvider<AppController>.value(
            value: controller,
            child: MaterialApp(
              theme: CourseLensTheme.light(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final widgetSyncCard = find.byKey(const Key('settings-widget-sync-card'));
        await tester.ensureVisible(widgetSyncCard);
        await tester.pumpAndSettle();

        expect(widgetSyncCard, findsOneWidget);
        expect(find.text('桌面与锁屏小组件'), findsOneWidget);
        expect(find.text('共享 Keychain 已同步'), findsOneWidget);
        expect(
          find.textContaining('TEAM999999.dev.courselens.courselens.glance'),
          findsOneWidget,
        );

        // Tap manual sync button -> pushes fresh snapshot and refreshes diagnostics
        final pushesBefore = mobileGlance.pushedSnapshots.length;
        mobileGlance.diagnostics = const GlanceDiagnostics(
          storageChannel: 'app_group',
          appGroupId: 'group.com.custom.cert',
          accessibleAppGroups: <String>['group.com.custom.cert'],
          hasSnapshot: true,
          widgetExtensionFound: true,
        );

        final syncBtn = find.byKey(const Key('settings-widget-sync-now-btn'));
        await tester.ensureVisible(syncBtn);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(mobileGlance.pushedSnapshots.length, greaterThan(pushesBefore));
        expect(find.text('App Group 已同步'), findsOneWidget);
        expect(find.textContaining('group.com.custom.cert'), findsOneWidget);
      },
    );
  });
}
