import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 全局模态路由观察器：
/// - 在模态抽屉 / 对话框 / 子页面压栈时通知底层路由上的原生 iOS 26 `UiKitView`（如 [NativeAppleTabBar]、
///   [NativeAppleGlassBackdrop] 及页面内原生控件）同步进入 `Offstage` 挂起态并释放命中测试，
///   既避免底层 `PlatformView` 迫使上层抽屉 `BackdropFilter` 升入 `FlutterOverlayView` 遮挡抽屉内控件，
///   又保留底层原生 `UIView` 实例不销毁；
/// - 同时追踪顶层模态路由的退场动画（`animation` 直至 `AnimationStatus.dismissed`），防止下拉关闭抽屉中途
///   底层 `PlatformView` 提前复出引发退场闪烁或截断。
class AppleModalRouteObserver extends RouteObserver<ModalRoute<dynamic>> {
  final Map<ModalRoute<dynamic>, Set<ModalRoute<dynamic>>> _exitingAbove =
      <ModalRoute<dynamic>, Set<ModalRoute<dynamic>>>{};
  final ValueNotifier<int> _coverageEpoch = ValueNotifier<int>(0);

  /// 当任意路由的模态覆盖态（含顶层弹窗退场动画完成瞬间）变化时递增通知。
  ValueListenable<int> get coverageListenable => _coverageEpoch;

  /// 判断 [route] 当前是否被上层模态路由覆盖（或上层模态路由仍在执行关闭退场动画）。
  bool isRouteCovered(ModalRoute<dynamic>? route) {
    if (route == null) return false;
    if (!route.isCurrent) return true;
    final exiting = _exitingAbove[route];
    if (exiting == null || exiting.isEmpty) return false;

    exiting.removeWhere((candidate) {
      final anim = candidate.animation;
      return anim == null ||
          anim.status == AnimationStatus.dismissed ||
          (!anim.isAnimating && anim.value <= 0.0);
    });
    if (exiting.isEmpty) {
      _exitingAbove.remove(route);
      return false;
    }
    return true;
  }

  void _clearExitingRoute(ModalRoute<dynamic> exitingRoute) {
    var removed = false;
    final emptyKeys = <ModalRoute<dynamic>>[];
    for (final entry in _exitingAbove.entries) {
      if (entry.value.remove(exitingRoute)) {
        removed = true;
      }
      if (entry.value.isEmpty) {
        emptyKeys.add(entry.key);
      }
    }
    for (final key in emptyKeys) {
      _exitingAbove.remove(key);
    }
    if (removed) {
      _coverageEpoch.value += 1;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route is ModalRoute<dynamic>) {
      _coverageEpoch.value += 1;
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is ModalRoute<dynamic> && previousRoute is ModalRoute<dynamic>) {
      final anim = route.animation;
      if (anim != null &&
          anim.status != AnimationStatus.dismissed &&
          anim.value > 0.0) {
        _exitingAbove
            .putIfAbsent(previousRoute, () => <ModalRoute<dynamic>>{})
            .add(route);

        void onStatus(AnimationStatus status) {
          if (status == AnimationStatus.dismissed) {
            anim.removeStatusListener(onStatus);
            _clearExitingRoute(route);
          }
        }

        anim.addStatusListener(onStatus);
        unawaited(
          route.completed.whenComplete(() {
            anim.removeStatusListener(onStatus);
            _clearExitingRoute(route);
          }),
        );
      }
    }
    super.didPop(route, previousRoute);
    _coverageEpoch.value += 1;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is ModalRoute<dynamic>) {
      _clearExitingRoute(route);
    }
    super.didRemove(route, previousRoute);
    _coverageEpoch.value += 1;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is ModalRoute<dynamic>) {
      _clearExitingRoute(oldRoute);
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _coverageEpoch.value += 1;
  }
}

final AppleModalRouteObserver appleModalRouteObserver =
    AppleModalRouteObserver();

/// 为子树广播当前标签页可见性（避免 `IndexedStack` 后台标签页中的原生 PlatformView 残留响应）
/// 与顶层导航壳原生液态玻璃启用状态。
class AppleNativeGlassScope extends InheritedWidget {
  const AppleNativeGlassScope({
    super.key,
    required this.isPageActive,
    this.useNativeGlass,
    required super.child,
  });

  /// 当前所属主标签页是否处于前台激活态。
  final bool isPageActive;

  /// 外层导航壳已解析的原生液态玻璃开关（独立挂载在弹窗或测试中时可为 `null`）。
  final bool? useNativeGlass;

  /// 读取当前子树是否位于前台激活页面（无作用域时默认 `true`）。
  static bool isPageActiveOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppleNativeGlassScope>();
    return scope?.isPageActive ?? true;
  }

  /// 读取外层导航壳广播的原生液态玻璃开关（无作用域时返回 `null`）。
  static bool? maybeUseNativeGlassOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppleNativeGlassScope>();
    return scope?.useNativeGlass;
  }

  @override
  bool updateShouldNotify(AppleNativeGlassScope oldWidget) {
    return oldWidget.isPageActive != isPageActive ||
        oldWidget.useNativeGlass != useNativeGlass;
  }
}

/// Apple 原生窗口半透明 / Liquid Glass 能力与原生控件桥接层。
///
/// 通过 `courselens/apple_window` MethodChannel 同步 macOS 窗口外观、弹出原生 `NSMenu`，
/// 并探测 iOS 26+ / macOS 26+ 原生 `UIGlassEffect` / `UITabBar` / `UISegmentedControl` /
/// `UISwitch` / `UISlider` / `UIMenu` / `UIButton` / `NSGlassEffectView` 能力；
/// 在 Web、非 Apple 平台及无原生通道处理器的测试环境中安全降级为空操作 / `false`。
abstract final class AppleWindowBridge {
  /// 原生窗口同步与能力探测 MethodChannel 名称。
  static const String channelName = 'courselens/apple_window';

  /// macOS 窗口液态玻璃状态同步方法名。
  static const String setLiquidGlassMethod = 'setLiquidGlass';

