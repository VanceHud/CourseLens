import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/ai/ai_assistant_screen.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/apple/apple_glass_shell.dart';
import 'package:courselens/ui/core/widgets.dart';
import 'package:courselens/ui/onboarding/onboarding_screen.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryAssetBundle extends AssetBundle {
  _InMemoryAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return utf8.decode(bytes);
  }
}

class _TestResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '初始引导测试常驻服务';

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

HttpResponse _html(
  String url,
  String body, {
  int status = 200,
  String? finalUrl,
  List<String> setCookies = const <String>[],
}) =>
    HttpResponse(
      status: status,
      headers: <String, List<String>>{
        'Content-Type': const <String>['text/html; charset=utf-8'],
        if (setCookies.isNotEmpty) 'Set-Cookie': setCookies,
      },
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: finalUrl ?? url,
    );

HttpResponse _json(String url, Object payload, {int status = 200}) =>
    HttpResponse(
      status: status,
      headers: const <String, List<String>>{
        'Content-Type': <String>['application/json; charset=utf-8'],
      },
      body: Uint8List.fromList(utf8.encode(jsonEncode(payload))),
      finalUrl: url,
    );

class _MockZfLoginEngine implements HttpEngine {
  _MockZfLoginEngine(this.publicKeyJson, this.loginHtml);

  final String publicKeyJson;
  final String loginHtml;

