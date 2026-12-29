import 'package:material_ui/material_ui.dart';

import '../../core/feature_flags.dart';
import '../apple/apple_glass_shell.dart';
import '../state/app_controller.dart';

/// 五端统一自适应液态玻璃导航外壳（委托给 [AppleGlassShell]）：
/// - 窄屏（`<= 720px`）：iOS 26+ 使用原生 `UITabBar` 液态玻璃底栏，其余平台优雅降级为光学液态玻璃悬浮底栏；
/// - 宽屏（`> 720px`）：macOS 26+ 使用原生 `NSGlassEffectView` 悬浮侧边栏，其余桌面与 Web 端优雅降级为同源光学侧边栏。
class AdaptiveAppShell extends StatelessWidget {
  const AdaptiveAppShell({
    super.key,
    required this.selectedIndex,
    required this.onSelectTab,
    required this.grabTaskCount,
    required this.isGrabRunning,
    required this.isDemoMode,
    required this.pages,
    this.grabEnabled = CourseLensFeatures.grabCourseEnabled,
    this.schoolName = '',
    this.studentName = '',
    this.studentId = '',
    this.department = '',
    this.className = '',
    this.themeMode = ThemeMode.system,
    this.connectionState,
    this.onCycleThemeMode,
    this.onLoginTap,
    this.onOpenSettings,
    this.onCloseSettings,
    this.isDesktopAiPanelOpen = false,
    this.onToggleDesktopAiPanel,
    this.desktopAiPanel,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final int grabTaskCount;
  final bool isGrabRunning;
  final bool isDemoMode;
  final List<Widget> pages;
  final bool grabEnabled;
  final String schoolName;
  final String studentName;
  final String studentId;
  final String department;
  final String className;
  final ThemeMode themeMode;
  final ServerConnectionState? connectionState;
  final VoidCallback? onCycleThemeMode;
  final VoidCallback? onLoginTap;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onCloseSettings;
  final bool isDesktopAiPanelOpen;
  final VoidCallback? onToggleDesktopAiPanel;
  final Widget? desktopAiPanel;

  @override
  Widget build(BuildContext context) {
    return AppleGlassShell(
      selectedIndex: selectedIndex,
      onSelectTab: onSelectTab,
      grabEnabled: grabEnabled,
      grabTaskCount: grabTaskCount,
      isGrabRunning: isGrabRunning,
      isDemoMode: isDemoMode,
      pages: pages,
      schoolName: schoolName,
      studentName: studentName,
      studentId: studentId,
      department: department,
      className: className,
      themeMode: themeMode,
      connectionState: connectionState,
      onCycleThemeMode: onCycleThemeMode,
      onLoginTap: onLoginTap,
      onOpenSettings: onOpenSettings,
      onCloseSettings: onCloseSettings,
      isDesktopAiPanelOpen: isDesktopAiPanelOpen,
      onToggleDesktopAiPanel: onToggleDesktopAiPanel,
      desktopAiPanel: desktopAiPanel,
    );
  }
}
