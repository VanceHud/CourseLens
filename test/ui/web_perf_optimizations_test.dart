import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart' show GbkCodec;
import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/data/runtime/apple_window_bridge.dart';
import 'package:courselens/ui/core/active_tab_controller.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '测试环境常驻服务';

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
  Future<void> ensureInitialized() async {}

  @override
  Future<int> syncCourseReminders(List<CourseReminder> reminders) async => 0;

  @override
  Future<void> clearCourseReminders() async {}
}

Future<AppController> _createDemoController() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
    'cl.demo_mode': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    notifications: _NoopNotificationService(),
    residency: _NoopResidencyService(),
  );
  await controller.bootstrap();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppController 派生缓存与修订版本分流', () {
    test('课表与成绩派生 getter 重复读取命中同一缓存实例并在变更后失效', () async {
      final controller = await _createDemoController();
      addTearDown(controller.dispose);

      final items1 = controller.allDisplayItems;
      final items2 = controller.allDisplayItems;
      expect(identical(items1, items2), isTrue);

      final week1a = controller.activeDisplayItemsForWeek(1);
      final week1b = controller.activeDisplayItemsForWeek(1);
      expect(identical(week1a, week1b), isTrue);

      final grid1a = controller.gridDisplayItemsForWeek(1);
      final grid1b = controller.gridDisplayItemsForWeek(1);
      expect(identical(grid1a, grid1b), isTrue);

      final placements1a = controller.weekPlacements(1);
      final placements1b = controller.weekPlacements(1);
      expect(identical(placements1a, placements1b), isTrue);

      final grades1 = controller.filteredGrades;
      final grades2 = controller.filteredGrades;
      expect(identical(grades1, grades2), isTrue);

      final summary1 = controller.filteredGradeSummary;
      final summary2 = controller.filteredGradeSummary;
      expect(identical(summary1, summary2), isTrue);

      // 新增自定义课程后，allDisplayItems 与周派生缓存立即失效并反映新课
      await controller.upsertCustomCourse(
        CustomCourseItem(
          id: 'perf-test-course',
          name: '性能优化研讨',
          teacher: '张老师',
          location: '信息楼 302',
          day: 3,
          startPeriod: 5,
          endPeriod: 6,
          weeksText: '1-16周',
        ),
      );

      final itemsAfter = controller.allDisplayItems;
      expect(identical(items1, itemsAfter), isFalse);
      expect(itemsAfter.any((e) => e.ics.name == '性能优化研讨'), isTrue);

      final gridAfter = controller.gridDisplayItemsForWeek(1);
      expect(identical(grid1a, gridAfter), isFalse);
      expect(gridAfter.any((e) => e.ics.name == '性能优化研讨'), isTrue);

      // 切换成绩学期筛选后，成绩缓存立即失效
      if (controller.terms.isNotEmpty) {
        controller.setGradesTermFilter(controller.terms.first);
        final filteredAfter = controller.filteredGrades;
        expect(identical(grades1, filteredAfter), isFalse);
      }
    });

    test('纯导航切页仅递增 changeRevision 不递增 contentRevision，带锚点设置与数据变更同时递增',
        () async {
      final controller = await _createDemoController();
      addTearDown(controller.dispose);

      final change0 = controller.changeRevision;
      final content0 = controller.contentRevision;

      controller.selectTab(CourseLensTabs.courses);
      expect(controller.changeRevision, change0 + 1);
      expect(controller.contentRevision, content0);

      controller.openSettings();
      expect(controller.changeRevision, change0 + 2);
      expect(controller.contentRevision, content0);

      controller.openSettings(section: SettingsSectionTarget.ai);
      expect(controller.changeRevision, change0 + 3);
      expect(controller.contentRevision, content0 + 1);

      controller.setCurrentWeek(
        controller.currentWeek == 1 ? 2 : controller.currentWeek - 1,
      );
      expect(controller.changeRevision, change0 + 4);
      expect(controller.contentRevision, content0 + 2);
    });
  });

  group('ActiveAppControllerBuilder 离屏防重建与零开销切回', () {
    testWidgets('离屏屏蔽通知、切出零重建、无变更切回零重建、有变更切回立即同步', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cl.onboarding_completed': true,
        'cl.demo_mode': true,
      });
      final prefs = await PreferencesStore.open();
      final controller = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
      );
      addTearDown(controller.dispose);

      var buildCount = 0;
      var lastSeenWeek = -1;
      final isActiveNotifier = ValueNotifier<bool>(true);
      addTearDown(isActiveNotifier.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: CourseLensMotionScope(
              preference: MotionPreference.standard,
              child: ValueListenableBuilder<bool>(
                valueListenable: isActiveNotifier,
                child: ActiveAppControllerBuilder(
                  builder: (context, c) {
                    buildCount++;
                    lastSeenWeek = c.currentWeek;
                    return Text('week-${c.currentWeek}');
                  },
                ),
                builder: (_, isActive, child) => AppleNativeGlassScope(
                  isPageActive: isActive,
                  child: child!,
                ),
              ),
            ),
          ),
        ),
      );

      expect(buildCount, 1);
      expect(lastSeenWeek, controller.currentWeek);

      // 1. 纯导航切页不触发当前页重建
      controller.selectTab(CourseLensTabs.academic);
      await tester.pump();
      expect(buildCount, 1);

      // 2. 切出离屏：O(1) 返回缓存子树，零重建
      isActiveNotifier.value = false;
      await tester.pump();
      expect(buildCount, 1);

      // 3. 离屏期间发生业务变更：完全屏蔽重建
      final nextWeek = controller.currentWeek == 1 ? 2 : 1;
      controller.setCurrentWeek(nextWeek);
      await tester.pump();
      expect(buildCount, 1);

      // 4. 切回前台：发现 contentRevision 变化，立即以新数据重建一次
      isActiveNotifier.value = true;
      await tester.pump();
      expect(buildCount, 2);
      expect(lastSeenWeek, nextWeek);
      expect(find.text('week-$nextWeek'), findsOneWidget);

      // 5. 再次离屏并无变更切回：直接复用缓存子树，零重建
      isActiveNotifier.value = false;
      await tester.pump();
      isActiveNotifier.value = true;
      await tester.pump();
      expect(buildCount, 2);
    });
  });

  group('精简解码器与静态上海时区验证', () {
    test('GbkTextDecoder 与 CharsetTextDecoder 正确解码 UTF-8 / GBK / Latin-1 并安全回退',
        () {
      const gbkBytes = <int>[0xD6, 0xD0, 0xCE, 0xC4]; // "中文" in GBK
      final gbkEncoded = Uint8List.fromList(
        const GbkCodec().encode('教务系统课表'),
      );
      final utf8Encoded = Uint8List.fromList(utf8.encode('成绩单 GPA'));
      final latinEncoded = Uint8List.fromList(<int>[0x41, 0x42, 0x43]);

      for (final decoder in <TextDecoder>[
        const GbkTextDecoder(),
        const CharsetTextDecoder(),
      ]) {
        expect(decoder.decode(Uint8List.fromList(gbkBytes), 'gbk'), '中文');
        expect(decoder.decode(gbkEncoded, 'gb18030'), '教务系统课表');
        expect(decoder.decode(utf8Encoded, 'utf-8'), '成绩单 GPA');
        expect(decoder.decode(latinEncoded, 'iso-8859-1'), 'ABC');
        expect(decoder.decode(utf8Encoded, 'unknown-charset-xyz'), '成绩单 GPA');
      }
    });

    test('NotificationService 无需 latest_all 时区库即可初始化固定 UTC+8 Asia/Shanghai',
        () async {
      final service = NotificationService();
      await service.ensureInitialized();
      expect(tz.local.name, 'Asia/Shanghai');
      expect(tz.local.currentTimeZone.offset, const Duration(hours: 8));
      expect(tz.local.currentTimeZone.isDst, isFalse);
    });
  });
}
