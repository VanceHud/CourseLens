import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/data/runtime/apple_window_bridge.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/ai/ai_action_card.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/core/adaptive_shell.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/courses/schedule_sandbox_sheet.dart';
import 'package:courselens/ui/grab/grab_screen.dart';
import 'package:courselens/ui/settings/cloud_tasks_sheet.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/state/ai_academic_tool_bridge.dart';
import 'package:courselens/ui/state/ai_controller.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:courselens/ui/state/self_test_runner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'test residency';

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
  Future<bool> requestPermission() async => true;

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

class _FakeIosLiveActivityBridge implements LiveActivityBridge {
  @override
  bool get isSupported => true;

  @override
  Future<LiveActivityStatus> getStatus() async => const LiveActivityStatus(
        supported: true,
        activitiesEnabled: true,
        courseActivityActive: false,
        grabActivityActive: false,
      );

  @override
  Future<CourseLiveActivityResult> startOrUpdateCourseActivity(
    GlanceSnapshot snapshot,
  ) async =>
      const CourseLiveActivityResult(
        active: true,
        phase: 'upcoming',
        courseName: '高等数学',
      );

  @override
  Future<bool> endCourseActivity() async => true;

  @override
  Future<bool> startOrUpdateGrabActivity(GrabLiveActivityPayload payload) async =>
      true;

  @override
  Future<bool> endGrabActivity({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly = false,
  }) async =>
      true;

  @override
  Future<bool> endAllActivities() async => true;
}

class _FakeGlanceBridge implements GlanceBridge {
  void Function(String tab)? onOpenTab;

  @override
  bool get isSupported => true;