  /// iOS / macOS 原生液态玻璃能力探测方法名。
  static const String getCapabilitiesMethod = 'getCapabilities';

  /// macOS 原生 `NSMenu` 弹出菜单方法名。
  static const String showPopupMenuMethod = 'showPopupMenu';

  /// iOS / macOS 悬浮导航与工具栏原生玻璃表面 PlatformView 类型标识。
  static const String nativeGlassViewType = 'courselens/native_glass_view';

  /// iOS 26+ 原生 UIKit `UITabBar` 液态玻璃底栏 PlatformView 类型标识。
  static const String nativeTabBarViewType = 'courselens/native_tab_bar';

  /// iOS 26+ 原生 UIKit `UISegmentedControl` 液态玻璃分段控件 PlatformView 类型标识。
  static const String nativeSegmentedControlViewType =
      'courselens/native_segmented_control';

  /// iOS 26+ 原生 UIKit `UISwitch` 液态玻璃开关 PlatformView 类型标识。
  static const String nativeSwitchViewType = 'courselens/native_switch';

  /// iOS 26+ 原生 UIKit `UISlider` 液态玻璃滑块 PlatformView 类型标识。
  static const String nativeSliderViewType = 'courselens/native_slider';

  /// iOS 26+ 原生 UIKit Pull-Down `UIMenu` 触发按钮 PlatformView 类型标识。
  static const String nativePullDownButtonViewType =
      'courselens/native_pull_down_button';

  /// iOS 26+ 原生 UIKit `.glass()` / `.prominentGlass()` 胶囊按钮 PlatformView 类型标识。
  static const String nativeGlassButtonViewType =
      'courselens/native_glass_button';

  /// 底层 MethodChannel（暴露给测试环境注册 mock handler）。
  static const MethodChannel channel = MethodChannel(channelName);

  static final Map<TargetPlatform, bool> _cachedNativeGlassSupport =
      <TargetPlatform, bool>{};
  static final Map<TargetPlatform, Future<bool>> _inFlightNativeGlassChecks =
      <TargetPlatform, Future<bool>>{};
  static final ValueNotifier<int> _capabilityEpoch = ValueNotifier<int>(0);

  /// 当原生液态玻璃能力探测完成或测试重置缓存时递增通知，供子组件无闪烁响应式升级。
  static ValueListenable<int> get capabilityListenable => _capabilityEpoch;

  static bool get _isApplePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// 已缓存的原生液态玻璃能力探测结果。
  ///
  /// - 在 Web 与非 Apple 平台上同步返回 `false`；
  /// - 在 iOS / macOS 上首次调用 [supportsNativeLiquidGlass] 前返回 `null`，
  ///   探测完成后返回缓存的布尔值。
  static bool? get cachedSupportsNativeLiquidGlass {
    if (!_isApplePlatform) {
      return false;
    }
    return _cachedNativeGlassSupport[defaultTargetPlatform];
  }

  /// 将液态玻璃开关与深浅色状态同步给 macOS 原生窗口。
  ///
  /// 在 Web、非 macOS 平台以及未注册原生通道处理器的测试环境中安全空操作。
  static Future<void> syncLiquidGlass({
    required bool enabled,
    required bool isDark,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }
    try {
      await channel.invokeMethod<void>(
        setLiquidGlassMethod,
        <String, Object>{
          'enabled': enabled,
          'isDark': isDark,
        },
      );
    } on MissingPluginException {
      // 测试环境或未挂载原生通道时静默忽略。
    } on PlatformException {
      // 原生窗口桥接失败不影响 Flutter 主界面。
    } catch (_) {
      // 例如在未初始化 ServicesBinding 的纯 Dart 单测中安全空操作。
    }
  }

  /// 在 macOS 上于指定逻辑锚点弹出原生 AppKit `NSMenu`（macOS 26 Tahoe 液态玻璃菜单），
  /// 返回用户选中项的 `index`；取消或不支持时安全返回 `null`。
  static Future<int?> showNativePopupMenu({
    required Rect anchorRect,
    required List<Map<String, Object>> items,
    required bool isDark,
  }) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.macOS ||
        items.isEmpty) {
      return null;
    }
    try {
      final Object? result = await channel.invokeMethod<Object?>(
        showPopupMenuMethod,
        <String, Object>{
          'x': anchorRect.left,
          'y': anchorRect.top,
          'width': anchorRect.width,
          'height': anchorRect.height,
          'isDark': isDark,
          'items': items,
        },
      );
      if (result is int) {
        return result;
      }
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 探测当前运行环境是否支持原生 iOS 26+ `UIGlassEffect` 或 macOS 26+ `NSGlassEffectView`。
  ///
  /// 结果按平台缓存；在 Web、非 Apple 平台、旧版系统/SDK 或未注册通道的测试环境中
  /// 安全返回 `false`。
  static Future<bool> supportsNativeLiquidGlass() {
    if (!_isApplePlatform) {
      return Future<bool>.value(false);
    }

    final platform = defaultTargetPlatform;
    final cached = _cachedNativeGlassSupport[platform];
    if (cached != null) {
      return Future<bool>.value(cached);
    }

    final inFlight = _inFlightNativeGlassChecks[platform];
    if (inFlight != null) {
      return inFlight;
    }

    final future = _queryNativeLiquidGlassSupport(platform);
    _inFlightNativeGlassChecks[platform] = future;
    return future;
  }

  static Future<bool> _queryNativeLiquidGlassSupport(
    TargetPlatform platform,
  ) async {
    var supported = false;
    try {
      final Object? response = await channel.invokeMethod<Object?>(
        getCapabilitiesMethod,
      );
      if (response is Map<Object?, Object?>) {
        final Object? flag = response['supportsNativeLiquidGlass'];
        if (flag is bool) {
          supported = flag;
        }
      }
    } on MissingPluginException {
      supported = false;
    } on PlatformException {
      supported = false;
    } catch (_) {
      supported = false;
    } finally {
      final previous = _cachedNativeGlassSupport[platform];
      _cachedNativeGlassSupport[platform] = supported;
      _inFlightNativeGlassChecks.remove(platform);
      if (previous != supported) {
        _capabilityEpoch.value += 1;
      }
    }
    return supported;
  }

  /// 仅用于测试重置缓存的能力探测结果。
  @visibleForTesting
  static void resetCapabilitiesCacheForTest() {
    final hadEntries = _cachedNativeGlassSupport.isNotEmpty ||
        _inFlightNativeGlassChecks.isNotEmpty;
    _cachedNativeGlassSupport.clear();
    _inFlightNativeGlassChecks.clear();
    if (hadEntries) {
      _capabilityEpoch.value += 1;
    }
  }
}

