import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/apple/apple_glass.dart';
import 'package:courselens/ui/core/motion.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/core/widgets.dart';
import 'package:courselens/ui/settings/settings_screen.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => 'Liquid Glass 测试常驻服务';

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

Future<(PreferencesStore, AppController)> _createController({
  Map<String, Object> initialPrefs = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await PreferencesStore.open();
  final controller = AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _StubResidencyService(),
    nowProvider: () => DateTime(2025, 11, 10, 9, 30),
  );
  await controller.bootstrap();
  return (prefs, controller);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppleGlassPreference 解析与全平台默认判定', () {
    test('fromStorageKey 默认回退为 auto，精确识别 reduced，并将旧版 on / off 平滑迁移至 auto', () {
      expect(AppleGlassPreference.fromStorageKey(null), AppleGlassPreference.auto);
      expect(AppleGlassPreference.fromStorageKey(''), AppleGlassPreference.auto);
      expect(
        AppleGlassPreference.fromStorageKey('auto'),
        AppleGlassPreference.auto,
      );
      expect(
        AppleGlassPreference.fromStorageKey('unknown'),
        AppleGlassPreference.auto,
      );
      expect(
        AppleGlassPreference.fromStorageKey('on'),
        AppleGlassPreference.auto,
      );
      expect(
        AppleGlassPreference.fromStorageKey(' reduced '),
        AppleGlassPreference.reduced,
      );
      expect(
        AppleGlassPreference.fromStorageKey(' off '),
        AppleGlassPreference.auto,
      );
    });

    test('auto 与 reduced 在全平台与 Web 均启用液态玻璃，仅 reduced 关闭实时模糊', () {
      for (final platform in TargetPlatform.values) {
        for (final isWeb in const <bool>[false, true]) {
          expect(
            resolveAppleLiquidGlass(
              AppleGlassPreference.auto,
              platform: platform,
              isWeb: isWeb,
            ),
            isTrue,
          );
          expect(
            resolveAppleLiquidGlass(
              AppleGlassPreference.reduced,
              platform: platform,
              isWeb: isWeb,
            ),
            isTrue,
          );
        }
      }
      expect(
        resolveAppleLiquidGlassReducedEffects(AppleGlassPreference.auto),
        isFalse,
      );
      expect(
        resolveAppleLiquidGlassReducedEffects(AppleGlassPreference.reduced),
        isTrue,
      );
    });
  });

  group('PreferencesStore 与 AppController 偏好持久化', () {
    test('PreferencesStore 默认 auto，支持持久化与读取', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      expect(prefs.appleGlassPreferenceKey, 'auto');

      await prefs.setAppleGlassPreferenceKey('reduced');
      expect(prefs.appleGlassPreferenceKey, 'reduced');
    });

    test('AppController 读取、切换、持久化并重置 appleGlassPreference', () async {
      final (prefs, controller) = await _createController();
      expect(controller.appleGlassPreference, AppleGlassPreference.auto);
      expect(controller.isAppleLiquidGlassEnabled, isTrue);
      expect(controller.isAppleLiquidGlassReducedEffects, isFalse);
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.iOS, isWeb: false),
        isTrue,
      );
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.macOS, isWeb: false),
        isTrue,
      );
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.android, isWeb: false),
        isTrue,
      );
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.windows, isWeb: false),
        isTrue,
      );
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.iOS, isWeb: true),
        isTrue,
      );

      var notifications = 0;
      controller.addListener(() => notifications += 1);

      await controller.updateAppleGlassPreference(AppleGlassPreference.reduced);
      expect(controller.appleGlassPreference, AppleGlassPreference.reduced);
      expect(prefs.appleGlassPreferenceKey, 'reduced');
      expect(notifications, 1);
      expect(controller.isAppleLiquidGlassEnabled, isTrue);
      expect(controller.isAppleLiquidGlassReducedEffects, isTrue);
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.android, isWeb: false),
        isTrue,
      );
      expect(
        controller.isAppleLiquidGlassFor(TargetPlatform.windows, isWeb: true),
        isTrue,
      );

      // 相同值幂等，不重复通知
      await controller.updateAppleGlassPreference(AppleGlassPreference.reduced);
      expect(notifications, 1);

      // 使用同一 PreferencesStore 构造新控制器应还原已持久化偏好
      final restored = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        residency: _StubResidencyService(),
      );
      expect(restored.appleGlassPreference, AppleGlassPreference.reduced);

      // 清除全部本地数据后回落到默认 auto
      await controller.clearAllLocalData();
      expect(controller.appleGlassPreference, AppleGlassPreference.auto);
      expect(prefs.appleGlassPreferenceKey, 'auto');
    });
  });

  group('LiquidGlassTheme 与 CourseLensTheme 注册校验', () {
    test('CourseLensTheme 全平台统一注册静谧光学液态玻璃与柔光省电双态令牌', () {
      final lightGlass = CourseLensTheme.light();
      final darkGlass = CourseLensTheme.dark();

      expect(lightGlass.extension<LiquidGlassTheme>()?.enabled, isTrue);
      expect(lightGlass.extension<LiquidGlassTheme>()?.reducedEffects, isFalse);
      expect(darkGlass.extension<LiquidGlassTheme>()?.enabled, isTrue);
      expect(darkGlass.extension<LiquidGlassTheme>()?.reducedEffects, isFalse);
      expect(
        lightGlass.scaffoldBackgroundColor,
        LiquidGlassTheme.light.backdropBase,
      );
      expect(
        darkGlass.scaffoldBackgroundColor,
        LiquidGlassTheme.dark.backdropBase,
      );

      final lightReduced = CourseLensTheme.light(reducedEffects: true);
      final darkReduced = CourseLensTheme.dark(reducedEffects: true);
      expect(lightReduced.extension<LiquidGlassTheme>()?.enabled, isTrue);
      expect(lightReduced.extension<LiquidGlassTheme>()?.reducedEffects, isTrue);
      expect(darkReduced.extension<LiquidGlassTheme>()?.enabled, isTrue);
      expect(darkReduced.extension<LiquidGlassTheme>()?.reducedEffects, isTrue);
    });

    test('LiquidGlassTheme.copyWith 与 lerp 行为正确', () {
      final modified = LiquidGlassTheme.light.copyWith(
        blurSigma: 30.0,
        refractionStrength: 0.3,
        reducedEffects: true,
      );
      expect(modified.blurSigma, 30.0);
      expect(modified.refractionStrength, 0.3);
      expect(modified.enabled, isTrue);
      expect(modified.reducedEffects, isTrue);

      final mid = LiquidGlassTheme.light.lerp(LiquidGlassTheme.darkReduced, 0.5);
      expect(mid.brightness, Brightness.dark);
      expect(mid.reducedEffects, isTrue);
      expect(mid.blurSigma, closeTo(23.0, 0.001));
    });

    testWidgets('context.isLiquidGlassEnabled 与 context.liquidGlass 正确解析', (
      WidgetTester tester,
    ) async {
      late bool glassLightEnabled;
      late bool glassDarkEnabled;
      late bool fallbackEnabled;
      late LiquidGlassTheme darkGlassTokens;

      await tester.pumpWidget(
        Column(
          children: <Widget>[
            Theme(
              data: ThemeData.light(),
              child: Builder(
                builder: (ctx) {
                  fallbackEnabled = ctx.isLiquidGlassEnabled;
                  expect(ctx.liquidGlass.enabled, isTrue);
                  return const SizedBox.shrink();
                },
              ),
            ),
            Theme(
              data: CourseLensTheme.light(),
              child: Builder(
                builder: (ctx) {
                  glassLightEnabled = ctx.isLiquidGlassEnabled;
                  return const SizedBox.shrink();
                },
              ),
            ),
            Theme(
              data: CourseLensTheme.dark(),
              child: Builder(
                builder: (ctx) {
                  glassDarkEnabled = ctx.isLiquidGlassEnabled;
                  darkGlassTokens = ctx.liquidGlass;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      );

      expect(fallbackEnabled, isTrue);
      expect(glassLightEnabled, isTrue);
      expect(glassDarkEnabled, isTrue);
      expect(darkGlassTokens.isDark, isTrue);
      expect(darkGlassTokens.enabled, isTrue);
    });
  });

  group('LiquidGlassShaderRegistry 与核心玻璃组件渲染及降级', () {
    test('LiquidGlassShaderRegistry 在测试环境安全跳过/降级且不抛异常', () async {
      LiquidGlassShaderRegistry.resetForTesting();
      final program = await LiquidGlassShaderRegistry.preload();
      // flutter test 运行于非 Impeller 后端，安全返回 null
      expect(program, isNull);
      expect(LiquidGlassShaderRegistry.isLoaded, isFalse);

      // 即使强制触发加载失败路径，也应静默捕获并标记 hasFailed 而不抛出
      await expectLater(
        LiquidGlassShaderRegistry.preload(ignoreSupportCheck: true),
        completes,
      );
      LiquidGlassShaderRegistry.resetForTesting();
    });

    testWidgets('LiquidGlassSurface 变体、BackdropFilter 策略与交互按压安全收敛', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(liquidGlass: true),
          home: const Scaffold(
            body: Column(
              children: <Widget>[
                LiquidGlassSurface(
                  key: ValueKey<String>('regular-glass'),
                  variant: LiquidGlassVariant.regular,
                  interactive: true,
                  padding: EdgeInsets.all(12),
                  child: Text('悬浮玻璃'),
                ),
                LiquidGlassSurface(
                  key: ValueKey<String>('card-glass'),
                  variant: LiquidGlassVariant.card,
                  padding: EdgeInsets.all(12),
                  child: Text('内容卡片玻璃'),
                ),
                LiquidGlassSurface(
                  key: ValueKey<String>('tinted-glass'),
                  variant: LiquidGlassVariant.tinted,
                  padding: EdgeInsets.all(12),
                  child: Text('强调玻璃'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('悬浮玻璃'), findsOneWidget);
      expect(find.text('内容卡片玻璃'), findsOneWidget);
      expect(find.text('强调玻璃'), findsOneWidget);

      // regular 变体启用 BackdropFilter 模糊，card 变体默认不启用重度 BackdropFilter
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('regular-glass')),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('card-glass')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );

      // 交互按压触发并在释放后完整收敛
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>('regular-glass'))),
      );
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('高对比度、柔光省电与关闭动效下 LiquidGlassSurface 自动降级且关闭 BackdropFilter', (
      WidgetTester tester,
    ) async {
      // 1. 高对比度自动降级
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.dark(liquidGlass: true),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(400, 800),
              highContrast: true,
            ),
            child: LiquidGlassAmbientBackdrop(
              child: Scaffold(
                body: LiquidGlassSurface(
                  key: ValueKey<String>('hc-glass'),
                  variant: LiquidGlassVariant.regular,
                  interactive: true,
                  child: Text('高对比度内容'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('高对比度内容'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('hc-glass')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );

      // 2. 柔光省电（reducedEffects: true）自动降级为无模糊轻玻璃，macOS 画布不透明
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(liquidGlass: true, reducedEffects: true),
          home: const LiquidGlassAmbientBackdrop(
            transparentForNativeWindow: true,
            child: Scaffold(
              body: LiquidGlassSurface(
                key: ValueKey<String>('reduced-glass'),
                variant: LiquidGlassVariant.regular,
                interactive: true,
                child: Text('柔光省电内容'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('柔光省电内容'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('reduced-glass')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      final backdropBox = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(LiquidGlassAmbientBackdrop),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(backdropBox.color, LiquidGlassTheme.lightReduced.macBackdropBase);

      // 3. 单独关闭动效（MotionPreference.off）时自动降级关闭 BackdropFilter
      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.dark(liquidGlass: true),
          home: const CourseLensMotionScope(
            preference: MotionPreference.off,
            child: LiquidGlassAmbientBackdrop(
              child: Scaffold(
                body: LiquidGlassSurface(
                  key: ValueKey<String>('motion-off-glass'),
                  variant: LiquidGlassVariant.regular,
                  child: Text('关闭动效内容'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('关闭动效内容'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('motion-off-glass')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    });

    testWidgets('LiquidGlassPill、LiquidGlassButton、LiquidGlassSegmentedControl 与 AmbientBackdrop 交互完整', (
      WidgetTester tester,
    ) async {
      var pillTapped = 0;
      var buttonTapped = 0;
      var selectedSegment = 'week';
      Color? innerScaffoldBg;

      await tester.pumpWidget(
        MaterialApp(
          theme: CourseLensTheme.light(liquidGlass: true),
          home: StatefulBuilder(
            builder: (context, setState) {
              return LiquidGlassAmbientBackdrop(
                child: Builder(
                  builder: (innerCtx) {
                    innerScaffoldBg = Theme.of(innerCtx).scaffoldBackgroundColor;
                    return Scaffold(
                      body: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            LiquidGlassPill(
                              tooltip: '周次胶囊',
                              onTap: () => pillTapped += 1,
                              child: const Text('第 8 周'),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: <Widget>[
                                LiquidGlassButton(
                                  label: '刷新',
                                  icon: LucideIcons.refreshCw,
                                  style: LiquidGlassButtonStyle.prominent,
                                  onPressed: () => buttonTapped += 1,
                                ),
                                LiquidGlassButton(
                                  icon: LucideIcons.plus,
                                  circular: true,
                                  tooltip: '添加',
                                  style: LiquidGlassButtonStyle.clear,
                                  onPressed: () => buttonTapped += 1,
                                ),
                                const LiquidGlassButton(
                                  label: '不可用',
                                  style: LiquidGlassButtonStyle.destructive,
                                  onPressed: null,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            LiquidGlassSegmentedControl<String>(
                              selected: selectedSegment,
                              onChanged: (next) =>
                                  setState(() => selectedSegment = next),
                              options: const <LiquidGlassSegmentOption<String>>[
                                LiquidGlassSegmentOption<String>(
                                  value: 'week',
                                  label: '周视图',
                                  icon: LucideIcons.calendar,
                                ),
                                LiquidGlassSegmentOption<String>(
                                  value: 'day',
                                  label: '日视图',
                                  badgeText: '3',
                                ),
                                LiquidGlassSegmentOption<String>(
                                  value: 'list',
                                  label: '列表',
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: LiquidGlassSegmentedControl<String>(
                                expand: false,
                                compact: true,
                                selected: selectedSegment,
                                onChanged: (next) =>
                                    setState(() => selectedSegment = next),
                                options:
                                    const <LiquidGlassSegmentOption<String>>[
                                  LiquidGlassSegmentOption<String>(
                                    value: 'week',
                                    label: '紧凑周',
                                  ),
                                  LiquidGlassSegmentOption<String>(
                                    value: 'day',
                                    label: '紧凑日',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(innerScaffoldBg, Colors.transparent);

      await tester.tap(find.text('第 8 周'));
      await tester.tap(find.text('刷新'));
      await tester.tap(find.text('日视图'));
      await tester.pumpAndSettle();

      expect(pillTapped, 1);
      expect(buttonTapped, 1);
      expect(selectedSegment, 'day');
      expect(tester.takeException(), isNull);
    });
  });

  group('SettingsScreen「外观风格」设置项', () {
    testWidgets('展示液态玻璃 / 柔光省电 / 经典简约三档切换并正确持久化至 AppController 与 PreferencesStore', (
      WidgetTester tester,
    ) async {
      final (prefs, controller) = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(liquidGlass: true),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('材质渲染'), findsOneWidget);
      expect(find.text('液态玻璃'), findsOneWidget);
      expect(find.text('柔光省电'), findsOneWidget);
      expect(find.text('已生效'), findsOneWidget);
      expect(controller.appleGlassPreference, AppleGlassPreference.auto);

      final glassControl = find.byType(
        EditorialSegmentedControl<AppleGlassPreference>,
      );

      final reducedButton = find.descendant(
        of: glassControl,
        matching: find.text('柔光省电'),
      );
      await tester.ensureVisible(reducedButton);
      await tester.pumpAndSettle();
      await tester.tap(reducedButton);
      await tester.pumpAndSettle();

      expect(controller.appleGlassPreference, AppleGlassPreference.reduced);
      expect(prefs.appleGlassPreferenceKey, 'reduced');
      expect(controller.isAppleLiquidGlassEnabled, isTrue);
      expect(controller.isAppleLiquidGlassReducedEffects, isTrue);
      expect(find.text('无模糊省电'), findsOneWidget);

      // 不再暴露旧版「经典简约」选项
      expect(
        find.descendant(of: glassControl, matching: find.text('经典简约')),
        findsNothing,
      );

      final autoButton = find.descendant(
        of: glassControl,
        matching: find.text('液态玻璃'),
      );
      await tester.ensureVisible(autoButton);
      await tester.pumpAndSettle();
      await tester.tap(autoButton);
      await tester.pumpAndSettle();

      expect(controller.appleGlassPreference, AppleGlassPreference.auto);
      expect(prefs.appleGlassPreferenceKey, 'auto');
      expect(controller.isAppleLiquidGlassEnabled, isTrue);
      expect(controller.isAppleLiquidGlassReducedEffects, isFalse);
    });

    testWidgets('液态玻璃模式下宽度 <= 720px 为底部悬浮胶囊栏预留含安全区底边距', (
      WidgetTester tester,
    ) async {
      final (_, controller) = (await tester.runAsync(_createController))!;
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(600, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ChangeNotifierProvider<AppController>.value(
          value: controller,
          child: MaterialApp(
            theme: CourseLensTheme.light(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(600, 844),
                padding: EdgeInsets.only(bottom: 34),
              ),
              child: SettingsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listView = tester.widget<ListView>(find.byType(ListView).first);
      final resolved = listView.padding?.resolve(TextDirection.ltr);
      expect(resolved, isNotNull);
      expect(resolved!.bottom, closeTo(146.0, 0.01));
    });

    test('CourseLensTheme 全平台统一静谧光学中性色与墨黑主操作/钴蓝点缀令牌', () {
      final lightTheme = CourseLensTheme.light();
      final darkTheme = CourseLensTheme.dark();

      expect(lightTheme.colorScheme.primary, const Color(0xFF14161B));
      expect(darkTheme.colorScheme.primary, const Color(0xFFF2F4F8));
      expect(lightTheme.extension<LiquidGlassTheme>()!.accent, const Color(0xFF2C52B5));
      expect(darkTheme.extension<LiquidGlassTheme>()!.accent, const Color(0xFF6E95F5));
      expect(lightTheme.chipTheme.shape, isA<StadiumBorder>());
      expect(darkTheme.chipTheme.shape, isA<StadiumBorder>());
      expect(darkTheme.extension<LiquidGlassTheme>()!.backdropBase, const Color(0xFF0B0C0F));
      expect(darkTheme.extension<LiquidGlassTheme>()!.cardTint, const Color(0xFF15171C));
      expect(
        darkTheme.extension<LiquidGlassTheme>()!.macBackdropBase,
        darkTheme.extension<LiquidGlassTheme>()!.backdropBase,
      );
      expect(
        darkTheme.extension<LiquidGlassTheme>()!.macCardTint,
        darkTheme.extension<LiquidGlassTheme>()!.cardTint,
      );
    });
  });
}
