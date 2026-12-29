import 'package:courselens/cli/cli_args.dart';
import 'package:courselens/cli/cli_formatters.dart';
import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/ai/ai_action_card.dart';
import 'package:courselens/ui/state/ai_academic_tool_bridge.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'noop';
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

Future<AppController> _bootDemoController({
  bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _NoopResidencyService(),
    grabCourseEnabled: grabCourseEnabled,
  );
  await controller.bootstrap();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CLI 解析器与格式化器支持默认关闭的 worker monitor --schedule 与 --kind schedule', () {
    final invSet = CliArgs.parse(<String>[
      'worker',
      'monitor',
      'set',
      '--schedule',
      'on',
      '--interval',
      '1800',
    ]);
    expect(invSet.command, CliCommandKind.workerMonitorSet);
    expect(invSet.monitorSchedule, isTrue);
    expect(invSet.monitorGrades, isNull);
    expect(invSet.monitorExams, isNull);
    expect(invSet.intervalSec, 1800);

    final invCheck = CliArgs.parse(<String>[
      'worker',
      'monitor',
      'check',
      '--kind',
      'schedule',
    ]);
    expect(invCheck.command, CliCommandKind.workerMonitorCheck);
    expect(invCheck.monitorKind, 'schedule');

    const status = WorkerMonitorStatus(
      grades: WorkerSingleMonitorView(taskId: 'monitor:grades', kind: 'grades'),
      exams: WorkerSingleMonitorView(
        taskId: 'monitor:exams',
        kind: 'exams',
        intervalSec: 3600,
      ),
    );
    expect(status.schedule.enabled, isFalse);
    final md = CliFormatters.formatWorkerMonitorStatus(
      json: false,
      workerUrl: 'https://worker.example.dev',
      status: status,
    );
    expect(md, contains('monitor:schedule'));
    expect(md, contains('OFF (默认关闭，零后台唤醒)'));
  });

  test('AppController 选课沙盘预览不污染导出日程，且支持一键零发包转入抢课队列', () async {
    final controller = await _bootDemoController(grabCourseEnabled: true);
    addTearDown(controller.dispose);

    final baseExportCount = controller.displayIcsEntries.length;
    final offer = controller.courseOffers.firstWhere((o) => o.id == 'AI402');
    final sections = await controller.loadSectionsForCourse('AI402');

    final added = await controller.toggleSandboxCandidate(
      offer: offer,
      section: sections.first,
    );
    expect(added, isTrue);
    expect(controller.sandboxCourses.length, 1);
    // 红线保护：选课沙盘绝不污染真实 displayIcsEntries
    expect(controller.displayIcsEntries.length, baseExportCount);
    // 但周视图视觉网格包含 [沙盘] 图层项
    expect(
      controller.gridDisplayItemsForWeek(1).any((i) => i.isSandbox),
      isTrue,
    );

    final enqueued = await controller.exportSandboxToGrabQueue();
    expect(enqueued, 1);
    expect(
      controller.grabSnapshot.candidates.any((c) => c.course == 'AI402'),
      isTrue,
    );
  });

  test('AiAcademicToolBridge propose_batch_add_custom_courses 遵循两步确认红线', () async {
    final controller = await _bootDemoController();
    addTearDown(controller.dispose);
    final bridge = AiAcademicToolBridge(controller);

    final beforeCount = controller.customCourses.length;
    final res = await bridge.executeTool(
      'propose_batch_add_custom_courses',
      <String, dynamic>{
        'batch_title': '大学物理实验排班',
        'courses': <Map<String, Object?>>[
          <String, Object?>{
            'name': '迈克尔逊干涉仪实验',
            'day': 2,
            'start_period': 5,
            'end_period': 6,
            'weeks_text': '第4周',
            'location': '物理楼302',
            'teacher': '孙老师',
          },
          <String, Object?>{
            'name': '霍尔效应实验',
            'day': 4,
            'start_period': 7,
            'end_period': 8,
            'weeks_text': '第6周',
            'location': '物理楼305',
            'teacher': '孙老师',
          },
        ],
      },
    );

    // 未确认前零写入！
    expect(res.isError, isFalse);
    expect(res.proposal, isNotNull);
    expect(res.proposal!.kind, AiActionKind.batchAddCustomCourses);
    expect(controller.customCourses.length, beforeCount);

    // 用户点击确认后批量落盘
    final exec = await bridge.executeConfirmedProposal(res.proposal!);
    expect(exec.ok, isTrue);
    expect(controller.customCourses.length, beforeCount + 2);
  });

  testWidgets('成绩页多标准 GPA 切换、GPA 模拟器、空课比对跳空教室与 AI 批量确认卡无溢出渲染',
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 860);

    final controller = (await tester.runAsync(_bootDemoController))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    // 1. 成绩页打开 GPA 模拟推演面板并切换 WES 4.0
    controller.selectTab(CourseLensTabs.academic);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('grades-open-gpa-simulator-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('grades-open-gpa-simulator-btn')));
    await tester.pumpAndSettle();
    expect(find.text('GPA 模拟推演与多标准换算'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gpa-scale-pill-wes4')));
    await tester.pumpAndSettle();
    expect(controller.gpaScale, GpaScaleKind.wes4);
    Navigator.of(tester.element(find.text('GPA 模拟推演与多标准换算'))).pop();
    await tester.pumpAndSettle();

    // 2. 课表页打开多人空课比对抽屉并一键带入空教室检索
    controller.selectTab(CourseLensTabs.schedule);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apple-schedule-free-slot-matcher')));
    await tester.pumpAndSettle();
    expect(find.text('多人空课比对 · 约自习排班'), findsOneWidget);

    final jumpFinder = find.text('查空教室');
    await tester.drag(
      find.byKey(const Key('free-slot-matcher-list')),
      const Offset(0, -640),
    );
    await tester.pumpAndSettle();
    expect(jumpFinder, findsWidgets);
    await tester.ensureVisible(jumpFinder.first);
    await tester.pumpAndSettle();
    await tester.tap(jumpFinder.first);
    await tester.pumpAndSettle();
    expect(controller.selectedTabIndex, CourseLensTabs.courses);
    expect(controller.coursesSubViewIndex, 2);

    // 3. 渲染 AiActionCard 批量导入卡片无异常
    final batchProposal = AiActionProposal(
      id: 'prop-batch-1',
      kind: AiActionKind.batchAddCustomCourses,
      title: '批量导入：实验课表',
      subtitle: '共 2 条排课',
      details: const <String, String>{'识别条数': '2 条'},
      payload: <String, Object?>{
        'courses': <Map<String, Object?>>[
          const CustomCourseItem(
            id: 'c1',
            name: '光学实验',
            teacher: '林老师',
            location: 'B201',
            day: 3,
            startPeriod: 5,
            endPeriod: 6,
            weeksText: '1-4周',
          ).toJson(),
          const CustomCourseItem(
            id: 'c2',
            name: '电磁学实验',
            teacher: '林老师',
            location: 'B203',
            day: 5,
            startPeriod: 5,
            endPeriod: 6,
            weeksText: '5-8周',
          ).toJson(),
        ],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MultiProvider(
            providers: [
              ChangeNotifierProvider<AppController>.value(value: controller),
              ChangeNotifierProvider.value(value: controller.ai),
            ],
            child: AiActionCard(
              messageId: 'm1',
              proposal: batchProposal,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('确认导入 2 条日程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