final Set<Factory<OneSequenceGestureRecognizer>> _kEagerGestureRecognizers =
    <Factory<OneSequenceGestureRecognizer>>{
  Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
};

const Set<Factory<OneSequenceGestureRecognizer>> _kEmptyGestureRecognizers =
    <Factory<OneSequenceGestureRecognizer>>{};

/// 悬浮导航壳与工具栏胶囊使用的原生 Apple Liquid Glass 背景视图（`UIGlassEffect` / `NSGlassEffectView`）。
///
/// 通过按 `viewId` 绑定的 `MethodChannel` 原地同步 `isDark`、`cornerRadius`、`style`、`tintColorArgb`
/// 与 `hidden`，切换深浅色主题或后台切页时不会销毁重建底层原生视图；
/// 在非 Apple 平台与 Web 上安全退化为 `SizedBox.shrink()`。
class NativeAppleGlassBackdrop extends StatefulWidget {
  const NativeAppleGlassBackdrop({
    super.key,
    required this.cornerRadius,
    required this.isDark,
    this.interactive = true,
    this.style,
    this.tintColorArgb,
    this.hidden = false,
  });

  /// 玻璃表面圆角半径（逻辑像素）。
  final double cornerRadius;

  /// 是否使用暗色外观材质。
  final bool isDark;

  /// 是否在 iOS 26+ `UIGlassEffect` 上启用原生交互质感标记。
  final bool interactive;

  /// 可选材质风格（`'regular'` 或 `'clear'`；省略时按系统默认 `'regular'`）。
  final String? style;

  /// 可选玻璃着色 ARGB 整数值（对应 `UIGlassEffect.tintColor` / `NSGlassEffectView.tintColor`）。
  final int? tintColorArgb;

  /// 是否临时隐藏底层原生玻璃视图。
  final bool hidden;

  @override
  State<NativeAppleGlassBackdrop> createState() =>
      _NativeAppleGlassBackdropState();
}

class _NativeAppleGlassBackdropState extends State<NativeAppleGlassBackdrop>
    with RouteAware {
  MethodChannel? _viewChannel;
  ModalRoute<dynamic>? _subscribedRoute;
  bool _coveredByModalRoute = false;
  bool _isPageActive = true;
  bool _hasEverBeenActive = false;

  bool get _hiddenByModalOnIOS =>
      _coveredByModalRoute &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get _effectiveHidden =>
      widget.hidden || !_isPageActive || _hiddenByModalOnIOS;

  @override
  void initState() {
    super.initState();
    appleModalRouteObserver.coverageListenable.addListener(_onRouteCoverageChanged);
  }

  void _onRouteCoverageChanged() {
    final nextCovered = appleModalRouteObserver.isRouteCovered(_subscribedRoute);
    if (nextCovered == _coveredByModalRoute) return;
    _coveredByModalRoute = nextCovered;
    if (mounted) {
      setState(() {});
    }
    unawaited(_syncState());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextActive = AppleNativeGlassScope.isPageActiveOf(context);
    var shouldSync = false;
    if (nextActive && !_hasEverBeenActive) {
      _hasEverBeenActive = true;
    }
    if (nextActive != _isPageActive) {
      _isPageActive = nextActive;
      shouldSync = true;
    }

    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appleModalRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appleModalRouteObserver.subscribe(this, route);
      }
    }
    final nextCovered = appleModalRouteObserver.isRouteCovered(route);
    if (nextCovered != _coveredByModalRoute) {
      _coveredByModalRoute = nextCovered;
      shouldSync = true;
    }

    if (shouldSync) {
      unawaited(_syncState());
    }
  }

  @override
  void didPushNext() {
    _onRouteCoverageChanged();
  }

  @override
  void didPopNext() {
    _onRouteCoverageChanged();
  }

  @override
  void didUpdateWidget(covariant NativeAppleGlassBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDark != widget.isDark ||
        oldWidget.cornerRadius != widget.cornerRadius ||
        oldWidget.interactive != widget.interactive ||
        oldWidget.style != widget.style ||
        oldWidget.tintColorArgb != widget.tintColorArgb ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void dispose() {
    appleModalRouteObserver.coverageListenable
        .removeListener(_onRouteCoverageChanged);
    if (_subscribedRoute != null) {
      appleModalRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    _viewChannel = MethodChannel('courselens/native_glass_view_$viewId');
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'isDark': widget.isDark,
        'cornerRadius': widget.cornerRadius,
        'interactive': widget.interactive,
        if (widget.style != null) 'style': widget.style!,
        if (widget.tintColorArgb != null)
          'tintColorArgb': widget.tintColorArgb!
        else
          'clearTint': true,
        'hidden': _effectiveHidden,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return const SizedBox.shrink();
    }
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.iOS && platform != TargetPlatform.macOS) {
      return const SizedBox.shrink();
    }
    if (!_hasEverBeenActive && !_isPageActive) {
      return const SizedBox.shrink();
    }

    final effectiveHidden = _effectiveHidden;
    final creationParams = <String, Object>{
      'cornerRadius': widget.cornerRadius,
      'isDark': widget.isDark,
      'interactive': widget.interactive,
      if (widget.style != null) 'style': widget.style!,
      if (widget.tintColorArgb != null) 'tintColorArgb': widget.tintColorArgb!,
      if (effectiveHidden) 'hidden': true,
    };
    final viewKey = ValueKey<String>('native_glass_${platform.name}');

    final Widget platformView = platform == TargetPlatform.iOS
        ? UiKitView(
            key: viewKey,
            viewType: AppleWindowBridge.nativeGlassViewType,
            hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            creationParams: creationParams,
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _onPlatformViewCreated,
          )
        : AppKitView(
            key: viewKey,
            viewType: AppleWindowBridge.nativeGlassViewType,
            hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            creationParams: creationParams,
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _onPlatformViewCreated,
          );

    return Offstage(
      offstage: effectiveHidden,
      child: IgnorePointer(child: platformView),
    );
  }
}