  @override
  Future<HttpResponse> execute(HttpRequest request) async {
    final path = Uri.parse(request.url).path;
    if (path.endsWith('/xtgl/login_slogin.html') &&
        request.method == HttpMethod.get) {
      return _html(
        request.url,
        loginHtml,
        setCookies: const <String>['JSESSIONID=OB_PRE; Path=/jwglxt'],
      );
    }
    if (path.endsWith('/xtgl/login_getPublicKey.html')) {
      return _json(request.url, jsonDecode(publicKeyJson) as Object);
    }
    if (path.endsWith('/xtgl/login_slogin.html') &&
        request.method == HttpMethod.post) {
      return _html(
        request.url,
        '<html><body><input id="sessionUserKey" value="20260001"/>'
        '<h4 class="media-heading">周启明&nbsp;&nbsp;学生</h4></body></html>',
        finalUrl:
            'https://jwglxt.example-univ.edu.cn/jwglxt/xtgl/index_initMenu.html',
        setCookies: const <String>['JSESSIONID=OB_AUTH; Path=/jwglxt'],
      );
    }
    if (path.endsWith('/xtgl/index_initMenu.html')) {
      return _html(
        request.url,
        '<html><body><input id="sessionUserKey" value="20260001"/>'
        '<h4 class="media-heading">周启明&nbsp;&nbsp;学生</h4></body></html>',
      );
    }
    if (path.endsWith('/xtgl/index_cxYhxxIndex.html')) {
      return _html(
        request.url,
        '<html><body><h4 class="media-heading">周启明&nbsp;&nbsp;学生</h4>'
        '<p>信息学院 计科261</p></body></html>',
      );
    }
    if (path.endsWith('/kbcx/xskbcx_cxXskbcxIndex.html')) {
      return _html(
        request.url,
        '<html><body><select id="xnm"><option value="2026" selected>2026-2027</option></select>'
        '<select id="xqm"><option value="3" selected>1</option></select></body></html>',
      );
    }
    if (path.endsWith('/kbcx/xskbcx_cxXsgrkb.html')) {
      return _json(request.url, <String, Object?>{
        'xsxx': <String, String>{
          'XM': '周启明',
          'XH': '20260001',
          'JGMC': '信息学院',
          'BJMC': '计科261',
        },
        'kbList': <Map<String, Object?>>[
          <String, Object?>{
            'kch_id': 'CS101',
            'kcmc': '计算机导论',
            'xm': '王教授',
            'cdmc': '致知楼201',
            'xqmc': '主校区',
            'xqj': '1',
            'jcs': '1-2',
            'zcd': '1-16周',
            'xf': '3.0',
          },
        ],
        'sjkList': const <Object?>[],
      });
    }
    if (path.endsWith('/kbcx/xskbcx_cxRjc.html')) {
      return _json(request.url, const <Object?>[]);
    }
    if (path.endsWith('/cjcx/cjcx_cxDgXscj.html') ||
        path.endsWith('/cjcx/cjcx_cxXsgrcj.html') ||
        path.endsWith('/kwgl/kscx_cxXsksxxIndex.html') ||
        path.endsWith('/xsxxxggl/xsgrxxwh_cxXsgrxx.html') ||
        path.endsWith('/xkgl/common_cxXsxkmd.html') ||
        path.endsWith('/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html')) {
      return _json(request.url, const <String, Object?>{'items': <Object?>[]});
    }
    if (path.endsWith('/xsxy/xsxyqk_cxXsxyqkIndex.html')) {
      return _html(request.url, '<html><body></body></html>');
    }
    if (path.endsWith('/xsxk/zzxkyzb_cxZzxkYzbIndex.html')) {
      return _html(
        request.url,
        '<html><body><input id="iskxk" value="0"/>当前不在选课时间内</body></html>',
      );
    }
    return _html(request.url, '', status: 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final assetBundle = _InMemoryAssetBundle(<String, Uint8List>{
    'assets/fixtures/demo.fixtures.json':
        File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
  });
  final publicKeyJson =
      File('test/fixtures/academic/qust-publickey.json').readAsStringSync();
  final loginHtml =
      File('test/fixtures/academic/qust-login-jwglxt.html').readAsStringSync();

  Future<AppController> createController({
    Map<String, Object> initialPrefs = const <String, Object>{},
    SecureStore? secureStore,
    HttpEngine? liveEngine,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    final prefs = await PreferencesStore.open();
    final controller = AppController(
      preferences: prefs,
      secureStore: secureStore ?? InMemorySecureStore(),
      notifications: _NoopNotificationService(),
      residency: _TestResidencyService(),
      assetBundle: assetBundle,
      liveHttpEngineBuilder: liveEngine == null ? null : (_, _) => liveEngine,
      nowProvider: () => DateTime(2026, 9, 14, 9, 30),
    );
    await controller.bootstrap();
    if (themeMode != ThemeMode.system) {
      await controller.updateThemeMode(themeMode);
    }
    return controller;
  }

  group('初始引导触发策略与老用户兼容', () {
    test('全新空白偏好默认显示初始引导，完成后落盘且再次构造不再弹出', () async {
      final controller = await createController();
      addTearDown(controller.dispose);

      expect(controller.shouldShowOnboarding, isTrue);
      expect(controller.isReplayingOnboarding, isFalse);

      await controller.completeOnboarding();
      expect(controller.shouldShowOnboarding, isFalse);

      final prefs = await PreferencesStore.open();
      expect(prefs.onboardingCompleted, isTrue);

      final recreated = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: _TestResidencyService(),
        assetBundle: assetBundle,
      );
      addTearDown(recreated.dispose);
      expect(recreated.shouldShowOnboarding, isFalse);
    });

    test('老用户存在历史账号/活跃账号/实连标记/Worker 网关或安全存储会话时自动静默跳过', () async {
      final profile = const AccountProfile(
        schoolId: 'demo_u',
        schoolName: '示例大学',
        accountKey: '2025001',
        academicBaseUrl: 'https://jw.demo.edu.cn/jwglxt',
      );
      final cases = <String, Map<String, Object>>{
        'cl.accounts': <String, Object>{
          'cl.accounts': jsonEncode(<Object>[profile.toJson()]),
        },
        'cl.active_account': <String, Object>{
          'cl.active_account': profile.compositeId,
        },
        'cl.demo_mode=false': const <String, Object>{
          'cl.demo_mode': false,
        },
        'cl.worker_base_url': const <String, Object>{
          'cl.worker_base_url': 'https://gw.example.workers.dev',
        },
      };

      for (final entry in cases.entries) {
        final ctrl = await createController(initialPrefs: entry.value);
        addTearDown(ctrl.dispose);
        expect(
          ctrl.shouldShowOnboarding,
          isFalse,
          reason: '老用户信号 ${entry.key} 应静默跳过首次引导',
        );
        final prefs = await PreferencesStore.open();
        expect(prefs.onboardingCompleted, isTrue);
      }

      // 即使 SharedPreferences 为空，但系统安全存储已有归档会话，bootstrap 也会自动静默跳过
      final secureStore = InMemorySecureStore();
      final archive = SessionArchive(
        store: secureStore,
        service: 'dev.courselens.sessions',
      );
      await archive.save(
        const SavedAccount(
          schoolId: 'demo_u',
          accountKey: '2025001',
          protocol: 'jwglxt',
          baseUrl: 'https://jw.demo.edu.cn/jwglxt',
          username: '2025001',
        ),
        const <StoredCookie>[],
      );
      final restoredCtrl = await createController(secureStore: secureStore);
      addTearDown(restoredCtrl.dispose);
      expect(restoredCtrl.shouldShowOnboarding, isFalse);
    });
  });

  group('全屏三步引导交互、双主题与五端响应式渲染', () {
    testWidgets('全新冷启动展示 3 步引导，支持前进/后退保留草稿、高校中立并可跳过进入演示主界面', (
      WidgetTester tester,
    ) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);

      final controller = (await tester.runAsync(
        () => createController(
          initialPrefs: const <String, Object>{
            'cl.apple_glass_preference': 'off',
          },
        ),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // Step 1
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(AppleGlassSidebar), findsNothing);
      expect(find.text('欢迎使用 CourseLens'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('纯客户端运行 · 凭据零上传'), findsOneWidget);

      // Step 1 -> Step 2
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('连接高校教务'), findsOneWidget);
      // 严守高校中立：打开预设弹窗前不得硬编码暴露特定高校名称
      expect(find.textContaining('青科大'), findsNothing);

      // 填写明文 HTTP 地址触发安全警告，且切换步骤后草稿完整保留
      await tester.enterText(
        find.byKey(const Key('onboarding-academic-url-field')),
        'http://jw.example.edu.cn/jwglxt',
      );
      await tester.pumpAndSettle();
      expect(find.byType(PlainTextHttpWarning), findsOneWidget);

      // Step 2 -> Step 3
      await tester.tap(find.byKey(const Key('onboarding-continue-demo')));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      expect(find.text('可选：配置 AI 教务助手'), findsOneWidget);

      // Step 3 -> Step 2 回退校验草稿保活
      await tester.tap(find.byKey(const Key('onboarding-prev-button')));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      final urlField = tester.widget<TextField>(
        find.byKey(const Key('onboarding-academic-url-field')),
      );
      expect(urlField.controller?.text, 'http://jw.example.edu.cn/jwglxt');

      // Step 2 -> Step 3 -> 完成进入主工作台
      await tester.tap(find.byKey(const Key('onboarding-continue-demo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onboarding-finish-button')));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(AppleGlassSidebar), findsOneWidget);
      expect(controller.isDemoMode, isTrue);
      expect(controller.selectedTabIndex, CourseLensTabs.schedule);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与宽屏下液态玻璃与柔光省电（浅色/深色）三步遍历零溢出零异常', (
      WidgetTester tester,
    ) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;

      final configs = <(Size, AppleGlassPreference, ThemeMode)>[
        (const Size(390, 844), AppleGlassPreference.reduced, ThemeMode.light),
        (const Size(390, 844), AppleGlassPreference.auto, ThemeMode.dark),
        (const Size(1280, 760), AppleGlassPreference.reduced, ThemeMode.dark),
        (const Size(1280, 760), AppleGlassPreference.auto, ThemeMode.light),
      ];

      for (final (size, glassPref, themeMode) in configs) {
        tester.view.physicalSize = size;
        final controller = (await tester.runAsync(
          () => createController(
            initialPrefs: <String, Object>{
              'cl.apple_glass_preference': glassPref.name,
            },
            themeMode: themeMode,
          ),
        ))!;
        addTearDown(controller.dispose);

        await tester.pumpWidget(CourseLensApp(controller: controller));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('2 / 3'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('onboarding-continue-demo')));
        await tester.pumpAndSettle();
        expect(find.text('3 / 3'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingScreen), findsNothing);
        expect(find.byType(AppleGlassShell), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('引导内真实教务登录、BYOK AI 配置与设置页重放', () {
    testWidgets('Step 2 内嵌直连登录真实高校成功并展示已连接卡片，Step 3 接入 BYOK AI 后直达 AI 页', (
      WidgetTester tester,
    ) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 860);

      final engine = _MockZfLoginEngine(publicKeyJson, loginHtml);
      final controller = (await tester.runAsync(
        () => createController(
          initialPrefs: const <String, Object>{
            'cl.apple_glass_preference': 'off',
          },
          liveEngine: engine,
        ),
      ))!;
      addTearDown(controller.dispose);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 进入 Step 2 并打开预设模板选择器验证共享弹窗可用
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('onboarding-preset-picker')));
      await tester.pumpAndSettle();
      expect(find.text('选择教务预设模板'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      // 填写任意高校教务地址与凭据并点击「登录并连接」
      await tester.enterText(
        find.byKey(const Key('onboarding-academic-url-field')),
        'https://jwglxt.example-univ.edu.cn/jwglxt',
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-username-field')),
        '20260001',
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-password-field')),
        'secret-pass',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('onboarding-login-submit')),
      );
      await tester.tap(find.byKey(const Key('onboarding-login-submit')));
      await tester.pumpAndSettle();

      expect(controller.isDemoMode, isFalse);
      expect(controller.identity.name, '周启明');
      expect(find.byKey(const Key('onboarding-connected-banner')), findsOneWidget);

      // 进入 Step 3 并通过快速配置抽屉保存一个本地免密 Ollama 模型配置档
      await tester.tap(find.byKey(const Key('onboarding-next-button')));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('onboarding-ai-preset-ollama')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('ai-quick-setup-save')));
      await tester.tap(find.byKey(const Key('ai-quick-setup-save')));
      await tester.pumpAndSettle();

      expect(controller.ai.isConfigured, isTrue);
      expect(
        find.byKey(const Key('onboarding-ai-configured-card')),
        findsOneWidget,
      );

      // 点击「打开 AI 助手」完成引导并直达 AI 标签页
      await tester.tap(find.byKey(const Key('onboarding-open-ai-finish')));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(controller.selectedTabIndex, CourseLensTabs.ai);
      expect(find.byType(AiAssistantScreen), findsOneWidget);
      expect(controller.isDemoMode, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('设置页可重新查看初始引导，关闭后无损回到设置页；清除数据不劫持当前会话但下次冷启动重现引导', (
      WidgetTester tester,
    ) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 900);

      final controller = (await tester.runAsync(
        () => createController(
          initialPrefs: const <String, Object>{
            'cl.apple_glass_preference': 'off',
            'cl.onboarding_completed': true,
          },
        ),
      ))!;
      addTearDown(controller.dispose);
      controller.openSettings();

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);

      // 滚动到设置页底部「数据与诊断」并点击「重新查看初始引导」
      final reopenFinder = find.byKey(const Key('settings-reopen-onboarding'));
      await tester.scrollUntilVisible(
        reopenFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(reopenFinder);
      await tester.pumpAndSettle();

      expect(controller.shouldShowOnboarding, isTrue);
      expect(controller.isReplayingOnboarding, isTrue);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('关闭引导'), findsOneWidget);

      // 点击「关闭引导」无损返回设置页
      await tester.tap(find.byKey(const Key('onboarding-skip-button')));
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(controller.selectedTabIndex, CourseLensTabs.settings);
      expect(find.byType(SettingsScreen), findsOneWidget);

      // 清除全部本地数据后当前会话停留在设置页，但持久化完成标记已清空（下次冷启动会展示引导）
      await tester.runAsync(controller.clearAllLocalData);
      await tester.pumpAndSettle();
      expect(controller.shouldShowOnboarding, isFalse);
      expect(find.byType(SettingsScreen), findsOneWidget);

      final prefsAfterClear = (await tester.runAsync(PreferencesStore.open))!;
      expect(prefsAfterClear.onboardingCompleted, isFalse);
      final nextColdLaunch = AppController(
        preferences: prefsAfterClear,
        secureStore: InMemorySecureStore(),
        notifications: _NoopNotificationService(),
        residency: _TestResidencyService(),
        assetBundle: assetBundle,
      );
      addTearDown(nextColdLaunch.dispose);
      expect(nextColdLaunch.shouldShowOnboarding, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
