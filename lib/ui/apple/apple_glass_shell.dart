import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/feature_flags.dart';
import '../../data/runtime/apple_window_bridge.dart';
import '../core/motion.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'apple_glass.dart';

class _AppleNavDestination {
  const _AppleNavDestination({
    required this.tabIndex,
    required this.label,
    required this.icon,
    required this.sfSymbol,
    String? selectedSfSymbol,
    this.isGrab = false,
    this.isAi = false,
  }) : selectedSfSymbol = selectedSfSymbol ?? sfSymbol;

  final int tabIndex;
  final String label;
  final IconData icon;
  final String sfSymbol;
  final String selectedSfSymbol;
  final bool isGrab;
  final bool isAi;
}

const List<_AppleNavDestination> _kAppleNavItemsWithGrab =
    <_AppleNavDestination>[
  _AppleNavDestination(
    tabIndex: CourseLensTabs.courses,
    label: '课程',
    icon: LucideIcons.bookOpen,
    sfSymbol: 'book.pages',
    selectedSfSymbol: 'book.pages.fill',
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.schedule,
    label: '课表',
    icon: LucideIcons.calendar,
    sfSymbol: 'calendar',
    selectedSfSymbol: 'calendar',
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.ai,
    label: 'AI',
    icon: LucideIcons.aperture,
    sfSymbol: 'camera.aperture',
    selectedSfSymbol: 'camera.aperture',
    isAi: true,
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.academic,
    label: '学业',
    icon: LucideIcons.graduationCap,
    sfSymbol: 'graduationcap',
    selectedSfSymbol: 'graduationcap.fill',
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.grab,
    label: '抢课',
    icon: LucideIcons.zap,
    sfSymbol: 'bolt',
    selectedSfSymbol: 'bolt.fill',
    isGrab: true,
  ),
];

const List<_AppleNavDestination> _kAppleNavItemsWithoutGrab =
    <_AppleNavDestination>[
  _AppleNavDestination(
    tabIndex: CourseLensTabs.courses,
    label: '课程',
    icon: LucideIcons.bookOpen,
    sfSymbol: 'book.pages',
    selectedSfSymbol: 'book.pages.fill',
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.schedule,
    label: '课表',
    icon: LucideIcons.calendar,
    sfSymbol: 'calendar',
    selectedSfSymbol: 'calendar',
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.ai,
    label: 'AI',
    icon: LucideIcons.aperture,
    sfSymbol: 'camera.aperture',
    selectedSfSymbol: 'camera.aperture',
    isAi: true,
  ),
  _AppleNavDestination(
    tabIndex: CourseLensTabs.academic,
    label: '学业',
    icon: LucideIcons.graduationCap,
    sfSymbol: 'graduationcap',
    selectedSfSymbol: 'graduationcap.fill',
  ),
];

List<_AppleNavDestination> _visibleAppleNavItems({required bool grabEnabled}) =>
    grabEnabled ? _kAppleNavItemsWithGrab : _kAppleNavItemsWithoutGrab;

final List<NativeAppleTabItem> _kNativeTabItemsWithGrab = <NativeAppleTabItem>[
  for (final item in _kAppleNavItemsWithGrab)
    NativeAppleTabItem(
      label: item.label,
      sfSymbol: item.sfSymbol,
      selectedSfSymbol: item.selectedSfSymbol,
    ),
];

final List<NativeAppleTabItem> _kNativeTabItemsWithoutGrab =
    <NativeAppleTabItem>[
  for (final item in _kAppleNavItemsWithoutGrab)
    NativeAppleTabItem(
      label: item.label,
      sfSymbol: item.sfSymbol,
      selectedSfSymbol: item.selectedSfSymbol,
    ),
];

List<NativeAppleTabItem> _visibleNativeTabItems({required bool grabEnabled}) =>
    grabEnabled ? _kNativeTabItemsWithGrab : _kNativeTabItemsWithoutGrab;

(IconData, String) _appleThemeModeVisual(ThemeMode themeMode) {
  return switch (themeMode) {
    ThemeMode.system => (LucideIcons.monitor, '外观：跟随系统'),
    ThemeMode.light => (LucideIcons.sun, '外观：浅色模式'),
    ThemeMode.dark => (LucideIcons.moon, '外观：深色模式'),
  };
}