/// 原生 iOS 26 `UITabBar` 标签项配置（使用 SF Symbols 原生符号）。
@immutable
class NativeAppleTabItem {
  const NativeAppleTabItem({
    required this.label,
    required this.sfSymbol,
    String? selectedSfSymbol,
  }) : selectedSfSymbol = selectedSfSymbol ?? sfSymbol;

  final String label;
  final String sfSymbol;
  final String selectedSfSymbol;

  Map<String, Object> toMap() => <String, Object>{
        'label': label,
        'sfSymbol': sfSymbol,
        'selectedSfSymbol': selectedSfSymbol,
      };
}

/// iOS 26+ 原生 UIKit `UITabBar` 液态玻璃底部导航栏：
/// - 完整享受苹果系统原生悬浮液态玻璃胶囊、实时光折射、按压/横滑液态透镜与触感反馈；
/// - 使用 `EagerGestureRecognizer` 确保点击与横向滑动直达原生 `UITabBar`，不被祖先手势抢占；
/// - 订阅 [appleModalRouteObserver]：当 Flutter 弹出抽屉、对话框、进入设置页或软键盘升起时，
///   在保留原生视图实例不销毁重建的前提下同步设为 `Offstage` + `IgnorePointer` + 透传命中测试并隐藏原生容器，
///   彻底避免隐身底栏拦截键盘上方输入框按钮或页面底部控件点击，关闭后无闪烁立即恢复；
/// - 在非 iOS 平台与 Web 上安全返回 `SizedBox.shrink()`。
class NativeAppleTabBar extends StatefulWidget {
  const NativeAppleTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelectTab,
    required this.isDark,
    this.accentColorArgb,
    this.grabTaskCount = 0,
    this.isGrabRunning = false,
    this.grabTabIndex = 4,
    this.hidden = false,
  });

  /// 顶部为 iOS 26 液态玻璃放大透镜形变预留的 14pt 净空（与 Swift `NativeTabBarContainerView.lensHeadroom` 一致）。
  static const double lensHeadroom = 14.0;

  /// 原生悬浮胶囊视觉高度。
  static const double barContentHeight = 62.0;

  final List<NativeAppleTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelectTab;
  final bool isDark;
  final int? accentColorArgb;
  final int grabTaskCount;
  final bool isGrabRunning;
  final int grabTabIndex;
  final bool hidden;

  @override
  State<NativeAppleTabBar> createState() => _NativeAppleTabBarState();
}

class _NativeAppleTabBarState extends State<NativeAppleTabBar> with RouteAware {
  MethodChannel? _viewChannel;
  ModalRoute<dynamic>? _subscribedRoute;
  bool _hiddenByRoute = false;

  bool get _effectiveHidden => _hiddenByRoute || widget.hidden;

  @override
  void initState() {
    super.initState();
    appleModalRouteObserver.coverageListenable
        .addListener(_syncHiddenFromRoute);
  }

  void _syncHiddenFromRoute({bool notifyBuild = true}) {
    final nextHidden = appleModalRouteObserver.isRouteCovered(_subscribedRoute);
    _setHiddenByRoute(nextHidden, notifyBuild: notifyBuild);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appleModalRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appleModalRouteObserver.subscribe(this, route);
      }
    }
    _syncHiddenFromRoute(notifyBuild: false);
  }

  @override
  void didUpdateWidget(covariant NativeAppleTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.accentColorArgb != widget.accentColorArgb ||
        oldWidget.grabTaskCount != widget.grabTaskCount ||
        oldWidget.isGrabRunning != widget.isGrabRunning ||
        oldWidget.grabTabIndex != widget.grabTabIndex ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void didPushNext() {
    _syncHiddenFromRoute();
  }

  @override
  void didPopNext() {
    _syncHiddenFromRoute();
  }

  void _setHiddenByRoute(bool hidden, {bool notifyBuild = true}) {
    if (_hiddenByRoute == hidden) return;
    _hiddenByRoute = hidden;
    if (notifyBuild && mounted) {
      setState(() {});
    }
    unawaited(_syncState());
  }

  @override
  void dispose() {
    appleModalRouteObserver.coverageListenable
        .removeListener(_syncHiddenFromRoute);
    if (_subscribedRoute != null) {
      appleModalRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_tab_bar_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onSelectTab' && call.arguments is Map) {
        final map = call.arguments as Map<Object?, Object?>;
        final idx = map['index'];
        if (idx is int && idx >= 0 && idx < widget.items.length) {
          widget.onSelectTab(idx);
        }
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'selectedIndex': widget.selectedIndex.clamp(0, widget.items.length - 1),
        'isDark': widget.isDark,
        if (widget.accentColorArgb != null)
          'accentColorArgb': widget.accentColorArgb!,
        'grabTaskCount': widget.grabTaskCount,
        'isGrabRunning': widget.isGrabRunning,
        'grabTabIndex': widget.grabTabIndex,
        'hidden': _effectiveHidden,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }

    final effectiveHidden = _effectiveHidden;
    final creationParams = <String, Object>{
      'items': <Map<String, Object>>[
        for (final item in widget.items) item.toMap(),
      ],
      'selectedIndex': widget.selectedIndex.clamp(0, widget.items.length - 1),
      'isDark': widget.isDark,
      if (widget.accentColorArgb != null)
        'accentColorArgb': widget.accentColorArgb!,
      'grabTaskCount': widget.grabTaskCount,
      'isGrabRunning': widget.isGrabRunning,
      'grabTabIndex': widget.grabTabIndex,
      'hidden': effectiveHidden,
    };

    return Offstage(
      offstage: effectiveHidden,
      child: IgnorePointer(
        ignoring: effectiveHidden,
        child: UiKitView(
          key: const ValueKey<String>('native_ios_tab_bar'),
          viewType: AppleWindowBridge.nativeTabBarViewType,
          hitTestBehavior: effectiveHidden
              ? PlatformViewHitTestBehavior.transparent
              : PlatformViewHitTestBehavior.opaque,
          gestureRecognizers: effectiveHidden
              ? _kEmptyGestureRecognizers
              : _kEagerGestureRecognizers,
          creationParams: creationParams,
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _onPlatformViewCreated,
        ),
      ),
    );
  }
}

