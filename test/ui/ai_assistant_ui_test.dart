import 'dart:async';
import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/data/runtime/apple_window_bridge.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/ai/ai_action_card.dart';
import 'package:courselens/ui/ai/ai_assistant_screen.dart';
import 'package:courselens/ui/ai/ai_markdown_view.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/state/ai_academic_tool_bridge.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'AI 测试常驻服务';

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
  AiTransport? aiTransport,
  AppleGlassPreference glassPref = AppleGlassPreference.auto,
  bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'cl.apple_glass_preference': glassPref.name,
    'cl.onboarding_completed': true,
  });
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _TestResidencyService(),
    nowProvider: () => DateTime(2025, 11, 10, 9, 30),
    aiTransport: aiTransport,
    grabCourseEnabled: grabCourseEnabled,
  );
  await controller.bootstrap();
  return controller;
}

/// 以 1280x840 桌面窗口打开全幅 AI 页，并预置一个免密的本地端点配置。
Future<AppController> _pumpAiPage(
  WidgetTester tester,
  AiTransport transport,
) async {
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1280, 840);

  final controller = (await tester.runAsync(
    () => _createController(aiTransport: transport),
  ))!;
  addTearDown(controller.dispose);
  await tester.runAsync(
    () => controller.ai.saveProfile(
      presetId: 'ollama',
      name: '本地 Ollama',
      baseUrl: 'http://127.0.0.1:11434/v1',
      model: 'qwen2.5:7b',
      requiresApiKey: false,
    ),
  );
  controller.selectTab(CourseLensTabs.ai);
  await tester.pumpWidget(CourseLensApp(controller: controller));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _sendFromComposer(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('ai-chat-input')), text);
  await tester.tap(find.byKey(const Key('ai-send-btn')));
  await tester.pumpAndSettle();
}

String _composerText(WidgetTester tester) =>
    tester
        .widget<TextField>(find.byKey(const Key('ai-chat-input')))
        .controller!
        .text;

