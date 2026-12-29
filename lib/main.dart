import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:provider/provider.dart';

import 'data/courselens_data.dart';
import 'data/runtime/apple_window_bridge.dart';
import 'ui/ai/ai_assistant_screen.dart';
import 'ui/apple/apple_courses_screen.dart';
import 'ui/apple/apple_glass.dart';
import 'ui/apple/apple_schedule_screen.dart';
import 'ui/core/adaptive_shell.dart';
import 'ui/core/motion.dart';
import 'ui/core/theme.dart';
import 'ui/grab/grab_screen.dart';
import 'ui/grades/grades_screen.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/settings/settings_screen.dart';
import 'ui/state/ai_controller.dart';
import 'ui/state/app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await PreferencesStore.open();
  final controller = AppController(preferences: preferences);
  unawaited(controller.bootstrap());
  runApp(CourseLensApp(controller: controller));
}

/// CourseLens 五端统一根组件（Web / Android / Windows / macOS / iOS）。
class CourseLensApp extends StatefulWidget {
  const CourseLensApp({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<CourseLensApp> createState() => _CourseLensAppState();
}

class _CourseLensAppState extends State<CourseLensApp>
    with WidgetsBindingObserver {
  late final ThemeData _lightGlassTheme = CourseLensTheme.light();
  late final ThemeData _darkGlassTheme = CourseLensTheme.dark();
  late final ThemeData _lightReducedGlassTheme =
      CourseLensTheme.light(reducedEffects: true);
  late final ThemeData _darkReducedGlassTheme =
      CourseLensTheme.dark(reducedEffects: true);

  bool? _lastSyncedWindowGlass;
  bool? _lastSyncedDark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.onAppResumed());
    }
  }

  void _scheduleWindowGlassSync({
    required bool enabled,
    required bool isDark,
  }) {
    if (_lastSyncedWindowGlass == enabled && _lastSyncedDark == isDark) {
      return;
    }
    _lastSyncedWindowGlass = enabled;
    _lastSyncedDark = isDark;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        AppleWindowBridge.syncLiquidGlass(
          enabled: enabled,
          isDark: isDark,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: <ChangeNotifierProvider<ChangeNotifier>>[
        ChangeNotifierProvider<AppController>.value(value: widget.controller),
        ChangeNotifierProvider<AiController>.value(value: widget.controller.ai),
      ],
      child: Selector<
          AppController,
          ({
            ThemeMode themeMode,
            MotionPreference motionPreference,
            AppleGlassPreference appleGlassPreference,
          })>(
        selector: (_, ctrl) => (
          themeMode: ctrl.themeMode,
          motionPreference: ctrl.motionPreference,
          appleGlassPreference: ctrl.appleGlassPreference,
        ),
        builder: (context, prefs, child) {
          final reducedEffects =
              resolveAppleLiquidGlassReducedEffects(prefs.appleGlassPreference);
          final isNativeMacOS =
              !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
          if (!reducedEffects &&
              prefs.motionPreference != MotionPreference.off &&
              LiquidGlassShaderRegistry.isSupported) {
            unawaited(LiquidGlassShaderRegistry.preload());
          }
          final lightTheme =
              reducedEffects ? _lightReducedGlassTheme : _lightGlassTheme;
          final darkTheme =
              reducedEffects ? _darkReducedGlassTheme : _darkGlassTheme;
          return MaterialApp(
            title: 'CourseLens',
            debugShowCheckedModeBanner: false,
            navigatorObservers: <NavigatorObserver>[appleModalRouteObserver],
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode: prefs.themeMode,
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
            builder: (context, appChild) {
              final platformBrightness =
                  MediaQuery.platformBrightnessOf(context);
              final effectiveIsDark = switch (prefs.themeMode) {
                ThemeMode.dark => true,
                ThemeMode.light => false,
                ThemeMode.system => platformBrightness == Brightness.dark,
              };
              _scheduleWindowGlassSync(
                enabled: !reducedEffects,
                isDark: effectiveIsDark,
              );
              final content = LiquidGlassAmbientBackdrop(
                enabled: true,
                transparentForNativeWindow: isNativeMacOS,
                child: appChild ?? const SizedBox.shrink(),
              );
              return CourseLensMotionScope(
                preference: prefs.motionPreference,
                child: content,
              );
            },
            home: child,
          );
        },
        child: const CourseLensHome(),
      ),
    );
  }
}