/// 路由与激活标签页感知混入：
/// - 当所属主标签页在 `IndexedStack` 中处于后台（`!isPageActive`）、显式 `hidden`，
///   或上方压入模态抽屉 / 对话框（含退场动画期间）时，自动将底层 `UiKitView` 置为 `Offstage` 挂起并释放命中测试：
///   既保留原生 `UIView` 实例零闪烁恢复，又彻底消除底层 `PlatformView` 抬升上层抽屉 `BackdropFilter`
///   为 `FlutterOverlayView` 后遮挡抽屉内部 Flutter 控件的合成器缺陷。
mixin _AppleRouteAndTabAwareMixin<T extends StatefulWidget>
    on State<T>, RouteAware {
  ModalRoute<dynamic>? _subscribedRoute;
  bool _coveredByModalRoute = false;
  bool _isPageActive = true;
  bool _hasEverBeenActive = false;

  bool get widgetHidden;
  bool get widgetEnabled;

  bool get effectiveHidden =>
      widgetHidden || !_isPageActive || _coveredByModalRoute;
  bool get effectiveInteractionEnabled => !effectiveHidden && widgetEnabled;

  void onVisibilityOrInteractionChanged();

  @override
  void initState() {
    super.initState();
    appleModalRouteObserver.coverageListenable
        .addListener(_handleRouteCoverageTick);
  }

  void _handleRouteCoverageTick() {
    final nextCovered =
        appleModalRouteObserver.isRouteCovered(_subscribedRoute);
    if (_coveredByModalRoute == nextCovered) return;
    _coveredByModalRoute = nextCovered;
    if (mounted) {
      setState(() {});
    }
    onVisibilityOrInteractionChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    var changed = false;

    // 1. 同步标签页可见性（未曾激活过的后台标签页延迟创建底层原生视图）
    final nextPageActive = AppleNativeGlassScope.isPageActiveOf(context);
    if (nextPageActive && !_hasEverBeenActive) {
      _hasEverBeenActive = true;
    }
    if (nextPageActive != _isPageActive) {
      _isPageActive = nextPageActive;
      changed = true;
    }

    // 2. 订阅当前 ModalRoute 感知上层抽屉 / 弹窗压栈与退场完成
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appleModalRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appleModalRouteObserver.subscribe(this, route);
      }
    }
    final nextCovered = appleModalRouteObserver.isRouteCovered(route);
    if (_coveredByModalRoute != nextCovered) {
      _coveredByModalRoute = nextCovered;
      changed = true;
    }

    if (changed) {
      onVisibilityOrInteractionChanged();
    }
  }

  @override
  void didPushNext() {
    _handleRouteCoverageTick();
  }

  @override
  void didPopNext() {
    _handleRouteCoverageTick();
  }

  @override
  void dispose() {
    appleModalRouteObserver.coverageListenable
        .removeListener(_handleRouteCoverageTick);
    if (_subscribedRoute != null) {
      appleModalRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    super.dispose();
  }

  Widget wrapInteractiveIOSPlatformView({
    required Key viewKey,
    required String viewType,
    required Map<String, Object> creationParams,
    required PlatformViewCreatedCallback onPlatformViewCreated,
  }) {
    if (!_hasEverBeenActive && !_isPageActive) {
      return const SizedBox.shrink();
    }
    final hidden = effectiveHidden;
    final interactive = effectiveInteractionEnabled;
    return Offstage(
      offstage: hidden,
      child: IgnorePointer(
        ignoring: !interactive,
        child: UiKitView(
          key: viewKey,
          viewType: viewType,
          hitTestBehavior: interactive
              ? PlatformViewHitTestBehavior.opaque
              : PlatformViewHitTestBehavior.transparent,
          gestureRecognizers: interactive
              ? _kEagerGestureRecognizers
              : _kEmptyGestureRecognizers,
          creationParams: creationParams,
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: onPlatformViewCreated,
        ),
      ),
    );
  }
}

/// 原生 iOS 26 `UISegmentedControl` 单个分段项载荷。
@immutable
class NativeAppleSegmentItem {
  const NativeAppleSegmentItem({
    required this.label,
    this.sfSymbol,
  });

  final String label;
  final String? sfSymbol;

  Map<String, Object> toMap() => <String, Object>{
        'label': label,
        if (sfSymbol != null && sfSymbol!.isNotEmpty) 'sfSymbol': sfSymbol!,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativeAppleSegmentItem &&
          other.label == label &&
          other.sfSymbol == sfSymbol;

  @override
  int get hashCode => Object.hash(label, sfSymbol);
}

/// iOS 26+ 原生 UIKit `UISegmentedControl` 液态玻璃分段切换器：
/// 完整呈现按压/横滑时的苹果原生液态玻璃放大透镜与触感反馈。
class NativeAppleSegmentedControl extends StatefulWidget {
  const NativeAppleSegmentedControl({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    required this.isDark,
    this.expand = true,
    this.enabled = true,
    this.hidden = false,
  });

  final List<NativeAppleSegmentItem> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool isDark;
  final bool expand;
  final bool enabled;
  final bool hidden;

