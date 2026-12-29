import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/courses/grab_enqueue_sheet.dart';
import 'package:courselens/ui/grab/grab_screen.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'Grab UI widget test residency';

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

http.Response _jsonUtf8(Object payload, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(payload)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

Future<AppController> _createDemoController({
  DateTime? fixedNow,
  http.Client? workerHttpClient,
  AssetBundle? assetBundle,
}) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    notifications: _NoopNotifications(),
    residency: _TestResidencyService(),
    assetBundle: assetBundle,
    workerHttpClient: workerHttpClient,
    nowProvider: () => fixedNow ?? DateTime(2026, 3, 18, 9, 30),
    grabCourseEnabled: true,
  );
  await controller.bootstrap();
  return controller;
}

Widget _wrapGrabApp({
  required AppController controller,
  required Widget home,
  Brightness brightness = Brightness.light,
  bool liquidGlass = true,
  bool reducedEffects = false,
}) {
  final baseTheme = brightness == Brightness.dark
      ? CourseLensTheme.dark(
          liquidGlass: liquidGlass,
          reducedEffects: reducedEffects,
        )
      : CourseLensTheme.light(
          liquidGlass: liquidGlass,
          reducedEffects: reducedEffects,
        );
  final resolvedGlass =
      (baseTheme.extension<LiquidGlassTheme>() ??
              (brightness == Brightness.dark
                  ? LiquidGlassTheme.dark
                  : LiquidGlassTheme.light))
          .copyWith(enabled: liquidGlass);
  final theme = baseTheme.copyWith(
    extensions: baseTheme.extensions.values
        .where((e) => e is! LiquidGlassTheme)
        .followedBy(<ThemeExtension<dynamic>>[resolvedGlass]),
  );

  return ChangeNotifierProvider<AppController>.value(
    value: controller,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: theme,
      home: CourseLensMotionScope(
        preference: MotionPreference.standard,
        child: LiquidGlassAmbientBackdrop(
          enabled: liquidGlass,
          child: home,
        ),
      ),
    ),
  );
}

