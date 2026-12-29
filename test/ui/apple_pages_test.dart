import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/apple_courses_screen.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/apple/apple_schedule_screen.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/courses/grab_enqueue_sheet.dart';
import 'package:courselens/ui/grades/grades_screen.dart';
import 'package:courselens/ui/schedule/custom_course_sheet.dart';
import 'package:courselens/ui/schedule/schedule_settings_sheet.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'Apple pages widget test residency';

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

Future<AppController> _createDemoController({
  DateTime? fixedNow,
  bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
}) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    nowProvider: () => fixedNow ?? DateTime(2026, 3, 18, 9, 30),
    grabCourseEnabled: grabCourseEnabled,
  );
  await controller.bootstrap();
  return controller;
}

Widget _wrapGlassApp({
  required AppController controller,
  required Widget home,
  Brightness brightness = Brightness.light,
}) {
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
      theme: brightness == Brightness.dark
          ? CourseLensTheme.dark(liquidGlass: true)
          : CourseLensTheme.light(liquidGlass: true),
      home: CourseLensMotionScope(
        preference: MotionPreference.standard,
        child: LiquidGlassAmbientBackdrop(
          enabled: true,
          child: home,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppleCoursesScreen', () {
    for (final viewport in <(String, Size, Brightness)>[
      ('iPhone narrow light 390x844', const Size(390, 844), Brightness.light),
      ('iPhone narrow dark 390x844', const Size(390, 844), Brightness.dark),
      ('macOS wide light 1280x800', const Size(1280, 800), Brightness.light),
      ('macOS wide dark 1280x800', const Size(1280, 800), Brightness.dark),
    ]) {
      testWidgets(
        'renders cleanly with zero overflow across all sub-views (${viewport.$1})',
        (WidgetTester tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = viewport.$2;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final controller = (await tester.runAsync(_createDemoController))!;
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            _wrapGlassApp(
              controller: controller,
              home: const AppleCoursesScreen(),
              brightness: viewport.$3,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('课程'), findsOneWidget);
          expect(
            find.byKey(const Key('apple-courses-hero-card')),
            findsOneWidget,
          );
          expect(find.text('编译原理与实践'), findsWidgets);
          expect(tester.takeException(), isNull);

          // 切换至「已选名单」
          await tester.tap(find.text('已选名单'));
          await tester.pumpAndSettle();
          expect(controller.coursesSubViewIndex, 1);
          expect(find.textContaining('学期已选/配课名单'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 切换至「空教室查询」并执行演示查询
          await tester.tap(find.text('空教室查询'));
          await tester.pumpAndSettle();
          expect(controller.coursesSubViewIndex, 2);
          await tester.ensureVisible(find.text('查询空闲教室'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('查询空闲教室'));
          await tester.pumpAndSettle();
          expect(controller.hasSearchedEmptyClassrooms, isTrue);
          expect(find.text('明德楼103'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 校验窄屏列表底部为悬浮液态玻璃底栏预留充足滚动留白
          if (viewport.$2.width <= CourseLensMetrics.desktopBreakpoint) {
            final listView = tester.widget<ListView>(
              find.descendant(
                of: find.byType(AppleCoursesScreen),
                matching: find.byType(ListView),
              ),
            );
            final resolvedPad =
                listView.padding?.resolve(TextDirection.ltr) ?? EdgeInsets.zero;
            expect(resolvedPad.bottom, greaterThanOrEqualTo(96.0));
          }
        },
      );
    }

    testWidgets(
      'supports search, only-available filter, expand section, grab enqueue sheet, and grab shortcut',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(
          () => _createDemoController(grabCourseEnabled: true),
        ))!;
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapGlassApp(
            controller: controller,
            home: const AppleCoursesScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // 满员课程 AI402 初始可见；开启「仅看有余量」后自动过滤掉满员课程
        expect(find.text('深度学习与大模型系统'), findsOneWidget);
        await tester.tap(find.text('仅看有余量'));
        await tester.pumpAndSettle();
        expect(find.text('深度学习与大模型系统'), findsNothing);
        expect(find.text('编译原理与实践'), findsWidgets);

        // 取消「仅看有余量」并使用关键词检索 AI402
        await tester.tap(find.text('仅看有余量'));
        await tester.pumpAndSettle();
        final keywordField = find.widgetWithText(TextField, '课程名 / 课程号');
        await tester.enterText(keywordField, '深度学习');
        await tester.tap(find.text('检索'));
        await tester.pumpAndSettle();
        expect(find.text('深度学习与大模型系统'), findsOneWidget);
        expect(find.text('音乐审美与数字声学'), findsNothing);

        // 展开教学班并打开抢课配置抽屉
        await tester.ensureVisible(find.text('深度学习与大模型系统'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('深度学习与大模型系统'));
        await tester.pumpAndSettle();
        expect(find.text('满员捡漏'), findsOneWidget);

        await tester.ensureVisible(find.text('满员捡漏'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('满员捡漏'));
        await tester.pumpAndSettle();
        expect(find.byType(GrabEnqueueSheet), findsOneWidget);

        // 关闭弹窗后测试头部抢课快捷胶囊
        Navigator.of(tester.element(find.byType(GrabEnqueueSheet))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('apple-courses-grab-shortcut')));
        await tester.pumpAndSettle();
        expect(controller.selectedTabIndex, CourseLensTabs.grab);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AppleScheduleScreen', () {
    for (final viewport in <(String, Size, Brightness)>[
      ('iPhone narrow light 390x844', const Size(390, 844), Brightness.light),
      ('iPhone narrow dark 390x844', const Size(390, 844), Brightness.dark),
      ('macOS wide light 1280x800', const Size(1280, 800), Brightness.light),
      ('macOS wide dark 1280x800', const Size(1280, 800), Brightness.dark),
    ]) {
      testWidgets(
        'renders cleanly with zero overflow and switches week/day/list views (${viewport.$1})',
        (WidgetTester tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = viewport.$2;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final controller = (await tester.runAsync(_createDemoController))!;
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            _wrapGlassApp(
              controller: controller,
              home: const AppleScheduleScreen(),
              brightness: viewport.$3,
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('apple-schedule-week-capsule')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('apple-schedule-timetable-grid')),
            findsOneWidget,
          );

          // Apple HIG 性能规范：课表网格内部不得堆叠重度 BackdropFilter
          expect(
            find.descendant(
              of: find.byKey(const Key('apple-schedule-timetable-grid')),
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );

          // 宽屏展示右侧联动栏，窄屏展示极简今日条且顶部总高度克制（课表网格首屏立即可见）
          if (viewport.$2.width >= CourseLensMetrics.splitViewBreakpoint) {
            expect(
              find.byKey(const Key('apple-desktop-today-rail')),
              findsOneWidget,
            );
          } else {
            expect(
              find.byKey(const Key('apple-mobile-today-glance-strip')),
              findsOneWidget,
            );
            final gridTop = tester
                .getTopLeft(
                  find.byKey(const Key('apple-schedule-timetable-grid')),
                )
                .dy;
            expect(
              gridTop,
              lessThan(220.0),
              reason: 'iPhone 窄屏顶部导航区必须精简，确保首屏即见大面积课表网格',
            );
            final listView = tester.widget<ListView>(
              find.descendant(
                of: find.byType(AppleScheduleScreen),
                matching: find.byType(ListView),
              ),
            );
            final resolvedPad =
                listView.padding?.resolve(TextDirection.ltr) ?? EdgeInsets.zero;
            expect(resolvedPad.bottom, greaterThanOrEqualTo(112.0));
          }
          expect(tester.takeException(), isNull);

          // 切换至「日视图」
          await tester.tap(find.text('日视图'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('apple-schedule-day-view')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // 切换至「列表视图」
          await tester.tap(find.text('列表视图'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('apple-schedule-list-view')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // 切回「周视图」
          await tester.tap(find.text('周视图'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('apple-schedule-timetable-grid')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'supports week navigation, week quick-picker, non-current toggle, and modal sheets',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapGlassApp(
            controller: controller,
            home: const AppleScheduleScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final initialWeek = controller.currentWeek;

        // 下一周 / 上一周胶囊导航
        await tester.tap(find.byKey(const Key('apple-schedule-next-week')));
        await tester.pumpAndSettle();
        expect(controller.currentWeek, initialWeek + 1);

        // 离开本周后出现「本周」快捷返回胶囊
        if (controller.actualCurrentWeek != null) {
          expect(
            find.byKey(const Key('apple-schedule-jump-today-week')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('apple-schedule-jump-today-week')),
          );
          await tester.pumpAndSettle();
          expect(controller.currentWeek, controller.actualCurrentWeek);
        } else {
          await tester.tap(find.byKey(const Key('apple-schedule-prev-week')));
          await tester.pumpAndSettle();
          expect(controller.currentWeek, initialWeek);
        }

        // 展开周次速选条并切换到第 5 周
        await tester.tap(find.byKey(const Key('apple-schedule-week-selector')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('apple-schedule-week-strip')),
          findsOneWidget,
        );
        await tester.tap(find.text('5周'));
        await tester.pumpAndSettle();
        expect(controller.currentWeek, 5);

        // 切换「显示非本周课程」
        expect(controller.showNonCurrentWeekCourses, isFalse);
        await tester.tap(find.text('显示非本周课程'));
        await tester.pumpAndSettle();
        expect(controller.showNonCurrentWeekCourses, isTrue);

        // 打开自定义课程抽屉
        await tester.tap(find.byKey(const Key('apple-schedule-add-custom')));
        await tester.pumpAndSettle();
        expect(find.byType(CustomCourseSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(CustomCourseSheet))).pop();
        await tester.pumpAndSettle();

        // 打开课表设置抽屉
        await tester.tap(find.byKey(const Key('apple-schedule-settings')));
        await tester.pumpAndSettle();
        expect(find.byType(ScheduleSettingsSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(ScheduleSettingsSheet))).pop();
        await tester.pumpAndSettle();

        // 打开 .ics 导出预检确认弹窗
        await tester.tap(find.byKey(const Key('apple-schedule-export-ics')));
        await tester.pumpAndSettle();
        expect(find.text('确认导出 .ics 日历文件'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // 点击课表中的课程块弹出液态玻璃课程详情抽屉
        final weekEntries = controller.entriesForWeek(controller.currentWeek);
        if (weekEntries.isNotEmpty) {
          final firstCourseName = weekEntries.first.name;
          final tileFinder = find.descendant(
            of: find.byKey(const Key('apple-schedule-timetable-grid')),
            matching: find.text(firstCourseName),
          );
          if (tileFinder.evaluate().isNotEmpty) {
            await tester.ensureVisible(tileFinder.first);
            await tester.pumpAndSettle();
            await tester.tap(tileFinder.first);
            await tester.pumpAndSettle();
            expect(find.text('星期与节次'), findsOneWidget);
            Navigator.of(tester.element(find.text('星期与节次'))).pop();
            await tester.pumpAndSettle();
          }
        }

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'consolidates secondary actions into apple-schedule-more-menu on narrow iPhone viewport',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapGlassApp(
            controller: controller,
            home: const AppleScheduleScreen(),
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();

        final moreButton = find.byKey(const Key('apple-schedule-more-menu'));
        expect(moreButton, findsOneWidget);

        // 1. 切换「显示非本周课程」
        expect(controller.showNonCurrentWeekCourses, isFalse);
        await tester.tap(moreButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('显示非本周课程'));
        await tester.pumpAndSettle();
        expect(controller.showNonCurrentWeekCourses, isTrue);

        // 2. 打开「作息与周数设置」抽屉
        await tester.tap(moreButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('作息与周数设置'));
        await tester.pumpAndSettle();
        expect(find.byType(ScheduleSettingsSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(ScheduleSettingsSheet))).pop();
        await tester.pumpAndSettle();

        // 3. 打开「导出 .ics 日历」确认弹窗
        await tester.tap(moreButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('导出 .ics 日历'));
        await tester.pumpAndSettle();
        expect(find.text('确认导出 .ics 日历文件'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'aligns desktop toolbar controls right and keeps schedule top buttons unified at 36pt on a single row',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(980, 720);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        // 1. 课程页顶栏右侧玻璃操作胶囊必须紧贴右边缘，而非紧挨标题
        await tester.pumpWidget(
          _wrapGlassApp(
            controller: controller,
            home: const AppleCoursesScreen(),
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();

        final coursesRefreshRight = tester
            .getTopRight(find.byKey(const Key('apple-courses-refresh-button')))
            .dx;
        final coursesSegRect = tester.getRect(
          find.byKey(const Key('apple-courses-segmented-control')),
        );
        final coursesRefreshRect = tester.getRect(
          find.byKey(const Key('apple-courses-refresh-button')),
        );
        expect(
          coursesRefreshRight,
          greaterThan(900.0),
          reason: 'macOS 宽屏顶栏操作组必须右对齐到窗口右侧',
        );
        expect(coursesSegRect.height, closeTo(36.0, 0.5));
        expect(
          (coursesSegRect.center.dy - coursesRefreshRect.center.dy).abs(),
          lessThan(1.5),
          reason: 'macOS 宽屏课程页分段控制器与右侧玻璃按钮应处于同一顶栏水平基线',
        );
        expect(tester.takeException(), isNull);

        // 2. 课表页 980px 宽屏：周次、视图分段与右侧操作簇在同一行且高度统一为 36pt，零溢出
        await tester.pumpWidget(
          _wrapGlassApp(
            controller: controller,
            home: const AppleScheduleScreen(),
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();

        final weekRect = tester.getRect(
          find.byKey(const Key('apple-schedule-week-capsule')),
        );
        final segRect = tester.getRect(
          find.byKey(const Key('apple-schedule-view-toggle')),
        );
        final addRect = tester.getRect(
          find.byKey(const Key('apple-schedule-add-custom')),
        );
        final scheduleRefreshRight = tester
            .getTopRight(find.byKey(const Key('apple-schedule-refresh')))
            .dx;

        expect(weekRect.height, closeTo(36.0, 0.5));
        expect(segRect.height, closeTo(36.0, 0.5));
        expect((weekRect.center.dy - segRect.center.dy).abs(), lessThan(1.5));
        expect((weekRect.center.dy - addRect.center.dy).abs(), lessThan(1.5));
        expect(
          (coursesRefreshRect.center.dy - addRect.center.dy).abs(),
          lessThan(1.5),
          reason: '课程页与课表页的 macOS 顶栏按钮必须对齐在同一竖向基线',
        );
        expect(
          (coursesRefreshRight - scheduleRefreshRight).abs(),
          lessThan(2.0),
          reason: '课程页与课表页的顶栏右侧操作胶囊必须对齐在同一右边缘',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Apple Liquid Glass top toolbar flicker regression', () {
    testWidgets(
      'courses, schedule, and grades top segmented pills keep stable bounds, glide smoothly, and suppress InkWell highlight flash',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1040, 680);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);

        Future<void> verifyTopSegmentedControl({
          required Widget screen,
          required Key controlKey,
          required List<String> taps,
        }) async {
          await tester.pumpWidget(
            _wrapGlassApp(
              controller: controller,
              home: screen,
              brightness: Brightness.light,
            ),
          );
          await tester.pumpAndSettle();

          final controlFinder = find.byKey(controlKey);
          expect(controlFinder, findsOneWidget);

          final initialRect = tester.getRect(controlFinder);

          // 1. InkWell 禁用默认灰底 highlight / splash，杜绝点击瞬间闪灰
          final inkWells = tester.widgetList<InkWell>(
            find.descendant(
              of: controlFinder,
              matching: find.byType(InkWell),
            ),
          );
          expect(inkWells, isNotEmpty);
          for (final inkWell in inkWells) {
            expect(inkWell.highlightColor, Colors.transparent);
            expect(inkWell.splashColor, Colors.transparent);
          }

          // 2. BackdropFilter 位于独立兄弟层，不直接包裹可交互前景按钮
          final backdropFinder = find.descendant(
            of: controlFinder,
            matching: find.byType(BackdropFilter),
          );
          expect(backdropFinder, findsOneWidget);
          expect(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );

          // 3. 依次切换各分段并包含中途快速连切，校验外框宽/位置零抖动且滑块平滑插值
          final thumbFinder = find.descendant(
            of: controlFinder,
            matching: find.byKey(
              const ValueKey<String>('liquid-glass-intrinsic-thumb'),
            ),
          );
          expect(thumbFinder, findsOneWidget);

          for (var i = 0; i < taps.length; i++) {
            final label = taps[i];
            final beforeThumb = tester.getRect(thumbFinder);
            await tester.tap(
              find.descendant(
                of: controlFinder,
                matching: find.text(label),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 55));

            final midRect = tester.getRect(controlFinder);
            expect(
              (midRect.width - initialRect.width).abs(),
              lessThan(0.5),
              reason: '$controlKey width must not jump mid-switch ($label)',
            );
            expect(
              (midRect.left - initialRect.left).abs(),
              lessThan(0.5),
              reason: '$controlKey x-offset must not jump mid-switch ($label)',
            );

            final midThumb = tester.getRect(thumbFinder);
            expect(
              midThumb.width,
              greaterThan(0),
              reason: 'sliding thumb must remain visible mid-switch ($label)',
            );

            await tester.pump(const Duration(milliseconds: 60));
            final midRect2 = tester.getRect(controlFinder);
            expect(
              (midRect2.width - initialRect.width).abs(),
              lessThan(0.5),
            );

            // 验证中段切换与最终收敛
            await tester.pumpAndSettle();
            final endRect = tester.getRect(controlFinder);
            final endThumb = tester.getRect(thumbFinder);
            expect((endRect.width - initialRect.width).abs(), lessThan(0.5));
            expect(
              (endThumb.left - beforeThumb.left).abs(),
              greaterThan(4.0),
              reason: 'thumb should move to newly selected segment ($label)',
            );
            expect(tester.takeException(), isNull);
          }
        }

        await verifyTopSegmentedControl(
          screen: const AppleCoursesScreen(),
          controlKey: const Key('apple-courses-segmented-control'),
          taps: const <String>['已选名单', '空教室查询', '自主选课'],
        );

        await verifyTopSegmentedControl(
          screen: const AppleScheduleScreen(),
          controlKey: const Key('apple-schedule-view-toggle'),
          taps: const <String>['日视图', '列表视图', '周视图'],
        );

        final examsLabel = controller.exams.isEmpty
            ? '考试安排'
            : '考试安排(${controller.exams.length})';
        await verifyTopSegmentedControl(
          screen: const GradesScreen(),
          controlKey: const Key('apple-grades-segmented-control'),
          taps: <String>[examsLabel, '学业进度', '成绩单'],
        );
      },
    );

    testWidgets(
      'AppleGlassShell tab switches between courses, schedule, and grades never push an OpacityLayer over top BackdropFilters',
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1040, 680);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = (await tester.runAsync(_createDemoController))!;
        addTearDown(controller.dispose);
        await tester.runAsync(
          () => controller.updateAppleGlassPreference(AppleGlassPreference.auto),
        );

        await tester.pumpWidget(CourseLensApp(controller: controller));
        await tester.pumpAndSettle();

        expect(find.byType(AppleGlassShell), findsOneWidget);

        final tabControlKeys = <int, Key>{
          CourseLensTabs.courses: const Key('apple-courses-segmented-control'),
          CourseLensTabs.schedule: const Key('apple-schedule-view-toggle'),
          CourseLensTabs.academic: const Key('apple-grades-segmented-control'),
        };

        for (final tabIndex in const <int>[
          CourseLensTabs.courses,
          CourseLensTabs.schedule,
          CourseLensTabs.academic,
          CourseLensTabs.courses,
          CourseLensTabs.academic,
          CourseLensTabs.schedule,
        ]) {
          controller.selectTab(tabIndex);
          await tester.pump();
          final controlFinder = find.byKey(tabControlKeys[tabIndex]!);
          for (var step = 0; step < 5; step++) {
            final ancestorFades = tester.widgetList<FadeTransition>(
              find.ancestor(
                of: controlFinder,
                matching: find.byType(FadeTransition),
              ),
            );
            expect(ancestorFades, isNotEmpty);
            for (final fade in ancestorFades) {
              expect(
                fade.opacity.value,
                1.0,
                reason:
                    'AppleGlassShell must keep all ancestor FadeTransitions at 1.0 (tab=$tabIndex, step=$step) to prevent BackdropFilter flicker',
              );
            }
            await tester.pump(const Duration(milliseconds: 40));
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