  @override
  State<NativeAppleSegmentedControl> createState() =>
      _NativeAppleSegmentedControlState();
}

class _NativeAppleSegmentedControlState
    extends State<NativeAppleSegmentedControl>
    with RouteAware, _AppleRouteAndTabAwareMixin<NativeAppleSegmentedControl> {
  MethodChannel? _viewChannel;

  @override
  bool get widgetHidden => widget.hidden;

  @override
  bool get widgetEnabled => widget.enabled;

  @override
  void onVisibilityOrInteractionChanged() {
    unawaited(_syncState());
  }

  @override
  void didUpdateWidget(covariant NativeAppleSegmentedControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.items, widget.items) ||
        oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.expand != widget.expand ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_segmented_control_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onChanged' && call.arguments is Map) {
        final map = call.arguments as Map<Object?, Object?>;
        final idx = map['index'];
        if (idx is int && idx >= 0 && idx < widget.items.length) {
          widget.onChanged(idx);
        }
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'items': <Map<String, Object>>[
          for (final item in widget.items) item.toMap(),
        ],
        'selectedIndex': widget.items.isEmpty
            ? -1
            : widget.selectedIndex.clamp(0, widget.items.length - 1),
        'isDark': widget.isDark,
        'expand': widget.expand,
        'enabled': widget.enabled,
        'hidden': effectiveHidden,
        'interactionEnabled': effectiveInteractionEnabled,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final creationParams = <String, Object>{
      'items': <Map<String, Object>>[
        for (final item in widget.items) item.toMap(),
      ],
      'selectedIndex': widget.selectedIndex.clamp(0, widget.items.length - 1),
      'isDark': widget.isDark,
      'expand': widget.expand,
      'enabled': widget.enabled,
      'hidden': effectiveHidden,
      'interactionEnabled': effectiveInteractionEnabled,
    };

    return wrapInteractiveIOSPlatformView(
      viewKey: const ValueKey<String>('native_ios_segmented'),
      viewType: AppleWindowBridge.nativeSegmentedControlViewType,
      creationParams: creationParams,
      onPlatformViewCreated: _onPlatformViewCreated,
    );
  }
}

/// iOS 26+ 原生 UIKit `UISwitch` 液态玻璃开关：
/// 按压与拖拽时滑块自动形变为透明液态玻璃胶囊透镜。
class NativeAppleSwitch extends StatefulWidget {
  const NativeAppleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.isDark,
    this.activeColorArgb,
    this.hidden = false,
  });

  /// 预留 iOS 26 宽胶囊液态玻璃滑块放大净空后的推荐容器宽度。
  static const double intrinsicWidth = 74.0;

  /// 预留 iOS 26 液态玻璃滑块放大净空后的推荐容器高度。
  static const double intrinsicHeight = 42.0;

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool isDark;
  final int? activeColorArgb;
  final bool hidden;

  @override
  State<NativeAppleSwitch> createState() => _NativeAppleSwitchState();
}

class _NativeAppleSwitchState extends State<NativeAppleSwitch>
    with RouteAware, _AppleRouteAndTabAwareMixin<NativeAppleSwitch> {
  MethodChannel? _viewChannel;

  @override
  bool get widgetHidden => widget.hidden;

  @override
  bool get widgetEnabled => widget.onChanged != null;

  @override
  void onVisibilityOrInteractionChanged() {
    unawaited(_syncState(animated: false));
  }

  @override
  void didUpdateWidget(covariant NativeAppleSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.activeColorArgb != widget.activeColorArgb ||
        (oldWidget.onChanged != null) != (widget.onChanged != null) ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState(animated: oldWidget.value != widget.value));
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_switch_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onChanged' && call.arguments is Map) {
        final map = call.arguments as Map<Object?, Object?>;
        final next = map['value'];
        if (next is bool) {
          widget.onChanged?.call(next);
        }
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState(animated: false));
  }

  Future<void> _syncState({required bool animated}) async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'value': widget.value,
        'animated': animated,
        'isDark': widget.isDark,
        if (widget.activeColorArgb != null)
          'activeColorArgb': widget.activeColorArgb!,
        'enabled': widgetEnabled,
        'hidden': effectiveHidden,
        'interactionEnabled': effectiveInteractionEnabled,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }

    final creationParams = <String, Object>{
      'value': widget.value,
      'isDark': widget.isDark,
      if (widget.activeColorArgb != null)
        'activeColorArgb': widget.activeColorArgb!,
      'enabled': widgetEnabled,
      'hidden': effectiveHidden,
      'interactionEnabled': effectiveInteractionEnabled,
    };

    return SizedBox(
      width: NativeAppleSwitch.intrinsicWidth,
      height: NativeAppleSwitch.intrinsicHeight,
      child: wrapInteractiveIOSPlatformView(
        viewKey: const ValueKey<String>('native_ios_switch'),
        viewType: AppleWindowBridge.nativeSwitchViewType,
        creationParams: creationParams,
        onPlatformViewCreated: _onPlatformViewCreated,
      ),
    );
  }
}

/// iOS 26+ 原生 UIKit `UISlider` 液态玻璃滑块：
/// 拖拽过程中滑块自动形变为清透液态玻璃透镜胶囊，并支持离散步进刻度触感。
class NativeAppleSlider extends StatefulWidget {
  const NativeAppleSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.isDark,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.activeColorArgb,
    this.hidden = false,
  });

  static const double intrinsicHeight = 44.0;

  final double value;
  final ValueChanged<double>? onChanged;
  final bool isDark;
  final double min;
  final double max;
  final int? divisions;
  final int? activeColorArgb;
  final bool hidden;

  @override
  State<NativeAppleSlider> createState() => _NativeAppleSliderState();
}

