import 'dart:async';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/data/runtime/apple_window_bridge.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/apple_courses_screen.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/apple/apple_schedule_screen.dart';
import 'package:courselens/ui/core/adaptive_shell.dart';
import 'package:courselens/ui/core/status_header.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/grab/grab_screen.dart';
import 'package:courselens/ui/grades/gpa_simulator_sheet.dart';
import 'package:courselens/ui/grades/grades_screen.dart';
import 'package:courselens/ui/schedule/schedule_settings_sheet.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/shadcn/shadcn.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'Apple 液态玻璃外壳测试常驻服务';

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

Future<AppController> _createController({
  ThemeMode initialTheme = ThemeMode.light,
  AppleGlassPreference initialGlass = AppleGlassPreference.auto,
  bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.apple_glass_preference': initialGlass.name,
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    nowProvider: () => DateTime(2025, 11, 10, 9, 30),
    grabCourseEnabled: grabCourseEnabled,
  );
  await controller.bootstrap();
  if (initialTheme != ThemeMode.system) {
    await controller.updateThemeMode(initialTheme);
  }
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppleWindowBridge.resetCapabilitiesCacheForTest();
  });

  tearDown(() {
    AppleWindowBridge.resetCapabilitiesCacheForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppleWindowBridge.channel, null);
  });

  testWidgets(
    'iOS 窄屏默认启用 AppleGlassShell 悬浮胶囊底栏并路由 Tab 0/1 至 Apple 专属页（浅色/深色零异常）',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(
        () => _createController(
          initialTheme: ThemeMode.light,
          grabCourseEnabled: true,
        ),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(find.byKey(const Key('apple-glass-tab-lens')), findsOneWidget);
      expect(find.byType(LiquidGlassAmbientBackdrop), findsOneWidget);

      // 默认 Tab 1 -> AppleScheduleScreen；IndexedStack 中 Tab 0 -> AppleCoursesScreen
      expect(find.byType(AppleScheduleScreen), findsOneWidget);
      expect(
        find.byType(AppleCoursesScreen, skipOffstage: false),
        findsOneWidget,
      );

      // 点击底栏切换至「课程」Tab 0，验证 AppleCoursesScreen 完整上屏
      await tester.tap(
        find.descendant(
          of: find.byType(AppleGlassBottomBar),
          matching: find.text('课程'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppleCoursesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 遍历其余主标签页（浅色：课程·课表·AI·学业·抢课）+ 折叠设置页
      for (final label in const <String>['课表', 'AI', '学业', '抢课']) {
        await tester.tap(
          find.descendant(
            of: find.byType(AppleGlassBottomBar),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'light tab=$label');
      }
      // 折叠设置按钮可打开设置页并收起底栏
      await tester.tap(find.byKey(const Key('folded-settings-button')));
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.settings);
      expect(find.byType(AppleGlassBottomBar), findsNothing);
      expect(tester.takeException(), isNull);

      // 切换深色模式再次验证全部 6 页
      await tester.runAsync(() => controller.updateThemeMode(ThemeMode.dark));
      await tester.pumpAndSettle();
      for (var tab = 0; tab < CourseLensTabs.totalPages; tab++) {
        controller.selectTab(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'dark tab=$tab');
      }
    },
  );

  testWidgets(
    'macOS 宽屏启用 AppleGlassSidebar 保留红绿灯顶距，支持循环主题、窗口桥接同步与关闭回退 shadcn',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final syncedPayloads = <Map<Object?, Object?>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.setLiquidGlassMethod) {
          syncedPayloads.add(call.arguments as Map<Object?, Object?>);
          return null;
        }
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': false,
            'osMajorVersion': 15,
          };
        }
        return null;
      });

      final controller = (await tester.runAsync(
        () => _createController(initialTheme: ThemeMode.system),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(find.byType(AppleScheduleScreen), findsOneWidget);
      expect(
        find.byType(AppleCoursesScreen, skipOffstage: false),
        findsOneWidget,
      );

      // macOS 红绿灯安全顶距验证
      final insetFinder = find.byKey(const Key('apple-macos-titlebar-inset'));
      expect(insetFinder, findsOneWidget);
      expect(
        tester.getSize(insetFinder).height,
        AppleGlassSidebar.macOSTrafficLightInset,
      );

      // 验证 AppleWindowBridge.syncLiquidGlass 已同步 enabled=true
      expect(syncedPayloads, isNotEmpty);
      expect(syncedPayloads.last['enabled'], isTrue);

      // 点击侧栏切换到课程页，验证 AppleCoursesScreen 上屏
      await tester.tap(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.text('课程'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppleCoursesScreen), findsOneWidget);

      // 点击侧栏玻璃主题切换按钮（跟随系统 -> 浅色 -> 深色）
      await tester.tap(find.text('外观：跟随系统'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, ThemeMode.light);
      expect(find.text('外观：浅色模式'), findsOneWidget);

      await tester.tap(find.text('外观：浅色模式'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, ThemeMode.dark);
      expect(find.text('外观：深色模式'), findsOneWidget);
      expect(syncedPayloads.last['enabled'], isTrue);
      expect(syncedPayloads.last['isDark'], isTrue);

      // 切换柔光省电 -> 保留 AppleGlassSidebar & 页面，窗口透明材质同步为 enabled=false
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.reduced),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(find.byType(AppleCoursesScreen), findsOneWidget);
      expect(
        find.byType(AppleScheduleScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(syncedPayloads.last['enabled'], isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android 默认启用 AppleGlassShell 液态玻璃，支持切换柔光省电无模糊降级',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 全平台默认开启液态玻璃外观
      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(find.byType(AppleScheduleScreen), findsOneWidget);
      expect(
        find.byType(AppleCoursesScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppleGlassBottomBar),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );

      // 切换柔光省电：保留 AppleGlassShell 与 Apple 页面，关闭底栏 BackdropFilter
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.reduced),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(find.byType(AppleScheduleScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppleGlassBottomBar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS 26 支持原生液态玻璃时挂载真原生 NativeAppleTabBar，高对比度或柔光省电下自动降级为 AppleGlassBottomBar',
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

      Widget buildHarness({
        required bool highContrast,
        bool reducedEffects = false,
      }) {
        return MaterialApp(
          theme: CourseLensTheme.light(
            liquidGlass: true,
            reducedEffects: reducedEffects,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(highContrast: highContrast),
            child: child!,
          ),
          home: AdaptiveAppShell(
            selectedIndex: 0,
            onSelectTab: (_) {},
            grabEnabled: true,
            grabTaskCount: 3,
            isGrabRunning: true,
            isDemoMode: true,
            pages: const <Widget>[
              Center(child: Text('P0')),
              Center(child: Text('P1')),
              Center(child: Text('P2')),
              Center(child: Text('P3')),
              Center(child: Text('P4')),
            ],
          ),
        );
      }

      await tester.pumpWidget(buildHarness(highContrast: false));
      await tester.pumpAndSettle();

      expect(find.byType(NativeAppleTabBar), findsOneWidget);
      expect(find.byType(AppleGlassBottomBar), findsNothing);
      final uiKitView = tester.widget<UiKitView>(find.byType(UiKitView));
      expect(uiKitView.viewType, AppleWindowBridge.nativeTabBarViewType);
      final params = uiKitView.creationParams as Map<String, Object?>;
      expect(params['grabTaskCount'], 3);
      expect(params['isGrabRunning'], isTrue);
      final items = params['items'] as List<Object?>;
      expect(items, hasLength(5));
      expect((items[2] as Map<String, Object?>)['label'], 'AI');
      expect((items[4] as Map<String, Object?>)['label'], '抢课');
      expect(params['grabTabIndex'], CourseLensTabs.grab);
      expect(tester.takeException(), isNull);

      // 柔光省电模式禁用原生玻璃与 BackdropFilter，安全回退为无模糊 Flutter 底栏
      await tester.pumpWidget(
        buildHarness(highContrast: false, reducedEffects: true),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NativeAppleTabBar), findsNothing);
      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppleGlassBottomBar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // 高对比度模式禁用原生玻璃，安全回退为高对比 Flutter 底栏
      await tester.pumpWidget(buildHarness(highContrast: true));
      await tester.pumpAndSettle();
      expect(find.byType(NativeAppleTabBar), findsNothing);
      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'macOS 26 支持原生液态玻璃时浮动侧边栏挂载 NativeAppleGlassBackdrop，柔光省电下回退无模糊侧栏',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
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

      var selectedTab = 0;
      Widget buildMacShell({bool reducedEffects = false}) {
        return MaterialApp(
          theme: CourseLensTheme.dark(
            liquidGlass: true,
            reducedEffects: reducedEffects,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => AdaptiveAppShell(
              selectedIndex: selectedTab,
              onSelectTab: (idx) => setState(() => selectedTab = idx),
              grabEnabled: true,
              grabTaskCount: 2,
              isGrabRunning: false,
              isDemoMode: false,
              schoolName: '测试大学',
              studentName: '林同学',
              studentId: '20250001',
              pages: const <Widget>[
                Center(child: Text('P0')),
                Center(child: Text('P1')),
                Center(child: Text('P2')),
                Center(child: Text('P3')),
                Center(child: Text('P4')),
              ],
            ),
          ),
        );
      }

      await tester.pumpWidget(buildMacShell());
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(find.byType(NativeAppleGlassBackdrop), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.text('抢课'),
        ),
      );
      await tester.pumpAndSettle();
      expect(selectedTab, CourseLensTabs.grab);

      // 柔光省电回退为无原生玻璃、无 BackdropFilter 的轻量化侧边栏
      await tester.pumpWidget(buildMacShell(reducedEffects: true));
      await tester.pumpAndSettle();
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(find.byType(NativeAppleGlassBackdrop), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ShadCard / ShadTabs / StatusHeaderBanner / showShadSheet / showShadGlassDialog 在液态玻璃与 shadcn 模式下准确切换',
    (WidgetTester tester) async {
      var selectedTab = 0;

      Widget buildShowcase({
        required bool liquidGlass,
        required bool isDark,
        bool isBusy = false,
      }) {
        return MaterialApp(
          theme: isDark
              ? CourseLensTheme.dark(liquidGlass: liquidGlass)
              : CourseLensTheme.light(liquidGlass: liquidGlass),
          home: Scaffold(
            body: Builder(
              builder: (context) => SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    StatusHeaderBanner(
                      isDemoMode: true,
                      schoolName: '测试大学',
                      studentName: '林同学',
                      studentId: '20250001',
                      statusMessage: '已同步最新数据',
                      isBusy: isBusy,
                      showIdentityStrip: true,
                      showStatusMessage: true,
                    ),
                    const SizedBox(height: 12),
                    StatefulBuilder(
                      builder: (context, setState) => ShadTabs<int>(
                        selected: selectedTab,
                        onChanged: (v) => setState(() => selectedTab = v),
                        options: const <ShadTabOption<int>>[
                          ShadTabOption(value: 0, label: '已选课程'),
                          ShadTabOption(value: 1, label: '自主选课'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const ShadCard(
                      title: '学分概览',
                      description: '本学期已修课程统计',
                      elevated: true,
                      padding: EdgeInsets.all(14),
                      child: Text('18.5 学分'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => showShadSheet<void>(
                        context: context,
                        builder: (_) => const ShadSheetScaffold(
                          title: '玻璃抽屉标题',
                          subtitle: '副标题描述',
                          showCloseButton: true,
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('抽屉正文内容'),
                          ),
                        ),
                      ),
                      child: const Text('打开抽屉'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => showShadGlassDialog<void>(
                        context: context,
                        builder: (_) => const Text('玻璃弹窗内容'),
                      ),
                      child: const Text('打开弹窗'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1) 柔光省电模式 -> 仍使用统一液态玻璃布局，但零 BackdropFilter
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(reducedEffects: true),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const ShadCard(title: '玻璃卡片', child: Text('卡片正文')),
                  const SizedBox(height: 12),
                  ShadTabs<int>(
                    selected: selectedTab,
                    onChanged: (_) {},
                    options: const <ShadTabOption<int>>[
                      ShadTabOption<int>(value: 0, label: '已选课程'),
                      ShadTabOption<int>(value: 1, label: '自主选课'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlassSurface), findsWidgets);
      expect(find.byType(LiquidGlassSegmentedControl<int>), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      // 2) 开启液态玻璃（浅色 & 深色）
      for (final isDark in const <bool>[false, true]) {
        selectedTab = 0;
        await tester.pumpWidget(
          buildShowcase(liquidGlass: true, isDark: isDark),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LiquidGlassSegmentedControl<int>), findsOneWidget);
        // ShadCard 使用 LiquidGlassVariant.card 且内部不产生 BackdropFilter
        final cardFinder = find.byType(ShadCard);
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.byType(LiquidGlassSurface),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // 切换分段控件
        await tester.tap(find.text('自主选课'));
        await tester.pumpAndSettle();
        expect(selectedTab, 1);

        // 弹出液态玻璃抽屉
        await tester.tap(find.text('打开抽屉'));
        await tester.pumpAndSettle();
        expect(find.text('玻璃抽屉标题'), findsOneWidget);
        expect(find.text('抽屉正文内容'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('玻璃抽屉标题'), findsNothing);

        // 弹出液态玻璃弹窗
        await tester.tap(find.text('打开弹窗'));
        await tester.pumpAndSettle();
        expect(find.text('玻璃弹窗内容'), findsOneWidget);
        expect(find.byType(ShadGlassDialog), findsOneWidget);
        Navigator.of(tester.element(find.text('玻璃弹窗内容'))).pop();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // 3) StatusHeaderBanner isBusy=true 进度条在液态玻璃下渲染零异常
      await tester.pumpWidget(
        buildShowcase(liquidGlass: true, isDark: false, isBusy: true),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'macOS 窄窗口 (<= 720px) 在悬浮底栏布局下仍保留红绿灯顶部安全内边距',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(640, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassBottomBar), findsOneWidget);
      final narrowInset = tester.widget<Padding>(
        find.byKey(const Key('apple-macos-narrow-titlebar-inset')),
      );
      expect(
        narrowInset.padding,
        const EdgeInsets.only(top: AppleGlassSidebar.macOSTrafficLightInset),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS 窄屏全 5 个标签页均通栏延伸到底栏背后，且列表底部预留 >= 112pt 滚动留白',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(
        () => _createController(grabCourseEnabled: true),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      void expectEdgeToEdgeAndClearance(Type screenType) {
        final screenFinder = find.byType(screenType);
        expect(screenFinder, findsOneWidget);
        expect(tester.getBottomLeft(screenFinder).dy, 844.0);
        final listView = tester.widget<ListView>(
          find
              .descendant(
                of: screenFinder,
                matching: find.byType(ListView),
              )
              .first,
        );
        final resolved =
            listView.padding?.resolve(TextDirection.ltr) ?? EdgeInsets.zero;
        expect(
          resolved.bottom,
          greaterThanOrEqualTo(AppleGlassBottomBar.listBottomClearance),
        );
      }

      // Tab 1 (AppleScheduleScreen)
      expectEdgeToEdgeAndClearance(AppleScheduleScreen);

      // Tab 0 (AppleCoursesScreen)
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      expectEdgeToEdgeAndClearance(AppleCoursesScreen);

      // Tab 3 (GradesScreen)
      controller.selectTab(CourseLensTabs.academic);
      await tester.pumpAndSettle();
      expectEdgeToEdgeAndClearance(GradesScreen);

      // Tab 4 (GrabScreen)
      controller.selectTab(CourseLensTabs.grab);
      await tester.pumpAndSettle();
      expectEdgeToEdgeAndClearance(GrabScreen);

      // Tab 5 (SettingsScreen)
      controller.openSettings();
      await tester.pumpAndSettle();
      expectEdgeToEdgeAndClearance(SettingsScreen);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Windows 宽屏默认启用 AppleGlassSidebar（无 macOS 红绿灯顶距与原生窗口通道），支持柔光省电与经典简约切换',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var windowChannelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AppleWindowBridge.channel, (_) async {
        windowChannelCalls += 1;
        return null;
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(find.byType(NativeAppleGlassBackdrop), findsNothing);
      expect(find.byType(AppleScheduleScreen), findsOneWidget);
      expect(windowChannelCalls, 0);

      // 非 macOS 桌面侧栏不叠加 38pt 红绿灯安全顶距
      final insetFinder = find.byKey(const Key('apple-macos-titlebar-inset'));
      expect(insetFinder, findsOneWidget);
      expect(tester.getSize(insetFinder).height, 10.0);

      // 侧栏玻璃容器在默认模式下使用 Flutter BackdropFilter 降级渲染
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );

      // 切换柔光省电：保留 AppleGlassSidebar，关闭 BackdropFilter
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.reduced),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );

      // 切回标准液态玻璃：恢复 BackdropFilter
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppleGlassShell), findsOneWidget);
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS 26 全应用原生液态玻璃控件矩阵：顶栏胶囊、周次胶囊、分段切换、Pull-Down 菜单、回到本周按钮、设置开关与抽屉滑块协同工作并严格隔离后台页与弹窗',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      AppleWindowBridge.resetCapabilitiesCacheForTest();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(AppleWindowBridge.channel, null);
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 1. 课表页（默认激活页）：同时挂载底栏、周次胶囊与顶栏操作胶囊玻璃背景、视图切换原生分段控件与 Pull-Down 菜单
      expect(find.byType(NativeAppleTabBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-week-capsule')),
          matching: find.byType(NativeAppleGlassBackdrop),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-view-toggle')),
          matching: find.byType(NativeAppleSegmentedControl),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-more-menu')),
          matching: find.byType(NativeApplePullDownButton),
        ),
        findsOneWidget,
      );

      // 后台未激活标签页（如课程页、学业页）的 PlatformView 必须全部处于 Offstage
      expect(
        find.descendant(
          of: find.byType(AppleCoursesScreen, skipOffstage: false),
          matching: find.byType(UiKitView),
        ),
        findsNothing,
      );

      // 切换到非当前周时，「今」回到本周胶囊挂载原生 UIButton.Configuration.prominentGlass()
      final actualWeek = controller.actualCurrentWeek;
      if (actualWeek != null) {
        final targetWeek = actualWeek < controller.totalWeeks
            ? actualWeek + 1
            : actualWeek - 1;
        controller.setCurrentWeek(targetWeek);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('apple-schedule-jump-today-week')),
            matching: find.byType(NativeAppleGlassButton),
          ),
          findsOneWidget,
        );
      }

      // 2. 弹出「作息与周数设置」抽屉：主路由原生控件自动退居 Offstage，抽屉内总周数滑块挂载 NativeAppleSlider
      final hostContext = tester.element(find.byType(AppleScheduleScreen));
      unawaited(showScheduleSettingsSheet(hostContext));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('schedule-sheet-total-weeks-slider')),
          matching: find.byType(NativeAppleSlider),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(NativeAppleTabBar),
          matching: find.byType(UiKitView),
        ),
        findsNothing,
      );
      Navigator.of(
        tester.element(
          find.byKey(const Key('schedule-sheet-total-weeks-slider')),
        ),
      ).pop();
      await tester.pumpAndSettle();

      // 3. 进入设置页：开关挂载 NativeAppleSwitch，主题/质感/动效分段挂载 NativeAppleSegmentedControl
      controller.openSettings();
      await tester.pumpAndSettle();
      expect(find.byType(NativeAppleSwitch), findsWidgets);
      expect(find.byType(NativeAppleSegmentedControl), findsWidgets);

      // 4. 切换为柔光省电（AppleGlassPreference.reduced）：全部原生 PlatformView 安全卸载并回退 Flutter 控件
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.reduced),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNothing);
      expect(find.byType(NativeAppleSwitch), findsNothing);
      expect(find.byType(NativeAppleSegmentedControl), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'macOS 26 Tahoe 全应用原生液态玻璃：侧边栏、顶栏胶囊、分段轨道挂载 AppKitView，学期切换弹出原生 NSMenu',
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 820);
      AppleWindowBridge.resetCapabilitiesCacheForTest();
      final popupCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        }
        if (call.method == AppleWindowBridge.showPopupMenuMethod) {
          popupCalls.add(call);
          return 0;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(AppleWindowBridge.channel, null);
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // macOS 26 同时在侧边栏、周次胶囊、工具栏分段轨道与右侧操作胶囊挂载 AppKitView
      expect(
        find.descendant(
          of: find.byType(AppleGlassSidebar),
          matching: find.byType(AppKitView),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-week-capsule')),
          matching: find.byType(AppKitView),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-view-toggle')),
          matching: find.byType(AppKitView),
        ),
        findsOneWidget,
      );

      // 点击顶栏「切换学期」胶囊触发原生 AppKit NSMenu 通道调用
      if (controller.terms.isNotEmpty) {
        await tester.tap(find.byTooltip('切换学期'));
        await tester.pumpAndSettle();
        expect(popupCalls, hasLength(1));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS 26 顶部液态玻璃控件深度回归：统一 40pt 基线、原生玻璃无外层裁切/双阴影/缩放、无双层玻璃套娃、顶栏原生 SF Symbol 与懒加载隔离',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      AppleWindowBridge.resetCapabilitiesCacheForTest();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(AppleWindowBridge.channel, null);
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 1. 懒加载隔离：启动停留在课表页时，未访问过的后台标签页（课程、设置）不得实例化任何 UiKitView
      expect(
        find.descendant(
          of: find.byType(AppleCoursesScreen, skipOffstage: false),
          matching: find.byType(UiKitView, skipOffstage: false),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(SettingsScreen, skipOffstage: false),
          matching: find.byType(UiKitView, skipOffstage: false),
          skipOffstage: false,
        ),
        findsNothing,
      );

      // 2. 课表页顶部胶囊（周次胶囊、回到本周、右侧操作胶囊）统一为 40pt 且竖向居中对齐
      final weekCapsuleFinder = find.byKey(const Key('apple-schedule-week-capsule'));
      final clusterFinder = find.descendant(
        of: find.byType(AppleScheduleScreen),
        matching: find.byType(AppleToolbarGlassCluster),
      );
      final weekRectBefore = tester.getRect(weekCapsuleFinder);
      final clusterRectBefore = tester.getRect(clusterFinder);
      expect(weekRectBefore.height, closeTo(40.0, 0.5));
      expect(clusterRectBefore.height, closeTo(40.0, 0.5));
      expect((weekRectBefore.center.dy - clusterRectBefore.center.dy).abs(), lessThan(0.5));

      // 原生 UIGlassEffect 背景不能被外层 ClipRRect / ClipRSuperellipse / AnimatedScale 包裹
      final weekBackdrop = find.descendant(
        of: weekCapsuleFinder,
        matching: find.byType(NativeAppleGlassBackdrop),
      );
      expect(weekBackdrop, findsOneWidget);
      expect(
        find.ancestor(of: weekBackdrop, matching: find.byType(ClipRRect)),
        findsNothing,
      );
      expect(
        find.ancestor(of: weekBackdrop, matching: find.byType(ClipRSuperellipse)),
        findsNothing,
      );
      expect(
        find.ancestor(of: weekBackdrop, matching: find.byType(AnimatedScale)),
        findsNothing,
      );

      // 「•••」Pull-Down 菜单直接由原生 UIButton 绘制 SF Symbol 'ellipsis'
      final moreUiKit = tester.widget<UiKitView>(
        find.descendant(
          of: find.byKey(const Key('apple-schedule-more-menu')),
          matching: find.byType(UiKitView),
        ),
      );
      expect(
        (moreUiKit.creationParams as Map<String, Object?>)['sfSymbol'],
        'ellipsis',
      );

      // 视图分段控件预留完整 iOS 26 高度与放大透镜净空 (>= 44pt)
      final segRect = tester.getRect(
        find.byKey(const Key('apple-schedule-view-toggle')),
      );
      expect(segRect.height, greaterThanOrEqualTo(44.0));

      // 切到非当前周出现「今」原生玻璃胶囊：仍与周次胶囊严格对齐在 40pt 基线，无高度跳变
      final actualWeek = controller.actualCurrentWeek;
      if (actualWeek != null) {
        final targetWeek = actualWeek < controller.totalWeeks
            ? actualWeek + 1
            : actualWeek - 1;
        controller.setCurrentWeek(targetWeek);
        await tester.pumpAndSettle();

        final jumpFinder = find.byKey(const Key('apple-schedule-jump-today-week'));
        final jumpRect = tester.getRect(jumpFinder);
        final weekRectAfter = tester.getRect(weekCapsuleFinder);
        expect(jumpRect.height, closeTo(40.0, 0.5));
        expect((jumpRect.center.dy - weekRectAfter.center.dy).abs(), lessThan(0.5));
        expect((weekRectAfter.top - weekRectBefore.top).abs(), lessThan(0.5));
      }

      // 3. 切到课程页并向下滚动：ApplePageHeader 收缩但不嵌套外层玻璃胶囊（杜绝玻璃套玻璃）
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();

      final coursesHeaderFinder = find.descendant(
        of: find.byType(AppleCoursesScreen),
        matching: find.byType(ApplePageHeader),
      );
      final backdropsBeforeScroll = find
          .descendant(
            of: coursesHeaderFinder,
            matching: find.byType(NativeAppleGlassBackdrop),
          )
          .evaluate()
          .length;
      expect(backdropsBeforeScroll, 1);

      await tester.drag(
        find.descendant(
          of: find.byType(AppleCoursesScreen),
          matching: find.byType(ListView),
        ),
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<ApplePageHeader>(coursesHeaderFinder).isScrolled,
        isTrue,
      );
      final backdropsAfterScroll = find
          .descendant(
            of: coursesHeaderFinder,
            matching: find.byType(NativeAppleGlassBackdrop),
          )
          .evaluate()
          .length;
      expect(
        backdropsAfterScroll,
        backdropsBeforeScroll,
        reason: '滚动后 ApplePageHeader 不得再嵌套外层 NativeAppleGlassBackdrop',
      );
      // 悬浮顶栏布局挂载顶部 AppleScrollEdgeFade(isTop: true)
      expect(
        find.descendant(
          of: find.byType(AppleCoursesScreen),
          matching: find.byWidgetPredicate(
            (w) => w is AppleScrollEdgeFade && w.isTop,
          ),
        ),
        findsOneWidget,
      );

      // 4. 切到设置页并滚动：左返回胶囊 + 右状态胶囊始终保持独立，无外层双层套娃
      controller.openSettings();
      await tester.pumpAndSettle();

      final settingsHeaderFinder = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(ApplePageHeader),
      );
      final settingsBackdropsBefore = find
          .descendant(
            of: settingsHeaderFinder,
            matching: find.byType(NativeAppleGlassBackdrop),
          )
          .evaluate()
          .length;
      expect(settingsBackdropsBefore, 2);

      await tester.drag(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(ListView),
        ),
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<ApplePageHeader>(settingsHeaderFinder).isScrolled,
        isTrue,
      );
      expect(
        find
            .descendant(
              of: settingsHeaderFinder,
              matching: find.byType(NativeAppleGlassBackdrop),
            )
            .evaluate()
            .length,
        settingsBackdropsBefore,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'iOS 26 深色模式打开 GPA 模拟推演抽屉时挂起底层学业页 UiKitView 并完整渲染新课估分与目标反推',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      AppleWindowBridge.resetCapabilitiesCacheForTest();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AppleWindowBridge.channel, (call) async {
        if (call.method == AppleWindowBridge.getCapabilitiesMethod) {
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(AppleWindowBridge.channel, null);
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = (await tester.runAsync(
        () => _createController(initialTheme: ThemeMode.dark),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      controller.selectTab(CourseLensTabs.academic);
      await tester.pumpAndSettle();

      final gradesScreenFinder = find.byType(GradesScreen);
      final gradesViewsBefore = find
          .descendant(
            of: gradesScreenFinder,
            matching: find.byType(UiKitView),
          )
          .evaluate()
          .length;
      expect(gradesViewsBefore, greaterThanOrEqualTo(3));

      // 打开 GPA 模拟推演与多标准换算模态抽屉
      await tester.tap(find.byKey(const Key('grades-open-gpa-simulator-btn')));
      await tester.pumpAndSettle();

      final sheetFinder = find.byType(GpaSimulatorSheet);
      expect(sheetFinder, findsOneWidget);

      // 底层学业页与底栏的全部 UiKitView 必须进入 Offstage 挂起（零上屏 PlatformViewLayer），
      // 仅保留抽屉自身的原生 UISegmentedControl 与 UISlider
      expect(
        find.descendant(
          of: gradesScreenFinder,
          matching: find.byType(UiKitView),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheetFinder,
          matching: find.byType(UiKitView),
        ),
        findsWidgets,
      );

      // 滚动懒加载 ListView 并点击「加入推演列表」，验证按钮与推演课程列表完整可见且无布局异常
      final sheetScrollable = find.descendant(
        of: sheetFinder,
        matching: find.byType(Scrollable),
      );
      final addBtnFinder = find.byKey(const Key('gpa-sim-add-course-btn'));
      await tester.scrollUntilVisible(
        addBtnFinder,
        220,
        scrollable: sheetScrollable.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(addBtnFinder);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('新修叠加'),
        180,
        scrollable: sheetScrollable.first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('当前推演课程列表（1 门）'), findsOneWidget);
      expect(find.text('新修叠加'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 滚回顶部并切换至「目标 GPA 反推」模式，验证两处标签与反推横幅完整渲染
      final sheetSegFinder = find.descendant(
        of: sheetFinder,
        matching: find.byType(NativeAppleSegmentedControl),
      );
      await tester.scrollUntilVisible(
        sheetSegFinder,
        -220,
        scrollable: sheetScrollable.first,
      );
      await tester.pumpAndSettle();
      final sheetSeg = tester.widget<NativeAppleSegmentedControl>(sheetSegFinder);
      sheetSeg.onChanged(1);
      await tester.pumpAndSettle();

      expect(find.text('设定目标总 GPA 与剩余计划修读学分'), findsOneWidget);
      expect(find.textContaining('目标总 GPA：'), findsOneWidget);
      expect(find.textContaining('未来计划修读学分：'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 关闭抽屉后，学业页原生 UiKitView 零异常恢复上屏
      Navigator.of(tester.element(sheetFinder)).pop();
      await tester.pumpAndSettle();
      expect(
        find
            .descendant(
              of: gradesScreenFinder,
              matching: find.byType(UiKitView),
            )
            .evaluate()
            .length,
        gradesViewsBefore,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
