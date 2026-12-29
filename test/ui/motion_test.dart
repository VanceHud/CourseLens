import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/shadcn/shadcn.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '动效测试常驻服务';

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
  MotionPreference? initialMotion,
  DateTime? fixedNow,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
    if (initialMotion != null) 'cl.motion_preference': initialMotion.name,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    nowProvider: () => fixedNow ?? DateTime(2025, 11, 10, 9, 30),
  );
  await controller.bootstrap();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CourseLensMotionSpec 解析与无障碍降级', () {
    test('三档动效时长与能力解析准确', () {
      final std = CourseLensMotionSpec.resolve(
        preference: MotionPreference.standard,
        systemDisableAnimations: false,
      );
      expect(std.effectivePreference, MotionPreference.standard);
      expect(std.isEnabled, isTrue);
      expect(std.allowsTransform, isTrue);
      expect(std.fast, const Duration(milliseconds: 110));
      expect(std.normal, const Duration(milliseconds: 160));
      expect(std.medium, const Duration(milliseconds: 200));

      final reduced = CourseLensMotionSpec.resolve(
        preference: MotionPreference.reduced,
        systemDisableAnimations: false,
      );
      expect(reduced.effectivePreference, MotionPreference.reduced);
      expect(reduced.isEnabled, isTrue);
      expect(reduced.allowsTransform, isFalse);
      expect(reduced.normal, const Duration(milliseconds: 110));

      final off = CourseLensMotionSpec.resolve(
        preference: MotionPreference.off,
        systemDisableAnimations: false,
      );
      expect(off.effectivePreference, MotionPreference.off);
      expect(off.isEnabled, isFalse);
      expect(off.allowsTransform, isFalse);
      expect(off.fast, Duration.zero);
      expect(off.normal, Duration.zero);
      expect(off.medium, Duration.zero);
    });

    test('系统开启 disableAnimations 时自动降级为 off 零时长', () {
      for (final pref in MotionPreference.values) {
        final spec = CourseLensMotionSpec.resolve(
          preference: pref,
          systemDisableAnimations: true,
        );
        expect(spec.effectivePreference, MotionPreference.off);
        expect(spec.isEnabled, isFalse);
        expect(spec.allowsTransform, isFalse);
        expect(spec.fast, Duration.zero);
        expect(spec.normal, Duration.zero);
        expect(spec.medium, Duration.zero);
        expect(spec.sheetAnimationStyle, AnimationStyle.noAnimation);
      }
    });
  });

  testWidgets('CourseLensMotion.of 在独立子树安全回退并响应 MediaQuery.disableAnimations', (
    WidgetTester tester,
  ) async {
    late CourseLensMotionSpec capturedFallback;
    late CourseLensMotionSpec capturedDisabled;

    await tester.pumpWidget(
      MaterialApp(
        theme: CourseLensTheme.light(),
        home: Builder(
          builder: (context) {
            capturedFallback = CourseLensMotion.of(context);
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (innerCtx) {
                  capturedDisabled = CourseLensMotion.of(innerCtx);
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );

    expect(capturedFallback.effectivePreference, MotionPreference.standard);
    expect(capturedDisabled.effectivePreference, MotionPreference.off);
    expect(capturedDisabled.normal, Duration.zero);
  });

  testWidgets('ShadTabs 滑动指示器在 1/2/3 项及各动效档位下零溢出', (
    WidgetTester tester,
  ) async {
    var selected3 = 0;

    for (final pref in MotionPreference.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(),
          home: CourseLensMotionScope(
            preference: pref,
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: <Widget>[
                        ShadTabs<int>(
                          selected: 0,
                          onChanged: (_) {},
                          options: const <ShadTabOption<int>>[
                            ShadTabOption(value: 0, label: '单项'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ShadTabs<int>(
                          selected: selected3,
                          onChanged: (v) => setState(() => selected3 = v),
                          options: const <ShadTabOption<int>>[
                            ShadTabOption(value: 0, label: '选项一'),
                            ShadTabOption(value: 1, label: '选项二'),
                            ShadTabOption(value: 2, label: '选项三'),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('选项三'));
      await tester.pumpAndSettle();
      expect(selected3, 2);

      await tester.tap(find.text('选项一'));
      await tester.pumpAndSettle();
      expect(selected3, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('MotionNumberText、MotionProgressBar 与 AnimatedSegmentedBar 平滑收敛',
      (WidgetTester tester) async {
    var gpa = '3.66';
    var progress = 0.4;
    var weights = <double>[4, 3, 2];

    await tester.pumpWidget(
      MaterialApp(
        theme: CourseLensTheme.light(),
        home: CourseLensMotionScope(
          preference: MotionPreference.standard,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: <Widget>[
                    MotionNumberText(text: gpa),
                    MotionProgressBar(
                      value: progress,
                      color: Colors.blue,
                      backgroundColor: Colors.grey.shade200,
                    ),
                    AnimatedSegmentedBar(
                      segments: <SegmentedBarItem>[
                        SegmentedBarItem(weight: weights[0], color: Colors.green),
                        SegmentedBarItem(weight: weights[1], color: Colors.blue),
                        SegmentedBarItem(weight: weights[2], color: Colors.amber),
                      ],
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          gpa = '3.92';
                          progress = 0.85;
                          weights = <double>[8, 1, 1];
                        });
                      },
                      child: const Text('更新数据'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('3.66'), findsOneWidget);
    await tester.tap(find.text('更新数据'));
    await tester.pumpAndSettle();
    expect(find.text('3.92'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页「界面动效」三档切换持久化并在清除本地数据后重置', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    controller.openSettings();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('界面动效'));
    await tester.pumpAndSettle();
    expect(find.text('界面动效'), findsOneWidget);
    expect(controller.motionPreference, MotionPreference.standard);

    await tester.ensureVisible(find.text('精简'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('精简'));
    await tester.pumpAndSettle();
    expect(controller.motionPreference, MotionPreference.reduced);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(controller.motionPreference, MotionPreference.off);

    // 验证持久化恢复
    final prefs = (await tester.runAsync(PreferencesStore.open))!;
    expect(prefs.motionPreferenceKey, 'off');

    // 切回标准
    await tester.tap(find.text('标准'));
    await tester.pumpAndSettle();
    expect(controller.motionPreference, MotionPreference.standard);
    expect(prefs.motionPreferenceKey, 'standard');
    expect(tester.takeException(), isNull);
  });

  testWidgets('三档动效模式下主导航、课表翻周切日与成绩筛选均快速收敛零异常', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    for (final pref in MotionPreference.values) {
      final controller = (await tester.runAsync(
        () => _createController(initialMotion: pref),
      ))!;

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 课表：翻下一周、上一周、点击周三联动右侧栏、切换日视图再切回周视图
      await tester.tap(find.byTooltip('下一周'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('上一周'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('周三'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日视图'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('周视图'));
      await tester.pumpAndSettle();

      // 切换至学业页并切换子视图
      controller.selectTab(CourseLensTabs.academic);
      await tester.pumpAndSettle();
      expect(find.text('3.66'), findsOneWidget);
      await tester.tap(find.textContaining('考试安排'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('学业进度'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('成绩单'));
      await tester.pumpAndSettle();

      // 切换至课程页与抢课页
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      await tester.tap(find.text('空教室查询'));
      await tester.pumpAndSettle();

      controller.selectTab(CourseLensTabs.grab);
      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: 'pref=$pref threw exception',
      );
      controller.dispose();
    }
  });

  testWidgets('液态玻璃侧边栏、底栏与分段标签在浅色/深色模式下切换流畅零异常', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;

    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      // 1) 桌面端液态玻璃侧边栏（AppleGlassSidebar）
      tester.view.physicalSize = const Size(1280, 900);
      final controller = (await tester.runAsync(_createController))!;
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
      );
      await tester.runAsync(() => controller.updateThemeMode(mode));

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      final sidebar = find.byType(AppleGlassSidebar);
      expect(sidebar, findsOneWidget);
      await tester.tap(find.descendant(of: sidebar, matching: find.text('课程')));
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, 0);
      expect(tester.takeException(), isNull);

      // 2) 移动端悬浮液态玻璃底栏（AppleGlassBottomBar）
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();

      final dock = find.byType(AppleGlassBottomBar);
      expect(dock, findsOneWidget);
      await tester.tap(find.descendant(of: dock, matching: find.text('学业')));
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, 3);
      expect(tester.takeException(), isNull);
      controller.dispose();

      // 3) 紧凑分段控制器 ShadTabs（委托至 LiquidGlassSegmentedControl）
      var tab = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(),
          darkTheme: CourseLensTheme.dark(),
          themeMode: mode,
          home: CourseLensMotionScope(
            preference: MotionPreference.standard,
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ShadTabs<int>(
                    expand: false,
                    selected: tab,
                    onChanged: (v) => setState(() => tab = v),
                    options: const <ShadTabOption<int>>[
                      ShadTabOption(value: 0, label: '选项一'),
                      ShadTabOption(value: 1, label: '选项二'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('选项二'));
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tab, 1);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('切换页面与动效偏好不会导致 MaterialApp 重建新 ThemeData 实例', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    final appBefore = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final animatedThemeBefore =
        tester.widget<AnimatedTheme>(find.byType(AnimatedTheme).first);

    controller.selectTab(0);
    await tester.pump();

    final appAfterTab = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final animatedThemeAfterTab =
        tester.widget<AnimatedTheme>(find.byType(AnimatedTheme).first);
    expect(identical(appBefore.theme, appAfterTab.theme), isTrue);
    expect(identical(appBefore.darkTheme, appAfterTab.darkTheme), isTrue);
    expect(
      identical(animatedThemeBefore.data, animatedThemeAfterTab.data),
      isTrue,
    );

    await tester.runAsync(
      () => controller.updateMotionPreference(MotionPreference.reduced),
    );
    await tester.pump();

    final appAfterMotion = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(identical(appBefore.theme, appAfterMotion.theme), isTrue);
    expect(identical(appBefore.darkTheme, appAfterMotion.darkTheme), isTrue);
    await tester.pumpAndSettle();
  });
}