class _NativeAppleSliderState extends State<NativeAppleSlider>
    with RouteAware, _AppleRouteAndTabAwareMixin<NativeAppleSlider> {
  MethodChannel? _viewChannel;

  @override
  bool get widgetHidden => widget.hidden;

  @override
  bool get widgetEnabled => widget.onChanged != null;

  @override
  void onVisibilityOrInteractionChanged() {
    unawaited(_syncState());
  }

  @override
  void didUpdateWidget(covariant NativeAppleSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.min != widget.min ||
        oldWidget.max != widget.max ||
        oldWidget.divisions != widget.divisions ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.activeColorArgb != widget.activeColorArgb ||
        (oldWidget.onChanged != null) != (widget.onChanged != null) ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_slider_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onChanged' && call.arguments is Map) {
        final map = call.arguments as Map<Object?, Object?>;
        final raw = map['value'];
        if (raw is num) {
          widget.onChanged?.call(raw.toDouble());
        }
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'value': widget.value.clamp(widget.min, widget.max),
        'min': widget.min,
        'max': widget.max,
        'divisions': widget.divisions ?? 0,
        'isDark': widget.isDark,
        if (widget.activeColorArgb != null)
          'activeColorArgb': widget.activeColorArgb!,
        'enabled': widgetEnabled,
        'hidden': effectiveHidden,
        'interactionEnabled': effectiveInteractionEnabled,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }

    final creationParams = <String, Object>{
      'value': widget.value.clamp(widget.min, widget.max),
      'min': widget.min,
      'max': widget.max,
      'divisions': widget.divisions ?? 0,
      'isDark': widget.isDark,
      if (widget.activeColorArgb != null)
        'activeColorArgb': widget.activeColorArgb!,
      'enabled': widgetEnabled,
      'hidden': effectiveHidden,
      'interactionEnabled': effectiveInteractionEnabled,
    };

    return SizedBox(
      height: NativeAppleSlider.intrinsicHeight,
      child: wrapInteractiveIOSPlatformView(
        viewKey: const ValueKey<String>('native_ios_slider'),
        viewType: AppleWindowBridge.nativeSliderViewType,
        creationParams: creationParams,
        onPlatformViewCreated: _onPlatformViewCreated,
      ),
    );
  }
}

/// 原生 iOS `UIMenu` / macOS `NSMenu` 序列化条目载荷。
@immutable
class NativeAppleMenuPayloadEntry {
  const NativeAppleMenuPayloadEntry.item({
    required this.index,
    required this.title,
    this.subtitle,
    this.sfSymbol,
    this.checked = false,
    this.enabled = true,
    this.destructive = false,
  }) : isDivider = false;

  const NativeAppleMenuPayloadEntry.divider()
      : isDivider = true,
        index = -1,
        title = '',
        subtitle = null,
        sfSymbol = null,
        checked = false,
        enabled = false,
        destructive = false;

  final bool isDivider;
  final int index;
  final String title;
  final String? subtitle;
  final String? sfSymbol;
  final bool checked;
  final bool enabled;
  final bool destructive;

  Map<String, Object> toMap() {
    if (isDivider) {
      return const <String, Object>{'type': 'divider'};
    }
    return <String, Object>{
      'type': 'item',
      'index': index,
      'title': title,
      if (subtitle != null && subtitle!.isNotEmpty) 'subtitle': subtitle!,
      if (sfSymbol != null && sfSymbol!.isNotEmpty) 'sfSymbol': sfSymbol!,
      'checked': checked,
      'enabled': enabled,
      'destructive': destructive,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NativeAppleMenuPayloadEntry &&
          other.isDivider == isDivider &&
          other.index == index &&
          other.title == title &&
          other.subtitle == subtitle &&
          other.sfSymbol == sfSymbol &&
          other.checked == checked &&
          other.enabled == enabled &&
          other.destructive == destructive;

  @override
  int get hashCode => Object.hash(
        isDivider,
        index,
        title,
        subtitle,
        sfSymbol,
        checked,
        enabled,
        destructive,
      );
}

/// iOS 26+ 原生 UIKit Pull-Down `UIMenu` 触发按钮：
/// - 当提供 [sfSymbol] 或 [label] 时，由 UIKit 原生绘制清晰 SF Symbol / 文本与按压反馈（零双层叠绘）；
/// - 省略时作为透明宿主叠放于自定义 Flutter 触发器之上，点击或按住拖动即展开苹果原生液态玻璃弹出菜单。
class NativeApplePullDownButton extends StatefulWidget {
  const NativeApplePullDownButton({
    super.key,
    required this.entries,
    required this.onSelectedIndex,
    required this.isDark,
    this.sfSymbol,
    this.label,
    this.foregroundColorArgb,
    this.symbolPointSize,
    this.tooltip,
    this.accentColorArgb,
    this.enabled = true,
    this.hidden = false,
  });

  final List<NativeAppleMenuPayloadEntry> entries;
  final ValueChanged<int> onSelectedIndex;
  final bool isDark;
  final String? sfSymbol;
  final String? label;
  final int? foregroundColorArgb;
  final double? symbolPointSize;
  final String? tooltip;
  final int? accentColorArgb;
  final bool enabled;
  final bool hidden;

  @override
  State<NativeApplePullDownButton> createState() =>
      _NativeApplePullDownButtonState();
}

class _NativeApplePullDownButtonState extends State<NativeApplePullDownButton>
    with RouteAware, _AppleRouteAndTabAwareMixin<NativeApplePullDownButton> {
  MethodChannel? _viewChannel;

  @override
  bool get widgetHidden => widget.hidden;

  @override
  bool get widgetEnabled => widget.enabled && widget.entries.isNotEmpty;

  @override
  void onVisibilityOrInteractionChanged() {
    unawaited(_syncState());
  }

  @override
  void didUpdateWidget(covariant NativeApplePullDownButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.entries, widget.entries) ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.sfSymbol != widget.sfSymbol ||
        oldWidget.label != widget.label ||
        oldWidget.foregroundColorArgb != widget.foregroundColorArgb ||
        oldWidget.symbolPointSize != widget.symbolPointSize ||
        oldWidget.tooltip != widget.tooltip ||
        oldWidget.accentColorArgb != widget.accentColorArgb ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_pull_down_button_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onSelected' && call.arguments is Map) {
        final map = call.arguments as Map<Object?, Object?>;
        final idx = map['index'];
        if (idx is int) {
          widget.onSelectedIndex(idx);
        }
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'items': <Map<String, Object>>[
          for (final entry in widget.entries) entry.toMap(),
        ],
        'isDark': widget.isDark,
        'sfSymbol': widget.sfSymbol ?? '',
        'label': widget.label ?? '',
        if (widget.foregroundColorArgb != null)
          'foregroundColorArgb': widget.foregroundColorArgb!
        else
          'clearForeground': true,
        if (widget.symbolPointSize != null)
          'symbolPointSize': widget.symbolPointSize!,
        if (widget.tooltip != null) 'tooltip': widget.tooltip!,
        if (widget.accentColorArgb != null)
          'accentColorArgb': widget.accentColorArgb!,
        'enabled': widgetEnabled,
        'hidden': effectiveHidden,
        'interactionEnabled': effectiveInteractionEnabled,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }

    final creationParams = <String, Object>{
      'items': <Map<String, Object>>[
        for (final entry in widget.entries) entry.toMap(),
      ],
      'isDark': widget.isDark,
      if (widget.sfSymbol != null && widget.sfSymbol!.isNotEmpty)
        'sfSymbol': widget.sfSymbol!,
      if (widget.label != null && widget.label!.isNotEmpty)
        'label': widget.label!,
      if (widget.foregroundColorArgb != null)
        'foregroundColorArgb': widget.foregroundColorArgb!,
      if (widget.symbolPointSize != null)
        'symbolPointSize': widget.symbolPointSize!,
      if (widget.tooltip != null) 'tooltip': widget.tooltip!,
      if (widget.accentColorArgb != null)
        'accentColorArgb': widget.accentColorArgb!,
      'enabled': widgetEnabled,
      'hidden': effectiveHidden,
      'interactionEnabled': effectiveInteractionEnabled,
    };

    return wrapInteractiveIOSPlatformView(
      viewKey: const ValueKey<String>('native_ios_pull_down_button'),
      viewType: AppleWindowBridge.nativePullDownButtonViewType,
      creationParams: creationParams,
      onPlatformViewCreated: _onPlatformViewCreated,
    );
  }
}

