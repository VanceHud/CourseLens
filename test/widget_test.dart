import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:courselens/ui/state/self_test_runner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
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

Future<AppController> _createBootstrappedController({
  bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    grabCourseEnabled: grabCourseEnabled,
  );
  await controller.bootstrap();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('演示模式保存的开学日期不会被学期默认值覆盖，且不污染持久化 cl.semester_start', () async {
    final controller = await _createBootstrappedController();
    addTearDown(controller.dispose);
    expect(controller.isDemoMode, isTrue);

    final picked = SemesterStart(2025, 9, 8);
    expect(controller.semesterStart, isNot(picked));
    await controller.saveScheduleSettings(
      start: picked,
      weeks: controller.totalWeeks,
      periods: controller.periodTimes,
    );
    expect(controller.semesterStart, picked);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('cl.semester_start'), isNull);

    await controller.startDemoMode();
    expect(controller.semesterStart, isNot(picked));
  });

  testWidgets(
      '默认液态玻璃与经典简约模式下窄屏使用底栏、宽屏使用侧边栏',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = (await tester.runAsync(
      () => _createBootstrappedController(grabCourseEnabled: true),
    ))!;
    addTearDown(controller.dispose);

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    // 全平台默认启用液态玻璃导航壳
    expect(find.byType(AppleGlassBottomBar), findsOneWidget);
    expect(find.byType(AppleGlassSidebar), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    expect(find.byType(AppleGlassSidebar), findsOneWidget);
    expect(find.byType(AppleGlassBottomBar), findsNothing);
    expect(tester.takeException(), isNull);

    // 切换至柔光省电模式仍保留统一液态玻璃导航壳并关闭实时模糊
    await tester.runAsync(
      () => controller.updateAppleGlassPreference(AppleGlassPreference.reduced),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppleGlassSidebar), findsOneWidget);
    expect(find.byType(AppleGlassBottomBar), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    expect(find.byType(AppleGlassBottomBar), findsOneWidget);
    expect(find.byType(AppleGlassSidebar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('演示模式加载完整数据，五大标签页无溢出渲染并支持抢课沙盒单拍推进',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 840);

    final controller = (await tester.runAsync(
      () => _createBootstrappedController(grabCourseEnabled: true),
    ))!;
    addTearDown(controller.dispose);

    expect(controller.isDemoMode, isTrue);
    expect(controller.identity.name, '演示同学');
    expect(controller.schedule.entries.length, 5);
    expect(controller.gradeReport.grades.length, 5);
    expect(controller.exams.length, 2);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    // 遍历全部 6 个页面（5 个主标签 + 折叠设置页），验证零异常、零布局溢出
    for (var tab = 0; tab < CourseLensTabs.totalPages; tab++) {
      controller.selectTab(tab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // 校验成绩页 GPA 与学分汇总
    controller.selectTab(CourseLensTabs.academic);
    await tester.pumpAndSettle();
    expect(find.text('3.66'), findsOneWidget);
    expect(find.text('16.5'), findsOneWidget);

    // 校验抢课队列入队与两拍沙盒推进（第 1 拍余量不足 -> 第 2 拍成功抢入）
    final aiOffer =
        controller.courseOffers.firstWhere((o) => o.id == 'AI402');
    final sections = await controller.loadSectionsForCourse('AI402');
    await controller.enqueueGrab(
      offer: aiOffer,
      section: sections.first,
      mode: GrabMode.SCAVENGE,
    );
    controller.selectTab(CourseLensTabs.grab);
    await tester.pumpAndSettle();

    await controller.stepGrabOnce(nowEpochSeconds: 1800000000);
    await tester.pumpAndSettle();
    expect(
      controller.grabSnapshot.candidates.single.outcomeName,
      'NO_CAPACITY',
    );

    await controller.stepGrabOnce(nowEpochSeconds: 1800000015);
    await tester.pumpAndSettle();
    expect(
      controller.grabSnapshot.candidates.single.outcomeName,
      'SUCCEEDED',
    );
  });

  test('28 步离线全链路自检（SelfTestRunner）28/28 全部通过', () async {
    final results = await SelfTestRunner.runAll();
    expect(results.length, 28);
    for (final step in results) {
      expect(
        step.passed,
        isTrue,
        reason: 'Step #${step.index} (${step.title}) failed: ${step.detail}',
      );
    }
  });

  test('硬红线 6 架构纯度守卫：lib/core/ 零 Flutter 与零平台库导入', () {
    final coreDir = Directory('lib/core');
    expect(coreDir.existsSync(), isTrue);
    final dartFiles = coreDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(dartFiles, isNotEmpty);

    const forbidden = <String>[
      'package:flutter/',
      'dart:io',
      'dart:html',
      'dart:js_interop',
    ];
    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      for (final token in forbidden) {
        expect(
          content.contains(token),
          isFalse,
          reason: '${file.path} 违反硬红线 6，出现了禁止导入: $token',
        );
      }
    }
  });
}