  @override
  bool get ownsMacOsMenuBar => false;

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
    onOpenTab = onOpenWindow;
  }

  @override
  Future<void> updateSnapshot(
    GlanceSnapshot snapshot, {
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {}

  @override
  Future<void> setPreferences({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {}

  @override
  Future<void> clearSnapshot() async {}

  @override
  Future<GlanceDiagnostics?> getDiagnostics() async => null;

  @override
  Future<void> dispose() async {}
}

http.Response _jsonUtf8(Object body, {int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

Future<AppController> _createController({
  bool? grabCourseEnabled,
  http.Client? workerHttpClient,
  LiveActivityBridge? liveActivityBridge,
  GlanceBridge? glanceBridge,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    notifications: _NoopNotificationService(),
    residency: _NoopResidencyService(),
    workerHttpClient: workerHttpClient,
    liveActivityBridge: liveActivityBridge,
    glanceBridge: glanceBridge,
    nowProvider: () => DateTime(2026, 3, 18, 9, 30),
    grabCourseEnabled:
        grabCourseEnabled ?? CourseLensFeatures.grabCourseEnabled,
  );
  await controller.bootstrap();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppleWindowBridge.resetCapabilitiesCacheForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppleWindowBridge.channel, null);
  });

  test('源码编译期开关 CourseLensFeatures.grabCourseEnabled 静态可读', () {
    const expected = bool.fromEnvironment(
      'ENABLE_GRAB_COURSE',
      defaultValue: false,
    );
    expect(CourseLensFeatures.grabCourseEnabled, equals(expected));
  });

  testWidgets(
    '关闭态下底栏与侧边栏均缩为 4 格、不挂载 GrabScreen、拦截 selectTab 与深链并保留普通选课',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final glanceBridge = _FakeGlanceBridge();
      final controller = (await tester.runAsync(
        () => _createController(
          grabCourseEnabled: false,
          glanceBridge: glanceBridge,
        ),
      ))!;
      addTearDown(controller.dispose);

      expect(controller.isGrabFeatureEnabled, isFalse);

      // 1. 窄屏底栏：仅 4 个主 Tab，无「抢课」，且 GrabScreen 未挂载
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(find.byType(GrabScreen), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppleGlassBottomBar),
          matching: find.text('抢课'),
        ),
        findsNothing,
      );
      for (final label in const <String>['课程', '课表', 'AI', '学业']) {
        expect(
          find.descendant(
            of: find.byType(AppleGlassBottomBar),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }

      // 2. 宽屏侧边栏：同样无「抢课」入口
      tester.view.physicalSize = const Size(1280, 840);
      await tester.pumpAndSettle();
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.text('抢课'),
        ),
        findsNothing,
      );

      // 3. 逻辑层拦截：selectTab(grab) 不生效；深链 'grab' 回退到课表页
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.courses);

      controller.selectTab(CourseLensTabs.grab);
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.courses);

      glanceBridge.onOpenTab?.call('grab');
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.schedule);

      // 4. 课程页：隐藏抢课快捷按钮与「加入抢课 / 满员捡漏」，保留「加入沙盘」和「选课」
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('apple-courses-grab-shortcut')),
        findsNothing,
      );

      final firstOffer = controller.courseOffers.first;
      await tester.tap(find.text(firstOffer.name).first);
      await tester.pumpAndSettle();
      expect(find.text('加入抢课'), findsNothing);
      expect(find.text('满员捡漏'), findsNothing);
      expect(find.text('加入沙盘'), findsWidgets);
      expect(find.text('选课'), findsWidgets);

      // 5. 选课沙盘弹窗：隐藏「一键转入抢课队列」，保留「去课表查看排布」
      final sections = await tester.runAsync(
        () => controller.loadSectionsForCourse(firstOffer.id),
      );
      await tester.runAsync(
        () => controller.toggleSandboxCandidate(
          offer: firstOffer,
          section: sections!.first,
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: ScheduleSandboxSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sandbox-export-to-grab-btn')), findsNothing);
      expect(find.text('一键转入抢课队列'), findsNothing);
      expect(find.text('去课表查看排布'), findsOneWidget);
    },
  );

  testWidgets(
    'iOS 26+ 原生 UITabBar 在关闭态下仅下发 4 个标签且 grabTabIndex = -1',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        }
        return null;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(liquidGlass: true),
          home: AdaptiveAppShell(
            selectedIndex: CourseLensTabs.schedule,
            onSelectTab: (_) {},
            grabEnabled: false,
            grabTaskCount: 5,
            isGrabRunning: true,
            isDemoMode: true,
            pages: const <Widget>[
              Center(child: Text('P0')),
              Center(child: Text('P1')),
              Center(child: Text('P2')),
              Center(child: Text('P3')),
              SizedBox.shrink(),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final uiKitView = tester.widget<UiKitView>(find.byType(UiKitView));
      final params = uiKitView.creationParams as Map<String, Object?>;
      final items = params['items'] as List<Object?>;
      expect(items, hasLength(4));
      expect(params['grabTabIndex'], -1);
      expect(params['grabTaskCount'], 0);
      expect(params['isGrabRunning'], isFalse);
      expect(
        items.any((e) => (e as Map<String, Object?>)['label'] == '抢课'),
        isFalse,
      );
    },
  );

  testWidgets(
    '关闭态下云端刷新零请求 /v1/grab，CloudTasksSheet 与 SettingsScreen 隐藏全部抢课项',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      var grabEndpointHits = 0;
      const workerUrl = 'https://flag-worker.example.workers.dev';
      final client = MockClient((req) async {
        final p = req.url.path;
        if (p.startsWith('/v1/grab') || p.contains('/grab:')) {
          grabEndpointHits += 1;
          return _jsonUtf8(
            <String, Object?>{
              'status': 'FEATURE_DISABLED',
              'error': '云端抢课功能已关闭',
            },
            status: 403,
          );
        }
        if (p == '/v1/session') {
          return _jsonUtf8(<String, Object?>{
            'ok': true,
            'authenticated': true,
            'alive': true,
            'systemId': 'ZF',
            'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
            'username': '20250001',
            'identity': <String, String>{
              'name': '测试同学',
              'studentId': '20250001',
            },
            'capabilities': <String>['proxy', 'cloud-tasks', 'webhook', 'monitor'],
            'grabEnabled': false,
            'grabRunning': false,
          });
        }
        if (p == '/v1/tasks') {
          return _jsonUtf8(<String, Object?>{
            'ok': true,
            'lazyKeepaliveActive': true,
            'hasPasswordAuth': true,
            'grabEnabled': false,
            'grabRunning': false,
            'activeTaskCount': 0,
            'tasks': <Map<String, Object?>>[
              <String, Object?>{
                'taskId': 'monitor:grades',
                'type': 'MONITOR_GRADES',
                'title': '成绩变动定时检测',
                'enabled': false,
                'status': 'DISABLED',
                'intervalSec': 1800,
              },
            ],
          });
        }
        if (p == '/v1/webhook') {
          return _jsonUtf8(<String, Object?>{
            'ok': true,
            'configured': false,
            'enabled': false,
            'provider': 'auto',
          });
        }
        if (p == '/v1/monitor') {
          return _jsonUtf8(<String, Object?>{
            'ok': true,
            'grades': <String, Object?>{'enabled': false, 'intervalSec': 1800},
            'exams': <String, Object?>{'enabled': false, 'intervalSec': 3600},
            'schedule': <String, Object?>{'enabled': false, 'intervalSec': 3600},
          });
        }
        if (p == '/v1/cache') {
          return _jsonUtf8(<String, Object?>{'ok': true, 'enabled': true});
        }
        if (p == '/v1/calendar/config') {
          return _jsonUtf8(<String, Object?>{'ok': true, 'enabled': false});
        }
        if (p == '/v1/proxy') {
          return _jsonUtf8(<String, Object?>{
            'status': 200,
            'finalUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
            'headers': const <String, Object?>{},
            'bodyBase64': base64Encode(utf8.encode('{"kbList":[],"items":[]}')),
          });
        }
        return _jsonUtf8(<String, Object?>{'status': 'NOT_FOUND'}, status: 404);
      });

      final controller = (await tester.runAsync(
        () => _createController(
          grabCourseEnabled: false,
          workerHttpClient: client,
          liveActivityBridge: _FakeIosLiveActivityBridge(),
        ),
      ))!;
      addTearDown(controller.dispose);

      await tester.runAsync(
        () => controller.loginWithWorkerApiKey(
          workerUrl: workerUrl,
          apiKey: 'cl_flag_test_key',
        ),
      );
      await tester.runAsync(() => controller.refreshWorkerCloudState());

      // 本地与云端抢课操作均被守卫拦截，零 /v1/grab 网络请求
      expect(await tester.runAsync(() => controller.syncLocalGrabQueueToCloud()), isNull);
      expect(await tester.runAsync(() => controller.startCloudGrabConfirmed()), isNull);
      expect(await tester.runAsync(() => controller.loadCloudTaskDetail('grab:x')), isNull);
      expect(await tester.runAsync(() => controller.triggerCloudTaskNow('grab:x', confirmed: true)), isNull);
      expect(await tester.runAsync(() => controller.deleteCloudTaskById('grab:x')), isFalse);
      expect(grabEndpointHits, equals(0));

      // CloudTasksSheet 不渲染云端抢课分区
      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: CloudTasksSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('成绩变动定时检测'), findsOneWidget);
      expect(find.textContaining('云端无人值守抢课'), findsNothing);
      expect(find.text('启动云端抢课'), findsNothing);

      // SettingsScreen 隐藏灵动岛抢课开关与 Webhook 抢课芯片
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(430, 1800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<ChangeNotifier>>[
            ChangeNotifierProvider<AppController>.value(value: controller),
            ChangeNotifierProvider<AiController>.value(value: controller.ai),
          ],
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-grab-live-activity-switch')), findsNothing);
      expect(find.text('抢课成功通知'), findsNothing);
      expect(find.text('抢课异常告警'), findsNothing);
    },
  );

  testWidgets(
    '关闭态下 AI 工具清单移除 propose_enqueue_grab，桥接与历史提案卡片安全拦截',
    (WidgetTester tester) async {
      // 工具注册表与系统提示词校验
      final offTools = AiToolRegistry.toOpenAiToolsJson(grabCourseEnabled: false);
      final onTools = AiToolRegistry.toOpenAiToolsJson(grabCourseEnabled: true);
      expect(
        offTools.any((t) => (t['function'] as Map)['name'] == 'propose_enqueue_grab'),
        isFalse,
      );
      expect(
        onTools.any((t) => (t['function'] as Map)['name'] == 'propose_enqueue_grab'),
        isTrue,
      );

      final offPrompt = const AiSystemContext(
        todayText: '2026-03-18（周三）',
        schoolName: '测试大学',
        isDemoMode: true,
        activeTermId: '2025-2026-2',
        currentWeek: 3,
        grabCourseEnabled: false,
      ).buildSystemPrompt();
      expect(offPrompt.contains('加入抢课队列'), isFalse);

      // 桥接层拒绝生成与执行抢课提案
      final controller = (await tester.runAsync(
        () => _createController(grabCourseEnabled: false),
      ))!;
      addTearDown(controller.dispose);
      final bridge = AiAcademicToolBridge(controller);
      final toolRes = await tester.runAsync(
        () => bridge.executeTool('propose_enqueue_grab', <String, dynamic>{
          'course_id': 'AI402',
          'mode': 'SCAVENGE',
        }),
      );
      expect(toolRes!.isError, isTrue);
      expect(toolRes.proposal, isNull);
      expect(toolRes.outputJson, contains('FEATURE_DISABLED'));

      final legacyProposal = AiActionProposal(
        id: 'legacy-grab-1',
        kind: AiActionKind.enqueueGrab,
        title: '加入抢课队列：人工智能导论',
        subtitle: 'AI402-01',
        payload: const <String, Object?>{
          'courseId': 'AI402',
          'sectionId': 'AI402-01',
          'mode': 'SCAVENGE',
        },
      );
      final execRes = await tester.runAsync(
        () => bridge.executeConfirmedProposal(legacyProposal),
      );
      expect(execRes!.ok, isFalse);
      expect(controller.grabSnapshot.taskCount, 0);

      // 历史持久化卡片禁用确认且不渲染「前往抢课队列」
      await tester.pumpWidget(
        MultiProvider(
          providers: <ChangeNotifierProvider<ChangeNotifier>>[
            ChangeNotifierProvider<AppController>.value(value: controller),
            ChangeNotifierProvider<AiController>.value(value: controller.ai),
          ],
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  AiActionCard(messageId: 'm1', proposal: legacyProposal),
                  AiActionCard(
                    messageId: 'm2',
                    proposal: AiActionProposal(
                      id: 'legacy-grab-2',
                      kind: AiActionKind.enqueueGrab,
                      title: '加入抢课队列：人工智能导论',
                      subtitle: 'AI402-01',
                      status: AiActionProposalStatus.confirmed,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('当前版本未启用抢课功能'), findsOneWidget);
      expect(find.byKey(const Key('ai-proposal-confirm-legacy-grab-1')), findsNothing);
      expect(find.text('前往抢课队列'), findsNothing);
    },
  );

  test('SelfTestRunner 在关闭态与开启态下均 28/28 全部通过', () async {
    final offResults = await SelfTestRunner.runAll(grabCourseEnabled: false);
    expect(offResults.length, 28);
    expect(offResults.every((s) => s.passed), isTrue);
    expect(offResults.any((s) => s.title.contains('抢课队列')), isFalse);

    final onResults = await SelfTestRunner.runAll(grabCourseEnabled: true);
    expect(onResults.length, 28);
    expect(onResults.every((s) => s.passed), isTrue);
    expect(onResults.any((s) => s.title.contains('抢课队列')), isTrue);
  });
}