/// iOS 26+ 原生 UIKit `UIButton.Configuration.glass()` / `.prominentGlass()` 悬浮液态玻璃按钮。
class NativeAppleGlassButton extends StatefulWidget {
  const NativeAppleGlassButton({
    super.key,
    required this.onPressed,
    required this.isDark,
    this.label,
    this.sfSymbol,
    this.style = 'regular',
    this.compact = false,
    this.tooltip,
    this.tintColorArgb,
    this.foregroundColorArgb,
    this.hidden = false,
  });

  final VoidCallback? onPressed;
  final bool isDark;
  final String? label;
  final String? sfSymbol;
  final String style;
  final bool compact;
  final String? tooltip;
  final int? tintColorArgb;
  final int? foregroundColorArgb;
  final bool hidden;

  @override
  State<NativeAppleGlassButton> createState() => _NativeAppleGlassButtonState();
}

class _NativeAppleGlassButtonState extends State<NativeAppleGlassButton>
    with RouteAware, _AppleRouteAndTabAwareMixin<NativeAppleGlassButton> {
  MethodChannel? _viewChannel;

  @override
  bool get widgetHidden => widget.hidden;

  @override
  bool get widgetEnabled => widget.onPressed != null;

  @override
  void onVisibilityOrInteractionChanged() {
    unawaited(_syncState());
  }

  @override
  void didUpdateWidget(covariant NativeAppleGlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label ||
        oldWidget.sfSymbol != widget.sfSymbol ||
        oldWidget.style != widget.style ||
        oldWidget.compact != widget.compact ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.tooltip != widget.tooltip ||
        oldWidget.tintColorArgb != widget.tintColorArgb ||
        oldWidget.foregroundColorArgb != widget.foregroundColorArgb ||
        (oldWidget.onPressed != null) != (widget.onPressed != null) ||
        oldWidget.hidden != widget.hidden) {
      unawaited(_syncState());
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('courselens/native_glass_button_$viewId');
    ch.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onPressed') {
        widget.onPressed?.call();
      }
      return null;
    });
    _viewChannel = ch;
    unawaited(_syncState());
  }

  Future<void> _syncState() async {
    final ch = _viewChannel;
    if (ch == null) return;
    try {
      await ch.invokeMethod<void>('updateState', <String, Object>{
        'label': widget.label ?? '',
        'sfSymbol': widget.sfSymbol ?? '',
        'style': widget.style,
        'compact': widget.compact,
        'isDark': widget.isDark,
        if (widget.tooltip != null) 'tooltip': widget.tooltip!,
        if (widget.tintColorArgb != null)
          'tintColorArgb': widget.tintColorArgb!
        else
          'clearTint': true,
        if (widget.foregroundColorArgb != null)
          'foregroundColorArgb': widget.foregroundColorArgb!
        else
          'clearForeground': true,
        'enabled': widgetEnabled,
        'hidden': effectiveHidden,
        'interactionEnabled': effectiveInteractionEnabled,
      });
    } on MissingPluginException {
      // 测试环境安全空操作。
    } on PlatformException {
      // 忽略单次同步失败。
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }

    final creationParams = <String, Object>{
      if (widget.label != null) 'label': widget.label!,
      if (widget.sfSymbol != null) 'sfSymbol': widget.sfSymbol!,
      'style': widget.style,
      'compact': widget.compact,
      'isDark': widget.isDark,
      if (widget.tooltip != null) 'tooltip': widget.tooltip!,
      if (widget.tintColorArgb != null) 'tintColorArgb': widget.tintColorArgb!,
      if (widget.foregroundColorArgb != null)
        'foregroundColorArgb': widget.foregroundColorArgb!,
      'enabled': widgetEnabled,
      'hidden': effectiveHidden,
      'interactionEnabled': effectiveInteractionEnabled,
    };

    return wrapInteractiveIOSPlatformView(
      viewKey: const ValueKey<String>('native_ios_glass_btn'),
      viewType: AppleWindowBridge.nativeGlassButtonViewType,
      creationParams: creationParams,
      onPlatformViewCreated: _onPlatformViewCreated,
    );
  }
}