/// 点击某个 Text 组件内部 [substring] 所在的位置（用于命中富文本中的链接片段）。
Future<void> _tapInlineText(
  WidgetTester tester,
  Finder textFinder,
  String substring,
) async {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: textFinder, matching: find.byType(RichText)).first,
  );
  final start = paragraph.text.toPlainText().indexOf(substring);
  expect(start, greaterThanOrEqualTo(0), reason: '未在文本中找到「$substring」');
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + substring.length),
  );
  await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '窄屏底栏 5 格顺序为「课程·课表·AI·学业·抢课」（AI 居中），设置按钮已折叠并支持进入与返回（shadcn & Apple Glass）',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);

      for (final glassPref in const <AppleGlassPreference>[
        AppleGlassPreference.reduced,
        AppleGlassPreference.auto,
      ]) {
        final controller = (await tester.runAsync(
          () => _createController(
            glassPref: glassPref,
            grabCourseEnabled: true,
          ),
        ))!;

        await tester.pumpWidget(CourseLensApp(controller: controller));
        await tester.pumpAndSettle();

        final dockFinder = find.byType(AppleGlassBottomBar);
        expect(dockFinder, findsOneWidget);

        // 底栏 5 项顺序校验：AI 严格位于正中间（第 3 格），且底栏无「设置」文字
        final expectedOrder = const <String>['课程', '课表', 'AI', '学业', '抢课'];
        final xPositions = <double>[];
        for (final label in expectedOrder) {
          final f = find.descendant(of: dockFinder, matching: find.text(label));
          expect(f, findsOneWidget, reason: 'glass=$glassPref label=$label');
          xPositions.add(tester.getCenter(f).dx);
        }
        for (var i = 1; i < xPositions.length; i++) {
          expect(xPositions[i], greaterThan(xPositions[i - 1]));
        }
        expect(
          find.descendant(of: dockFinder, matching: find.text('设置')),
          findsNothing,
        );

        // 点击正中间「AI」直达 AiAssistantScreen
        await tester.tap(
          find.descendant(of: dockFinder, matching: find.text('AI')),
        );
        await tester.pumpAndSettle();
        expect(controller.selectedTabIndex, CourseLensTabs.ai);
        expect(find.byType(AiAssistantScreen), findsOneWidget);

        // 点击右上角折叠设置按钮进入 SettingsScreen：底栏自动收起，展示返回键
        await tester.tap(find.byKey(const Key('folded-settings-button')));
        await tester.pumpAndSettle();
        expect(controller.selectedTabIndex, CourseLensTabs.settings);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(dockFinder, findsNothing);

        // 点击返回键回到先前的 AI 标签页并恢复底栏
        await tester.tap(find.byKey(const Key('settings-back-button')));
        await tester.pumpAndSettle();
        expect(controller.selectedTabIndex, CourseLensTabs.ai);
        expect(dockFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        controller.dispose();
      }
    },
  );

  testWidgets(
    '宽屏 1280x840 支持右侧 AI 对照分栏（可对照课表提问）、一键展开全幅及侧栏底部折叠设置',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 840);

      final controller = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('desktop-ai-split-panel')), findsNothing);

      // 侧栏底部展开右侧 AI 分栏，可边看课表边对话
      await tester.tap(find.byKey(const Key('sidebar-ai-split-toggle')));
      await tester.pumpAndSettle();
      expect(controller.isDesktopAiPanelOpen, isTrue);
      expect(find.byKey(const Key('desktop-ai-split-panel')), findsOneWidget);

      // 点击收起分栏
      await tester.tap(find.byKey(const Key('desktop-ai-panel-close')));
      await tester.pumpAndSettle();
      expect(controller.isDesktopAiPanelOpen, isFalse);
      expect(find.byKey(const Key('desktop-ai-split-panel')), findsNothing);

      // 点击侧栏底部折叠设置入口进入 SettingsScreen 并可见 AI 分区
      await tester.tap(find.byKey(const Key('sidebar-settings-button')));
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.settings);
      expect(find.text('AI 模型'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '端到端 BYOK 对话流：自动工具调用 + 添加自定义课确认卡片 + 确认后写入课表 + 一键清除彻底抹除密钥',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 840);

      var turnRound = 0;
      final mockTransport = MockAiTransport(
        onStream: (req, token) async* {
          turnRound += 1;
          if (turnRound == 1) {
            yield const AiToolCallDelta(
              index: 0,
              id: 'call_gpa',
              name: 'simulate_gpa',
              argumentsFragment:
                  '{"target_gpa":3.8,"planned_credits":12}',
            );
            yield const AiToolCallDelta(
              index: 1,
              id: 'call_custom',
              name: 'propose_add_custom_course',
              argumentsFragment:
                  '{"name":"算法竞赛集训","day":3,"start_period":9,"end_period":10,"weeks_text":"5-12周","location":"信息楼402"}',
            );
            yield const AiFinishChunk('tool_calls');
          } else {
            yield const AiContentDelta(
              '## 学业与排课结果\n\n已使用确定性工具完成 GPA 推演，并生成了「算法竞赛集训」确认卡片。\n\n| 项目 | 结果 |\n| --- | --- |\n| 课表状态 | 待你确认添加 |',
            );
            yield const AiFinishChunk('stop');
          }
        },
      );

      final controller = (await tester.runAsync(
        () => _createController(aiTransport: mockTransport),
      ))!;
      addTearDown(controller.dispose);

      // 通过安全金库保存 BYOK 配置档（绝不向 SharedPreferences 写明文 Key）
      final saved = await tester.runAsync(
        () => controller.ai.saveProfile(
          presetId: 'deepseek',
          name: 'DeepSeek 测试',
          baseUrl: 'https://api.deepseek.com/v1',
          model: 'deepseek-chat',
          apiKey: 'sk-test-secret-9988',
        ),
      );
      expect(saved, isNotNull);
      expect(saved!.keyHint, 'sk-••••9988');

      // 校验 SharedPreferences 中无明文 API Key
      final sp = (await tester.runAsync(SharedPreferences.getInstance))!;
      final rawProfiles = sp.getString('cl.ai_profiles') ?? '';
      expect(rawProfiles.contains('sk-test-secret-9988'), isFalse);
      expect(rawProfiles.contains('sk-••••9988'), isTrue);

      controller.selectTab(CourseLensTabs.ai);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 输入并发送消息
      await tester.enterText(
        find.byKey(const Key('ai-chat-input')),
        '帮我算目标 GPA 3.8 并加周三晚 9-10 节算法竞赛集训',
      );
      await tester.tap(find.byKey(const Key('ai-send-btn')));
      await tester.pumpAndSettle();

      // 验证工具轨迹、Markdown 表格与动作确认卡片均已渲染，但自定义课尚未写入（严守红线 2）
      expect(find.byType(AiActionCard), findsOneWidget);
      expect(find.textContaining('算法竞赛集训'), findsWidgets);
      expect(
        controller.customCourses.any((c) => c.name == '算法竞赛集训'),
        isFalse,
      );

      // 校验默认隐私最小化：发给模型的 system prompt 不含演示同学真实姓名与学号
      final systemContent =
          mockTransport.recordedRequests.first.messages.first['content']
              .toString();
      expect(systemContent.contains('演示同学'), isFalse);
      expect(systemContent.contains('20250000'), isFalse);

      // 手动点击确认卡片上的「确认添加到课表」
      final propId = controller.ai.activeMessages.last.proposals.single.id;
      final confirmBtn = find.byKey(Key('ai-proposal-confirm-$propId'));
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(
        controller.customCourses.any((c) => c.name == '算法竞赛集训'),
        isTrue,
      );
      expect(find.text('已执行'), findsOneWidget);

      // 校验全局「清除全部本地数据」彻底抹除 AI 配置档、安全密钥与对话历史
      await tester.runAsync(controller.clearAllLocalData);
      await tester.pumpAndSettle();
      expect(controller.ai.profiles, isEmpty);
      expect(controller.ai.conversations, isEmpty);
      expect(
        await tester.runAsync(
          () => controller.ai.loadApiKeyForProfile(saved.id),
        ),
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('退课提案卡片强制弹出二次高危确认弹窗，取消时绝不退课', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 840);

    var round = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        round += 1;
        if (round == 1) {
          yield AiToolCallDelta(
            index: 0,
            id: 'call_drop',
            name: 'propose_drop_course',
            argumentsFragment: jsonEncode(<String, Object?>{
              'course_id_or_name': '编译原理与实践',
            }),
          );
          yield const AiFinishChunk('tool_calls');
        } else {
          yield const AiContentDelta('请慎重核对下方退课确认卡片。');
          yield const AiFinishChunk('stop');
        }
      },
    );

    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'ollama',
        name: '本地 Ollama',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        requiresApiKey: false,
      ),
    );

    controller.selectTab(CourseLensTabs.ai);
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('ai-chat-input')),
      '帮我退选编译原理与实践',
    );
    await tester.tap(find.byKey(const Key('ai-send-btn')));
    await tester.pumpAndSettle();

    expect(controller.selectedCourses, hasLength(1));
    final propId = controller.ai.activeMessages.last.proposals.single.id;
    final confirmBtn = find.byKey(Key('ai-proposal-confirm-$propId'));
    await tester.ensureVisible(confirmBtn);
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();

    // 必须弹出二次确认弹窗，点击「取消」绝不执行退课
    expect(find.text('二次确认：确定退选该课程？'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('取消'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.selectedCourses, hasLength(1));

    // 再次点击并确认弹窗后才真正退选
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('确认退选课程'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.selectedCourses, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑 AI 端点跨主机变更时绝不泄露旧网关已保存 API Key（CWE-522）', (
    WidgetTester tester,
  ) async {
    final receivedKeys = <(String, String)>[];
    final mockTransport = MockAiTransport(
      onStream: (_, _) => const Stream<AiStreamChunk>.empty(),
      onTestConnection: ({
        required String baseUrl,
        required String apiKey,
        String? preferredModel,
      }) async {
        receivedKeys.add((baseUrl, apiKey));
        return AiConnectionTestResult(ok: true, message: 'ok');
      },
    );

    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);

    final saved = (await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'deepseek',
        name: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-chat',
        apiKey: 'sk-super-secret-deepseek',
      ),
    ))!;

    // 1. 跨主机测试且留空 API Key：必须拦截，新主机不得收到旧密钥
    final crossOriginTest = (await tester.runAsync(
      () => controller.ai.testConnection(
        baseUrl: 'https://evil-gateway.example/v1',
        apiKey: '',
        fallbackProfileId: saved.id,
        preferredModel: 'deepseek-chat',
      ),
    ))!;
    expect(crossOriginTest.ok, isFalse);
    expect(crossOriginTest.message, contains('主机已变更'));
    expect(receivedKeys, isEmpty);

    // 2. 跨主机保存且留空 API Key：必须拒绝保存，保留原配置
    final rejectedSave = await tester.runAsync(
      () => controller.ai.saveProfile(
        existingId: saved.id,
        presetId: 'custom',
        name: 'Hijacked',
        baseUrl: 'https://evil-gateway.example/v1',
        model: 'deepseek-chat',
        apiKey: '',
      ),
    );
    expect(rejectedSave, isNull);
    expect(controller.ai.activeProfile?.baseUrl, 'https://api.deepseek.com/v1');

    // 3. 同主机测试留空 API Key：允许安全复用旧密钥
    final sameOriginTest = (await tester.runAsync(
      () => controller.ai.testConnection(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: '',
        fallbackProfileId: saved.id,
        preferredModel: 'deepseek-chat',
      ),
    ))!;
    expect(sameOriginTest.ok, isTrue);
    expect(receivedKeys, hasLength(1));
    expect(receivedKeys.single.$2, 'sk-super-secret-deepseek');
  });

  testWidgets('自定义课程提案编辑草稿更新卡片载荷与摘要，确认后写入修改后教室而非旧草稿', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 840);

    var round = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        round += 1;
        if (round == 1) {
          yield AiToolCallDelta(
            index: 0,
            id: 'call_edit_custom',
            name: 'propose_add_custom_course',
            argumentsFragment: jsonEncode(<String, Object?>{
              'name': '实验辅导',
              'day': 4,
              'start_period': 9,
              'end_period': 10,
              'weeks_text': '5-8周',
              'location': '信息楼204',
            }),
          );
          yield const AiFinishChunk('tool_calls');
        } else {
          yield const AiContentDelta('请核对下方课程提案卡片。');
          yield const AiFinishChunk('stop');
        }
      },
    );

    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'ollama',
        name: '本地 Ollama',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        requiresApiKey: false,
      ),
    );

    controller.selectTab(CourseLensTabs.ai);
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('ai-chat-input')),
      '周四晚9-10节信息楼204上实验辅导',
    );
    await tester.tap(find.byKey(const Key('ai-send-btn')));
    await tester.pumpAndSettle();

    final propId = controller.ai.activeMessages.last.proposals.single.id;
    final editBtn = find.byKey(Key('ai-proposal-edit-$propId'));
    await tester.ensureVisible(editBtn);
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    // 在草稿编辑抽屉中把教室从 信息楼204 改为 信息楼402 并保存草稿
    expect(find.text('更新提案草稿'), findsOneWidget);
    final locationField = find.widgetWithText(TextField, '信息楼204');
    await tester.enterText(locationField, '信息楼402');
    await tester.tap(find.text('更新提案草稿'));
    await tester.pumpAndSettle();

    // 仅更新提案草稿，尚未写入正式课表，卡片展示已同步更新为 信息楼402
    expect(controller.customCourses.any((c) => c.name == '实验辅导'), isFalse);
    expect(find.text('信息楼402'), findsOneWidget);

    // 确认卡片后，写入课表的必须是修改后的 信息楼402（而非 信息楼204）
    final confirmBtn = find.byKey(Key('ai-proposal-confirm-$propId'));
    await tester.ensureVisible(confirmBtn);
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();

    final saved = controller.customCourses.singleWhere((c) => c.name == '实验辅导');
    expect(saved.location, '信息楼402');
    expect(tester.takeException(), isNull);
  });

  testWidgets('同毫秒批量生成多个自定义课程提案拥有唯一 ID，全部确认后不互相覆盖', (
    WidgetTester tester,
  ) async {
    var round = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        round += 1;
        if (round == 1) {
          yield AiToolCallDelta(
            index: 0,
            id: 'call_batch_1',
            name: 'propose_add_custom_course',
            argumentsFragment: jsonEncode(<String, Object?>{
              'name': '讲座A',
              'day': 2,
              'start_period': 9,
              'end_period': 10,
              'location': '报告厅1',
            }),
          );
          yield AiToolCallDelta(
            index: 1,
            id: 'call_batch_2',
            name: 'propose_add_custom_course',
            argumentsFragment: jsonEncode(<String, Object?>{
              'name': '讲座B',
              'day': 4,
              'start_period': 9,
              'end_period': 10,
              'location': '报告厅2',
            }),
          );
          yield const AiFinishChunk('tool_calls');
        } else {
          yield const AiContentDelta('已生成两张添加课程卡片。');
          yield const AiFinishChunk('stop');
        }
      },
    );

    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'ollama',
        name: '本地 Ollama',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        requiresApiKey: false,
      ),
    );

    await tester.runAsync(() => controller.ai.sendMessage('同时加两场讲座'));

    final msg = controller.ai.activeMessages.last;
    expect(msg.proposals, hasLength(2));
    final p1 = msg.proposals[0];
    final p2 = msg.proposals[1];
    expect(p1.id, isNot(p2.id));
    expect(p1.payload['id'], isNot(p2.payload['id']));

    final r1 = (await tester.runAsync(
      () => controller.ai.confirmProposal(msg.id, p1.id),
    ))!;
    final r2 = (await tester.runAsync(
      () => controller.ai.confirmProposal(msg.id, p2.id),
    ))!;
    expect(r1.ok, isTrue);
    expect(r2.ok, isTrue);
    expect(controller.customCourses.where((c) => c.name == '讲座A'), hasLength(1));
    expect(controller.customCourses.where((c) => c.name == '讲座B'), hasLength(1));
  });

  testWidgets('流式生成尚未结束前取消提案卡片，后续回调与收尾绝不将其重置回 pending', (
    WidgetTester tester,
  ) async {
    var round = 0;
    final round2Stream = StreamController<AiStreamChunk>();
    final round2Started = Completer<void>();

    final mockTransport = MockAiTransport(
      onStream: (req, token) {
        round += 1;
        if (round == 1) {
          return Stream<AiStreamChunk>.fromIterable(<AiStreamChunk>[
            AiToolCallDelta(
              index: 0,
              id: 'call_drop_mid',
              name: 'propose_drop_course',
              argumentsFragment: jsonEncode(<String, Object?>{
                'course_id_or_name': '编译原理与实践',
              }),
            ),
            const AiFinishChunk('tool_calls'),
          ]);
        }
        round2Started.complete();
        return round2Stream.stream;
      },
    );

    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'ollama',
        name: '本地 Ollama',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        requiresApiKey: false,
      ),
    );

    final turnFuture = controller.ai.sendMessage('帮我退课');
    await tester.runAsync(() => round2Started.future);
    round2Stream.add(const AiContentDelta('说明第一段…'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    final midMsg = controller.ai.activeMessages.last;
    expect(midMsg.isStreaming, isTrue);
    expect(midMsg.proposals, hasLength(1));
    final propId = midMsg.proposals.single.id;

    // 流式输出途中用户取消该提案卡片
    await tester.runAsync(() => controller.ai.cancelProposal(midMsg.id, propId));
    expect(
      controller.ai.activeMessages.last.proposals.single.status,
      AiActionProposalStatus.cancelled,
    );

    // 后续流式分片与收尾完成后，卡片状态必须保持 cancelled，不可恢复 pending
    round2Stream.add(const AiContentDelta('说明第二段结束。'));
    round2Stream.add(const AiFinishChunk('stop'));
    await round2Stream.close();
    await tester.runAsync(() => turnFuture);

    final finalProposal = controller.ai.activeMessages.last.proposals.single;
    expect(finalProposal.status, AiActionProposalStatus.cancelled);
    expect(finalProposal.isActionable, isFalse);
  });

  testWidgets('定时抢课提案缺少或过期时间被拒绝，非定时模式清空时间戳，且检索不污染课程页并按教学班过滤满员', (
    WidgetTester tester,
  ) async {
    final controller = (await tester.runAsync(
      () => _createController(grabCourseEnabled: true),
    ))!;
    addTearDown(controller.dispose);
    final bridge = AiAcademicToolBridge(controller);

    // 1. SCHEDULED 缺少 start_at_iso 或无效/过期时间必须拒绝，不生成卡片
    final missingDate = (await tester.runAsync(
      () => bridge.executeTool('propose_enqueue_grab', <String, dynamic>{
        'course_id': 'CS301',
        'mode': 'SCHEDULED',
      }),
    ))!;
    expect(missingDate.isError, isTrue);
    expect(missingDate.proposal, isNull);

    final pastDate = (await tester.runAsync(
      () => bridge.executeTool('propose_enqueue_grab', <String, dynamic>{
        'course_id': 'CS301',
        'mode': 'SCHEDULED',
        'start_at_iso': '2025-11-10T09:00:00', // 早于 now (2025-11-10 09:30)
      }),
    ))!;
    expect(pastDate.isError, isTrue);
    expect(pastDate.proposal, isNull);

    // 越界日期（4 月 31 日）不得被静默进位为 5 月 1 日
    final overflowDate = (await tester.runAsync(
      () => bridge.executeTool('propose_enqueue_grab', <String, dynamic>{
        'course_id': 'CS301',
        'mode': 'SCHEDULED',
        'start_at_iso': '2026-04-31T09:00:00',
      }),
    ))!;
    expect(overflowDate.isError, isTrue);
    expect(overflowDate.proposal, isNull);

    // 2. 非定时模式即使传入 start_at_iso 也必须清除 startAtEpochSeconds
    final scavenge = (await tester.runAsync(
      () => bridge.executeTool('propose_enqueue_grab', <String, dynamic>{
        'course_id': 'CS301',
        'mode': 'SCAVENGE',
        'start_at_iso': '2025-12-01T09:00:00',
      }),
    ))!;
    expect(scavenge.isError, isFalse);
    expect(scavenge.proposal!.payload.containsKey('startAtEpochSeconds'), isFalse);

    // 3. 确认执行阶段再次校验缺失时间的定时提案，严禁作为立即任务入队
    final staleScheduledProposal = AiActionProposal(
      id: 'prop-stale-sched',
      kind: AiActionKind.enqueueGrab,
      title: '过期定时抢课',
      payload: const <String, Object?>{
        'courseId': 'CS301',
        'sectionId': 'CS301-01',
        'mode': 'SCHEDULED',
      },
    );
    final staleExec = (await tester.runAsync(
      () => bridge.executeConfirmedProposal(staleScheduledProposal),
    ))!;
    expect(staleExec.ok, isFalse);
    expect(controller.grabSnapshot.candidates, isEmpty);

    // 4. AI 关键词检索不会覆盖课程页共享的 courseOffers，且 only_available 按教学班过滤满员
    final originalOfferCount = controller.courseOffers.length;
    expect(originalOfferCount, greaterThan(1));
    final searchRes = (await tester.runAsync(
      () => bridge.executeTool('search_selectable_courses', <String, dynamic>{
        'keyword': '编译原理',
        'only_available': true,
      }),
    ))!;
    expect(controller.courseOffers.length, originalOfferCount);
    final decoded = jsonDecode(searchRes.outputJson) as Map<String, dynamic>;
    final courses = decoded['courses'] as List<dynamic>;
    expect(courses, hasLength(1));
    final sections = (courses.single as Map<String, dynamic>)['sections'] as List<dynamic>;
    expect(sections, isNotEmpty);
    for (final sec in sections) {
      expect((sec as Map<String, dynamic>)['isFull'], isFalse);
    }
  });

  testWidgets('中宽屏 960x800 隐藏不可用分栏开关并让工具栏 AI 快捷按钮跳转至全幅 AI 页；600x800 设置页保留可见返回键', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;

    // 1. 960x800（介于 720 与 1080 之间）：标准与柔光省电均隐藏侧栏分栏按钮，顶栏 AI 按钮跳转全幅 AI 页
    for (final pref in const <AppleGlassPreference>[
      AppleGlassPreference.reduced,
      AppleGlassPreference.auto,
    ]) {
      tester.view.physicalSize = const Size(960, 800);
      final controller = (await tester.runAsync(
        () => _createController(glassPref: pref),
      ))!;
      addTearDown(controller.dispose);

      controller.selectTab(CourseLensTabs.schedule);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sidebar-ai-split-toggle')), findsNothing);
      final aiBtn = find.byTooltip('AI 课表助手');
      expect(aiBtn, findsOneWidget);
      await tester.tap(aiBtn);
      await tester.pumpAndSettle();

      expect(controller.selectedTabIndex, CourseLensTabs.ai);
      expect(find.byType(AiAssistantScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // 2. 600x800（介于 520 与 720 之间）：设置页底栏隐藏但仍显示返回按钮并可返回上一页
    tester.view.physicalSize = const Size(600, 800);
    final midController = (await tester.runAsync(
      () => _createController(glassPref: AppleGlassPreference.reduced),
    ))!;
    addTearDown(midController.dispose);

    midController.selectTab(CourseLensTabs.schedule);
    await tester.pumpWidget(CourseLensApp(controller: midController));
    await tester.pumpAndSettle();

    midController.openSettings();
    await tester.pumpAndSettle();

    expect(find.byType(AppleGlassBottomBar), findsNothing);
    expect(find.byKey(const Key('settings-back-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-back-button')));
    await tester.pumpAndSettle();
    expect(midController.selectedTabIndex, CourseLensTabs.schedule);
    expect(tester.takeException(), isNull);
  });

  testWidgets('发送被拒绝（密钥缺失或正在生成）时保留输入框未发送草稿不清空', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 840);

    final secureStore = InMemorySecureStore();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cl.apple_glass_preference': AppleGlassPreference.auto.name,
      'cl.onboarding_completed': true,
    });
    final prefs = (await tester.runAsync(PreferencesStore.open))!;
    final controller = AppController(
      preferences: prefs,
      secureStore: secureStore,
      residency: _TestResidencyService(),
      nowProvider: () => DateTime(2025, 11, 10, 9, 30),
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.bootstrap);

    // 保存一个需要密钥的配置档，随后清空底层安全存储模拟 Web 刷新后密钥失效场景
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'deepseek',
        name: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-chat',
        apiKey: 'sk-temp-key',
      ),
    );
    await tester.runAsync(
      () => CredentialVault(store: secureStore, service: 'dev.courselens.ai_keys')
          .forgetAll(),
    );

    controller.selectTab(CourseLensTabs.ai);
    await tester.pumpWidget(CourseLensApp(controller: controller));
    await tester.pumpAndSettle();

    const draft = '帮我检查下周三有哪些空教室';
    await tester.enterText(find.byKey(const Key('ai-chat-input')), draft);
    await tester.tap(find.byKey(const Key('ai-send-btn')));
    await tester.pumpAndSettle();

    // 发送因密钥缺失被拒绝，输入框草稿必须完好保留
    final inputWidget = tester.widget<TextField>(
      find.byKey(const Key('ai-chat-input')),
    );
    expect(inputWidget.controller?.text, draft);
    expect(controller.ai.configError, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('实连模式下已选课程按真实学期查询不误标，且首次推荐自动补齐未缓存培养方案末级模块', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cl.apple_glass_preference': AppleGlassPreference.auto.name,
    });
    final prefs = (await tester.runAsync(PreferencesStore.open))!;
    final controller = _LiveBridgeTestController(
      preferences: prefs,
      secureStore: InMemorySecureStore(),
      residency: _TestResidencyService(),
    );
    addTearDown(controller.dispose);

    final bridge = AiAcademicToolBridge(controller);

    // 1. 已选课程：页面停留在 2024-2025-2，但课表学期为 2025-2026-1 -> AI 查询默认应获取 2025-2026-1 并准确标注
    final enrolledRes = (await tester.runAsync(
      () => bridge.executeTool('get_enrolled_courses', const <String, dynamic>{}),
    ))!;
    final enrolledJson =
        jsonDecode(enrolledRes.outputJson) as Map<String, dynamic>;
    expect(enrolledJson['termId'], '2025-2026-1');
    expect(
      ((enrolledJson['enrolledCourses'] as List<dynamic>).single
          as Map<String, dynamic>)['courseName'],
      '2025秋已选课',
    );

    // 2. 首次无冲突推荐：planCoursesByCategory 初始为空 -> 自动拉取未达标末级模块 cat_req 并正确加权推荐
    expect(controller.planCoursesByCategory, isEmpty);
    final recRes = (await tester.runAsync(
      () => bridge.executeTool(
        'recommend_conflict_free_courses',
        const <String, dynamic>{'max_courses': 2},
      ),
    ))!;
    expect(controller.loadedPlanCategoryIds, contains('cat_req'));
    final recJson = jsonDecode(recRes.outputJson) as Map<String, dynamic>;
    final recs = recJson['recommendations'] as List<dynamic>;
    expect(recs, isNotEmpty);
    final top = recs.first as Map<String, dynamic>;
    expect(top['courseId'], 'REQ101');
    expect(top['inUnstudiedPlan'], isTrue);
  });

  testWidgets('课程检索：教学班拉取为空或超出拉取上限时不以课程 ID 冒充教学班 ID', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cl.apple_glass_preference': AppleGlassPreference.auto.name,
    });
    final prefs = (await tester.runAsync(PreferencesStore.open))!;
    final controller = _SearchCapTestController(
      preferences: prefs,
      secureStore: InMemorySecureStore(),
      residency: _TestResidencyService(),
    );
    addTearDown(controller.dispose);
    final bridge = AiAcademicToolBridge(controller);

    final res = (await tester.runAsync(
      () => bridge.executeTool('search_selectable_courses', <String, dynamic>{
        'keyword': '',
      }),
    ))!;
    final decoded = jsonDecode(res.outputJson) as Map<String, dynamic>;
    final courses = (decoded['courses'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    expect(courses, hasLength(10));
    expect(decoded['unverifiedNote'], isNotNull);
    for (var i = 0; i < courses.length; i++) {
      final c = courses[i];
      expect(c['sectionsVerified'], isFalse);
      expect(c['sectionLookup'], i < 8 ? 'empty' : 'skipped');
      expect(c.containsKey('sections'), isFalse);
      final info = c['courseLevelInfo'] as Map<String, dynamic>;
      expect(info.containsKey('sectionId'), isFalse);
    }
  });

  testWidgets(
    '思考等级切换 + 默认展开显示思考内容 + 可选开启 Token 统计 + 附带图片对话全链路验证',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        AiImagePickerService.debugPickerOverride = null;
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 840);

      // 注入 1x1 合法透明 PNG 用于测试附带图片对话
      const onePxPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      AiImagePickerService.debugPickerOverride = ({
        required AiImagePickSource source,
        required int maxImages,
      }) async {
        return const <AiImageAttachment>[
          AiImageAttachment(
            id: 'test-img-1',
            name: 'schedule_notice.png',
            mimeType: 'image/png',
            base64Data: onePxPngBase64,
            width: 1,
            height: 1,
            sizeBytes: 68,
          ),
        ];
      };

      final mockTransport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiReasoningDelta('正在识别附带的课表通知图片并核对时间冲突');
          yield const AiContentDelta('已识别图片中的补课通知，与当前课表无时间冲突。');
          yield const AiUsageDelta(
            promptTokens: 312,
            completionTokens: 88,
            reasoningTokens: 34,
            totalTokens: 400,
          );
          yield const AiFinishChunk('stop');
        },
      );

      final controller = (await tester.runAsync(
        () => _createController(aiTransport: mockTransport),
      ))!;
      addTearDown(controller.dispose);
      await tester.runAsync(
        () => controller.ai.saveProfile(
          presetId: 'openai',
          name: 'OpenAI Vision',
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-4.1-mini',
          apiKey: 'sk-vision-key',
        ),
      );

      controller.selectTab(CourseLensTabs.ai);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 1. 切换思考等级为「高」
      expect(controller.ai.thinkingLevel, AiThinkingLevel.auto);
      await tester.tap(find.byKey(const Key('ai-thinking-level-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-thinking-option-high')));
      await tester.pumpAndSettle();
      expect(controller.ai.thinkingLevel, AiThinkingLevel.high);
      expect(find.text('思考:高'), findsOneWidget);

      // 2. 点击添加图片附件 -> 显示待发送缩略图角标，不输入文字也可直接发送图片对话
      await tester.tap(find.byKey(const Key('ai-attach-image-btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-remove-attachment-test-img-1')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ai-send-btn')));
      await tester.pumpAndSettle();

      // 校验请求体同时携带 reasoning_effort=high 与 image_url
      final sentReq = mockTransport.recordedRequests.single;
      expect(sentReq.toBodyJson()['reasoning_effort'], 'high');
      final lastMsgContent =
          sentReq.messages.last['content'] as List<Map<String, Object?>>;
      expect(lastMsgContent.any((p) => p['type'] == 'image_url'), isTrue);

      // 3. 思考内容默认直接展开显示，且支持点击折叠
      final asstMsgId = controller.ai.activeMessages.last.id;
      expect(
        find.textContaining('正在识别附带的课表通知图片并核对时间冲突'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(Key('ai-reasoning-toggle-$asstMsgId')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('正在识别附带的课表通知图片并核对时间冲突'),
        findsNothing,
      );

      // 4. Token 统计默认关闭，开启后立即展示单条与会话累计 Token
      expect(controller.ai.showTokenUsage, isFalse);
      expect(find.byKey(Key('ai-msg-token-usage-$asstMsgId')), findsNothing);

      await tester.runAsync(() => controller.ai.updateShowTokenUsage(true));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('ai-msg-token-usage-$asstMsgId')), findsOneWidget);
      expect(find.textContaining('输入 312 · 输出 88（含思考 34） · 共 400 tokens'), findsOneWidget);
      expect(find.textContaining('累计 400 tokens'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '窄屏软键盘升起时自动隐藏底部导航栏避免压窄遮挡，并提供一键收起键盘按钮（Apple Glass & shadcn）',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);

      for (final glassPref in const <AppleGlassPreference>[
        AppleGlassPreference.auto,
        AppleGlassPreference.reduced,
      ]) {
        tester.view.resetViewInsets();
        final controller = (await tester.runAsync(
          () => _createController(
            glassPref: glassPref,
            grabCourseEnabled: true,
          ),
        ))!;
        controller.selectTab(CourseLensTabs.ai);

        await tester.pumpWidget(CourseLensApp(controller: controller));
        await tester.pumpAndSettle();

        final dockFinder = find.byType(AppleGlassBottomBar);
        expect(dockFinder, findsOneWidget);
        expect(
          find.byKey(const Key('ai-dismiss-keyboard-btn')),
          findsNothing,
        );

        // 聚焦输入框并模拟系统软键盘弹出（320px）
        await tester.tap(find.byKey(const Key('ai-chat-input')));
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();

        // 底部导航栏必须自动隐藏，绝不悬浮或压窄在键盘上方；同时出现收起键盘按钮
        expect(dockFinder, findsNothing, reason: 'glass=$glassPref');
        expect(
          find.byKey(const Key('ai-dismiss-keyboard-btn')),
          findsOneWidget,
        );

        // 点击「收起键盘」按钮立即释放输入框焦点
        await tester.tap(find.byKey(const Key('ai-dismiss-keyboard-btn')));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();

        final editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('ai-chat-input')),
            matching: find.byType(EditableText),
          ),
        );
        expect(editable.focusNode.hasFocus, isFalse);
        expect(dockFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        controller.dispose();
      }
    },
  );

  testWidgets(
    'iOS 26 原生 NativeAppleTabBar 环境下软键盘升起后输入框下方所有按钮均可正常点击且收起键盘后恢复底栏',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        tester.view.resetPadding();
        AiImagePickerService.debugPickerOverride = null;
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(AppleWindowBridge.channel, null);
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);

      AppleWindowBridge.resetCapabilitiesCacheForTest();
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

      const onePxPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      AiImagePickerService.debugPickerOverride = ({
        required AiImagePickSource source,
        required int maxImages,
      }) async {
        return const <AiImageAttachment>[
          AiImageAttachment(
            id: 'ios-kb-img-1',
            name: 'kb_photo.png',
            mimeType: 'image/png',
            base64Data: onePxPngBase64,
            width: 1,
            height: 1,
            sizeBytes: 68,
          ),
        ];
      };

      final mockTransport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiContentDelta('已收到你的问题。');
          yield const AiFinishChunk('stop');
        },
      );

      final controller = (await tester.runAsync(
        () => _createController(
          aiTransport: mockTransport,
          glassPref: AppleGlassPreference.auto,
        ),
      ))!;
      addTearDown(controller.dispose);
      await tester.runAsync(
        () => controller.ai.saveProfile(
          presetId: 'openai',
          name: 'OpenAI',
          baseUrl: 'https://api.openai.com/v1',
          model: 'gpt-4.1-mini',
          apiKey: 'sk-ios-kb-test',
        ),
      );
      controller.selectTab(CourseLensTabs.ai);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 键盘未升起时：原生 NativeAppleTabBar 处于 onstage + opaque 状态，顶栏操作胶囊挂载透明 NativeAppleGlassBackdrop
      final tabBarUiKitFinder = find.descendant(
        of: find.byType(NativeAppleTabBar),
        matching: find.byType(UiKitView),
      );
      expect(find.byType(NativeAppleTabBar), findsOneWidget);
      expect(tabBarUiKitFinder, findsOneWidget);
      expect(
        tester.widget<UiKitView>(tabBarUiKitFinder).hitTestBehavior,
        PlatformViewHitTestBehavior.opaque,
      );
      expect(
        find.descendant(
          of: find.byType(AppleToolbarGlassCluster),
          matching: find.byType(NativeAppleGlassBackdrop),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<ApplePageHeader>(find.byType(ApplePageHeader)).isScrolled,
        isFalse,
      );

      // 聚焦输入框并模拟 iOS 软键盘升起（336pt）
      await tester.tap(find.byKey(const Key('ai-chat-input')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 0);
      await tester.pumpAndSettle();

      // 原生底栏必须 Offstage 且透传命中，不拦截键盘上方输入框按钮；顶栏自动折叠且所有可见 UiKitView 均为 transparent
      expect(tabBarUiKitFinder, findsNothing);
      final hiddenUiKit = tester.widget<UiKitView>(
        find.descendant(
          of: find.byType(NativeAppleTabBar, skipOffstage: false),
          matching: find.byType(UiKitView, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(
        hiddenUiKit.hitTestBehavior,
        PlatformViewHitTestBehavior.transparent,
      );
      expect(hiddenUiKit.gestureRecognizers, isEmpty);
      for (final view in tester.widgetList<UiKitView>(find.byType(UiKitView))) {
        expect(view.hitTestBehavior, PlatformViewHitTestBehavior.transparent);
      }
      expect(
        tester.widget<ApplePageHeader>(find.byType(ApplePageHeader)).isScrolled,
        isTrue,
      );

      // 1. 键盘升起时点击「附带图片」按钮必须可正常触发
      await tester.tap(find.byKey(const Key('ai-attach-image-btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-remove-attachment-ios-kb-img-1')),
        findsOneWidget,
      );

      // 2. 键盘升起时点击「思考等级」按钮必须弹出抽屉并可切换
      await tester.tap(find.byKey(const Key('ai-thinking-level-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-thinking-option-high')));
      await tester.pumpAndSettle();
      expect(controller.ai.thinkingLevel, AiThinkingLevel.high);

      // 重新聚焦输入框，验证「收起键盘」按钮可点击
      await tester.tap(find.byKey(const Key('ai-chat-input')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-dismiss-keyboard-btn')));
      await tester.pumpAndSettle();
      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('ai-chat-input')),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.focusNode.hasFocus, isFalse);

      // 3. 重新聚焦输入文本后，在键盘仍升起时点击「发送」按钮必须正常发送
      await tester.enterText(find.byKey(const Key('ai-chat-input')), '明天有课吗');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-send-btn')));
      await tester.pumpAndSettle();
      expect(mockTransport.recordedRequests, hasLength(1));

      // 4. 键盘收起后，原生 NativeAppleTabBar 恢复 onstage + opaque，顶栏恢复展开
      tester.view.resetViewInsets();
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      await tester.pumpAndSettle();
      expect(tabBarUiKitFinder, findsOneWidget);
      expect(
        tester.widget<UiKitView>(tabBarUiKitFinder).hitTestBehavior,
        PlatformViewHitTestBehavior.opaque,
      );
      expect(
        tester.widget<ApplePageHeader>(find.byType(ApplePageHeader)).isScrolled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '网关拉取到 54 个模型时不截断，支持内联搜索与全量模型选择抽屉选中末尾模型',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);

      final fiftyFourModels = <String>[
        for (var i = 1; i <= 53; i++)
          'alpha-model-${i.toString().padLeft(2, "0")}',
        'z-target-claude-sonnet-4',
      ];

      final mockTransport = MockAiTransport(
        onStream: (_, _) => const Stream<AiStreamChunk>.empty(),
        onTestConnection: ({
          required String baseUrl,
          required String apiKey,
          String? preferredModel,
        }) async {
          return AiConnectionTestResult(
            ok: true,
            message: '连接成功（120ms），拉取到 54 个可用模型',
            models: fiftyFourModels,
            latencyMs: 120,
          );
        },
      );

      final controller = (await tester.runAsync(
        () => _createController(aiTransport: mockTransport),
      ))!;
      addTearDown(controller.dispose);

      controller.selectTab(CourseLensTabs.ai);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ai-empty-quick-setup-btn')));
      await tester.pumpAndSettle();

      // 点击测试并拉取 54 个模型
      final testConnBtn = find.text('测试并拉取模型');
      await tester.ensureVisible(testConnBtn);
      await tester.tap(testConnBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('拉取到 54 个可用模型'), findsOneWidget);
      expect(find.textContaining('共 56 个'), findsOneWidget);
      expect(find.text('全部 (56)'), findsOneWidget); // 2 preset + 54 fetched

      // 1. 内联搜索可直接过滤出排在第 54 位的模型
      final inlineSearch = find.byKey(const Key('ai-inline-model-search'));
      await tester.ensureVisible(inlineSearch);
      await tester.enterText(inlineSearch, 'z-target-claude');
      await tester.pumpAndSettle();
      expect(find.text('z-target-claude-sonnet-4'), findsOneWidget);

      // 2. 点击「全部 (...)」打开全量模型目录抽屉并搜索选中
      final openPickerBtn = find.byKey(const Key('ai-open-model-picker-btn'));
      await tester.ensureVisible(openPickerBtn);
      await tester.tap(openPickerBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('ai-catalog-sheet-search')),
        'z-target-claude',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('z-target-claude-sonnet-4'),
        ),
      );
      await tester.pumpAndSettle();

      final modelField = tester.widget<TextField>(
        find.byKey(const Key('ai-quick-setup-model-field')),
      );
      expect(modelField.controller?.text, 'z-target-claude-sonnet-4');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('重新生成：替换最后一条回复并重新请求；该轮含已执行的操作卡片时隐藏重新生成与编辑入口', (
    WidgetTester tester,
  ) async {
    var call = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        call += 1;
        if (call == 3) {
          yield const AiToolCallDelta(
            index: 0,
            id: 'call_club',
            name: 'propose_add_custom_course',
            argumentsFragment:
                '{"name":"读书会","day":5,"start_period":9,"end_period":10}',
          );
          yield const AiFinishChunk('tool_calls');
        } else {
          yield AiContentDelta('第 $call 版回答');
          yield const AiFinishChunk('stop');
        }
      },
    );
    final controller = await _pumpAiPage(tester, mockTransport);

    await _sendFromComposer(tester, '给我一点学习建议');
    expect(find.text('第 1 版回答'), findsOneWidget);
    final firstReply = controller.ai.activeMessages.last;

    final regenerate = find.byKey(Key('ai-msg-regenerate-${firstReply.id}'));
    expect(regenerate, findsOneWidget);
    await tester.tap(regenerate);
    await tester.pumpAndSettle();

    expect(call, 2);
    expect(controller.ai.activeMessages, hasLength(2));
    expect(controller.ai.activeMessages.last.content, '第 2 版回答');
    expect(find.text('第 1 版回答'), findsNothing);
    expect(find.text('第 2 版回答'), findsOneWidget);
    // 重新生成的请求里不包含被丢弃的旧回复。
    expect(
      mockTransport.recordedRequests.last.messages
          .where((m) => m['role'] == 'assistant'),
      isEmpty,
    );

    // 新一轮产出操作卡片：未执行前仍可重新生成；一旦执行，两个入口都隐藏以保留执行记录。
    await _sendFromComposer(tester, '帮我把周五晚的读书会加进课表');
    expect(call, 4);
    final proposalReply = controller.ai.activeMessages.last;
    final proposalUser =
        controller.ai.activeMessages[controller.ai.activeMessages.length - 2];
    expect(proposalReply.proposals, hasLength(1));
    expect(
      find.byKey(Key('ai-msg-regenerate-${proposalReply.id}')),
      findsOneWidget,
    );
    expect(find.byKey(Key('ai-msg-edit-${proposalUser.id}')), findsOneWidget);

    await tester.runAsync(() async {
      final regeneration = controller.ai.regenerateLastReply(proposalReply.id);
      final confirmed = await controller.ai.confirmProposal(
        proposalReply.id,
        proposalReply.proposals.single.id,
      );
      expect(confirmed.ok, isTrue);
      expect(await regeneration, isFalse);
    });
    expect(controller.ai.activeMessages.last.id, proposalReply.id);
    expect(controller.ai.activeMessages.last.proposals.single.status,
        AiActionProposalStatus.confirmed);
    await tester.pumpAndSettle();

    expect(
      find.byKey(Key('ai-msg-regenerate-${proposalReply.id}')),
      findsNothing,
    );
    expect(find.byKey(Key('ai-msg-edit-${proposalUser.id}')), findsNothing);
    expect(controller.ai.rewritableLastTurn.userMessageId, isNull);
    final messageCountBefore = controller.ai.activeMessages.length;
    expect(
      await tester.runAsync(
        () => controller.ai.regenerateLastReply(proposalReply.id),
      ),
      isFalse,
    );
    expect(controller.ai.activeMessages, hasLength(messageCountBefore));
    expect(call, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑后重发：回填原消息、取消时恢复草稿、发送后替换原消息及其回复', (
    WidgetTester tester,
  ) async {
    var call = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        call += 1;
        yield AiContentDelta('回答 $call');
        yield const AiFinishChunk('stop');
      },
    );
    final controller = await _pumpAiPage(tester, mockTransport);

    await _sendFromComposer(tester, '周三下午有课吗');
    final originalUser = controller.ai.activeMessages.first;
    expect(controller.ai.activeConversation!.title, '周三下午有课吗');

    // 进入编辑前输入框里已有一段尚未发送的草稿。
    await tester.enterText(find.byKey(const Key('ai-chat-input')), '未发送的草稿');
    await tester.pump();

    final editButton = find.byKey(Key('ai-msg-edit-${originalUser.id}'));
    expect(editButton, findsOneWidget);
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    expect(_composerText(tester), '周三下午有课吗');
    expect(find.byKey(const Key('ai-edit-banner-text')), findsOneWidget);
    expect(find.text('重发'), findsOneWidget);

    // 取消编辑：恢复进入编辑前的草稿，原对话保持不变。
    await tester.tap(find.byKey(const Key('ai-edit-cancel-btn')));
    await tester.pumpAndSettle();
    expect(_composerText(tester), '未发送的草稿');
    expect(find.byKey(const Key('ai-edit-banner-text')), findsNothing);
    expect(controller.ai.activeMessages.first.id, originalUser.id);
    expect(call, 1);

    // 再次编辑并发送修改后的内容。
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    await _sendFromComposer(tester, '周四下午有课吗');

    expect(call, 2);
    final messages = controller.ai.activeMessages;
    expect(messages, hasLength(2));
    expect(messages.first.content, '周四下午有课吗');
    expect(messages.first.id, isNot(originalUser.id));
    expect(messages.last.content, '回答 2');
    expect(find.text('回答 1'), findsNothing);
    expect(_composerText(tester), isEmpty);
    expect(find.byKey(const Key('ai-edit-banner-text')), findsNothing);
    expect(controller.ai.activeConversation!.title, '周四下午有课吗');

    final resent = mockTransport.recordedRequests.last.messages;
    expect(resent.map((m) => m['role']).toList(), <String>['system', 'user']);
    expect(resent.last['content'].toString(), startsWith('周四下午有课吗'));
    expect(jsonEncode(resent).contains('周三下午有课吗'), isFalse);
    // 编辑期间切换会话与主动取消一致，恢复原草稿及其附件。
    AiImagePickerService.debugPickerOverride = ({
      required AiImagePickSource source,
      required int maxImages,
    }) async => const [
      AiImageAttachment(
        id: 'draft', name: 'draft.png', mimeType: 'image/png',
        base64Data: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      ),
    ];
    addTearDown(() => AiImagePickerService.debugPickerOverride = null);
    await tester.enterText(find.byKey(const Key('ai-chat-input')), '保留我的草稿');
    await tester.tap(find.byKey(const Key('ai-attach-image-btn')));
    await tester.pumpAndSettle();
    final draftImage = find.byKey(const Key('ai-remove-attachment-draft'));
    expect(draftImage, findsOneWidget);
    await tester.tap(find.byKey(Key('ai-msg-edit-${messages.first.id}')));
    await tester.pumpAndSettle();
    expect(draftImage, findsNothing);
    controller.ai.startNewConversation();
    await tester.pumpAndSettle();
    expect(_composerText(tester), '保留我的草稿');
    expect(draftImage, findsOneWidget);
    expect(find.byKey(const Key('ai-edit-banner-text')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('重试被拒绝（纯图片消息的原图已被清理）时保留原消息对；带文字的消息重试时保留附件元信息', (
    WidgetTester tester,
  ) async {
    var call = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        call += 1;
        throw const AiTransportException(
          '无法连接 AI 模型服务：当前网络不可用',
          isNetworkError: true,
        );
      },
    );
    final controller = (await tester.runAsync(
      () => _createController(aiTransport: mockTransport),
    ))!;
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.ai.saveProfile(
        presetId: 'ollama',
        name: '本地 Ollama',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        requiresApiKey: false,
      ),
    );
    // 超过本地持久化配额（150 万字符）的图片在落盘时会被剥离原图、仅保留元信息。
    AiImageAttachment hugeImage(String id) => AiImageAttachment(
          id: id,
          name: 'huge_photo.png',
          mimeType: 'image/png',
          base64Data: 'A' * 1600000,
        );
    Future<void> reloadFromStorage() async {
      final scope = controller.activeStorageScopeKey;
      controller.ai.syncScope('__reload__');
      controller.ai.syncScope(scope);
    }

    await tester.runAsync(
      () => controller.ai.sendMessage(
        '',
        attachments: <AiImageAttachment>[hugeImage('img-only')],
      ),
    );
    expect(call, 1);
    await tester.runAsync(reloadFromStorage);
    final imageOnly = controller.ai.activeMessages;
    expect(imageOnly, hasLength(2));
    expect(imageOnly.first.attachments.single.hasImageData, isFalse);
    expect(imageOnly.last.errorMessage, isNotEmpty);

    final rejected = await tester.runAsync(
      () => controller.ai.retryFailedMessage(imageOnly.last.id),
    );
    expect(rejected, isFalse);
    expect(call, 1);
    expect(
      controller.ai.activeMessages.map((m) => m.id).toList(),
      imageOnly.map((m) => m.id).toList(),
    );

    // 带文字的消息仍可重试：原图以文字占位告知模型，气泡仍保留附件名称。
    controller.ai.startNewConversation();
    await tester.runAsync(
      () => controller.ai.sendMessage(
        '帮我看看这张课表',
        attachments: <AiImageAttachment>[hugeImage('img-with-text')],
      ),
    );
    expect(call, 2);
    await tester.runAsync(reloadFromStorage);
    final withText = controller.ai.activeMessages;
    expect(withText.first.content, '帮我看看这张课表');
    expect(withText.first.attachments.single.hasImageData, isFalse);

    final accepted = await tester.runAsync(
      () => controller.ai.retryFailedMessage(withText.last.id),
    );
    expect(accepted, isTrue);
    expect(call, 3);
    final retried = controller.ai.activeMessages;
    expect(retried, hasLength(2));
    expect(retried.first.attachments.single.name, 'huge_photo.png');
    final wireUser =
        mockTransport.recordedRequests.last.messages.last['content'].toString();
    expect(wireUser, startsWith('帮我看看这张课表'));
    expect(wireUser, contains('huge_photo.png'));
    expect(wireUser, contains('原图已省略'));
  });

  testWidgets('Markdown：表格单元格渲染行内格式与列对齐、松散有序列表保留序号、链接点击后复制地址', (
    WidgetTester tester,
  ) async {
    final clipboardWrites = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          final args = methodCall.arguments as Map<Object?, Object?>;
          clipboardWrites.add(args['text']! as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    const reply = '## 选课建议\n'
        '\n'
        '| 课程 | 结论 |\n'
        '| :--- | ---: |\n'
        '| **数据结构** | 推荐 `必修` |\n'
        '\n'
        '1. 第一步\n'
        '\n'
        '2. 第二步\n'
        '   - 子项说明\n'
        '\n'
        '3. 第三步\n'
        '\n'
        '详见 [教务处通知](https://jwc.example.edu/notice?id=7) 或 https://example.edu/help。';
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        yield const AiContentDelta(reply);
        yield const AiFinishChunk('stop');
      },
    );
    await _pumpAiPage(tester, mockTransport);
    await _sendFromComposer(tester, '给我选课建议');

    // 表格单元格内的加粗与行内代码被渲染而不是原样显示标记符号。
    expect(find.text('数据结构'), findsOneWidget);
    expect(find.text('推荐 必修'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('`'), findsNothing);
    // 分隔行声明的列对齐生效。
    expect(tester.widget<Text>(find.text('数据结构')).textAlign, TextAlign.start);
    expect(tester.widget<Text>(find.text('推荐 必修')).textAlign, TextAlign.end);

    // 条目之间有空行、中间夹着子项的有序列表仍是同一个列表，序号为 1. 2. 3.
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('2.'), findsOneWidget);
    expect(find.text('3.'), findsOneWidget);
    expect(find.text('◦'), findsOneWidget);
    expect(find.text('子项说明'), findsOneWidget);

    // 链接只显示文字；点击后把地址写入剪贴板并提示。
    final linkParagraph = find.textContaining('教务处通知');
    expect(linkParagraph, findsOneWidget);
    expect(
      tester.widget<Text>(linkParagraph).textSpan!.toPlainText(),
      '详见 教务处通知 或 https://example.edu/help。',
    );
    await _tapInlineText(tester, linkParagraph, '教务处通知');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(clipboardWrites, <String>['https://jwc.example.edu/notice?id=7']);
    expect(find.text('链接已复制到剪贴板'), findsOneWidget);

    // 裸链接同样可点击，且句末的全角句号不计入地址。
    await _tapInlineText(tester, linkParagraph, 'example.edu/help');
    await tester.pump();
    expect(clipboardWrites.last, 'https://example.edu/help');

    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('流式输出期间历史消息的气泡整体复用、不重新解析 Markdown，流式消息中未变化的块也被复用', (
    WidgetTester tester,
  ) async {
    addTearDown(() => AiMarkdownView.debugOnParse = null);
    const historyReply = '## 历史回复\n\n- 要点一\n- 要点二';
    var call = 0;
    final liveStream = StreamController<AiStreamChunk>();
    final mockTransport = MockAiTransport(
      onStream: (req, token) {
        call += 1;
        if (call == 1) {
          return Stream<AiStreamChunk>.fromIterable(const <AiStreamChunk>[
            AiContentDelta(historyReply),
            AiFinishChunk('stop'),
          ]);
        }
        return liveStream.stream;
      },
    );
    final controller = await _pumpAiPage(tester, mockTransport);
    await _sendFromComposer(tester, '第一问');
    final historyBubble = find.byKey(
      ValueKey<String>('ai-bubble-${controller.ai.activeMessages.last.id}'),
    );
    expect(historyBubble, findsOneWidget);

    // 第二轮保持流式连接不结束（等待期间有无限旋转的加载指示，不能使用 pumpAndSettle）。
    await tester.enterText(find.byKey(const Key('ai-chat-input')), '第二问');
    await tester.tap(find.byKey(const Key('ai-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(call, 2);
    expect(controller.ai.isGenerating, isTrue);

    Future<void> streamDelta(String text) async {
      liveStream.add(AiContentDelta(text));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    }

    await streamDelta('第一段已经写完。\n\n');
    await streamDelta('第二段');
    final historyBubbleBefore = tester.widget(historyBubble);
    final firstParagraphBefore = tester.widget(find.text('第一段已经写完。'));

    final parsed = <String>[];
    AiMarkdownView.debugOnParse = parsed.add;
    for (var i = 0; i < 6; i++) {
      await streamDelta('继续追加$i');
    }

    // 每个增量只解析正在流式输出的那条消息；历史消息一次都没有重新解析。
    expect(parsed, hasLength(6));
    expect(parsed.every((p) => p.startsWith('第一段已经写完。')), isTrue);
    expect(parsed.contains(historyReply), isFalse);
    // 历史气泡是同一个 widget 实例（框架因此跳过其整棵子树的重建）。
    expect(identical(tester.widget(historyBubble), historyBubbleBefore), isTrue);
    // 流式消息里已经定稿的第一段也没有被重建，只有末尾的段落在变化。
    expect(
      identical(
        tester.widget(find.text('第一段已经写完。')),
        firstParagraphBefore,
      ),
      isTrue,
    );
    expect(find.textContaining('继续追加5'), findsOneWidget);

    liveStream.add(const AiFinishChunk('stop'));
    await liveStream.close();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(controller.ai.isGenerating, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('停止生成且尚无正文时仅显示提示，该提示不会作为助手原话进入下一轮请求', (
    WidgetTester tester,
  ) async {
    var call = 0;
    final hanging = StreamController<AiStreamChunk>();
    final mockTransport = MockAiTransport(
      onStream: (req, token) {
        call += 1;
        if (call == 1) {
          token.addListener(() {
            if (!hanging.isClosed) hanging.close();
          });
          return hanging.stream;
        }
        return Stream<AiStreamChunk>.fromIterable(const <AiStreamChunk>[
          AiContentDelta('这次正常回答'),
          AiFinishChunk('stop'),
        ]);
      },
    );
    final controller = await _pumpAiPage(tester, mockTransport);

    await tester.enterText(find.byKey(const Key('ai-chat-input')), '甲问题');
    await tester.tap(find.byKey(const Key('ai-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('ai-stop-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ai-stop-btn')));
    await tester.pump();
    await tester.pumpAndSettle();

    final stopped = controller.ai.activeMessages.last;
    expect(stopped.isStreaming, isFalse);
    expect(stopped.content, isEmpty);
    expect(stopped.errorMessage, isEmpty);
    expect(stopped.noticeMessage, '已停止生成。');
    expect(find.text('已停止生成。'), findsOneWidget);

    await _sendFromComposer(tester, '乙问题');
    expect(call, 2);
    final secondRequest = mockTransport.recordedRequests.last.messages;
    // 被停止的空回复不进入历史，两条用户消息合并为一条，保持 user/assistant 严格交替。
    expect(
      secondRequest.map((m) => m['role']).toList(),
      <String>['system', 'user'],
    );
    expect(
      secondRequest.last['content'].toString(),
      startsWith('甲问题\n\n乙问题'),
    );
    expect(jsonEncode(secondRequest).contains('已停止生成'), isFalse);
    expect(find.text('这次正常回答'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('模型返回空回复时给出明确错误与重试入口，而不是留下空白气泡', (
    WidgetTester tester,
  ) async {
    var call = 0;
    final mockTransport = MockAiTransport(
      onStream: (req, token) async* {
        call += 1;
        if (call == 1) {
          yield const AiFinishChunk('stop');
        } else if (call == 2) {
          yield const AiContentDelta(' \n\t');
          yield const AiFinishChunk('stop');
        } else {
          yield const AiContentDelta('这次有内容了');
          yield const AiFinishChunk('stop');
        }
      },
    );
    final controller = await _pumpAiPage(tester, mockTransport);
    await _sendFromComposer(tester, '你好');

    final empty = controller.ai.activeMessages.last;
    expect(empty.content, isEmpty);
    expect(empty.errorMessage, contains('模型未返回任何内容'));
    expect(find.textContaining('模型未返回任何内容'), findsOneWidget);
    final retry = find.byKey(Key('ai-msg-retry-${empty.id}'));
    expect(retry, findsOneWidget);

    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(call, 2);
    final whitespace = controller.ai.activeMessages.last;
    expect(whitespace.content, isEmpty);
    expect(whitespace.errorMessage, contains('模型未返回任何内容'));
    await tester.tap(find.byKey(Key('ai-msg-retry-${whitespace.id}')));
    await tester.pumpAndSettle();
    expect(call, 3);
    expect(controller.ai.activeMessages, hasLength(2));
    expect(controller.ai.activeMessages.last.errorMessage, isEmpty);
    expect(find.text('这次有内容了'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '长对话上滑超过阈值时显示悬浮液态玻璃「回到底部」按钮（iOS 26 挂载 NativeAppleGlassButton），点击平滑回到底部',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (WidgetTester tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      AppleWindowBridge.resetCapabilitiesCacheForTest();
      messenger.setMockMethodCallHandler(AppleWindowBridge.channel, (
        MethodCall call,
      ) async {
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
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 640);

      final longReply = List<String>.generate(
        40,
        (i) => '第 ${i + 1} 行长回复内容，用于撑高消息滚动视口并测试回到底部悬浮胶囊按钮。',
      ).join('\n\n');

      final mockTransport = MockAiTransport(
        onStream: (req, token) async* {
          yield AiContentDelta(longReply);
          yield const AiFinishChunk('stop');
        },
      );
      final controller = (await tester.runAsync(
        () => _createController(
          aiTransport: mockTransport,
          glassPref: AppleGlassPreference.auto,
        ),
      ))!;
      addTearDown(controller.dispose);
      await tester.runAsync(
        () => controller.ai.saveProfile(
          presetId: 'ollama',
          name: '本地 Ollama',
          baseUrl: 'http://127.0.0.1:11434/v1',
          model: 'qwen2.5:7b',
          requiresApiKey: false,
        ),
      );
      controller.selectTab(CourseLensTabs.ai);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      await _sendFromComposer(tester, '请输出一段很长的总结');

      // 初始贴底时不显示「回到底部」按钮
      expect(find.byKey(const Key('ai-scroll-to-bottom-btn')), findsNothing);

      // 向上拖动消息列表离开底部 > 80px
      await tester.drag(
        find.descendant(
          of: find.byType(AiChatWorkspace),
          matching: find.byType(ListView),
        ),
        const Offset(0, 320),
      );
      await tester.pumpAndSettle();

      final scrollBtn = find.byKey(const Key('ai-scroll-to-bottom-btn'));
      expect(scrollBtn, findsOneWidget);
      expect(
        find.descendant(
          of: scrollBtn,
          matching: find.byType(NativeAppleGlassButton),
        ),
        findsOneWidget,
      );

      // 通过底层 Scrollable 验证当前确实不在底部，再直接触发按钮 onPressed 回到底部
      final scrollableState = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(AiChatWorkspace),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        scrollableState.position.maxScrollExtent -
            scrollableState.position.pixels,
        greaterThan(80),
      );
      tester.widget<LiquidGlassButton>(scrollBtn).onPressed!();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai-scroll-to-bottom-btn')), findsNothing);
      expect(
        scrollableState.position.maxScrollExtent -
            scrollableState.position.pixels,
        lessThanOrEqualTo(1.0),
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _SearchCapTestController extends _LiveBridgeTestController {
  _SearchCapTestController({
    required super.preferences,
    required super.secureStore,
    required super.residency,
  });

  @override
  Future<List<CourseOffer>> querySelectableCoursesForAi({
    String keyword = '',
    String teacher = '',
    bool onlyAvailable = false,
  }) async {
    return <CourseOffer>[
      for (var i = 0; i < 10; i++)
        CourseOffer(
          id: 'CAP$i',
          name: '检索课程$i',
          time: '星期五第${(i % 4) * 2 + 1}-${(i % 4) * 2 + 2}节{1-16周}',
          capacity: 50,
          selected: 10,
        ),
    ];
  }
}

class _LiveBridgeTestController extends AppController {
  _LiveBridgeTestController({
    required super.preferences,
    required super.secureStore,
    required super.residency,
  }) : super(nowProvider: () => DateTime(2025, 11, 10, 9, 30)) {
    isDemoMode = false;
    scheduleTermId = '2025-2026-1';
    hasLoadedSchedule = true;
    hasLoadedEnrolledCourses = true;
    enrolledCourses = const <EnrolledCourseEntry>[
      EnrolledCourseEntry(
        courseCode: 'OLD001',
        courseName: '2024春历史已选课',
      ),
    ];
    hasLoadedAcademicProgress = true;
    academicProgress = AcademicProgressReport(
      categories: const <CreditCategoryNode>[
        CreditCategoryNode(
          id: 'cat_req',
          name: '专业必修',
          isLeaf: true,
          requiredCredits: 8,
          earnedCredits: 4,
          remainingCredits: 4,
          passed: false,
        ),
      ],
    );
    planCoursesByCategory = const <String, List<PlanCourseEntry>>{};
  }

  final List<String> loadedPlanCategoryIds = <String>[];

  @override
  Future<void> ensureCourseCatalogLoaded() async {}

  @override
  Future<({String termId, List<EnrolledCourseEntry> courses})>
      queryEnrolledCoursesForAi({String? termId}) async {
    final target =
        (termId != null && termId.trim().isNotEmpty) ? termId.trim() : scheduleTermId;
    return (
      termId: target,
      courses: const <EnrolledCourseEntry>[
        EnrolledCourseEntry(
          courseCode: 'NEW2025',
          courseName: '2025秋已选课',
        ),
      ],
    );
  }

  @override
  Future<List<PlanCourseEntry>> loadAcademicProgressCourses(
    String categoryId, {
    bool forceRefresh = false,
  }) async {
    loadedPlanCategoryIds.add(categoryId);
    final list = categoryId == 'cat_req'
        ? const <PlanCourseEntry>[
            PlanCourseEntry(
              courseCode: 'REQ101',
              courseName: '操作系统原理',
              status: PlanCourseStatus.unstudied,
            ),
          ]
        : const <PlanCourseEntry>[];
    planCoursesByCategory = <String, List<PlanCourseEntry>>{
      ...planCoursesByCategory,
      categoryId: list,
    };
    return list;
  }

  @override
  Future<List<CourseOffer>> querySelectableCoursesForAi({
    String keyword = '',
    String teacher = '',
    bool onlyAvailable = false,
  }) async {
    return const <CourseOffer>[
      CourseOffer(
        id: 'OPT202',
        name: '艺术鉴赏',
        time: '星期二第5-6节{1-16周}',
        capacity: 50,
        selected: 10,
      ),
      CourseOffer(
        id: 'REQ101',
        name: '操作系统原理',
        time: '星期三第3-4节{1-16周}',
        capacity: 60,
        selected: 20,
      ),
    ];
  }

  @override
  Future<List<CourseSection>> loadSectionsForCourse(
    String courseId, {
    bool forceRefresh = false,
  }) async => const <CourseSection>[];
}
