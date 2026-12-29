import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/apple/apple_schedule_screen.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/schedule/custom_course_sheet.dart';
import 'package:courselens/ui/settings/settings_components.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'UI 优化回归测试常驻服务';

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
  ThemeMode initialTheme = ThemeMode.system,
  DateTime? fixedNow,
  Map<String, Object> initialPreferences = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
    'cl.apple_glass_preference': 'off',
    ...initialPreferences,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    nowProvider: () => fixedNow ?? DateTime(2025, 11, 15, 10, 30),
  );
  await controller.bootstrap();
  if (initialTheme != ThemeMode.system) {
    await controller.updateThemeMode(initialTheme);
  }
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final systemId in <String?>['ZF', null, 'unknown']) {
    testWidgets('settings reload restores saved system $systemId', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = AccountProfile(
        schoolId: 'saved',
        schoolName: 'Saved university',
        accountKey: 'student',
        academicBaseUrl: 'https://saved.example.edu/jwglxt',
        systemId: systemId ?? 'AUTO',
      );
      final controller = (await tester.runAsync(
        () => _createController(
          initialPreferences: <String, Object>{
            'cl.demo_mode': false,
            if (systemId != null) ...<String, Object>{
              'cl.accounts': jsonEncode(<Object>[
                profile.copyWith(accountKey: 'other', systemId: 'QZ').toJson(),
                profile.toJson(),
              ]),
              'cl.active_account': profile.compositeId,
            },
          },
        ),
      ))!;
      addTearDown(controller.dispose);
      expect(controller.isDemoMode, isTrue);
      controller.openSettings();
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();
      final dropdown = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<AcademicSystem> &&
            widget.decoration.labelText == '教务系统类型',
      );
      expect(dropdown, findsOneWidget);
      expect(
        tester.state<FormFieldState<AcademicSystem>>(dropdown).value,
        systemId == 'ZF' ? AcademicSystem.ZF : AcademicSystem.AUTO,
      );
      expect(tester.takeException(), isNull);
    });
  }


  testWidgets('settings reload restores saved worker protocol and URL', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const savedWorkerUrl = 'https://saved-session.example.workers.dev';
    final profile = AccountProfile(
      schoolId: 'saved',
      schoolName: 'Saved university',
      accountKey: 'student',
      academicBaseUrl: 'https://saved.example.edu/jwglxt',
      workerUrl: savedWorkerUrl,
      systemId: 'ZF',
    );
    final controller = (await tester.runAsync(
      () => _createController(
        initialPreferences: <String, Object>{
          'cl.demo_mode': false,
          'cl.accounts': jsonEncode(<Object>[profile.toJson()]),
          'cl.active_account': profile.compositeId,
        },
      ),
    ))!;
    addTearDown(controller.dispose);
    expect(controller.isDemoMode, isTrue);
    controller.openSettings();
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    final workerUrlField = find.widgetWithText(TextField, '有状态 Worker 网关地址');
    expect(workerUrlField, findsOneWidget);
    expect(
      tester.widget<TextField>(workerUrlField).controller?.text,
      equals(savedWorkerUrl),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 375x812 浅色暖纸与深色暖炭模式遍历五大标签页及子视图零溢出零异常',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(
      () => _createController(initialTheme: ThemeMode.light),
    ))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    Future<void> walkAllTabsAndSubviews(Brightness expectedBrightness) async {
      final ctx = tester.element(find.byType(AppleGlassBottomBar));
      expect(Theme.of(ctx).brightness, expectedBrightness);
      expect(
        ctx.clColors.canvas,
        expectedBrightness == Brightness.dark
            ? CourseLensColors.dark.canvas
            : CourseLensColors.light.canvas,
      );

      for (var tab = 0; tab < CourseLensTabs.totalPages; tab++) {
        controller.selectTab(tab);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'tab=$tab brightness=$expectedBrightness threw exception',
        );
      }

      // 课程页：切换已选名单与空教室查询子视图
      controller.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('已选名单'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('空教室查询'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 学业页：切换考试安排与学业进度子视图
      controller.selectTab(CourseLensTabs.academic);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('考试安排'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('学业进度'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await walkAllTabsAndSubviews(Brightness.light);

    await tester.runAsync(() => controller.updateThemeMode(ThemeMode.dark));
    await tester.pumpAndSettle();
    await walkAllTabsAndSubviews(Brightness.dark);
  });

  testWidgets('桌面宽屏 1280x900 暖石侧边栏一键循环切换外观主题并在深色模式下零异常渲染',
      (WidgetTester tester) async {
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

    Finder findSidebarBrandAsset(String expectedAsset) {
      return find.descendant(
        of: find.byType(AppleGlassSidebar),
        matching: find.byWidgetPredicate((Widget widget) {
          if (widget is! Image) return false;
          final provider = widget.image;
          return provider is AssetImage && provider.assetName == expectedAsset;
        }),
      );
    }

    expect(find.byType(AppleGlassSidebar), findsOneWidget);
    expect(find.text('外观：跟随系统'), findsOneWidget);

    await tester.tap(find.text('外观：跟随系统'));
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.light);
    expect(find.text('外观：浅色模式'), findsOneWidget);
    expect(
      findSidebarBrandAsset('assets/brand/brand_mark.png'),
      findsOneWidget,
    );

    await tester.tap(find.text('外观：浅色模式'));
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.dark);
    expect(find.text('外观：深色模式'), findsOneWidget);
    expect(
      findSidebarBrandAsset('assets/brand/brand_mark_dark.png'),
      findsOneWidget,
    );

    for (var tab = 0; tab < CourseLensTabs.totalPages; tab++) {
      controller.selectTab(tab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.text('外观：深色模式'));
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.system);
    expect(find.text('外观：跟随系统'), findsOneWidget);
  });

  testWidgets('桌面宽屏 1280x900 课表呈现「今日概览 + 周课表」联动双栏，点击表头可同步右侧日程',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    final controller = (await tester.runAsync(
      () => _createController(fixedNow: DateTime(2025, 11, 10, 9, 0)),
    ))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('apple-desktop-today-rail')), findsOneWidget);
    expect(find.byKey(const Key('apple-mobile-today-glance-strip')), findsNothing);
    expect(tester.takeException(), isNull);

    // 点击周三表头切换右侧联动聚焦日
    await tester.tap(find.text('周三'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('apple-desktop-today-rail')),
        matching: find.textContaining('· 周三'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机窄屏 375x812 课表展示紧凑今日速览条并一屏铺满 7 日网格（无横向滚动），支持周/日切换与折叠周次条',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    controller.selectTab(1);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('apple-mobile-today-glance-strip')), findsOneWidget);
    expect(find.byKey(const Key('apple-desktop-today-rail')), findsNothing);

    // 默认折叠周次条且窄屏 7 日网格无需横向 SingleChildScrollView
    final horizontalScrolls = tester
        .widgetList<SingleChildScrollView>(
          find.descendant(
            of: find.byType(AppleScheduleScreen),
            matching: find.byType(SingleChildScrollView),
          ),
        )
        .where((s) => s.scrollDirection == Axis.horizontal)
        .toList();
    expect(horizontalScrolls, isEmpty);
    expect(tester.takeException(), isNull);

    // 展开折叠式周次条并跳转至第 2 周
    await tester.tap(find.byKey(const Key('apple-schedule-week-selector')));
    await tester.pumpAndSettle();
    expect(find.text('2周'), findsOneWidget);
    await tester.tap(find.text('2周'));
    await tester.pumpAndSettle();
    expect(controller.currentWeek, 2);
    expect(tester.takeException(), isNull);

    // 切换为日视图再切回周视图
    await tester.tap(find.text('日视图'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('周视图'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 375x812 学业页编辑风 GPA 总览与考试安排渲染完整无溢出',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    controller.selectTab(CourseLensTabs.academic);
    await tester.pumpAndSettle();

    expect(find.text('平均学分绩点 (GPA)'), findsOneWidget);
    expect(find.text('加权平均分'), findsOneWidget);
    expect(find.text('必修绩点'), findsOneWidget);
    expect(find.text('3.66'), findsOneWidget);
    expect(find.text('16.5'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.textContaining('考试安排'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('即将进行 / 待考安排').evaluate().isNotEmpty ||
          find.textContaining('历史已结束考试').evaluate().isNotEmpty ||
          find.text('暂无已公布的考试安排').evaluate().isNotEmpty,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面自定义课程抽屉随内容收缩，窗口变矮后仍可滚动保存', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1024, 620);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);
    final routeContext = GlobalKey();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppController>.value(
        value: controller,
        child: MaterialApp(
          theme: CourseLensTheme.light().copyWith(
            platform: TargetPlatform.macOS,
          ),
          home: Scaffold(key: routeContext),
        ),
      ),
    );
    showCustomCourseSheet(routeContext.currentContext!);
    await tester.pumpAndSettle();

    final sheet = find.byType(CustomCourseSheet);
    final title = find.text('添加自定义课程');
    final save = find.text('保存至课表');
    expect(
      tester.getTopLeft(title).dy - tester.getTopLeft(sheet).dy,
      lessThan(12),
      reason: 'The title should sit directly under the drag handle.',
    );
    expect(tester.getTopLeft(find.byType(BottomSheet)).dy, greaterThan(0));
    expect(
      tester.getBottomLeft(sheet).dy,
      closeTo(tester.view.physicalSize.height - 12, 1.0),
    );
    expect(save.hitTestable(), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '课程名称 *'),
      '布局回归测试课程',
    );
    tester.view.physicalSize = const Size(1024, 340);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsNothing);

    final form = find.descendant(
      of: sheet,
      matching: find.byType(SingleChildScrollView),
    );
    final titleTop = tester.getTopLeft(title);
    await tester.drag(form, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title), titleTop);
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(controller.customCourses.single.name, '布局回归测试课程');
  });

  testWidgets('窄屏 375x812 深色模式下自定义课程与作息设置弹窗（SheetScaffold）正常弹出零溢出',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(
      () => _createController(initialTheme: ThemeMode.dark),
    ))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    controller.selectTab(1);
    await tester.pumpAndSettle();

    // 打开自定义课程 Sheet
    await tester.tap(find.byTooltip('添加自定义课'));
    await tester.pumpAndSettle();
    expect(find.text('添加自定义课程'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('添加自定义课程'))).pop();
    await tester.pumpAndSettle();

    // 通过窄屏合并菜单打开作息与周数设置 Sheet
    await tester.tap(find.byKey(const Key('apple-schedule-more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('作息与周数设置'));
    await tester.pumpAndSettle();
    expect(find.text('学期与作息时间设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('学期与作息时间设置'))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('学期外今日概览不随浏览周变化，且不显示无效的「回今日」', (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    final controller = (await tester.runAsync(
      () => _createController(fixedNow: DateTime(2026, 11, 20, 10, 0)),
    ))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();
    expect(controller.actualCurrentWeek, isNull);

    for (final week in <int>[1, 2]) {
      controller.setCurrentWeek(week);
      await tester.pumpAndSettle();
      expect(find.text('今日不在本学期教学周内'), findsOneWidget);
      expect(find.textContaining('节课已全部结束'), findsNothing);
      expect(find.text('回今日'), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 375x812 课程详情弹窗按内容高度展示，不出现大片空白', (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();
    controller.selectTab(1);
    controller.setCurrentWeek(1);
    await tester.pumpAndSettle();

    await tester.tap(
      find
          .descendant(
            of: find.byType(AppleScheduleScreen),
            matching: find.text('高等数学'),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.text('星期与节次'), findsOneWidget);
    final sheetHeight = tester.getSize(find.byType(BottomSheet)).height;
    expect(sheetHeight, lessThan(812 * 0.75));
    expect(tester.takeException(), isNull);
  });

  testWidgets('选课页切换范围后已展开课程正常加载教学班，演示确认文案不提及真实请求', (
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
    controller.selectTab(0);
    await tester.pumpAndSettle();

    final geChip = find.text('通识选修课（演示沙盒）');
    final coreChip = find.text('主修/专业选修（演示沙盒）');

    await tester.tap(geChip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('音乐审美与数字声学'));
    await tester.pumpAndSettle();
    expect(find.text('通识晚间班'), findsOneWidget);

    await tester.tap(coreChip);
    await tester.pumpAndSettle();
    await tester.tap(geChip);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('音乐审美与数字声学'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(LiquidGlassButton, '选课'));
    await tester.pumpAndSettle();
    expect(find.textContaining('不会向教务系统发送请求'), findsOneWidget);
    expect(find.textContaining('正式发起选课请求'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新版设置页桌面宽屏展示左侧锚点目录、支持分区跳转且四象限主题零溢出', (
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

    controller.openSettings();
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    final rail = find.byKey(const Key('settings-section-rail'));
    expect(rail, findsOneWidget);
    expect(
      find.descendant(of: rail, matching: find.text('外观与体验')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: rail, matching: find.text('数据与诊断')),
      findsOneWidget,
    );

    // 点击左侧锚点目录跳转到「数据与诊断」，断言内容滚入视口且激活目录保持在「数据与诊断」
    bool isRailItemSelected(String label) {
      final semFinder = find.ancestor(
        of: find.descendant(of: rail, matching: find.text(label)),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        ),
      );
      return tester.widget<Semantics>(semFinder.first).properties.selected ==
          true;
    }

    await tester.tap(find.descendant(of: rail, matching: find.text('数据与诊断')));
    await tester.pumpAndSettle();
    final selfTestRect = tester.getRect(find.text('运行离线全链路自检'));
    final clearAllRect = tester.getRect(find.text('清除全部本地数据'));
    expect(selfTestRect.top, greaterThanOrEqualTo(0));
    expect(clearAllRect.bottom, lessThanOrEqualTo(900));
    expect(isRailItemSelected('数据与诊断'), isTrue);
    expect(isRailItemSelected('网络中继'), isFalse);

    await tester.tap(find.descendant(of: rail, matching: find.text('账号与连接')));
    await tester.pumpAndSettle();
    expect(isRailItemSelected('账号与连接'), isTrue);

    // 手动滚至底部时同样自动选中最终分区「数据与诊断」
    final listView = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(ListView),
    );
    await tester.drag(listView.first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(isRailItemSelected('数据与诊断'), isTrue);

    await tester.tap(find.descendant(of: rail, matching: find.text('账号与连接')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 遍历 2×2（亮/暗 × 经典 shadcn / Apple 液态玻璃）零溢出零异常
    for (final glassPref in <AppleGlassPreference>[
      AppleGlassPreference.reduced,
      AppleGlassPreference.auto,
    ]) {
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(glassPref),
      );
      for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
        await tester.runAsync(() => controller.updateThemeMode(mode));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'glass=$glassPref mode=$mode threw exception',
        );
      }
    }
  });

  testWidgets('桌面侧边栏在 1059px→1060px 展开时设置页左侧目录保持显示不消失', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);
    controller.openSettings();

    await tester.pumpWidget(CourseLensApp(controller: controller));

    // 低于 980px 时隐藏目录
    tester.view.physicalSize = const Size(979, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-section-rail')), findsNothing);
    expect(tester.takeException(), isNull);

    // 1059px（经典侧栏收起 64px）显示目录
    tester.view.physicalSize = const Size(1059, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-section-rail')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 1060px（经典侧栏展开 236px）目录仍保持显示且零溢出
    tester.view.physicalSize = const Size(1060, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-section-rail')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Apple 液态玻璃模式 1060px 同样保持目录且零溢出
    await tester.runAsync(
      () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-section-rail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏协议选择与课前提醒提前时长在经典与液态玻璃主题下均支持纯键盘 Tab/Enter/Space 操作', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);

    for (final glassPref in <AppleGlassPreference>[
      AppleGlassPreference.reduced,
      AppleGlassPreference.auto,
    ]) {
      final controller = (await tester.runAsync(_createController))!;
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(glassPref),
      );
      await tester.runAsync(
        () => controller.updateReminderSettings(enabled: true, leadMinutes: 15),
      );
      controller.openSettings();

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      Future<void> tabUntilLabelFocused(String label) async {
        final targetText = find.text(label);
        expect(targetText, findsOneWidget);
        final targetInkWell = find.ancestor(
          of: targetText,
          matching: find.byType(InkWell),
        );
        expect(targetInkWell, findsWidgets);
        final inkWellElement = tester.element(targetInkWell.first);
        var matched = false;
        for (var i = 0; i < 120; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final primary = FocusManager.instance.primaryFocus;
          if (primary?.context != null &&
              (primary!.context == inkWellElement ||
                  find
                      .descendant(
                        of: targetInkWell.first,
                        matching: find.byElementPredicate(
                          (e) => e == primary.context,
                        ),
                      )
                      .evaluate()
                      .isNotEmpty)) {
            matched = true;
            break;
          }
        }
        expect(
          matched,
          isTrue,
          reason: 'Tab should reach "$label" (glass=$glassPref)',
        );
        // 验证存在可见聚焦框
        final focusDecor = find.ancestor(
          of: targetText,
          matching: find.byWidgetPredicate((w) {
            if (w is! DecoratedBox ||
                w.position != DecorationPosition.foreground) {
              return false;
            }
            final dec = w.decoration;
            return dec is BoxDecoration && dec.border != null;
          }),
        );
        expect(
          focusDecor,
          findsWidgets,
          reason: '"$label" should show a visible focus ring (glass=$glassPref)',
        );
      }

      // 1. 纯键盘 Tab 至窄屏协议栏「CAS 统一认证」，Enter 激活
      await tabUntilLabelFocused('CAS 统一认证');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.textContaining('CAS 统一认证地址'), findsOneWidget);

      // 继续 Tab 至「Worker API Key 托管」，Space 激活
      await tabUntilLabelFocused('Worker API Key 托管');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Worker API Key'), findsOneWidget);

      // 2. 纯键盘 Tab 至课前提醒提前时长「30 分」，Space 激活，再 Tab/Enter 切换
      await tabUntilLabelFocused('30 分');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(controller.reminderLeadMinutes, 30);

      await tabUntilLabelFocused('10 分');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.reminderLeadMinutes, 10);

      expect(tester.takeException(), isNull);
      controller.dispose();
    }
  });

  testWidgets('精简动效模式下窄屏协议条无滑块位移且桌面目录跳转立即定位无滚动动画', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.updateMotionPreference(MotionPreference.reduced),
    );
    controller.openSettings();

    // 1. 窄屏下 SettingsProtocolBar 与 Apple LiquidGlassSegmentedControl 均不使用 AnimatedAlign 滑动
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    final protocolBar = find.byType(SettingsProtocolBar<LoginProtocolMode>);
    expect(protocolBar, findsOneWidget);
    expect(
      find.descendant(of: protocolBar, matching: find.byType(AnimatedAlign)),
      findsNothing,
    );

    await tester.runAsync(
      () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: protocolBar, matching: find.byType(AnimatedAlign)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(LiquidGlassSegmentedControl<ThemeMode>),
        matching: find.byType(AnimatedAlign),
      ),
      findsNothing,
    );

    // 2. 桌面宽屏下点击目录「数据与诊断」，单帧内直接到位（无滚动动画延迟）
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    final rail = find.byKey(const Key('settings-section-rail'));
    await tester.tap(find.descendant(of: rail, matching: find.text('数据与诊断')));
    await tester.pump();
    final clearAllRect = tester.getRect(find.text('清除全部本地数据'));
    expect(clearAllRect.bottom, lessThanOrEqualTo(900));
    expect(tester.takeException(), isNull);
  });

  testWidgets('通过键盘切换「界面动效」跨标准/精简边界时焦点保留在当前激活选项且 Tab 顺序连续', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 900);

    for (final glassPref in <AppleGlassPreference>[
      AppleGlassPreference.reduced,
      AppleGlassPreference.auto,
    ]) {
      final controller = (await tester.runAsync(_createController))!;
      await tester.runAsync(
        () => controller.updateAppleGlassPreference(glassPref),
      );
      controller.openSettings();

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      bool isOptionFocused(String label) {
        final targetInkWell = find.ancestor(
          of: find.text(label),
          matching: find.byType(InkWell),
        );
        if (targetInkWell.evaluate().isEmpty) return false;
        final inkWellElement = tester.element(targetInkWell.first);
        final primary = FocusManager.instance.primaryFocus;
        if (primary?.context == null) return false;
        return primary!.context == inkWellElement ||
            find
                .descendant(
                  of: targetInkWell.first,
                  matching: find.byElementPredicate(
                    (e) => e == primary.context,
                  ),
                )
                .evaluate()
                .isNotEmpty;
      }

      // 用 Tab 导航到「精简」（初始为标准动效）
      var reachedReduced = false;
      for (var i = 0; i < 140; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (isOptionFocused('精简')) {
          reachedReduced = true;
          break;
        }
      }
      expect(
        reachedReduced,
        isTrue,
        reason: 'Tab should reach 精简 (glass=$glassPref)',
      );

      // 1. Standard -> Reduced：Space 激活后焦点仍留在「精简」
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(controller.motionPreference, MotionPreference.reduced);
      expect(
        isOptionFocused('精简'),
        isTrue,
        reason: 'Focus must stay on 精简 after Standard -> Reduced (glass=$glassPref)',
      );

      // 紧接着按一次 Tab 应直接到达下一项「关闭」
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        isOptionFocused('关闭'),
        isTrue,
        reason: 'Next Tab after 精简 must focus 关闭 (glass=$glassPref)',
      );

      // 2. Reduced -> Off：Enter 激活后焦点仍留在「关闭」
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(controller.motionPreference, MotionPreference.off);
      expect(
        isOptionFocused('关闭'),
        isTrue,
        reason: 'Focus must stay on 关闭 after Reduced -> Off (glass=$glassPref)',
      );

      // 3. Shift+Tab 回到「标准」，Space 激活跨回 Standard 后焦点仍留在「标准」
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        isOptionFocused('标准'),
        isTrue,
        reason: 'Shift+Tab twice from 关闭 must focus 标准 (glass=$glassPref)',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(controller.motionPreference, MotionPreference.standard);
      expect(
        isOptionFocused('标准'),
        isTrue,
        reason: 'Focus must stay on 标准 after Off -> Standard (glass=$glassPref)',
      );

      // 紧接着按一次 Tab 应直接到达「精简」
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        isOptionFocused('精简'),
        isTrue,
        reason: 'Next Tab after 标准 must focus 精简 (glass=$glassPref)',
      );

      expect(tester.takeException(), isNull);
      controller.dispose();
    }
  });

  testWidgets('新版设置页手机窄屏 375x812 隐藏锚点目录、协议三段切换、可选学校折叠与课前提醒时长正常', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(375, 812);

    final controller = (await tester.runAsync(_createController))!;
    addTearDown(controller.dispose);

    controller.openSettings();
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    // 手机窄屏不渲染桌面锚点目录
    expect(find.byKey(const Key('settings-section-rail')), findsNothing);

    // 协议三段切换无溢出且可无缝切至 CAS 与 Worker
    expect(find.text('正方原生直连 (jwglxt)'), findsOneWidget);
    expect(find.text('CAS 统一认证'), findsOneWidget);
    expect(find.text('Worker API Key 托管'), findsOneWidget);

    await tester.tap(find.text('CAS 统一认证'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CAS 统一认证地址'), findsOneWidget);

    await tester.tap(find.text('正方原生直连 (jwglxt)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CAS 统一认证地址'), findsNothing);

    // 可选学校名称与代号默认折叠，点击展开
    expect(find.widgetWithText(TextField, '高校名称（选填）'), findsNothing);
    final optionalToggle = find.text('自定义高校名称与代号（可选）');
    await tester.ensureVisible(optionalToggle);
    await tester.tap(optionalToggle);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '高校名称（选填）'), findsOneWidget);
    expect(find.widgetWithText(TextField, '学校代号（选填）'), findsOneWidget);

    // 开启本地课前提醒后展示四档分段提前时长
    final reminderRow = find.text('开启本地课前通知提醒');
    await tester.ensureVisible(reminderRow);
    await tester.pumpAndSettle();
    await tester.tap(reminderRow);
    await tester.pumpAndSettle();
    expect(controller.remindersEnabled, isTrue);
    expect(find.text('提前提醒时长'), findsOneWidget);
    expect(find.text('15 分'), findsOneWidget);
    expect(find.text('30 分'), findsOneWidget);

    await tester.ensureVisible(find.text('30 分'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 分'));
    await tester.pumpAndSettle();
    expect(controller.reminderLeadMinutes, 30);

    // 手机端切换 Apple Liquid Glass 深/浅色模式零溢出零异常
    await tester.runAsync(
      () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => controller.updateThemeMode(ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