void main() {
  group('GrabScreen UI & UX upgrades', () {
    for (final cfg in <(String, Size, Brightness, bool, bool)>[
      ('narrow 375x812 light glass ON', const Size(375, 812), Brightness.light, true, false),
      ('narrow 375x812 dark glass OFF', const Size(375, 812), Brightness.dark, false, true),
      ('desktop 1440x900 light glass ON', const Size(1440, 900), Brightness.light, true, false),
      ('desktop 1440x900 dark glass OFF', const Size(1440, 900), Brightness.dark, false, true),
    ]) {
      testWidgets(
        'renders Command Deck, tasks, candidates & logs with zero overflow (${cfg.$1})',
        (WidgetTester tester) async {
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = cfg.$2;

          final fixedNow = DateTime(2026, 3, 18, 9, 30);
          final controller = (await tester.runAsync(
            () => _createDemoController(fixedNow: fixedNow),
          ))!;
          addTearDown(controller.dispose);

          final aiOffer =
              controller.courseOffers.firstWhere((o) => o.id == 'AI402');
          final aiSections = await tester.runAsync(
            () => controller.loadSectionsForCourse('AI402'),
          );
          await tester.runAsync(
            () => controller.enqueueGrab(
              offer: aiOffer,
              section: aiSections!.first,
              mode: GrabMode.SCAVENGE,
            ),
          );

          final csOffer = controller.courseOffers.firstWhere(
            (o) => o.id != 'AI402',
          );
          final csSections = await tester.runAsync(
            () => controller.loadSectionsForCourse(csOffer.id),
          );
          await tester.runAsync(
            () => controller.enqueueGrab(
              offer: csOffer,
              section: csSections!.first,
              mode: GrabMode.SCHEDULED,
              startAtEpochSeconds: fixedNow
                      .add(const Duration(minutes: 30))
                      .millisecondsSinceEpoch ~/
                  1000,
            ),
          );

          await tester.pumpWidget(
            _wrapGrabApp(
              controller: controller,
              home: const GrabScreen(),
              brightness: cfg.$3,
              liquidGlass: cfg.$4,
              reducedEffects: cfg.$5,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('grab-command-deck')), findsOneWidget);
          expect(find.byKey(const ValueKey<String>('grab-start-btn')), findsOneWidget);
          expect(find.byKey(const Key('grab-engine-switcher')), findsNothing);
          expect(find.text('队列任务'), findsOneWidget);
          expect(find.text('已抢入'), findsWidgets);
          expect(find.text('需关注'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.byKey(const Key('grab-cloud-entry-card')),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('grab-cloud-entry-card')), findsOneWidget);
          await tester.scrollUntilVisible(
            find.byKey(const Key('grab-logs-console')),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('grab-logs-console')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'clearing local queue requires Glass confirm dialog before removing tasks and logs',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 900);

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        final aiOffer =
            controller.courseOffers.firstWhere((o) => o.id == 'AI402');
        final sections = (await tester.runAsync(
          () => controller.loadSectionsForCourse('AI402'),
        ))!;
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: aiOffer,
            section: sections.first,
            mode: GrabMode.IMMEDIATE,
          ),
        );

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.grabSnapshot.taskCount, 1);

        // 1. Tap Clear -> confirm dialog appears; Cancel keeps queue intact
        await tester.tap(find.byKey(const Key('grab-clear-local-btn')));
        await tester.pumpAndSettle();
        expect(find.text('确认清空本机抢课队列？'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(controller.grabSnapshot.taskCount, 1);
        expect(controller.grabLogs, isNotEmpty);

        // 2. Tap Clear -> Confirm clears tasks & logs
        await tester.tap(find.byKey(const Key('grab-clear-local-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认清空队列'));
        await tester.pumpAndSettle();

        expect(controller.grabSnapshot.taskCount, 0);
        expect(controller.grabLogs, isEmpty);
        expect(find.text('抢课队列为空'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'scheduled countdown/ready pill, schedule edit dialog, disabled state, and GrabEnqueueSheet presets',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 900);

        final fixedNow = DateTime(2026, 3, 18, 9, 30);
        final controller = (await tester.runAsync(
          () => _createDemoController(fixedNow: fixedNow),
        ))!;
        addTearDown(controller.dispose);

        final offer = controller.courseOffers.first;
        final sections = (await tester.runAsync(
          () => controller.loadSectionsForCourse(offer.id),
        ))!;
        final futureSec =
            fixedNow.add(const Duration(minutes: 30)).millisecondsSinceEpoch ~/
                1000;
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: offer,
            section: sections.first,
            mode: GrabMode.SCHEDULED,
            startAtEpochSeconds: futureSec,
          ),
        );

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final taskId = controller.grabSnapshot.tasks.single.id;
        expect(find.textContaining('30 分钟后开抢'), findsOneWidget);
        expect(find.text('修改时间'), findsOneWidget);

        // Tap schedule chip directly -> opens dialog with all 4 presets
        await tester.tap(find.byKey(Key('grab-task-schedule-chip-$taskId')));
        await tester.pumpAndSettle();

        expect(find.text('设置定时开抢时刻'), findsOneWidget);
        expect(find.text('+10 分钟'), findsOneWidget);
        expect(find.text('+30 分钟'), findsOneWidget);
        expect(find.text('次日 08:30'), findsOneWidget);
        expect(find.text('次日 12:30'), findsOneWidget);

        await tester.tap(find.text('次日 08:30'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存定时开抢'));
        await tester.pumpAndSettle();

        final expectedNextMorning =
            DateTime(2026, 3, 19, 8, 30).millisecondsSinceEpoch ~/ 1000;
        expect(
          controller.grabSnapshot.tasks.single.startAtEpochSeconds,
          expectedNextMorning,
        );

        // Set scheduled time in the past -> shows ready state
        await tester.runAsync(
          () => controller.setGrabTaskMode(
            taskId,
            GrabMode.SCHEDULED,
            startAtEpochSeconds:
                fixedNow.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch ~/
                    1000,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('已到点 · 就绪'), findsOneWidget);

        // Disable task -> shows 已停用 badge
        await tester.runAsync(
          () => controller.setGrabTaskEnabled(taskId, false),
        );
        await tester.pumpAndSettle();
        expect(find.text('已停用'), findsOneWidget);

        // Verify GrabEnqueueSheet shares the 4 schedule presets
        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: Scaffold(
              body: GrabEnqueueSheet(
                offer: offer,
                section: sections.first,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('定时开抢'));
        await tester.pumpAndSettle();
        expect(find.text('+10 分钟'), findsOneWidget);
        expect(find.text('+30 分钟'), findsOneWidget);
        expect(find.text('次日 08:30'), findsOneWidget);
        expect(find.text('次日 12:30'), findsOneWidget);

        await tester.tap(find.text('+10 分钟'));
        await tester.pumpAndSettle();
        expect(find.text('10 分钟后开抢'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'candidate status filters and log level filters + clipboard copy work accurately',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1440, 900);

        String? copiedClipboardText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedClipboardText = args['text'] as String?;
            return null;
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        final aiOffer =
            controller.courseOffers.firstWhere((o) => o.id == 'AI402');
        final aiSections = (await tester.runAsync(
          () => controller.loadSectionsForCourse('AI402'),
        ))!;
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: aiOffer,
            section: aiSections.first,
            mode: GrabMode.SCAVENGE,
          ),
        );

        final secondOffer =
            controller.courseOffers.firstWhere((o) => o.id != 'AI402');
        final secondSections = (await tester.runAsync(
          () => controller.loadSectionsForCourse(secondOffer.id),
        ))!;
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: secondOffer,
            section: secondSections.first,
            mode: GrabMode.SCHEDULED,
            startAtEpochSeconds: 1900000000,
          ),
        );

        // Two steps make AI402 SUCCEEDED while scheduled secondOffer remains PENDING
        await tester.runAsync(
          () => controller.stepGrabOnce(nowEpochSeconds: 1800000000),
        );
        await tester.runAsync(
          () => controller.stepGrabOnce(nowEpochSeconds: 1800000015),
        );

        // Seed deterministic logs across all 4 levels
        controller.grabLogs
          ..clear()
          ..addAll(const <String>[
            '[09:30:04] 成功：已抢入 AI402',
            '[09:30:03] 网络超时落入 RESULT_UNKNOWN，待核实已选名单',
            '[09:30:02] 选课失败：时间冲突，跳过冲突教学班',
            '[09:30:01] 启动抢课轮询循环（每 2 秒推进一拍）',
          ]);

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Candidate filter tabs reflect 1 succeeded + 1 active + 0 attention
        expect(find.byKey(const Key('grab-candidates-section')), findsOneWidget);
        expect(find.text('全部 2'), findsOneWidget);
        expect(find.text('已抢入 1'), findsOneWidget);
        expect(find.text('进行中 1'), findsOneWidget);
        expect(find.text('异常 0'), findsOneWidget);

        await tester.tap(find.byKey(const Key('grab-candidate-filter-succeeded')));
        await tester.pumpAndSettle();
        expect(find.textContaining('AI402'), findsWidgets);

        await tester.tap(find.byKey(const Key('grab-candidate-filter-attention')));
        await tester.pumpAndSettle();
        expect(find.text('当前筛选状态下暂无候选教学班'), findsOneWidget);

        // Log filter badges show exact counts
        expect(find.text('全部 4'), findsOneWidget);
        expect(find.text('成功 1'), findsOneWidget);
        expect(find.text('警告 1'), findsOneWidget);
        expect(find.text('错误 1'), findsOneWidget);

        // Filter to warning -> RESULT_UNKNOWN log only (NOT misclassified as success)
        await tester.tap(find.byKey(const Key('grab-log-filter-warning')));
        await tester.pumpAndSettle();
        expect(find.textContaining('RESULT_UNKNOWN'), findsOneWidget);
        expect(find.textContaining('时间冲突'), findsNothing);

        // Copy filtered logs -> Clipboard receives exact warning line
        await tester.tap(find.byKey(const Key('grab-logs-copy-btn')));
        await tester.pumpAndSettle();
        expect(
          copiedClipboardText,
          '[09:30:03] 网络超时落入 RESULT_UNKNOWN，待核实已选名单',
        );
        expect(find.text('已复制'), findsOneWidget);

        // Filter to error
        await tester.tap(find.byKey(const Key('grab-log-filter-error')));
        await tester.pumpAndSettle();
        expect(find.textContaining('时间冲突'), findsOneWidget);
        expect(find.textContaining('RESULT_UNKNOWN'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dual-engine layering when Worker gateway is connected: cloud focus, local switch, cloud clear confirm & offline banner',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 900);

        final rawAssets = <String, Uint8List>{
          'assets/fixtures/demo.fixtures.json':
              File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
        };
        const workerUrl = 'https://worker.example.workers.dev';
        const apiKey = 'cl_grab_ui_test_key';
        var cloudCleared = false;
        var deleteCalls = 0;
        var cloudGrabRunning = false;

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
              'finalUrl': body['url'] as String? ??
                  'https://jwglxt.qust.edu.cn/jwglxt/',
              'headers': const <String, List<String>>{
                'content-type': <String>['application/json; charset=utf-8'],
              },
              'bodyBase64': base64Encode(
                utf8.encode('{"kbList":[],"sjkList":[],"items":[]}'),
              ),
            });
          }
          if (p == '/v1/tasks') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'lazyKeepaliveActive': true,
              'grabRunning': cloudGrabRunning,
              'grabStopped': false,
              'grabStopReason': '',
              'webhookConfigured': false,
              'activeTaskCount': cloudGrabRunning ? 1 : 0,
              'tasks': const <Object?>[],
            });
          }
          if (p == '/v1/grab' && req.method == 'GET') {
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': cloudGrabRunning,
              'stopped': false,
              'stopReason': '',
              'totalTicks': 3,
              'taskCount': cloudCleared ? 0 : 1,
              'tasks': cloudCleared
                  ? const <Object?>[]
                  : const <Map<String, Object?>>[
                      <String, Object?>{
                        'id': 'cloud-os-1',
                        'taskId': 'grab:cloud-os-1',
                        'name': '操作系统（01班）',
                        'mode': 'SCAVENGE',
                        'enabled': true,
                        'done': false,
                        'lastSummary': '等待余量释放（已巡检 3 拍）',
                        'targets': <Map<String, Object?>>[
                          <String, Object?>{
                            'id': 't1',
                            'courseCode': 'CS301',
                            'courseName': '操作系统',
                            'teachingClassId': 'JXB01',
                            'outcome': 'NO_CAPACITY',
                          },
                        ],
                      },
                    ],
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/grab' && req.method == 'DELETE') {
            deleteCalls++;
            cloudCleared = true;
            cloudGrabRunning = false;
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'running': false,
              'stopped': false,
              'stopReason': '',
              'totalTicks': 3,
              'taskCount': 0,
              'tasks': <Object?>[],
              'logs': <Object?>[],
            });
          }
          if (p == '/v1/webhook') {
            return _jsonUtf8(const <String, Object?>{
              'ok': true,
              'webhook': <String, Object?>{
                'configured': false,
                'enabled': false,
              },
            });
          }
          if (p == '/v1/monitor') {
            return _jsonUtf8(const <String, Object?>{'ok': true});
          }
          return http.Response('Not Found: $p', 404);
        });

        final controller = (await tester.runAsync(
          () => _createDemoController(
            workerHttpClient: mockClient,
            assetBundle: _MemAssetBundle(rawAssets),
          ),
        ))!;
        addTearDown(controller.dispose);

        final loggedIn = await tester.runAsync(
          () => controller.loginWithWorkerApiKey(
            workerUrl: workerUrl,
            apiKey: apiKey,
            label: '主力云端网关',
          ),
        );
        expect(loggedIn, isTrue);
        await tester.runAsync(() => controller.refreshWorkerCloudState());

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Worker connected -> engine switcher visible, defaults to Cloud
        expect(find.byKey(const Key('grab-engine-switcher')), findsOneWidget);
        expect(find.byKey(const Key('grab-cloud-entry-card')), findsNothing);
        expect(find.text('云端无人值守驾驶舱'), findsOneWidget);
        expect(find.byKey(const Key('grab-cloud-tasks-panel')), findsOneWidget);
        expect(find.text('操作系统（01班）'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('grab-start-btn')), findsNothing);

        // 2. Cloud clear requires confirmation before DELETE
        await tester.tap(find.byKey(const Key('grab-clear-cloud-btn')));
        await tester.pumpAndSettle();
        expect(find.text('确认清空云端抢课队列？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(deleteCalls, 0);

        await tester.tap(find.byKey(const Key('grab-clear-cloud-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认清空云端'));
        await tester.pumpAndSettle();
        expect(deleteCalls, 1);

        // 3. Switching to Local channel exposes local controls cleanly
        await tester.tap(find.textContaining('本机轮询'));
        await tester.pumpAndSettle();
        expect(find.text('本机抢课驾驶舱'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('grab-start-btn')), findsOneWidget);
        expect(find.byKey(const Key('grab-cloud-tasks-panel')), findsNothing);

        // 4. Switch back to Cloud and simulate unreachable gateway -> preserves grab-cloud-offline-banner
        await tester.tap(find.textContaining('云端托管'));
        await tester.pumpAndSettle();
        controller.cloudGrabSnapshot = null;
        controller.isServerUnreachable = true;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        controller.notifyListeners();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('grab-cloud-offline-banner')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'preserves offline read-only banner and start/pause button keys with live write safety guard',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(430, 900);

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        final offer = controller.courseOffers.first;
        final sections = (await tester.runAsync(
          () => controller.loadSectionsForCourse(offer.id),
        ))!;
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: offer,
            section: sections.first,
            mode: GrabMode.SCHEDULED,
            startAtEpochSeconds: 1900000000,
          ),
        );

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Start loop in demo mode -> grab-start-btn flips to grab-pause-btn
        expect(
          find.byKey(const ValueKey<String>('grab-start-btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey<String>('grab-start-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(controller.isGrabLoopRunning, isTrue);
        expect(
          find.byKey(const ValueKey<String>('grab-pause-btn')),
          findsOneWidget,
        );

        // Pause loop -> flips back to grab-start-btn
        await tester.tap(find.byKey(const ValueKey<String>('grab-pause-btn')));
        await tester.pumpAndSettle();
        expect(controller.isGrabLoopRunning, isFalse);
        expect(
          find.byKey(const ValueKey<String>('grab-start-btn')),
          findsOneWidget,
        );

        // 2. Offline read-only live mode -> shows grab-offline-readonly-banner and disables start
        controller.isDemoMode = false;
        controller.isOfflineReadOnly = true;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        controller.notifyListeners();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('grab-offline-readonly-banner')),
          findsOneWidget,
        );
        final startBtn = tester.widget<FilledButton>(
          find.byKey(const ValueKey<String>('grab-start-btn')),
        );
        expect(startBtn.onPressed, isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cloud merge sync UI updates copy, preserves cloud-only Physics task, and aborts cleanly when remote fetch fails',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 900);

        final rawAssets = <String, Uint8List>{
          'assets/fixtures/demo.fixtures.json':
              File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
        };

        var failGrabGet = false;
        var putCalls = 0;
        List<Map<String, Object?>> lastPutTasks = const <Map<String, Object?>>[];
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
            'name': '大学物理（仅云端）',
            'mode': 'SCAVENGE',
            'enabled': true,
            'done': false,
            'lastSummary': '持续监控余量中',
            'targets': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'task-PHYS201-P1-P1-1',
                'courseCode': 'PHYS201',
                'courseName': '大学物理（仅云端）',
                'teachingClassId': 'P1',
                'outcome': 'NO_CAPACITY',
              },
            ],
          },
        ];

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
                  'error': 'gateway timeout',
                },
                status: 503,
              );
            }
            return _jsonUtf8(<String, Object?>{
              'ok': true,
              'running': false,
              'stopped': false,
              'stopReason': '',
              'totalTicks': 1,
              'taskCount': cloudTasks.length,
              'tasks': cloudTasks,
              'logs': const <Object?>[],
            });
          }
          if (p == '/v1/grab/queue' && req.method == 'PUT') {
            putCalls++;
            final body = jsonDecode(req.body) as Map<String, Object?>;
            lastPutTasks = (body['tasks'] as List<Object?>)
                .cast<Map<String, Object?>>();
            cloudTasks = lastPutTasks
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
              'totalTicks': 1,
              'taskCount': cloudTasks.length,
              'tasks': cloudTasks,
              'logs': const <Object?>[],
            });
          }
          return http.Response('Not Found: $p', 404);
        });

        final controller = (await tester.runAsync(
          () => _createDemoController(
            workerHttpClient: mockClient,
            assetBundle: _MemAssetBundle(rawAssets),
          ),
        ))!;
        addTearDown(controller.dispose);

        await tester.runAsync(
          () => controller.loginWithWorkerApiKey(
            workerUrl: 'https://worker.example.workers.dev',
            apiKey: 'cl_merge_ui_key',
            label: '主力云端网关',
          ),
        );
        await tester.runAsync(() => controller.refreshWorkerCloudState());

        // Enqueue only Math locally with updated scheduled time
        await tester.runAsync(
          () => controller.enqueueGrab(
            offer: const CourseOffer(id: 'MATH101', name: '高等数学'),
            section: const CourseSection(
              id: 'S1',
              courseId: 'MATH101',
              name: '01班',
            ),
            mode: GrabMode.SCHEDULED,
            startAtEpochSeconds: 1800088888,
          ),
        );

        await tester.pumpWidget(
          _wrapGrabApp(
            controller: controller,
            home: const GrabScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('合并同步到云端'),
          findsWidgets,
        );
        expect(
          find.textContaining('将更新本机任务并保留仅云端任务'),
          findsOneWidget,
        );
        expect(find.text('大学物理（仅云端）'), findsOneWidget);

        // Tap merge sync -> updates Math while preserving cloud-only Physics
        await tester.tap(find.byKey(const Key('grab-merge-sync-cloud-btn')));
        await tester.pumpAndSettle();

        expect(putCalls, 1);
        expect(
          lastPutTasks.map((t) => t['id']).toList(),
          <String>['task-MATH101-S1', 'task-PHYS201-P1'],
        );
        expect(lastPutTasks[0]['startAtEpochSeconds'], 1800088888);
        expect(find.text('大学物理（仅云端）'), findsOneWidget);

        // Simulate remote GET failure -> aborts without sending PUT
        failGrabGet = true;
        await tester.tap(find.byKey(const Key('grab-merge-sync-cloud-btn')));
        await tester.pumpAndSettle();

        expect(putCalls, 1);
        expect(controller.lastError, contains('合并同步已中止'));
        expect(find.textContaining('合并同步已中止'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