class CourseLensHome extends StatelessWidget {
  const CourseLensHome({super.key});

  static const List<Widget> _pagesWithGrab = <Widget>[
    AppleCoursesScreen(),
    AppleScheduleScreen(),
    AiAssistantScreen(),
    GradesScreen(),
    GrabScreen(),
    SettingsScreen(),
  ];

  static const List<Widget> _pagesWithoutGrab = <Widget>[
    AppleCoursesScreen(),
    AppleScheduleScreen(),
    AiAssistantScreen(),
    GradesScreen(),
    SizedBox.shrink(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Selector<AppController, _CourseLensShellState>(
      selector: (_, c) {
        final grabEnabled = c.isGrabFeatureEnabled;
        return (
          controller: c,
          shouldShowOnboarding: c.shouldShowOnboarding,
          grabEnabled: grabEnabled,
          selectedTabIndex: c.selectedTabIndex,
          isDesktopAiPanelOpen: c.isDesktopAiPanelOpen,
          grabTaskCount: grabEnabled ? c.grabSnapshot.taskCount : 0,
          isGrabLoopRunning: grabEnabled && c.isGrabLoopRunning,
          isDemoMode: c.isDemoMode,
          schoolName: c.schoolName,
          studentName: c.identity.name,
          studentId: c.identity.studentId,
          department: c.identity.department,
          className: c.identity.className,
          themeMode: c.themeMode,
          connectionState: c.serverConnectionState,
        );
      },
      builder: (context, s, _) {
        final controller = s.controller;
        if (s.shouldShowOnboarding) {
          return const OnboardingScreen(
            key: ValueKey<String>('onboarding-root'),
          );
        }

        return AdaptiveAppShell(
          key: const ValueKey<String>('main-shell-root'),
          selectedIndex: s.selectedTabIndex,
          onSelectTab: controller.selectTab,
          onOpenSettings: () => controller.openSettings(),
          onCloseSettings: controller.closeSettings,
          isDesktopAiPanelOpen: s.isDesktopAiPanelOpen,
          onToggleDesktopAiPanel: () => controller.toggleDesktopAiPanel(),
          desktopAiPanel: AiChatWorkspace(
            key: const Key('desktop-ai-split-panel'),
            isSidePanel: true,
            onExpandFullScreen: () => controller.selectTab(CourseLensTabs.ai),
            onCloseSidePanel: () => controller.toggleDesktopAiPanel(open: false),
          ),
          grabEnabled: s.grabEnabled,
          grabTaskCount: s.grabTaskCount,
          isGrabRunning: s.isGrabLoopRunning,
          isDemoMode: s.isDemoMode,
          schoolName: s.schoolName,
          studentName: s.studentName,
          studentId: s.studentId,
          department: s.department,
          className: s.className,
          themeMode: s.themeMode,
          connectionState: s.connectionState,
          onLoginTap: () => controller.openSettings(),
          onCycleThemeMode: () {
            final next = switch (controller.themeMode) {
              ThemeMode.system => ThemeMode.light,
              ThemeMode.light => ThemeMode.dark,
              ThemeMode.dark => ThemeMode.system,
            };
            controller.updateThemeMode(next);
          },
          pages: s.grabEnabled ? _pagesWithGrab : _pagesWithoutGrab,
        );
      },
    );
  }
}

typedef _CourseLensShellState = ({
  AppController controller,
  bool shouldShowOnboarding,
  bool grabEnabled,
  int selectedTabIndex,
  bool isDesktopAiPanelOpen,
  int grabTaskCount,
  bool isGrabLoopRunning,
  bool isDemoMode,
  String schoolName,
  String studentName,
  String studentId,
  String department,
  String className,
  ThemeMode themeMode,
  ServerConnectionState connectionState,
});