/// Apple iOS 26 / macOS 26 (Tahoe) 自适应主导航外壳：
/// - **iOS 26+ 窄屏**：内容通栏滚入底部渐进羽化层与真实原生 UIKit `UITabBar`（[NativeAppleTabBar]）背后，
///   获得 100% 苹果原生液态玻璃折射、手指按压/横滑放大透镜与 SF Symbols；
/// - **旧版 iOS / macOS 窄窗 / 非 Apple 强制模式**：清透 Impeller 液态玻璃悬浮底栏，支持手指横滑切页与无硬框透明透镜；
/// - **macOS 宽屏**：纯净 `NSGlassEffectView` 悬浮侧边栏（保留 38pt 红绿灯顶距、零灰幕遮罩、零套娃边框）。
class AppleGlassShell extends StatefulWidget {
  const AppleGlassShell({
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
  State<AppleGlassShell> createState() => _AppleGlassShellState();
}

class _AppleGlassShellState extends State<AppleGlassShell> {
  bool _supportsNativeGlass =
      !kIsWeb && (AppleWindowBridge.cachedSupportsNativeLiquidGlass ?? false);
  final Set<int> _mountedPages = <int>{};

  @override
  void initState() {
    super.initState();
    _mountedPages.add(widget.selectedIndex);
    if (!kIsWeb) {
      AppleWindowBridge.capabilityListenable.addListener(_onCapabilityUpdated);
      if (AppleWindowBridge.cachedSupportsNativeLiquidGlass == null) {
        unawaited(_probeNativeGlassSupport());
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppleGlassShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _mountedPages.add(widget.selectedIndex);
  }

  @override
  void dispose() {
    if (!kIsWeb) {
      AppleWindowBridge.capabilityListenable
          .removeListener(_onCapabilityUpdated);
    }
    super.dispose();
  }

  void _onCapabilityUpdated() {
    final next = AppleWindowBridge.cachedSupportsNativeLiquidGlass ?? false;
    if (!mounted || next == _supportsNativeGlass) return;
    setState(() => _supportsNativeGlass = next);
  }

  Future<void> _probeNativeGlassSupport() async {
    final supported = await AppleWindowBridge.supportsNativeLiquidGlass();
    if (!mounted || supported == _supportsNativeGlass) return;
    setState(() => _supportsNativeGlass = supported);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final reducedEffects = glass.reducedEffects || !motion.isEnabled;
    final useNativeGlass =
        _supportsNativeGlass && !highContrast && !reducedEffects;
    final isIOS = !kIsWeb && theme.platform == TargetPlatform.iOS;
    final isMacOS = !kIsWeb && theme.platform == TargetPlatform.macOS;
    final useNativeIOSTabBar = useNativeGlass && isIOS;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide =
            constraints.maxWidth > CourseLensMetrics.desktopBreakpoint;
        // 液态玻璃外壳下禁用整页 OpacityLayer / 垂直位移过渡，防止顶栏 BackdropFilter
        // 在切页瞬间被离屏 saveLayer 阻断画布采样而产生闪烁，同时保持节点树稳定不丢焦点。
        // Web 端按首次访问懒挂载各 Tab，且所有端为离屏 Tab 关闭 TickerMode 并隔离 RepaintBoundary。
        final scopedPages = <Widget>[
          for (var i = 0; i < widget.pages.length; i++)
            if (!kIsWeb || _mountedPages.contains(i))
              AppleNativeGlassScope(
                isPageActive: i == widget.selectedIndex,
                useNativeGlass: useNativeGlass,
                child: TickerMode(
                  enabled: i == widget.selectedIndex,
                  child: RepaintBoundary(child: widget.pages[i]),
                ),
              )
            else
              const SizedBox.shrink(),
        ];
        final activeStack = MotionTabStack(
          index: widget.selectedIndex,
          enableOpacityTransition: false,
          enableSlideTransition: false,
          children: scopedPages,
        );
        final themedActivePage =
            theme.scaffoldBackgroundColor == Colors.transparent
                ? activeStack
                : Theme(
                    data: theme.copyWith(
                      scaffoldBackgroundColor: Colors.transparent,
                    ),
                    child: activeStack,
                  );

        final isSettingsActive =
            widget.selectedIndex == CourseLensTabs.settings;

        if (!isWide) {
          final safeBottom = MediaQuery.paddingOf(context).bottom;
          final view = View.maybeOf(context);
          final physicalBottomInset =
              (view != null && view.devicePixelRatio > 0)
                  ? view.viewInsets.bottom / view.devicePixelRatio
                  : 0.0;
          final isKeyboardOpen =
              MediaQuery.viewInsetsOf(context).bottom > 20 ||
              physicalBottomInset > 20;
          final hideBottomChrome = isSettingsActive || isKeyboardOpen;
          return PopScope(
            canPop: !isSettingsActive,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && isSettingsActive) {
                widget.onCloseSettings?.call();
              }
            },
            child: Scaffold(
              backgroundColor: Colors.transparent,
              extendBody: true,
              body: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Positioned.fill(
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        key: const Key('apple-macos-narrow-titlebar-inset'),
                        padding: EdgeInsets.only(
                          top: isMacOS
                              ? AppleGlassSidebar.macOSTrafficLightInset
                              : 0.0,
                        ),
                        child: themedActivePage,
                      ),
                    ),
                  ),
                  // iOS 26 底部滚动边缘渐进羽化（位于底栏背后，不拦截手势；折叠设置页或软键盘升起时自动隐藏）。
                  if (!hideBottomChrome)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: AppleScrollEdgeFade(
                        height:
                            AppleGlassBottomBar.barHeight + 28.0 + safeBottom,
                      ),
                    ),
                  if (useNativeIOSTabBar)
                    // iOS 26+ 原生 UIKit `UITabBar` 置顶为最后一层（折叠设置页或软键盘升起时原地隐身，避免被键盘压扁遮挡）。
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: NativeAppleTabBar.barContentHeight +
                          NativeAppleTabBar.lensHeadroom +
                          safeBottom,
                      child: Builder(
                        builder: (_) {
                          final visibleItems = _visibleAppleNavItems(
                            grabEnabled: widget.grabEnabled,
                          );
                          final nativeItems = _visibleNativeTabItems(
                            grabEnabled: widget.grabEnabled,
                          );
                          final activeSlot = visibleItems.indexWhere(
                            (e) => e.tabIndex == widget.selectedIndex,
                          );
                          return NativeAppleTabBar(
                            key: ValueKey<String>(
                              widget.grabEnabled
                                  ? 'native-apple-tab-bar-5'
                                  : 'native-apple-tab-bar-4',
                            ),
                            items: nativeItems,
                            selectedIndex: activeSlot >= 0 ? activeSlot : 0,
                            onSelectTab: (slot) {
                              if (slot >= 0 && slot < visibleItems.length) {
                                widget.onSelectTab(visibleItems[slot].tabIndex);
                              }
                            },
                            isDark: glass.isDark,
                            accentColorArgb: glass.accent.toARGB32(),
                            grabTaskCount:
                                widget.grabEnabled ? widget.grabTaskCount : 0,
                            isGrabRunning:
                                widget.grabEnabled && widget.isGrabRunning,
                            grabTabIndex: widget.grabEnabled
                                ? CourseLensTabs.grab
                                : -1,
                            hidden: hideBottomChrome,
                          );
                        },
                      ),
                    )
                  else if (!hideBottomChrome)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 0,
                      child: SafeArea(
                        top: false,
                        minimum: const EdgeInsets.only(bottom: 8),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: AppleGlassBottomBar(
                              selectedIndex: widget.selectedIndex,
                              onSelectTab: widget.onSelectTab,
                              grabEnabled: widget.grabEnabled,
                              grabTaskCount:
                                  widget.grabEnabled ? widget.grabTaskCount : 0,
                              isGrabRunning:
                                  widget.grabEnabled && widget.isGrabRunning,
                              useNativeGlass: useNativeGlass,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        final extendedSidebar =
            constraints.maxWidth >= CourseLensMetrics.railExtendedBreakpoint;
        final canUseSplitAiPanel = widget.desktopAiPanel != null &&
            CourseLensMetrics.supportsDesktopAiSplit(constraints.maxWidth);
        final showSplitAiPanel = canUseSplitAiPanel &&
            widget.isDesktopAiPanelOpen &&
            widget.selectedIndex != CourseLensTabs.ai;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Row(
            children: <Widget>[
              RepaintBoundary(
                child: AppleGlassSidebar(
                  extended: extendedSidebar,
                  selectedIndex: widget.selectedIndex,
                  onSelectTab: widget.onSelectTab,
                  grabEnabled: widget.grabEnabled,
                  grabTaskCount: widget.grabEnabled ? widget.grabTaskCount : 0,
                  isGrabRunning: widget.grabEnabled && widget.isGrabRunning,
                  isDemoMode: widget.isDemoMode,
                  schoolName: widget.schoolName,
                  studentName: widget.studentName,
                  studentId: widget.studentId,
                  department: widget.department,
                  className: widget.className,
                  themeMode: widget.themeMode,
                  connectionState: widget.connectionState,
                  onCycleThemeMode: widget.onCycleThemeMode,
                  onLoginTap: widget.onLoginTap,
                  onOpenSettings: widget.onOpenSettings,
                  isDesktopAiPanelOpen: widget.isDesktopAiPanelOpen,
                  onToggleDesktopAiPanel:
                      canUseSplitAiPanel ? widget.onToggleDesktopAiPanel : null,
                  isMacOS: isMacOS,
                  useNativeGlass: useNativeGlass,
                ),
              ),
              Expanded(
                child: SafeArea(
                  left: false,
                  child: Padding(
                    padding: EdgeInsets.only(top: isMacOS ? 18 : 0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: CourseLensMetrics.contentMaxWidth,
                        ),
                        child: themedActivePage,
                      ),
                    ),
                  ),
                ),
              ),
              if (showSplitAiPanel)
                SafeArea(
                  left: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      0,
                      isMacOS ? AppleGlassSidebar.macOSTrafficLightInset : 10,
                      10,
                      10,
                    ),
                    child: SizedBox(
                      width: CourseLensMetrics.aiSplitPanelWidth,
                      child: LiquidGlassSurface(
                        variant: LiquidGlassVariant.card,
                        enableBlur: false,
                        enableShader: false,
                        elevationShadow: true,
                        borderRadius: BorderRadius.circular(20),
                        child: widget.desktopAiPanel!,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 顶层固定导航壳（macOS 26 悬浮侧边栏 / 降级底栏）专用玻璃容器：
/// - 在支持原生 Liquid Glass 的 macOS 26+ 上直接透出纯粹 `NSGlassEffectView`（零灰幕与厚边框遮挡）；
/// - 其他环境无缝回退至 Impeller 着色器驱动的 [LiquidGlassSurface]。
class _ShellGlassContainer extends StatelessWidget {
  const _ShellGlassContainer({
    required this.child,
    required this.cornerRadius,
    required this.useNativeGlass,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.tintColor,
    this.interactive = false,
    this.expand = false,
  });

  final Widget child;
  final double cornerRadius;
  final bool useNativeGlass;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final bool interactive;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final radius = BorderRadius.circular(cornerRadius);
    final isPill = cornerRadius >= 28.0;

    if (!useNativeGlass) {
      return LiquidGlassSurface(
        variant: LiquidGlassVariant.regular,
        borderRadius: radius,
        width: width,
        height: height,
        padding: padding,
        margin: margin,
        tintColor: tintColor,
        elevationShadow: true,
        interactive: interactive,
        child: child,
      );
    }

    final Widget paddedChild =
        padding != null ? Padding(padding: padding!, child: child) : child;
    final Widget clippedChild = isPill
        ? ClipRRect(borderRadius: radius, child: paddedChild)
        : ClipRSuperellipse(borderRadius: radius, child: paddedChild);

    final Widget contentStack = Stack(
      fit: expand ? StackFit.expand : StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(
          child: NativeAppleGlassBackdrop(
            cornerRadius: cornerRadius,
            isDark: glass.isDark,
            interactive: interactive,
          ),
        ),
        RepaintBoundary(child: clippedChild),
      ],
    );

    return Container(
      width: width,
      height: height,
      margin: margin,
      child: contentStack,
    );
  }
}

/// 悬浮液态玻璃胶囊底部导航栏（供 iOS < 26、macOS 窄窗口与非 Apple 强制模式使用）：
/// - 支持按压与水平拖拽连续滑动切页（drag-to-scrub）+ iOS 轻触感反馈；
/// - 清透无硬边框滑动光学透镜（告别不透明灰蓝椭圆）。
class AppleGlassBottomBar extends StatefulWidget {
  const AppleGlassBottomBar({
    super.key,
    required this.selectedIndex,
    required this.onSelectTab,
    required this.grabTaskCount,
    required this.isGrabRunning,
    this.grabEnabled = CourseLensFeatures.grabCourseEnabled,
    this.useNativeGlass = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final int grabTaskCount;
  final bool isGrabRunning;
  final bool grabEnabled;
  final bool useNativeGlass;

  static const double barHeight = 58.0;

  /// 移动端通栏列表底部安全留白净空（不含 `MediaQuery.paddingOf(context).bottom`）。
  static const double listBottomClearance = 112.0;

  @override
  State<AppleGlassBottomBar> createState() => _AppleGlassBottomBarState();
}

class _AppleGlassBottomBarState extends State<AppleGlassBottomBar> {
  bool _scrubbing = false;
  int? _scrubIndex;

  void _selectIndex(int index, {bool haptic = true}) {
    if (index == widget.selectedIndex) return;
    if (haptic &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      unawaited(HapticFeedback.selectionClick());
    }
    widget.onSelectTab(index);
  }

  void _handleDrag(Offset localPosition, double width) {
    if (width <= 0) return;
    final items = _visibleAppleNavItems(grabEnabled: widget.grabEnabled);
    final count = items.length;
    final raw = (localPosition.dx / width * count).floor().clamp(0, count - 1);
    if (_scrubIndex != raw) {
      setState(() => _scrubIndex = raw);
      _selectIndex(items[raw].tabIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final items = _visibleAppleNavItems(grabEnabled: widget.grabEnabled);
    final count = items.length;
    final currentSlot =
        items.indexWhere((e) => e.tabIndex == widget.selectedIndex);
    final resolvedSlot = currentSlot >= 0 ? currentSlot : 0;
    final activeSlot =
        (_scrubbing && _scrubIndex != null ? _scrubIndex! : resolvedSlot)
            .clamp(0, count - 1);
    final alignX = count > 1 ? -1.0 + (2.0 * activeSlot / (count - 1)) : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (d) {
            setState(() {
              _scrubbing = true;
              _scrubIndex = resolvedSlot;
            });
            _handleDrag(d.localPosition, barWidth);
          },
          onHorizontalDragUpdate: (d) => _handleDrag(d.localPosition, barWidth),
          onHorizontalDragEnd: (_) => setState(() {
            _scrubbing = false;
            _scrubIndex = null;
          }),
          onHorizontalDragCancel: () => setState(() {
            _scrubbing = false;
            _scrubIndex = null;
          }),
          child: _ShellGlassContainer(
            cornerRadius: 29.0,
            height: AppleGlassBottomBar.barHeight,
            padding: const EdgeInsets.all(4.0),
            useNativeGlass: widget.useNativeGlass,
            interactive: true,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedAlign(
                      alignment: Alignment(alignX, 0),
                      duration: motion.isEnabled
                          ? (motion.allowsTransform
                              ? const Duration(milliseconds: 240)
                              : motion.fast)
                          : Duration.zero,
                      curve: motion.allowsTransform
                          ? const Cubic(0.22, 1.06, 0.36, 1.0)
                          : motion.fadeCurve,
                      child: FractionallySizedBox(
                        widthFactor: 1.0 / count,
                        heightFactor: 1.0,
                        child: AnimatedScale(
                          scale: _scrubbing && motion.allowsTransform
                              ? 1.05
                              : 1.0,
                          duration: motion.fast,
                          curve: Curves.easeOutCubic,
                          child: DecoratedBox(
                            key: const Key('apple-glass-tab-lens'),
                            decoration: _lensDecoration(
                              glass,
                              highContrast,
                              lifted: _scrubbing,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: <Widget>[
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _AppleGlassBottomTabItem(
                          item: items[i],
                          selected: i == activeSlot,
                          grabTaskCount:
                              items[i].isGrab ? widget.grabTaskCount : 0,
                          isGrabRunning: widget.isGrabRunning,
                          onTap: () => _selectIndex(items[i].tabIndex),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 清透苹果透镜指示器（零不透明灰底、零厚重白描边）。
  BoxDecoration _lensDecoration(
    LiquidGlassTheme glass,
    bool highContrast, {
    required bool lifted,
  }) {
    if (highContrast) {
      return BoxDecoration(
        color: glass.isDark ? const Color(0xFF2C2C2E) : Colors.white,
        borderRadius: BorderRadius.circular(25.0),
        border: Border.all(color: glass.highContrastBorder, width: 1.15),
      );
    }

    final fill = lifted
        ? (glass.isDark
            ? Colors.white.withValues(alpha: 0.20)
            : Colors.white.withValues(alpha: 0.72))
        : (glass.isDark
            ? Colors.white.withValues(alpha: 0.13)
            : Colors.black.withValues(alpha: 0.06));

    return BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(25.0),
      border: lifted
          ? Border.all(
              color: Colors.white.withValues(alpha: glass.isDark ? 0.28 : 0.85),
              width: 0.5,
            )
          : null,
      boxShadow: lifted
          ? <BoxShadow>[
              BoxShadow(
                color: glass.pillShadowColor,
                blurRadius: 12,
                spreadRadius: -2,
                offset: const Offset(0, 3),
              ),
            ]
          : null,
    );
  }
}

class _AppleGlassBottomTabItem extends StatefulWidget {
  const _AppleGlassBottomTabItem({
    required this.item,
    required this.selected,
    required this.grabTaskCount,
    required this.isGrabRunning,
    required this.onTap,
  });

  final _AppleNavDestination item;
  final bool selected;
  final int grabTaskCount;
  final bool isGrabRunning;
  final VoidCallback onTap;

  @override
  State<_AppleGlassBottomTabItem> createState() =>
      _AppleGlassBottomTabItemState();
}

class _AppleGlassBottomTabItemState extends State<_AppleGlassBottomTabItem> {
  bool _pressed = false;
  Offset? _downPos;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    final Color fg = widget.selected
        ? (highContrast ? shad.foreground : glass.accent)
        : shad.foreground.withValues(alpha: glass.isDark ? 0.72 : 0.62);

    Widget iconWidget = Icon(
      widget.item.icon,
      size: 20.0,
      color: fg,
    );

    if (widget.grabTaskCount > 0) {
      iconWidget = Badge(
        backgroundColor: widget.isGrabRunning ? glass.systemGreen : glass.accent,
        textColor: glass.isDark ? glass.onPrimaryInk : Colors.white,
        label: Text(
          '${widget.grabTaskCount}',
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            fontFeatures: CourseLensTheme.tabularFeatures,
          ),
        ),
        child: iconWidget,
      );
    }

    Widget content = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        iconWidget,
        const SizedBox(height: 2),
        AnimatedDefaultTextStyle(
          duration: motion.isEnabled ? motion.fast : Duration.zero,
          curve: motion.fadeCurve,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
            letterSpacing: -0.1,
            color: fg,
          ),
          child: Text(
            widget.item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    if (motion.allowsTransform) {
      content = AnimatedScale(
        scale: _pressed ? 0.90 : 1.0,
        duration: motion.fast,
        curve: const Cubic(0.22, 1.15, 0.36, 1.0),
        child: content,
      );
    }

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.item.label,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _downPos = e.position;
          _setPressed(true);
        },
        onPointerMove: (e) {
          if (!_pressed || _downPos == null) return;
          if ((e.position - _downPos!).distanceSquared > 81) {
            _setPressed(false);
          }
        },
        onPointerUp: (_) {
          _downPos = null;
          _setPressed(false);
        },
        onPointerCancel: (_) {
          _downPos = null;
          _setPressed(false);
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}

/// macOS 26 (Tahoe) 风格纯净悬浮液态玻璃侧边栏：
/// - 保留 38pt macOS 红绿灯安全顶距；
/// - 遵循 macOS Source List HIG：侧栏内零套娃描边卡片，采用无框品牌抬头、34pt 克制选中行与细腻 0.5pt 发丝分隔线。
class AppleGlassSidebar extends StatelessWidget {
  const AppleGlassSidebar({
    super.key,
    required this.extended,
    required this.selectedIndex,
    required this.onSelectTab,
    required this.grabTaskCount,
    required this.isGrabRunning,
    required this.isDemoMode,
    required this.schoolName,
    required this.studentName,
    required this.studentId,
    required this.department,
    required this.className,
    required this.themeMode,
    this.grabEnabled = CourseLensFeatures.grabCourseEnabled,
    this.connectionState,
    this.onCycleThemeMode,
    this.onLoginTap,
    this.onOpenSettings,
    this.isDesktopAiPanelOpen = false,
    this.onToggleDesktopAiPanel,
    this.isMacOS = false,
    this.useNativeGlass = false,
  });

  final bool extended;
  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final int grabTaskCount;
  final bool isGrabRunning;
  final bool isDemoMode;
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
  final bool isDesktopAiPanelOpen;
  final VoidCallback? onToggleDesktopAiPanel;
  final bool isMacOS;
  final bool useNativeGlass;

  /// macOS 透明标题栏融合时的顶部安全留白（避开左上角红绿灯窗口按钮）。
  static const double macOSTrafficLightInset = 38.0;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final (themeIcon, themeLabel) = _appleThemeModeVisual(themeMode);
    final effectiveState = connectionState ??
        (isDemoMode
            ? ServerConnectionState.demo
            : ServerConnectionState.online);
    final statusDotColor = switch (effectiveState) {
      ServerConnectionState.demo ||
      ServerConnectionState.offlineCached ||
      ServerConnectionState.unreachable =>
        glass.systemOrange,
      ServerConnectionState.sessionExpired => glass.systemRed,
      ServerConnectionState.online => glass.systemGreen,
    };
    final stateSuffix = switch (effectiveState) {
      ServerConnectionState.offlineCached => ' · 离线缓存',
      ServerConnectionState.unreachable => ' · 连接受限',
      ServerConnectionState.sessionExpired => ' · 待重登',
      _ => '',
    };
    final identityLine = formatStudentIdentityLine(
      isDemoMode: isDemoMode,
      studentName: studentName,
      studentId: studentId,
      department: department,
      className: className,
    );

    final dividerColor = highContrast
        ? glass.highContrastBorder
        : glass.separator.withValues(alpha: glass.isDark ? 0.35 : 0.22);

    final sidebarWidth = extended ? 232.0 : 68.0;

    final sidebarCard = _ShellGlassContainer(
      width: sidebarWidth,
      cornerRadius: 20.0,
      margin: EdgeInsets.fromLTRB(10, isMacOS ? 0 : 10, 0, 10),
      tintColor: glass.sidebarTint,
      useNativeGlass: useNativeGlass,
      expand: true,
      child: SafeArea(
        top: false,
        right: false,
        child: Column(
          crossAxisAlignment:
              extended ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          children: <Widget>[
            if (!isMacOS)
              const SizedBox(
                key: Key('apple-macos-titlebar-inset'),
                height: 10.0,
              )
            else
              const SizedBox(height: 10.0),
            // 顶部无框 macOS 品牌抬头（零套娃外框）
            Padding(
              padding: EdgeInsets.fromLTRB(
                extended ? 14 : 10,
                4,
                extended ? 14 : 10,
                12,
              ),
              child: _buildBrandHeader(
                context,
                glass: glass,
                shad: shad,
                statusDotColor: statusDotColor,
                stateSuffix: stateSuffix,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: extended ? 14 : 12),
              child: Divider(height: 1, thickness: 0.5, color: dividerColor),
            ),
            const SizedBox(height: 10),

            if (extended)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                  '工作台',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: shad.mutedForeground,
                  ),
                ),
              ),

            // macOS Source List 导航项
            Padding(
              padding: EdgeInsets.symmetric(horizontal: extended ? 8 : 8),
              child: Builder(
                builder: (_) {
                  final visibleItems =
                      _visibleAppleNavItems(grabEnabled: grabEnabled);
                  return Column(
                    children: <Widget>[
                      for (var i = 0; i < visibleItems.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(height: 2),
                        _AppleGlassSidebarTile(
                          item: visibleItems[i],
                          extended: extended,
                          selected: visibleItems[i].tabIndex == selectedIndex,
                          grabTaskCount:
                              visibleItems[i].isGrab ? grabTaskCount : 0,
                          isGrabRunning: isGrabRunning,
                          onTap: () => onSelectTab(visibleItems[i].tabIndex),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),

            const Spacer(),

            // 底部无框 macOS 账号脚注与外观切换
            Padding(
              padding: EdgeInsets.fromLTRB(
                extended ? 10 : 8,
                6,
                extended ? 10 : 8,
                10,
              ),
              child: Column(
                crossAxisAlignment: extended
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Divider(height: 1, thickness: 0.5, color: dividerColor),
                  ),
                  const SizedBox(height: 8),
                  if (extended) ...<Widget>[
                    _AppleGlassAccountRow(
                      key: const Key('sidebar-settings-button'),
                      isDemoMode: isDemoMode,
                      schoolName: isDemoMode
                          ? schoolName
                          : '${schoolName.trim().isEmpty ? '已连接教务' : schoolName}$stateSuffix',
                      identityLine: identityLine,
                      statusDotColor: statusDotColor,
                      selected: selectedIndex == CourseLensTabs.settings,
                      onTap: onOpenSettings ??
                          () => onSelectTab(CourseLensTabs.settings),
                    ),
                    if (isDemoMode) ...<Widget>[
                      const SizedBox(height: 8),
                      LiquidGlassButton(
                        style: LiquidGlassButtonStyle.prominent,
                        compact: true,
                        height: 32,
                        enableBlur: false,
                        enableShader: false,
                        label: '登录教务系统',
                        onPressed: onLoginTap ??
                            onOpenSettings ??
                            () => onSelectTab(CourseLensTabs.settings),
                      ),
                    ],
                  ] else ...<Widget>[
                    Tooltip(
                      message:
                          '设置与账号 · ${isDemoMode ? '演示模式' : '$schoolName$stateSuffix'} · $identityLine',
                      child: LiquidGlassButton(
                        key: const Key('sidebar-settings-button'),
                        circular: true,
                        compact: true,
                        height: 34,
                        style: selectedIndex == CourseLensTabs.settings
                            ? LiquidGlassButtonStyle.regular
                            : LiquidGlassButtonStyle.clear,
                        enableBlur: false,
                        enableShader: false,
                        onPressed: onOpenSettings ??
                            () => onSelectTab(CourseLensTabs.settings),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Icon(
                              LucideIcons.settings,
                              size: 16.5,
                              color: selectedIndex == CourseLensTabs.settings
                                  ? glass.accent
                                  : shad.foreground.withValues(alpha: 0.8),
                            ),
                            Positioned(
                              right: -2,
                              top: -1,
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: statusDotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (onToggleDesktopAiPanel != null &&
                      selectedIndex != CourseLensTabs.ai) ...<Widget>[
                    const SizedBox(height: 4),
                    if (extended)
                      _AppleGlassThemeCycleButton(
                        key: const Key('sidebar-ai-split-toggle'),
                        themeMode: themeMode,
                        icon: LucideIcons.panelRight,
                        label: isDesktopAiPanelOpen ? '收起 AI 分栏' : '展开 AI 对照分栏',
                        onTap: onToggleDesktopAiPanel!,
                      )
                    else
                      LiquidGlassButton(
                        key: const Key('sidebar-ai-split-toggle'),
                        circular: true,
                        compact: true,
                        height: 34,
                        tooltip: isDesktopAiPanelOpen ? '收起 AI 分栏' : '展开 AI 对照分栏',
                        style: isDesktopAiPanelOpen
                            ? LiquidGlassButtonStyle.regular
                            : LiquidGlassButtonStyle.clear,
                        enableBlur: false,
                        enableShader: false,
                        onPressed: onToggleDesktopAiPanel,
                        child: Icon(
                          LucideIcons.panelRight,
                          size: 16.5,
                          color: isDesktopAiPanelOpen
                              ? glass.accent
                              : shad.foreground.withValues(alpha: 0.8),
                        ),
                      ),
                  ],
                  if (onCycleThemeMode != null) ...<Widget>[
                    const SizedBox(height: 4),
                    if (extended)
                      _AppleGlassThemeCycleButton(
                        themeMode: themeMode,
                        icon: themeIcon,
                        label: themeLabel,
                        onTap: onCycleThemeMode!,
                      )
                    else
                      LiquidGlassButton(
                        circular: true,
                        compact: true,
                        height: 34,
                        tooltip: themeLabel,
                        style: LiquidGlassButtonStyle.clear,
                        enableBlur: false,
                        enableShader: false,
                        onPressed: onCycleThemeMode,
                        child: _AppleAnimatedThemeIcon(
                          themeMode: themeMode,
                          icon: themeIcon,
                          size: 16.5,
                          color: shad.foreground.withValues(alpha: 0.8),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!isMacOS) {
      return sidebarCard;
    }

    return SizedBox(
      width: sidebarWidth + 10.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(
            key: Key('apple-macos-titlebar-inset'),
            height: macOSTrafficLightInset,
          ),
          Expanded(child: sidebarCard),
        ],
      ),
    );
  }

  Widget _buildBrandHeader(
    BuildContext context, {
    required LiquidGlassTheme glass,
    required ShadColors shad,
    required Color statusDotColor,
    required String stateSuffix,
  }) {
    final brandMark = CourseLensTheme.adaptiveClipRounded(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        glass.isDark
            ? 'assets/brand/brand_mark_dark.png'
            : 'assets/brand/brand_mark.png',
        width: 28,
        height: 28,
        errorBuilder: (_, _, _) => Container(
          width: 28,
          height: 28,
          color: glass.fillTertiary,
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.graduationCap,
            color: shad.foreground,
            size: 16,
          ),
        ),
      ),
    );

    if (!extended) {
      return Tooltip(
        message: isDemoMode
            ? 'CourseLens · 演示模式'
            : (schoolName.trim().isEmpty
                ? 'CourseLens$stateSuffix'
                : 'CourseLens · $schoolName$stateSuffix'),
        child: Center(child: brandMark),
      );
    }

    return Row(
      children: <Widget>[
        brandMark,
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'CourseLens',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  letterSpacing: -0.35,
                  color: shad.foreground,
                ),
              ),
              const SizedBox(height: 1.5),
              Row(
                children: <Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: statusDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      isDemoMode
                          ? '演示工作台'
                          : '${schoolName.trim().isEmpty ? '高校教务已连接' : schoolName}$stateSuffix',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: shad.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AppleGlassSidebarTile extends StatefulWidget {
  const _AppleGlassSidebarTile({
    required this.item,
    required this.extended,
    required this.selected,
    required this.grabTaskCount,
    required this.isGrabRunning,
    required this.onTap,
  });

  final _AppleNavDestination item;
  final bool extended;
  final bool selected;
  final int grabTaskCount;
  final bool isGrabRunning;
  final VoidCallback onTap;

  @override
  State<_AppleGlassSidebarTile> createState() => _AppleGlassSidebarTileState();
}

class _AppleGlassSidebarTileState extends State<_AppleGlassSidebarTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    final Color iconColor = widget.selected
        ? (highContrast ? shad.foreground : glass.accent)
        : shad.foreground.withValues(alpha: glass.isDark ? 0.76 : 0.64);
    final Color textColor = widget.selected
        ? shad.foreground
        : shad.foreground.withValues(alpha: glass.isDark ? 0.82 : 0.76);

    Widget icon = Icon(
      widget.item.icon,
      size: 16.5,
      color: iconColor,
    );

    if (!widget.extended && widget.grabTaskCount > 0) {
      icon = Badge(
        backgroundColor: widget.isGrabRunning ? glass.systemGreen : glass.accent,
        textColor: glass.isDark ? glass.onPrimaryInk : Colors.white,
        label: Text(
          '${widget.grabTaskCount}',
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            fontFeatures: CourseLensTheme.tabularFeatures,
          ),
        ),
        child: icon,
      );
    }

    final Color bgColor;
    if (widget.selected) {
      bgColor = highContrast
          ? (glass.isDark ? const Color(0xFF2C2C2E) : Colors.white)
          : (glass.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.065));
    } else if (_hovered) {
      bgColor = (glass.isDark ? Colors.white : Colors.black)
          .withValues(alpha: glass.isDark ? 0.06 : 0.035);
    } else {
      bgColor = Colors.transparent;
    }

    final ShapeDecoration decoration = ShapeDecoration(
      color: bgColor,
      shape: CourseLensTheme.adaptiveRoundedShape(
        borderRadius: BorderRadius.circular(10),
        side: (highContrast && widget.selected)
            ? BorderSide(color: glass.highContrastBorder, width: 1.15)
            : BorderSide.none,
      ),
    );

    Widget tile = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.item.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: MotionPressable(
            pressedScale: 0.98,
            child: AnimatedContainer(
              duration: motion.isEnabled ? motion.fast : Duration.zero,
              curve: motion.enterCurve,
              height: 34,
              padding: EdgeInsets.symmetric(horizontal: widget.extended ? 10 : 0),
              decoration: decoration,
              child: widget.extended
                  ? Row(
                      children: <Widget>[
                        icon,
                        const SizedBox(width: 9),
                        Expanded(
                          child: AnimatedDefaultTextStyle(
                            duration:
                                motion.isEnabled ? motion.fast : Duration.zero,
                            curve: motion.fadeCurve,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              letterSpacing: -0.1,
                              color: textColor,
                            ),
                            child: Text(
                              widget.item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (widget.grabTaskCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: widget.isGrabRunning
                                  ? glass.systemGreen
                                  : glass.accent.withValues(
                                      alpha: glass.isDark ? 0.26 : 0.14,
                                    ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${widget.grabTaskCount}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: widget.isGrabRunning
                                    ? (glass.isDark
                                        ? glass.onPrimaryInk
                                        : Colors.white)
                                    : glass.accent,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ),
                      ],
                    )
                  : Center(child: icon),
            ),
          ),
        ),
      ),
    );

    if (!widget.extended) {
      tile = Tooltip(message: widget.item.label, child: tile);
    }
    return tile;
  }
}

class _AppleGlassAccountRow extends StatefulWidget {
  const _AppleGlassAccountRow({
    super.key,
    required this.isDemoMode,
    required this.schoolName,
    required this.identityLine,
    required this.statusDotColor,
    required this.onTap,
    this.selected = false,
  });

  final bool isDemoMode;
  final String schoolName;
  final String identityLine;
  final Color statusDotColor;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<_AppleGlassAccountRow> createState() => _AppleGlassAccountRowState();
}

class _AppleGlassAccountRowState extends State<_AppleGlassAccountRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;

    return Semantics(
      button: true,
      label:
          '${widget.isDemoMode ? '演示模式' : widget.schoolName} ${widget.identityLine}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: MotionPressable(
            pressedScale: 0.985,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: ShapeDecoration(
                color: widget.selected
                    ? (glass.isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.065))
                    : (_hovered
                        ? (glass.isDark ? Colors.white : Colors.black)
                            .withValues(alpha: glass.isDark ? 0.06 : 0.04)
                        : Colors.transparent),
                shape: CourseLensTheme.adaptiveRoundedShape(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: widget.statusDotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.isDemoMode
                              ? '演示模式'
                              : (widget.schoolName.trim().isEmpty
                                  ? '已连接教务'
                                  : widget.schoolName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.settings,
                        size: 13.5,
                        color: widget.selected
                            ? glass.accent
                            : shad.mutedForeground,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2.5),
                  Text(
                    widget.identityLine,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: shad.mutedForeground,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleGlassThemeCycleButton extends StatefulWidget {
  const _AppleGlassThemeCycleButton({
    super.key,
    required this.themeMode,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final ThemeMode themeMode;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_AppleGlassThemeCycleButton> createState() =>
      _AppleGlassThemeCycleButtonState();
}

class _AppleGlassThemeCycleButtonState
    extends State<_AppleGlassThemeCycleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;

    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: MotionPressable(
            pressedScale: 0.985,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: ShapeDecoration(
                color: _hovered
                    ? (glass.isDark ? Colors.white : Colors.black)
                        .withValues(alpha: glass.isDark ? 0.06 : 0.04)
                    : Colors.transparent,
                shape: CourseLensTheme.adaptiveRoundedShape(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Row(
                children: <Widget>[
                  _AppleAnimatedThemeIcon(
                    themeMode: widget.themeMode,
                    icon: widget.icon,
                    size: 14.5,
                    color: shad.mutedForeground,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: shad.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleAnimatedThemeIcon extends StatelessWidget {
  const _AppleAnimatedThemeIcon({
    required this.themeMode,
    required this.icon,
    required this.size,
    required this.color,
  });

  final ThemeMode themeMode;
  final IconData icon;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    final child = Icon(
      icon,
      key: ValueKey<ThemeMode>(themeMode),
      size: size,
      color: color,
    );
    if (!motion.isEnabled) return child;
    return AnimatedSwitcher(
      duration: motion.fast,
      switchInCurve: motion.enterCurve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (widget, animation) {
        Widget result = FadeTransition(opacity: animation, child: widget);
        if (motion.allowsTransform) {
          result = RotationTransition(
            turns: Tween<double>(begin: 0.85, end: 1.0).animate(animation),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.82, end: 1.0).animate(animation),
              child: result,
            ),
          );
        }
        return result;
      },
      child: child,
    );
  }
}
