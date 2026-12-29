import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../data/runtime/apple_window_bridge.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../shadcn/shadcn_theme.dart';
import 'apple_native_controls.dart';
import 'liquid_glass_theme.dart';

/// Impeller 液态玻璃着色器加载缓存（在 `flutter test`、Web、Skia 或加载失败时自动静默降级）。
abstract final class LiquidGlassShaderRegistry {
  static const String assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _pendingLoad;
  static bool _failed = false;
  static final ValueNotifier<bool> _loadedNotifier = ValueNotifier<bool>(false);

  /// 当前图形后端是否支持 Impeller `ui.ImageFilter.shader` 折射滤镜。
  static bool get isSupported =>
      !kIsWeb && ui.ImageFilter.isShaderFilterSupported;

  /// 着色器程序是否已加载就绪。
  static bool get isLoaded => _program != null;

  /// 最近一次加载是否已失败并进入降级模式。
  static bool get hasFailed => _failed;

  /// 已缓存的 [ui.FragmentProgram]（未就绪或降级时返回 `null`）。
  static ui.FragmentProgram? get program => _program;

  /// 当着色器异步加载完成时触发一次通知，供已挂载的 [LiquidGlassSurface] 无缝升级。
  static ValueListenable<bool> get loadedListenable => _loadedNotifier;

  /// 预加载并缓存 `shaders/liquid_glass.frag`；任何异常都会安全捕获并返回 `null`。
  static Future<ui.FragmentProgram?> preload({
    bool ignoreSupportCheck = false,
  }) async {
    if (_program != null) return _program;
    if (_failed) return null;
    if (!ignoreSupportCheck && !isSupported) return null;

    final inFlight = _pendingLoad;
    if (inFlight != null) return inFlight;

    final future = _loadInternal();
    _pendingLoad = future;
    return future;
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      final loaded = await ui.FragmentProgram.fromAsset(assetPath);
      _program = loaded;
      _loadedNotifier.value = true;
      return loaded;
    } catch (_) {
      _failed = true;
      return null;
    } finally {
      _pendingLoad = null;
    }
  }

  /// 仅用于单元测试重置缓存状态。
  @visibleForTesting
  static void resetForTesting() {
    _program = null;
    _pendingLoad = null;
    _failed = false;
    _loadedNotifier.value = false;
  }
}

/// 严格遵循 Apple HIG 双层分离原则的液态玻璃 / 分组表面组件：
/// - `LiquidGlassVariant.card`（内容层）：纯净 Apple Inset Grouped 表面（`RoundedSuperellipseBorder`
///   连续超椭圆圆角、零 `BackdropFilter`、零双层线框描边），保证长列表与课表 120fps 锐利可读；
/// - `LiquidGlassVariant.regular` / `clear` / `tinted`（悬浮导航与控件层）：当 [allowNativeGlass] 为 `true`
///   且运行于 iOS 26+ / macOS 26+ 时挂载真原生 `UIGlassEffect` / `NSGlassEffectView`；
///   其他环境组合 `BackdropFilter` 与 Impeller `shaders/liquid_glass.frag` 折射滤镜，配单层 `0.5px` 方向性菲涅尔镜面边；
/// - 自动遵循 [CourseLensMotion]、`MediaQuery.disableAnimations` 与 `MediaQuery.highContrast`。
class LiquidGlassSurface extends StatefulWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.variant = LiquidGlassVariant.regular,
    this.borderRadius,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.alignment,
    this.blurSigma,
    this.tintColor,
    this.borderColor,
    this.borderWidth,
    this.elevationShadow = true,
    this.enableShader = true,
    this.enableBlur = true,
    this.allowNativeGlass = false,
    this.interactive = false,
    this.clipBehavior = Clip.antiAlias,
    this.refractionStrength,
    this.specularIntensity,
    this.pressPosition = const Offset(0.5, 0.5),
    this.pressIntensity = 0.0,
    this.backdropGroupKey,
  });

  final Widget child;
  final LiquidGlassVariant variant;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final AlignmentGeometry? alignment;
  final double? blurSigma;
  final Color? tintColor;
  final Color? borderColor;
  final double? borderWidth;
  final bool elevationShadow;
  final bool enableShader;
  final bool enableBlur;

  /// 是否允许在支持原生液态玻璃的 iOS 26+ / macOS 26+ 悬浮导航控件层挂载 [NativeAppleGlassBackdrop]。
  final bool allowNativeGlass;
  final bool interactive;
  final Clip clipBehavior;
  final double? refractionStrength;
  final double? specularIntensity;
  final Offset pressPosition;
  final double pressIntensity;
  final BackdropKey? backdropGroupKey;

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface>
    with SingleTickerProviderStateMixin {
  AnimationController? _pressController;

  AnimationController _ensurePressController() {
    return _pressController ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
      reverseDuration: const Duration(milliseconds: 220),
    );
  }

  bool _pressed = false;
  Offset? _pointerDownGlobal;
  Offset _localPressNorm = const Offset(0.5, 0.5);
  Size? _measuredSize;
  bool _sizeCallbackScheduled = false;

  ui.FragmentShader? _cachedShader;
  ui.ImageFilter? _cachedFilter;
  Object? _cachedFilterSignature;
  bool _listeningGlobals = false;

  void _syncGlobalListeners() {
    final shouldListen = !kIsWeb && widget.variant != LiquidGlassVariant.card;
    if (shouldListen == _listeningGlobals) return;
    _listeningGlobals = shouldListen;
    if (shouldListen) {
      LiquidGlassShaderRegistry.loadedListenable.addListener(_onShaderLoaded);
      AppleWindowBridge.capabilityListenable.addListener(_onCapabilityChanged);
      appleModalRouteObserver.coverageListenable
          .addListener(_onRouteCoverageChanged);
    } else {
      LiquidGlassShaderRegistry.loadedListenable.removeListener(_onShaderLoaded);
      AppleWindowBridge.capabilityListenable
          .removeListener(_onCapabilityChanged);
      appleModalRouteObserver.coverageListenable
          .removeListener(_onRouteCoverageChanged);
    }
  }

  @override
  void initState() {
    super.initState();
    _syncGlobalListeners();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeProbeNativeGlass();
    _maybePreloadShader();
  }

  void _maybeProbeNativeGlass() {
    if (!widget.allowNativeGlass ||
        widget.variant == LiquidGlassVariant.card ||
        !widget.enableBlur ||
        kIsWeb) {
      return;
    }
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.iOS && platform != TargetPlatform.macOS) {
      return;
    }
    if (AppleWindowBridge.cachedSupportsNativeLiquidGlass == null) {
      unawaited(AppleWindowBridge.supportsNativeLiquidGlass());
    }
  }

  void _maybePreloadShader() {
    if (widget.variant == LiquidGlassVariant.card ||
        !widget.enableShader ||
        !widget.enableBlur ||
        !LiquidGlassShaderRegistry.isSupported) {
      return;
    }
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast || glass.reducedEffects || !motion.isEnabled) {
      return;
    }
    if (widget.allowNativeGlass &&
        (AppleWindowBridge.cachedSupportsNativeLiquidGlass ?? false)) {
      return;
    }
    unawaited(LiquidGlassShaderRegistry.preload());
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncGlobalListeners();
    if (widget.allowNativeGlass && !oldWidget.allowNativeGlass) {
      _maybeProbeNativeGlass();
    }
    if (widget.variant != LiquidGlassVariant.card &&
        widget.enableShader &&
        (!oldWidget.enableShader || !oldWidget.enableBlur)) {
      _maybePreloadShader();
    }
    if (!widget.interactive) {
      if (_pressed) {
        _pressed = false;
      }
      _pressController?.dispose();
      _pressController = null;
    }
  }

  @override
  void dispose() {
    if (_listeningGlobals) {
      _listeningGlobals = false;
      LiquidGlassShaderRegistry.loadedListenable.removeListener(_onShaderLoaded);
      AppleWindowBridge.capabilityListenable
          .removeListener(_onCapabilityChanged);
      appleModalRouteObserver.coverageListenable
          .removeListener(_onRouteCoverageChanged);
    }
    _pressController?.dispose();
    _pressController = null;
    _cachedShader?.dispose();
    _cachedShader = null;
    _cachedFilter = null;
    super.dispose();
  }

  void _onRouteCoverageChanged() {
    if (!mounted ||
        !widget.allowNativeGlass ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    setState(() {});
  }

  void _onCapabilityChanged() {
    if (!mounted || !widget.allowNativeGlass) return;
    setState(() {});
  }

  void _onShaderLoaded() {
    if (!mounted) return;
    _invalidateFilterCache();
    setState(() {});
  }

  void _invalidateFilterCache() {
    _cachedShader?.dispose();
    _cachedShader = null;
    _cachedFilter = null;
    _cachedFilterSignature = null;
  }

  void _scheduleMeasureIfNeeded() {
    if (_sizeCallbackScheduled) return;
    _sizeCallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sizeCallbackScheduled = false;
      if (!mounted) return;
      final ro = context.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        final next = ro.size;
        final prev = _measuredSize;
        if (prev == null ||
            (prev.width - next.width).abs() > 2.0 ||
            (prev.height - next.height).abs() > 2.0) {
          setState(() => _measuredSize = next);
        }
      }
    });
  }

  void _updatePressPosition(Offset localPosition) {
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return;
    final size = ro.size;
    if (size.width <= 0 || size.height <= 0) return;
    _localPressNorm = Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _handlePointerDown(PointerDownEvent event, CourseLensMotionSpec motion) {
    _pointerDownGlobal = event.position;
    _updatePressPosition(event.localPosition);
    if (!_pressed) {
      setState(() => _pressed = true);
    }
    if (widget.variant == LiquidGlassVariant.card) return;
    final ctrl = _ensurePressController();
    if (motion.isEnabled) {
      ctrl.duration = motion.fast;
      ctrl.forward();
    } else {
      ctrl.value = 1.0;
    }
  }

  void _handlePointerMove(PointerMoveEvent event, CourseLensMotionSpec motion) {
    if (!_pressed) return;
    final down = _pointerDownGlobal;
    if (down != null && (event.position - down).distanceSquared > 144) {
      _releasePress(motion);
      return;
    }
    _updatePressPosition(event.localPosition);
  }

  void _releasePress(CourseLensMotionSpec motion) {
    _pointerDownGlobal = null;
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    }
    final ctrl = _pressController;
    if (ctrl == null) return;
    if (motion.isEnabled) {
      ctrl.reverseDuration = motion.medium;
      ctrl.reverse();
    } else {
      ctrl.value = 0.0;
    }
  }

  double _computeCornerRatio(BorderRadius radius) {
    final r = radius.topLeft.x;
    if (r >= 400.0) return 1.0;
    if (r <= 0.0) return 0.0;
    final explicitW = widget.width;
    final explicitH = widget.height;
    final size = (explicitW != null &&
            explicitW.isFinite &&
            explicitH != null &&
            explicitH.isFinite)
        ? Size(explicitW, explicitH)
        : _measuredSize;
    if (size == null || size.width <= 0 || size.height <= 0) {
      return (r / 28.0).clamp(0.12, 1.0);
    }
    final minHalf = math.max(math.min(size.width, size.height) * 0.5, 1.0);
    return (r / minHalf).clamp(0.0, 1.0);
  }

  ui.ImageFilter? _resolveBackdropFilter({
    required double blurSigma,
    required bool useShader,
    required LiquidGlassTheme glass,
    required Color tint,
    required double cornerRatio,
    required Offset pressPos,
    required double pressIntensity,
  }) {
    if (!useShader && blurSigma <= 0.0) {
      _invalidateFilterCache();
      return null;
    }

    final refraction = widget.refractionStrength ??
        (widget.variant == LiquidGlassVariant.clear
            ? glass.refractionStrength * 0.85
            : glass.refractionStrength);
    final chromatic = glass.chromaticStrength;
    final specular = widget.specularIntensity ?? glass.specularIntensity;
    final darkFlag = glass.isDark ? 1.0 : 0.0;

    final qPress = (pressIntensity * 100.0).round();
    final qPosX = (pressPos.dx * 100.0).round();
    final qPosY = (pressPos.dy * 100.0).round();
    final qCorner = (cornerRatio * 100.0).round();

    final signature = Object.hash(
      useShader,
      (blurSigma * 10.0).round(),
      qCorner,
      (refraction * 1000.0).round(),
      (chromatic * 1000.0).round(),
      (specular * 1000.0).round(),
      glass.isDark,
      tint.toARGB32(),
      qPosX,
      qPosY,
      qPress,
    );

    if (_cachedFilter != null && _cachedFilterSignature == signature) {
      return _cachedFilter;
    }

    _cachedShader?.dispose();
    _cachedShader = null;

    final ui.ImageFilter? blurFilter = blurSigma > 0.0
        ? ui.ImageFilter.blur(
            sigmaX: blurSigma,
            sigmaY: blurSigma,
            tileMode: TileMode.clamp,
          )
        : null;

    if (useShader) {
      final program = LiquidGlassShaderRegistry.program;
      if (program != null && LiquidGlassShaderRegistry.isSupported) {
        try {
          final shader = program.fragmentShader();
          shader.setFloat(2, cornerRatio);
          shader.setFloat(3, refraction);
          shader.setFloat(4, chromatic);
          shader.setFloat(5, specular);
          shader.setFloat(6, darkFlag);
          shader.setFloat(7, tint.r);
          shader.setFloat(8, tint.g);
          shader.setFloat(9, tint.b);
          shader.setFloat(10, tint.a);
          shader.setFloat(11, pressPos.dx);
          shader.setFloat(12, pressPos.dy);
          shader.setFloat(13, pressIntensity);

          final shaderFilter = ui.ImageFilter.shader(shader);
          _cachedShader = shader;
          _cachedFilter = blurFilter != null
              ? ui.ImageFilter.compose(outer: shaderFilter, inner: blurFilter)
              : shaderFilter;
          _cachedFilterSignature = signature;
          return _cachedFilter;
        } catch (_) {
          // Safely degrade to Gaussian blur if runtime shader filter throws.
        }
      }
    }

    _cachedFilter = blurFilter;
    _cachedFilterSignature = signature;
    return _cachedFilter;
  }

  /// 纯正内容分组卡片分支（全平台统一色阶与发丝边界、连续超椭圆圆角、零 BackdropFilter）。
  Widget _buildContentCardSurface(
    BuildContext context, {
    required LiquidGlassTheme glass,
    required CourseLensMotionSpec motion,
    required bool highContrast,
    required BorderRadius radius,
    required Color baseTint,
  }) {
    final resolvedTint = widget.tintColor ?? baseTint;
    final isPill = radius.topLeft.x >= 400.0;

    final Color subtleStrokeColor = highContrast
        ? glass.highContrastBorder
        : (widget.borderColor ??
            (glass.isDark
                ? glass.hairlineBorder.withValues(alpha: 0.14)
                : glass.hairlineBorder.withValues(alpha: 0.08)));
    final double strokeWidth = highContrast
        ? 1.15
        : (widget.borderWidth ?? glass.borderWidth);

    final OutlinedBorder shape = isPill
        ? StadiumBorder(
            side: BorderSide(color: subtleStrokeColor, width: strokeWidth),
          )
        : CourseLensTheme.adaptiveRoundedShape(
            borderRadius: radius,
            side: BorderSide(color: subtleStrokeColor, width: strokeWidth),
          );

    Widget content = widget.child;
    if (widget.padding != null) {
      content = Padding(padding: widget.padding!, child: content);
    }
    if (widget.alignment != null) {
      content = Align(alignment: widget.alignment!, child: content);
    }

    Widget clipped = isPill
        ? ClipRRect(
            borderRadius: radius,
            clipBehavior: widget.clipBehavior,
            child: content,
          )
        : CourseLensTheme.adaptiveClipRounded(
            borderRadius: radius,
            clipBehavior: widget.clipBehavior,
            child: content,
          );

    final List<BoxShadow>? shadows =
        (!highContrast && widget.elevationShadow && !glass.isDark)
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 12,
                  spreadRadius: -2,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ]
            : null;

    Widget surface = Container(
      margin: widget.margin,
      width: widget.width,
      height: widget.height,
      constraints: widget.constraints,
      decoration: ShapeDecoration(
        color: highContrast ? glass.highContrastFill : resolvedTint,
        shape: shape,
        shadows: shadows,
      ),
      child: clipped,
    );

    if (widget.interactive) {
      if (motion.allowsTransform) {
        surface = AnimatedScale(
          scale: _pressed ? 0.985 : 1.0,
          duration: motion.fast,
          curve: Curves.easeOutCubic,
          child: surface,
        );
      }
      surface = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) => _handlePointerDown(e, motion),
        onPointerMove: (e) => _handlePointerMove(e, motion),
        onPointerUp: (_) => _releasePress(motion),
        onPointerCancel: (_) => _releasePress(motion),
        child: surface,
      );
    }

    return surface;
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final reducedEffects = glass.reducedEffects || !motion.isEnabled;
    final radius =
        widget.borderRadius ?? BorderRadius.circular(glass.radiusCard);
    final baseTint = widget.tintColor ?? glass.tintForVariant(widget.variant);

    if (widget.variant == LiquidGlassVariant.card) {
      return _buildContentCardSurface(
        context,
        glass: glass,
        motion: motion,
        highContrast: highContrast,
        radius: radius,
        baseTint: baseTint,
      );
    }

    final isPill = radius.topLeft.x >= 400.0;
    final scopeNative = AppleNativeGlassScope.maybeUseNativeGlassOf(context);
    final isApple = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final rawNativeSupported = scopeNative ??
        (AppleWindowBridge.cachedSupportsNativeLiquidGlass ?? false);
    final useNativeBackdrop = widget.allowNativeGlass &&
        widget.enableBlur &&
        isApple &&
        rawNativeSupported &&
        !highContrast &&
        !reducedEffects;

    if (useNativeBackdrop) {
      final coveredOnIOS = !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          appleModalRouteObserver.isRouteCovered(ModalRoute.of(context));

      Widget content = widget.child;
      if (widget.padding != null) {
        content = Padding(padding: widget.padding!, child: content);
      }
      if (widget.alignment != null) {
        content = Align(alignment: widget.alignment!, child: content);
      }

      if (widget.interactive && motion.allowsTransform) {
        content = AnimatedScale(
          scale: _pressed ? 0.965 : 1.0,
          duration: motion.fast,
          curve: Curves.easeOutCubic,
          child: content,
        );
      }

      final Widget clippedContent = isPill
          ? ClipRRect(
              borderRadius: radius,
              clipBehavior: widget.clipBehavior,
              child: content,
            )
          : ClipRSuperellipse(
              borderRadius: radius,
              clipBehavior: widget.clipBehavior,
              child: content,
            );

      final int? nativeTintArgb = widget.tintColor?.toARGB32() ??
          (widget.variant == LiquidGlassVariant.tinted
              ? glass.accentTint.toARGB32()
              : null);

      // 原生 UIGlassEffect / NSGlassEffectView 自行绘制连续胶囊圆角、镜面边与系统悬浮阴影：
      // 严禁在其外层套 Flutter ClipRRect / BoxShadow / AnimatedScale，避免
      // FlutterClippingMaskView 裁切原生玻璃外晕、暗影折射发脏及 PlatformView 缩放抖动。
      // 当被上层模态路由覆盖时，NativeAppleGlassBackdrop 自动置为 Offstage 挂起，并在此补齐零模糊替身底。
      final Widget nativeStack = Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          Positioned.fill(
            child: NativeAppleGlassBackdrop(
              cornerRadius: isPill ? 999.0 : radius.topLeft.x,
              isDark: glass.isDark,
              interactive: widget.interactive,
              style: widget.variant == LiquidGlassVariant.clear
                  ? 'clear'
                  : 'regular',
              tintColorArgb: nativeTintArgb,
            ),
          ),
          if (coveredOnIOS)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _resolveReducedTint(glass, baseTint),
                    borderRadius: radius,
                    border: Border.all(
                      color: glass.hairlineBorder.withValues(
                        alpha: glass.isDark ? 0.18 : 0.10,
                      ),
                      width: glass.borderWidth,
                    ),
                  ),
                ),
              ),
            ),
          RepaintBoundary(child: clippedContent),
        ],
      );

      Widget surface = Container(
        margin: widget.margin,
        width: widget.width,
        height: widget.height,
        constraints: widget.constraints,
        child: nativeStack,
      );

      if (widget.interactive) {
        surface = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _handlePointerDown(e, motion),
          onPointerMove: (e) => _handlePointerMove(e, motion),
          onPointerUp: (_) => _releasePress(motion),
          onPointerCancel: (_) => _releasePress(motion),
          child: surface,
        );
      }

      return surface;
    }

    final rawBlur = widget.blurSigma ?? glass.blurForVariant(widget.variant);
    // Web（CanvasKit / Skwasm）实时 BackdropFilter 每次重绘均会触发 WebGL FBO 回读（ReadPixels
    // GPU stall），且静态侧栏/顶栏并无滚动穿透需求；在 Web 上改用高可读光学磨砂渐变 + 菲涅尔镜面边，
    // 原生 iOS/macOS/Android/Windows 保持完整实时模糊与着色器链路不变。
    final effectiveBlur = (!widget.enableBlur ||
            kIsWeb ||
            highContrast ||
            reducedEffects ||
            rawBlur <= 0.0)
        ? 0.0
        : rawBlur;

    final bool shouldUseShader = !highContrast &&
        !reducedEffects &&
        widget.enableShader &&
        widget.enableBlur &&
        effectiveBlur > 0.0 &&
        LiquidGlassShaderRegistry.isSupported &&
        LiquidGlassShaderRegistry.isLoaded;

    if (shouldUseShader &&
        radius.topLeft.x < 400.0 &&
        (widget.width == null || widget.height == null)) {
      _scheduleMeasureIfNeeded();
    }

    Widget buildBody(
      BuildContext context,
      Widget child, {
      required double effectivePress,
      required Offset effectivePressPos,
    }) {
      final filter = _resolveBackdropFilter(
        blurSigma: effectiveBlur,
        useShader: shouldUseShader,
        glass: glass,
        tint: baseTint,
        cornerRatio: _computeCornerRatio(radius),
        pressPos: effectivePressPos,
        pressIntensity: effectivePress,
      );

      final bool shaderHandlesTint = shouldUseShader && _cachedShader != null;

      Widget content = child;
      if (widget.padding != null) {
        content = Padding(padding: widget.padding!, child: content);
      }
      if (widget.alignment != null) {
        content = Align(alignment: widget.alignment!, child: content);
      }

      final bool useFrostedTint = !highContrast &&
          (reducedEffects || (kIsWeb && widget.enableBlur && effectiveBlur <= 0.0));

      final interiorDecoration = _buildInteriorDecoration(
        glass: glass,
        radius: radius,
        baseTint: useFrostedTint
            ? _resolveReducedTint(glass, baseTint)
            : baseTint,
        highContrast: highContrast,
        shaderHandlesTint: shaderHandlesTint,
      );

      Widget backdropLayer = DecoratedBox(decoration: interiorDecoration);
      if (filter != null) {
        backdropLayer = BackdropFilter(
          filter: filter,
          backdropGroupKey: widget.backdropGroupKey,
          child: backdropLayer,
        );
      }

      final Widget rimLayer = Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(
            painter: _LiquidGlassRimPainter(
              borderRadius: radius,
              highContrast: highContrast,
              isDark: glass.isDark,
              rimHighlight: glass.rimHighlight,
              rimSecondary: glass.rimSecondary,
              hairlineBorder: widget.borderColor ??
                  (highContrast
                      ? glass.highContrastBorder
                      : glass.hairlineBorder),
              borderWidth: widget.borderWidth ??
                  (highContrast ? 1.15 : glass.borderWidth),
              pressGlowColor: glass.pressGlowColor,
              pressPosition: effectivePressPos,
              pressIntensity: shaderHandlesTint ? 0.0 : effectivePress,
            ),
          ),
        ),
      );

      // 将 BackdropFilter 与菲涅尔镜面边放在兄弟层中，前景子组件在独立 RepaintBoundary 中重绘；
      // 非交互容器（如模态抽屉与对话框）将镜面边置于 content 之前，避免内容层含原生 UiKitView 时
      // 整幅外框 CustomPaint 被迫抬升为顶层 FlutterOverlayView。
      final Widget painted = Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(child: backdropLayer),
          ),
          if (!widget.interactive) rimLayer,
          RepaintBoundary(child: content),
          if (widget.interactive) rimLayer,
        ],
      );

      final Widget clipped = isPill
          ? ClipRRect(
              borderRadius: radius,
              clipBehavior: widget.clipBehavior,
              child: painted,
            )
          : CourseLensTheme.adaptiveClipRounded(
              borderRadius: radius,
              clipBehavior: widget.clipBehavior,
              child: painted,
            );

      final List<BoxShadow>? shadows = (!highContrast && widget.elevationShadow)
          ? _buildShadows(glass)
          : null;

      Widget surface = Container(
        margin: widget.margin,
        width: widget.width,
        height: widget.height,
        constraints: widget.constraints,
        decoration: ShapeDecoration(
          shape: isPill
              ? const StadiumBorder()
              : CourseLensTheme.adaptiveRoundedShape(borderRadius: radius),
          shadows: shadows,
        ),
        child: clipped,
      );

      if (widget.interactive) {
        if (motion.allowsTransform) {
          surface = AnimatedScale(
            scale: _pressed ? 0.972 : 1.0,
            duration: motion.fast,
            curve: Curves.easeOutCubic,
            child: surface,
          );
        }
        surface = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _handlePointerDown(e, motion),
          onPointerMove: (e) => _handlePointerMove(e, motion),
          onPointerUp: (_) => _releasePress(motion),
          onPointerCancel: (_) => _releasePress(motion),
          child: surface,
        );
      }

      return surface;
    }

    if (!widget.interactive) {
      return buildBody(
        context,
        widget.child,
        effectivePress: widget.pressIntensity.clamp(0.0, 1.0),
        effectivePressPos: widget.pressPosition,
      );
    }

    final pressController = _ensurePressController();

    return AnimatedBuilder(
      animation: pressController,
      builder: (context, child) {
        final effectivePress = math.max(
          widget.pressIntensity.clamp(0.0, 1.0),
          pressController.value,
        );
        final effectivePressPos = pressController.value > 0.001
            ? _localPressNorm
            : widget.pressPosition;
        return buildBody(
          context,
          child!,
          effectivePress: effectivePress,
          effectivePressPos: effectivePressPos,
        );
      },
      child: widget.child,
    );
  }

  /// 在无 `BackdropFilter` 的柔光省电/关闭动效降级态下提升浮层不透明度，
  /// 确保悬浮底栏、顶栏胶囊与弹窗覆盖滚动正文时保持高可读性与柔和苹果质感。
  Color _resolveReducedTint(LiquidGlassTheme glass, Color baseTint) {
    final Color backing = widget.variant == LiquidGlassVariant.tinted
        ? (glass.isDark ? const Color(0xFF1F2633) : const Color(0xFFEAF3FF))
        : (glass.isDark ? const Color(0xFF1E1E22) : const Color(0xFFFAFAFC));
    final double minAlpha = switch (widget.variant) {
      LiquidGlassVariant.clear => glass.isDark ? 0.84 : 0.88,
      LiquidGlassVariant.tinted => glass.isDark ? 0.90 : 0.92,
      LiquidGlassVariant.regular || LiquidGlassVariant.card =>
        glass.isDark ? 0.92 : 0.94,
    };
    final blended = Color.alphaBlend(baseTint, backing);
    return blended.withValues(alpha: math.max(baseTint.a, minAlpha));
  }

  BoxDecoration _buildInteriorDecoration({
    required LiquidGlassTheme glass,
    required BorderRadius radius,
    required Color baseTint,
    required bool highContrast,
    required bool shaderHandlesTint,
  }) {
    if (highContrast) {
      return BoxDecoration(
        color: glass.highContrastFill,
        borderRadius: radius,
      );
    }
    if (shaderHandlesTint) {
      return BoxDecoration(
        color: Colors.transparent,
        borderRadius: radius,
      );
    }

    // Fallback luminous glass depth when Impeller shader is unavailable.
    final topColor = Color.alphaBlend(
      Colors.white.withValues(alpha: glass.isDark ? 0.06 : 0.22),
      baseTint,
    );
    return BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[topColor, baseTint],
      ),
    );
  }

  List<BoxShadow> _buildShadows(LiquidGlassTheme glass) {
    if (kIsWeb) {
      // Skia Web 对 BlurStyle.normal 走硬件解析 RRect 阴影快速路径，
      // 避免 BlurStyle.outer 退化为离屏 mask 光栅化。
      return <BoxShadow>[
        BoxShadow(
          color: glass.shadowColor,
          blurRadius: glass.isDark ? 12 : 14,
          spreadRadius: -2,
          offset: const Offset(0, 3),
        ),
        if (!glass.isDark)
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
      ];
    }
    return <BoxShadow>[
      // BlurStyle.outer 仅在胶囊外部绘制柔和投影，避免黑影透入半透明玻璃内部造成发黑发闷。
      BoxShadow(
        color: glass.shadowColor,
        blurRadius: glass.isDark ? 12 : 16,
        offset: const Offset(0, 3),
        blurStyle: BlurStyle.outer,
      ),
      if (!glass.isDark)
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.04),
          blurRadius: 3,
          offset: const Offset(0, 1),
          blurStyle: BlurStyle.outer,
        ),
    ];
  }
}

/// 单层 0.5px 方向性菲涅尔镜面边绘制器（消除双层粗线框，呈现苹果级克制光学边缘）。
class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.highContrast,
    required this.isDark,
    required this.rimHighlight,
    required this.rimSecondary,
    required this.hairlineBorder,
    required this.borderWidth,
    required this.pressGlowColor,
    required this.pressPosition,
    required this.pressIntensity,
  });

  final BorderRadius borderRadius;
  final bool highContrast;
  final bool isDark;
  final Color rimHighlight;
  final Color rimSecondary;
  final Color hairlineBorder;
  final double borderWidth;
  final Color pressGlowColor;
  final Offset pressPosition;
  final double pressIntensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final rect = Offset.zero & size;
    final inset = borderWidth * 0.5;
    final strokeRect = rect.deflate(inset);
    final rrect = borderRadius.toRRect(strokeRect);

    if (highContrast) {
      final hcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = hairlineBorder;
      canvas.drawRRect(rrect, hcPaint);
      return;
    }

    if (pressIntensity > 0.005) {
      final center = Offset(
        pressPosition.dx * size.width,
        pressPosition.dy * size.height,
      );
      final glowRadius = math.max(size.width, size.height) * 0.6;
      final glowPaint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          math.max(glowRadius, 1.0),
          <Color>[
            pressGlowColor.withValues(
              alpha: (pressGlowColor.a * pressIntensity).clamp(0.0, 1.0),
            ),
            pressGlowColor.withValues(alpha: 0.0),
          ],
        );
      canvas.save();
      canvas.clipRRect(borderRadius.toRRect(rect));
      canvas.drawRect(rect, glowPaint);
      canvas.restore();
    }

    // Single refined directional specular stroke combining top-left highlight,
    // gentle perimeter definition, and soft bottom-right bounce.
    final specularPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          rimHighlight,
          hairlineBorder,
          hairlineBorder.withValues(alpha: hairlineBorder.a * 0.65),
          rimSecondary,
        ],
        stops: const <double>[0.0, 0.30, 0.72, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, specularPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.highContrast != highContrast ||
        oldDelegate.isDark != isDark ||
        oldDelegate.rimHighlight != rimHighlight ||
        oldDelegate.rimSecondary != rimSecondary ||
        oldDelegate.hairlineBorder != hairlineBorder ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.pressGlowColor != pressGlowColor ||
        oldDelegate.pressPosition != pressPosition ||
        (oldDelegate.pressIntensity - pressIntensity).abs() > 0.005;
  }
}

/// Apple Liquid Glass 胶囊表面组件（适用于悬浮周次胶囊、状态标签、筛选药丸）。
class LiquidGlassPill extends StatelessWidget {
  const LiquidGlassPill({
    super.key,
    required this.child,
    this.variant = LiquidGlassVariant.regular,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.margin,
    this.height,
    this.width,
    this.constraints,
    this.tintColor,
    this.borderColor,
    this.blurSigma,
    this.elevationShadow = true,
    this.enableShader = true,
    this.enableBlur = true,
    this.allowNativeGlass = false,
    this.interactive = false,
    this.onTap,
    this.tooltip,
    this.backdropGroupKey,
  });

  final Widget child;
  final LiquidGlassVariant variant;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? height;
  final double? width;
  final BoxConstraints? constraints;
  final Color? tintColor;
  final Color? borderColor;
  final double? blurSigma;
  final bool elevationShadow;
  final bool enableShader;
  final bool enableBlur;
  final bool allowNativeGlass;
  final bool interactive;
  final VoidCallback? onTap;
  final String? tooltip;
  final BackdropKey? backdropGroupKey;

  @override
  Widget build(BuildContext context) {
    Widget surface = LiquidGlassSurface(
      variant: variant,
      borderRadius: BorderRadius.circular(999),
      padding: padding,
      margin: margin,
      height: height,
      width: width,
      constraints: constraints,
      tintColor: tintColor,
      borderColor: borderColor,
      blurSigma: blurSigma,
      elevationShadow: elevationShadow,
      enableShader: enableShader,
      enableBlur: enableBlur,
      allowNativeGlass: allowNativeGlass,
      interactive: interactive || onTap != null,
      backdropGroupKey: backdropGroupKey,
      child: child,
    );

    if (onTap != null) {
      surface = Semantics(
        button: true,
        label: tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: surface,
          ),
        ),
      );
    }

    if (tooltip != null && tooltip!.isNotEmpty) {
      surface = Tooltip(message: tooltip!, child: surface);
    }
    return surface;
  }
}

/// [LiquidGlassButton] 视觉样式变体（严格映射 Apple HIG 按钮层级）。
enum LiquidGlassButtonStyle {
  /// 标准悬浮玻璃按钮（顶栏 / 浮层操作）。
  regular,

  /// 强调高亮按钮（Apple `.borderedProminent` 系统蓝实心胶囊）。
  prominent,

  /// 清澈中性次级按钮（Apple `.bordered` 浅灰/清透底）。
  clear,

  /// 危险/退课语义红色按钮。
  destructive,
}

/// Apple Liquid Glass 交互胶囊/圆形按钮（含轻弹簧按压、iOS 轻触感反馈与无障碍语义）。
class LiquidGlassButton extends StatefulWidget {
  const LiquidGlassButton({
    super.key,
    required this.onPressed,
    this.label,
    this.icon,
    this.sfSymbol,
    this.child,
    this.style = LiquidGlassButtonStyle.regular,
    this.compact = false,
    this.circular = false,
    this.padding,
    this.borderRadius,
    this.height,
    this.minWidth,
    this.tintColor,
    this.foregroundColor,
    this.tooltip,
    this.enableBlur = true,
    this.enableShader = true,
    this.allowNativeGlass = false,
    this.useNativeControl = false,
    this.backdropGroupKey,
  }) : assert(
          label != null || icon != null || sfSymbol != null || child != null,
          'LiquidGlassButton requires at least one of label, icon, sfSymbol, or child',
        );

  final VoidCallback? onPressed;
  final String? label;
  final IconData? icon;
  final String? sfSymbol;
  final Widget? child;
  final LiquidGlassButtonStyle style;
  final bool compact;
  final bool circular;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final double? height;
  final double? minWidth;
  final Color? tintColor;
  final Color? foregroundColor;
  final String? tooltip;
  final bool enableBlur;
  final bool enableShader;
  final bool allowNativeGlass;
  final bool useNativeControl;
  final BackdropKey? backdropGroupKey;

  @override
  State<LiquidGlassButton> createState() => _LiquidGlassButtonState();
}

class _LiquidGlassButtonState extends State<LiquidGlassButton> {
  bool _hovered = false;

  void _handleTap() {
    final cb = widget.onPressed;
    if (cb == null) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      unawaited(HapticFeedback.lightImpact());
    }
    cb();
  }

  Widget _buildFlutterOrBackdropButton(
    BuildContext context, {
    required bool useNativeGlass,
  }) {
    final glass = context.liquidGlass;
    final shad = context.shad;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final enabled = widget.onPressed != null;
    final isIconOnly =
        widget.circular || (widget.label == null && widget.child == null);
    final useNativeBackdrop =
        widget.allowNativeGlass && widget.enableBlur && useNativeGlass;

    final (
      LiquidGlassVariant variant,
      Color? resolvedTint,
      Color resolvedFg,
      bool showShadow,
    ) = switch (widget.style) {
      LiquidGlassButtonStyle.prominent => (
          LiquidGlassVariant.card,
          widget.tintColor ?? glass.primaryInk,
          widget.foregroundColor ?? glass.onPrimaryInk,
          false,
        ),
      LiquidGlassButtonStyle.clear => (
          widget.enableBlur
              ? LiquidGlassVariant.clear
              : LiquidGlassVariant.card,
          useNativeBackdrop
              ? widget.tintColor
              : (widget.tintColor ??
                  (widget.enableBlur
                      ? (_hovered ? glass.surfaceTint : glass.clearTint)
                      : glass.fillTertiary)),
          widget.foregroundColor ?? shad.foreground,
          false,
        ),
      LiquidGlassButtonStyle.destructive => (
          LiquidGlassVariant.card,
          widget.tintColor ??
              glass.systemRed.withValues(alpha: glass.isDark ? 0.22 : 0.12),
          widget.foregroundColor ?? glass.systemRed,
          false,
        ),
      LiquidGlassButtonStyle.regular => (
          widget.enableBlur
              ? LiquidGlassVariant.regular
              : LiquidGlassVariant.card,
          useNativeBackdrop
              ? widget.tintColor
              : (widget.tintColor ??
                  (widget.enableBlur
                      ? (_hovered ? glass.elevatedTint : glass.surfaceTint)
                      : glass.fillTertiary)),
          widget.foregroundColor ?? shad.foreground,
          widget.enableBlur && !highContrast,
        ),
    };

    final defaultHeight = widget.height ?? (widget.compact ? 34.0 : 42.0);
    final effectivePadding = widget.padding ??
        (isIconOnly
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: widget.compact ? 12 : 16,
                vertical: widget.compact ? 6 : 9,
              ));

    final effectiveRadius = widget.borderRadius ??
        BorderRadius.circular(isIconOnly ? 999 : glass.radiusPill);

    final Widget inner = widget.child ??
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (widget.icon != null)
              Icon(
                widget.icon,
                size: widget.compact ? 15.5 : 17.0,
                color: resolvedFg,
              ),
            if (widget.icon != null && widget.label != null)
              SizedBox(width: widget.compact ? 5 : 6),
            if (widget.label != null)
              Flexible(
                child: Text(
                  widget.label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.compact ? 13 : 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: resolvedFg,
                  ),
                ),
              ),
          ],
        );

    Widget button = LiquidGlassSurface(
      variant: variant,
      borderRadius: effectiveRadius,
      padding: effectivePadding,
      width: isIconOnly ? defaultHeight : null,
      height: defaultHeight,
      constraints: widget.minWidth != null
          ? BoxConstraints(minWidth: widget.minWidth!)
          : null,
      alignment: Alignment.center,
      tintColor: resolvedTint,
      borderColor: widget.style == LiquidGlassButtonStyle.prominent
          ? Colors.transparent
          : null,
      elevationShadow: showShadow,
      enableBlur: widget.enableBlur,
      enableShader: widget.enableShader,
      allowNativeGlass: widget.allowNativeGlass,
      interactive: enabled,
      backdropGroupKey: widget.backdropGroupKey,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: inner,
      ),
    );

    button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip ?? widget.label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) {
          if (enabled && !_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _handleTap : null,
          child: button,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.useNativeControl && !widget.allowNativeGlass) {
      return _buildFlutterOrBackdropButton(context, useNativeGlass: false);
    }

    return AppleNativeGlassBuilder(
      builder: (context, useNativeGlass) {
        if (widget.useNativeControl &&
            useNativeGlass &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            widget.child == null &&
            (widget.sfSymbol != null || widget.label != null)) {
          final glass = context.liquidGlass;
          final enabled = widget.onPressed != null;
          final defaultHeight = widget.height ?? (widget.compact ? 36.0 : 42.0);
          final isIconOnly = widget.circular || widget.label == null;
          const nativeHeadroomTotal = 8.0; // Swift NativeGlassButtonContainerView.headroom * 2

          final double visualWidth;
          if (isIconOnly) {
            visualWidth = defaultHeight;
          } else {
            final trimmedLabel = widget.label!.trim();
            final labelWidth = LiquidGlassSegmentedControl._measureBoldLabelWidth(
              context,
              trimmedLabel,
              TextStyle(
                fontSize: widget.compact ? 13.0 : 14.5,
                fontWeight: FontWeight.w600,
              ),
            );
            final hasSymbol =
                widget.sfSymbol != null && widget.sfSymbol!.isNotEmpty;
            final iconSpace = hasSymbol ? (widget.compact ? 21.0 : 24.0) : 0.0;
            final isShortSinglePill =
                widget.compact && !hasSymbol && trimmedLabel.length <= 2;
            final padSpace = isShortSinglePill
                ? 16.0
                : (widget.compact ? 24.0 : 32.0);
            visualWidth = math.max(
              math.max(widget.minWidth ?? 0.0, defaultHeight),
              labelWidth + iconSpace + padSpace,
            );
          }

          final (String nativeStyle, int? tintArgb, int? fgArgb) =
              switch (widget.style) {
            LiquidGlassButtonStyle.prominent => (
                'prominent',
                (widget.tintColor ?? glass.primaryInk).toARGB32(),
                (widget.foregroundColor ?? glass.onPrimaryInk).toARGB32(),
              ),
            LiquidGlassButtonStyle.destructive => (
                'destructive',
                widget.tintColor?.toARGB32(),
                (widget.foregroundColor ?? glass.systemRed).toARGB32(),
              ),
            LiquidGlassButtonStyle.clear => (
                'clear',
                widget.tintColor?.toARGB32(),
                widget.foregroundColor?.toARGB32(),
              ),
            LiquidGlassButtonStyle.regular => (
                'regular',
                widget.tintColor?.toARGB32(),
                widget.foregroundColor?.toARGB32(),
              ),
          };

          final coveredByModal =
              AppleNativeGlassBuilder.isCoveredByModal(context);

          // 布局盒严格保持 visualWidth × defaultHeight，与相邻顶栏胶囊对齐且不产生高度跳变；
          // 外扩 4pt OverflowBox 专供 iOS 26 原生 .glass() 阴影与按压微弹，不裁切外晕。
          return Semantics(
            button: true,
            enabled: enabled,
            label: widget.tooltip ?? widget.label,
            child: SizedBox(
              width: visualWidth,
              height: defaultHeight,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  OverflowBox(
                    alignment: Alignment.center,
                    minWidth: visualWidth + nativeHeadroomTotal,
                    maxWidth: visualWidth + nativeHeadroomTotal,
                    minHeight: defaultHeight + nativeHeadroomTotal,
                    maxHeight: defaultHeight + nativeHeadroomTotal,
                    child: NativeAppleGlassButton(
                      label: widget.label,
                      sfSymbol: widget.sfSymbol,
                      style: nativeStyle,
                      compact: widget.compact,
                      isDark: glass.isDark,
                      tooltip: widget.tooltip,
                      tintColorArgb: tintArgb,
                      foregroundColorArgb: fgArgb,
                      onPressed: enabled ? _handleTap : null,
                    ),
                  ),
                  if (coveredByModal)
                    IgnorePointer(
                      child: _buildFlutterOrBackdropButton(
                        context,
                        useNativeGlass: false,
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        return _buildFlutterOrBackdropButton(
          context,
          useNativeGlass: useNativeGlass,
        );
      },
    );
  }
}

/// [LiquidGlassSegmentedControl] 分段切换项模型。
@immutable
class LiquidGlassSegmentOption<T> {
  const LiquidGlassSegmentOption({
    required this.value,
    required this.label,
    this.icon,
    this.sfSymbol,
    this.badgeText,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? sfSymbol;
  final String? badgeText;
}

/// Apple iOS 26 / macOS Tahoe 风格紧致分段控制器：
/// - **iOS 26+ 原生模式**：自动升级为真原生 UIKit `UISegmentedControl`（[NativeAppleSegmentedControl]），
///   按压与横滑获得 100% 苹果原生液态玻璃放大水滴透镜与选择触感；
/// - **macOS 26+ 顶栏模式**（`toolbarStyle: true`）：外层胶囊挂载真原生 `NSGlassEffectView`；
/// - **其他环境 / 降级态**：内容区分段采用 `tertiarySystemFill` 柔和凹槽 + 细腻 `0.5px` 轮廓与浮起滑动指示胶囊。
class LiquidGlassSegmentedControl<T> extends StatelessWidget {
  const LiquidGlassSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.expand = true,
    this.compact = false,
    this.toolbarStyle = false,
    this.allowNativeControl = true,
    this.height,
    this.padding = const EdgeInsets.all(2.5),
    this.enableBlur = false,
    this.enableShader = false,
    this.backdropGroupKey,
  });

  final List<LiquidGlassSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool compact;
  final bool toolbarStyle;
  final bool allowNativeControl;
  final double? height;
  final EdgeInsetsGeometry padding;
  final bool enableBlur;
  final bool enableShader;
  final BackdropKey? backdropGroupKey;

  void _select(T value) {
    if (value == selected) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      unawaited(HapticFeedback.selectionClick());
    }
    onChanged(value);
  }

  BoxDecoration _thumbDecoration(
    LiquidGlassTheme glass,
    bool highContrast,
  ) {
    if (highContrast) {
      return BoxDecoration(
        color: glass.isDark ? const Color(0xFF3A3A3C) : Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: glass.highContrastBorder, width: 1.15),
      );
    }
    final thumbFill = toolbarStyle
        ? (glass.isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.92))
        : (glass.isDark ? const Color(0xFF3E3E42) : Colors.white);
    return BoxDecoration(
      color: thumbFill,
      borderRadius: BorderRadius.circular(999),
      border: glass.isDark
          ? Border.all(
              color: Colors.white.withValues(alpha: toolbarStyle ? 0.14 : 0.10),
              width: 0.5,
            )
          : null,
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: glass.isDark ? 0.22 : 0.09),
          blurRadius: 6,
          offset: const Offset(0, 1.5),
          blurStyle: !kIsWeb && toolbarStyle && glass.isDark
              ? BlurStyle.outer
              : BlurStyle.normal,
        ),
        if (!glass.isDark)
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 1,
            offset: const Offset(0, 0.5),
          ),
      ],
    );
  }

  BoxDecoration _transparentThumbDecoration(
    LiquidGlassTheme glass,
    bool highContrast,
  ) {
    if (highContrast) {
      return BoxDecoration(
        color: (glass.isDark ? const Color(0xFF3A3A3C) : Colors.white)
            .withValues(alpha: 0),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: glass.highContrastBorder.withValues(alpha: 0),
          width: 1.15,
        ),
      );
    }
    final Color baseColor = toolbarStyle
        ? Colors.white
        : (glass.isDark ? const Color(0xFF3E3E42) : Colors.white);
    return BoxDecoration(
      color: baseColor.withValues(alpha: 0),
      borderRadius: BorderRadius.circular(999),
      border: glass.isDark
          ? Border.all(
              color: Colors.white.withValues(alpha: 0),
              width: 0.5,
            )
          : null,
    );
  }

  static final Map<
      (String, String?, double?, FontWeight?, double?, TextDirection, double),
      double> _boldLabelWidthCache =
      <(String, String?, double?, FontWeight?, double?, TextDirection, double),
          double>{};

  static double _measureBoldLabelWidth(
    BuildContext context,
    String label,
    TextStyle boldStyle,
  ) {
    final resolvedStyle = DefaultTextStyle.of(context).style.merge(boldStyle);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final cacheKey = (
      label,
      resolvedStyle.fontFamily,
      resolvedStyle.fontSize,
      resolvedStyle.fontWeight,
      resolvedStyle.letterSpacing,
      textDirection,
      textScaler.scale(resolvedStyle.fontSize ?? 14.0),
    );
    final cached = _boldLabelWidthCache[cacheKey];
    if (cached != null) return cached;

    final painter = TextPainter(
      text: TextSpan(text: label, style: resolvedStyle),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();

    if (_boldLabelWidthCache.length >= 128) {
      _boldLabelWidthCache.clear();
    }
    _boldLabelWidthCache[cacheKey] = width;
    return width;
  }

  Widget _buildSegmentContent(
    BuildContext context,
    LiquidGlassSegmentOption<T> option, {
    required bool isSelected,
    required ShadColors shad,
    required LiquidGlassTheme glass,
    required CourseLensMotionSpec motion,
  }) {
    final fg = isSelected
        ? shad.foreground
        : shad.foreground.withValues(alpha: glass.isDark ? 0.68 : 0.62);
    final labelStyle = TextStyle(
      fontSize: compact ? 12 : 13,
      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
      letterSpacing: -0.15,
      color: fg,
      fontFeatures: CourseLensTheme.tabularFeatures,
    );

    Widget labelWidget = AnimatedDefaultTextStyle(
      duration: motion.isEnabled ? motion.fast : Duration.zero,
      curve: motion.fadeCurve,
      style: labelStyle,
      child: Text(
        option.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );

    if (!expand) {
      // 锁定紧凑分段文字最小宽度为选中态（w600）字宽，杜绝切换时字重跳变导致整颗顶栏胶囊横向抖动。
      final boldWidth = _measureBoldLabelWidth(
        context,
        option.label,
        labelStyle.copyWith(fontWeight: FontWeight.w600),
      );
      labelWidget = ConstrainedBox(
        constraints: BoxConstraints(minWidth: boldWidth),
        child: labelWidget,
      );
    }

    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (option.icon != null) ...<Widget>[
          Icon(
            option.icon,
            size: compact ? 13 : 14,
            color: fg,
          ),
          const SizedBox(width: 4.5),
        ],
        Flexible(child: labelWidget),
        if (option.badgeText != null && option.badgeText!.isNotEmpty) ...<Widget>[
          const SizedBox(width: 4.5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0.5),
            decoration: BoxDecoration(
              color: isSelected
                  ? glass.accent.withValues(alpha: glass.isDark ? 0.26 : 0.14)
                  : shad.mutedForeground.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              option.badgeText!,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isSelected ? glass.accent : shad.mutedForeground,
                fontFeatures: CourseLensTheme.tabularFeatures,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFlutterSegmentedControl(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final selectedIndex = options.indexWhere((o) => o.value == selected);
    final isExpandedGroup = expand && options.length > 1;
    final useSlidingLens = isExpandedGroup && motion.allowsTransform;
    final itemPad = toolbarStyle
        ? EdgeInsets.symmetric(horizontal: compact ? 11 : 13, vertical: 5.0)
        : EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 5.5 : 6.5,
          );
    final transparentThumb = _transparentThumbDecoration(glass, highContrast);

    Widget inner;
    if (isExpandedGroup) {
      final alignX = selectedIndex >= 0
          ? -1.0 + (2.0 * selectedIndex / (options.length - 1))
          : -1.0;

      inner = Stack(
        children: <Widget>[
          if (useSlidingLens && selectedIndex >= 0)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedAlign(
                  alignment: Alignment(alignX, 0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: FractionallySizedBox(
                    widthFactor: 1.0 / options.length,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: _thumbDecoration(glass, highContrast),
                    ),
                  ),
                ),
              ),
            )
          else
            const SizedBox.shrink(),
          Row(
            key: const ValueKey<String>('liquid-glass-segments-row'),
            children: <Widget>[
              for (final opt in options)
                Expanded(
                  child: _LiquidGlassSegmentTrigger(
                    label: opt.label,
                    selected: opt.value == selected,
                    focusRingColor: glass.accent,
                    onActivate: () => _select(opt.value),
                    child: AnimatedContainer(
                      duration: (!useSlidingLens && motion.isEnabled)
                          ? motion.fast
                          : Duration.zero,
                      curve: motion.fadeCurve,
                      padding: itemPad,
                      decoration: (!useSlidingLens && opt.value == selected)
                          ? _thumbDecoration(glass, highContrast)
                          : transparentThumb,
                      child: _buildSegmentContent(
                        context,
                        opt,
                        isSelected: opt.value == selected,
                        shad: shad,
                        glass: glass,
                        motion: motion,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    } else if (expand) {
      inner = Row(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          for (final opt in options)
            Expanded(
              child: _buildIndividualSegment(
                context,
                opt,
                isSelected: opt.value == selected,
                itemPad: itemPad,
                shad: shad,
                glass: glass,
                motion: motion,
                highContrast: highContrast,
                showOwnThumb: true,
                transparentThumb: transparentThumb,
              ),
            ),
        ],
      );
    } else {
      final useIntrinsicSlide = options.length > 1 && motion.allowsTransform;
      inner = _LiquidGlassIntrinsicSegmentedRow(
        selectedIndex: selectedIndex,
        animateSlide: useIntrinsicSlide,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        thumb: IgnorePointer(
          child: DecoratedBox(
            key: const ValueKey<String>('liquid-glass-intrinsic-thumb'),
            decoration: _thumbDecoration(glass, highContrast),
          ),
        ),
        children: <Widget>[
          for (final opt in options)
            _buildIndividualSegment(
              context,
              opt,
              isSelected: opt.value == selected,
              itemPad: itemPad,
              shad: shad,
              glass: glass,
              motion: motion,
              highContrast: highContrast,
              showOwnThumb: !useIntrinsicSlide,
              transparentThumb: transparentThumb,
            ),
        ],
      );
    }

    if (toolbarStyle) {
      return LiquidGlassPill(
        variant: LiquidGlassVariant.regular,
        height: height ?? 36.0,
        padding: const EdgeInsets.all(3.0),
        elevationShadow: !highContrast,
        enableBlur: true,
        enableShader: true,
        allowNativeGlass: allowNativeControl,
        backdropGroupKey: backdropGroupKey,
        child: inner,
      );
    }

    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: highContrast ? glass.highContrastFill : glass.fillTertiary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highContrast
              ? glass.highContrastBorder
              : glass.hairlineBorder.withValues(alpha: glass.isDark ? 0.10 : 0.08),
          width: highContrast ? 1.0 : 0.5,
        ),
      ),
      child: inner,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    if (!allowNativeControl) {
      return _buildFlutterSegmentedControl(context);
    }

    return AppleNativeGlassBuilder(
      builder: (context, useNativeGlass) {
        final motion = CourseLensMotion.of(context);
        if (useNativeGlass &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            motion.allowsTransform) {
          final glass = context.liquidGlass;
          final selectedIndex = options.indexWhere((o) => o.value == selected);
          // iOS 26 原生 UISegmentedControl 胶囊本体高度 34-36pt + 上下各 5pt 放大透镜净空，
          // 避免旧 34pt 容器扣净空后把原生控件压扁至 28pt 或裁切按压水滴透镜。
          final nativeHeight = height != null
              ? math.max(height!, 42.0)
              : (toolbarStyle ? 44.0 : (compact ? 44.0 : 46.0));
          final measureStyle = TextStyle(
            fontSize: compact ? 12.5 : 13.5,
            fontWeight: FontWeight.w600,
          );
          final nativeItems = <NativeAppleSegmentItem>[
            for (final opt in options)
              NativeAppleSegmentItem(
                label: (opt.badgeText != null && opt.badgeText!.isNotEmpty)
                    ? '${opt.label} (${opt.badgeText})'
                    : opt.label,
                sfSymbol: opt.sfSymbol,
              ),
          ];

          return LayoutBuilder(
            builder: (context, constraints) {
              var naturalWidth = 12.0;
              for (final item in nativeItems) {
                naturalWidth += _measureBoldLabelWidth(
                      context,
                      item.label,
                      measureStyle,
                    ) +
                    (compact ? 24.0 : 30.0);
              }
              final double resolvedWidth;
              if (expand && constraints.hasBoundedWidth) {
                resolvedWidth = constraints.maxWidth;
              } else if (constraints.hasBoundedWidth) {
                resolvedWidth = math.min(naturalWidth, constraints.maxWidth);
              } else {
                resolvedWidth = naturalWidth;
              }

              final coveredByModal =
                  AppleNativeGlassBuilder.isCoveredByModal(context);

              return SizedBox(
                width: resolvedWidth,
                height: nativeHeight,
                child: Stack(
                  fit: StackFit.passthrough,
                  alignment: Alignment.center,
                  children: <Widget>[
                    Positioned.fill(
                      child: NativeAppleSegmentedControl(
                        items: nativeItems,
                        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
                        expand: expand,
                        isDark: glass.isDark,
                        onChanged: (idx) {
                          if (idx >= 0 && idx < options.length) {
                            onChanged(options[idx].value);
                          }
                        },
                      ),
                    ),
                    if (coveredByModal)
                      IgnorePointer(
                        child: SizedBox(
                          width: resolvedWidth,
                          child: _buildFlutterSegmentedControl(context),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        }

        return _buildFlutterSegmentedControl(context);
      },
    );
  }

  Widget _buildIndividualSegment(
    BuildContext context,
    LiquidGlassSegmentOption<T> opt, {
    required bool isSelected,
    required EdgeInsets itemPad,
    required ShadColors shad,
    required LiquidGlassTheme glass,
    required CourseLensMotionSpec motion,
    required bool highContrast,
    required bool showOwnThumb,
    required BoxDecoration transparentThumb,
  }) {
    return _LiquidGlassSegmentTrigger(
      label: opt.label,
      selected: isSelected,
      focusRingColor: glass.accent,
      onActivate: () => _select(opt.value),
      child: AnimatedContainer(
        duration: (showOwnThumb && motion.isEnabled)
            ? motion.fast
            : Duration.zero,
        curve: motion.fadeCurve,
        padding: itemPad,
        decoration: (showOwnThumb && isSelected)
            ? _thumbDecoration(glass, highContrast)
            : transparentThumb,
        child: _buildSegmentContent(
          context,
          opt,
          isSelected: isSelected,
          shad: shad,
          glass: glass,
          motion: motion,
        ),
      ),
    );
  }
}

/// 紧凑自适应宽度分段行的无滞后滑动指示器容器：
/// 直接在单次 `performLayout` 内依据各分段真实几何位置与宽度插值滑动选中胶囊，
/// 避免跨帧测量闪烁、双胶囊同时淡入淡出残影，以及连续点击时的回跳。
class _LiquidGlassIntrinsicSegmentedRow extends StatefulWidget {
  const _LiquidGlassIntrinsicSegmentedRow({
    required this.selectedIndex,
    required this.animateSlide,
    required this.duration,
    required this.curve,
    required this.thumb,
    required this.children,
  });

  final int selectedIndex;
  final bool animateSlide;
  final Duration duration;
  final Curve curve;
  final Widget thumb;
  final List<Widget> children;

  @override
  State<_LiquidGlassIntrinsicSegmentedRow> createState() =>
      _LiquidGlassIntrinsicSegmentedRowState();
}

class _LiquidGlassIntrinsicSegmentedRowState
    extends State<_LiquidGlassIntrinsicSegmentedRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late CurvedAnimation _curved;

  int _fromIndex = -1;
  int _toIndex = -1;
  int _transitionToken = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 1.0,
      duration: widget.duration,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _fromIndex = widget.selectedIndex;
    _toIndex = widget.selectedIndex;
  }

  @override
  void didUpdateWidget(covariant _LiquidGlassIntrinsicSegmentedRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.curve != widget.curve) {
      _curved.dispose();
      _curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    }

    final count = widget.children.length;
    final nextIndex =
        (widget.selectedIndex >= 0 && widget.selectedIndex < count)
            ? widget.selectedIndex
            : -1;

    if (!widget.animateSlide || widget.duration == Duration.zero) {
      _fromIndex = nextIndex;
      _toIndex = nextIndex;
      _controller.value = 1.0;
      return;
    }

    if (nextIndex != _toIndex) {
      if (_toIndex >= 0 && _toIndex < count && nextIndex >= 0) {
        _fromIndex = _toIndex;
        _toIndex = nextIndex;
        _transitionToken += 1;
        _controller.forward(from: 0.0);
      } else {
        _fromIndex = nextIndex;
        _toIndex = nextIndex;
        _controller.value = 1.0;
      }
    } else if (_toIndex >= count) {
      _fromIndex = nextIndex;
      _toIndex = nextIndex;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showThumb = widget.animateSlide &&
        widget.selectedIndex >= 0 &&
        widget.selectedIndex < widget.children.length;
    return _IntrinsicSegmentedRenderWidget(
      fromIndex: _fromIndex,
      toIndex: _toIndex,
      transitionToken: _transitionToken,
      showThumb: showThumb,
      progress: _curved,
      children: <Widget>[
        widget.thumb,
        ...widget.children,
      ],
    );
  }
}

class _IntrinsicSegmentedRenderWidget extends MultiChildRenderObjectWidget {
  const _IntrinsicSegmentedRenderWidget({
    required this.fromIndex,
    required this.toIndex,
    required this.transitionToken,
    required this.showThumb,
    required this.progress,
    required super.children,
  });

  final int fromIndex;
  final int toIndex;
  final int transitionToken;
  final bool showThumb;
  final Animation<double> progress;

  @override
  _RenderIntrinsicSegmentedRow createRenderObject(BuildContext context) {
    return _RenderIntrinsicSegmentedRow(
      fromIndex: fromIndex,
      toIndex: toIndex,
      transitionToken: transitionToken,
      showThumb: showThumb,
      progress: progress,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderIntrinsicSegmentedRow renderObject,
  ) {
    renderObject
      ..syncTransition(
        fromIndex: fromIndex,
        toIndex: toIndex,
        transitionToken: transitionToken,
        showThumb: showThumb,
      )
      ..progress = progress;
  }
}

class _IntrinsicSegmentedParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderIntrinsicSegmentedRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _IntrinsicSegmentedParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox,
            _IntrinsicSegmentedParentData> {
  _RenderIntrinsicSegmentedRow({
    required int fromIndex,
    required int toIndex,
    required int transitionToken,
    required bool showThumb,
    required Animation<double> progress,
  })  : _fromIndex = fromIndex,
        _toIndex = toIndex,
        _transitionToken = transitionToken,
        _showThumb = showThumb,
        _progress = progress;

  int _fromIndex;
  int _toIndex;
  int _transitionToken;
  bool _showThumb;
  Animation<double> _progress;

  double? _overrideStartLeft;
  double? _overrideStartWidth;
  double? _lastThumbLeft;
  double? _lastThumbWidth;
  bool _wasAnimating = false;

  void syncTransition({
    required int fromIndex,
    required int toIndex,
    required int transitionToken,
    required bool showThumb,
  }) {
    var changed = false;
    if (_transitionToken != transitionToken) {
      if (_wasAnimating && _lastThumbLeft != null && _lastThumbWidth != null) {
        _overrideStartLeft = _lastThumbLeft;
        _overrideStartWidth = _lastThumbWidth;
      } else {
        _overrideStartLeft = null;
        _overrideStartWidth = null;
      }
      _transitionToken = transitionToken;
      changed = true;
    }
    if (_fromIndex != fromIndex) {
      _fromIndex = fromIndex;
      changed = true;
    }
    if (_toIndex != toIndex) {
      _toIndex = toIndex;
      changed = true;
    }
    if (_showThumb != showThumb) {
      _showThumb = showThumb;
      if (!showThumb) {
        _overrideStartLeft = null;
        _overrideStartWidth = null;
        _wasAnimating = false;
      }
      changed = true;
    }
    if (changed) {
      markNeedsLayout();
    }
  }

  set progress(Animation<double> value) {
    if (_progress == value) return;
    if (attached) {
      _progress.removeListener(_handleProgressTick);
    }
    _progress = value;
    if (attached) {
      _progress.addListener(_handleProgressTick);
    }
    markNeedsLayout();
  }

  void _handleProgressTick() {
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_handleProgressTick);
  }

  @override
  void detach() {
    _progress.removeListener(_handleProgressTick);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _IntrinsicSegmentedParentData) {
      child.parentData = _IntrinsicSegmentedParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final thumb = firstChild;
    if (thumb == null) return 0.0;
    var sum = 0.0;
    var child = childAfter(thumb);
    while (child != null) {
      sum += child.getMinIntrinsicWidth(height);
      child = childAfter(child);
    }
    return sum;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final thumb = firstChild;
    if (thumb == null) return 0.0;
    var sum = 0.0;
    var child = childAfter(thumb);
    while (child != null) {
      sum += child.getMaxIntrinsicWidth(height);
      child = childAfter(child);
    }
    return sum;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final thumb = firstChild;
    if (thumb == null) return 0.0;
    var maxH = 0.0;
    var child = childAfter(thumb);
    while (child != null) {
      maxH = math.max(maxH, child.getMinIntrinsicHeight(width));
      child = childAfter(child);
    }
    return maxH;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final thumb = firstChild;
    if (thumb == null) return 0.0;
    var maxH = 0.0;
    var child = childAfter(thumb);
    while (child != null) {
      maxH = math.max(maxH, child.getMaxIntrinsicHeight(width));
      child = childAfter(child);
    }
    return maxH;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final thumb = firstChild;
    if (thumb == null) return null;
    var child = childAfter(thumb);
    while (child != null) {
      final result = child.getDistanceToActualBaseline(baseline);
      if (result != null) {
        final pd = child.parentData! as _IntrinsicSegmentedParentData;
        return result + pd.offset.dy;
      }
      child = childAfter(child);
    }
    return null;
  }

  @override
  void performLayout() {
    final thumb = firstChild;
    if (thumb == null) {
      size = constraints.constrain(Size.zero);
      return;
    }

    final segments = <RenderBox>[];
    var cursor = childAfter(thumb);
    while (cursor != null) {
      segments.add(cursor);
      cursor = childAfter(cursor);
    }

    if (segments.isEmpty) {
      thumb.layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
      (thumb.parentData! as _IntrinsicSegmentedParentData).offset = Offset.zero;
      size = constraints.constrain(Size.zero);
      return;
    }

    final maxSegWidth =
        constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;
    final segConstraints = BoxConstraints(
      minWidth: 0.0,
      maxWidth: maxSegWidth,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );

    final segWidths = List<double>.filled(segments.length, 0.0);
    var totalWidth = 0.0;
    var maxHeight = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      seg.layout(segConstraints, parentUsesSize: true);
      segWidths[i] = seg.size.width;
      totalWidth += seg.size.width;
      maxHeight = math.max(maxHeight, seg.size.height);
    }

    // 窄视口防溢出保护：按自然宽比例缩减每个分段的最大宽度，确保长标签省略而不溢出。
    if (constraints.hasBoundedWidth &&
        totalWidth > constraints.maxWidth &&
        totalWidth > 0.0) {
      final scale = constraints.maxWidth / totalWidth;
      totalWidth = 0.0;
      maxHeight = 0.0;
      for (var i = 0; i < segments.length; i++) {
        final seg = segments[i];
        seg.layout(
          BoxConstraints(
            minWidth: 0.0,
            maxWidth: math.max(0.0, segWidths[i] * scale),
            minHeight: constraints.minHeight,
            maxHeight: constraints.maxHeight,
          ),
          parentUsesSize: true,
        );
        segWidths[i] = seg.size.width;
        totalWidth += seg.size.width;
        maxHeight = math.max(maxHeight, seg.size.height);
      }
    }

    final resolvedHeight = constraints.constrainHeight(maxHeight);
    final segLefts = List<double>.filled(segments.length, 0.0);
    var x = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      segLefts[i] = x;
      final pd = seg.parentData! as _IntrinsicSegmentedParentData;
      pd.offset = Offset(x, (resolvedHeight - seg.size.height) * 0.5);
      x += seg.size.width;
    }

    size = constraints.constrain(Size(totalWidth, resolvedHeight));

    final thumbPd = thumb.parentData! as _IntrinsicSegmentedParentData;
    if (!_showThumb || _toIndex < 0 || _toIndex >= segments.length) {
      thumb.layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
      thumbPd.offset = Offset.zero;
      _wasAnimating = false;
      _lastThumbLeft = null;
      _lastThumbWidth = null;
      return;
    }

    final t = _progress.value.clamp(0.0, 1.0);
    final targetLeft = segLefts[_toIndex];
    final targetWidth = segWidths[_toIndex];
    final hasValidFrom = _fromIndex >= 0 && _fromIndex < segments.length;

    final double thumbLeft;
    final double thumbWidth;
    if (t >= 1.0 ||
        (!hasValidFrom && _overrideStartLeft == null) ||
        (_overrideStartLeft == null && _fromIndex == _toIndex)) {
      thumbLeft = targetLeft;
      thumbWidth = targetWidth;
      _wasAnimating = false;
      _overrideStartLeft = null;
      _overrideStartWidth = null;
    } else {
      final startLeft = _overrideStartLeft ?? segLefts[_fromIndex];
      final startWidth = _overrideStartWidth ?? segWidths[_fromIndex];
      thumbLeft = ui.lerpDouble(startLeft, targetLeft, t)!;
      thumbWidth = ui.lerpDouble(startWidth, targetWidth, t)!;
      _wasAnimating = true;
    }

    _lastThumbLeft = thumbLeft;
    _lastThumbWidth = thumbWidth;
    thumb.layout(
      BoxConstraints.tightFor(
        width: math.max(0.0, thumbWidth),
        height: resolvedHeight,
      ),
      parentUsesSize: true,
    );
    thumbPd.offset = Offset(thumbLeft, 0.0);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final thumb = firstChild;
    if (thumb == null) return;
    if (_showThumb && thumb.size.width > 0.0 && thumb.size.height > 0.0) {
      final thumbPd = thumb.parentData! as _IntrinsicSegmentedParentData;
      context.paintChild(thumb, offset + thumbPd.offset);
    }
    var child = childAfter(thumb);
    while (child != null) {
      final pd = child.parentData! as _IntrinsicSegmentedParentData;
      context.paintChild(child, offset + pd.offset);
      child = childAfter(child);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final thumb = firstChild;
    var child = lastChild;
    while (child != null && child != thumb) {
      final current = child;
      final pd = current.parentData! as _IntrinsicSegmentedParentData;
      final isHit = result.addWithPaintOffset(
        offset: pd.offset,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) {
          return current.hitTest(result, position: transformed);
        },
      );
      if (isHit) return true;
      child = pd.previousSibling;
    }
    return false;
  }
}

class _LiquidGlassSegmentTrigger extends StatefulWidget {
  const _LiquidGlassSegmentTrigger({
    required this.label,
    required this.selected,
    required this.focusRingColor,
    required this.onActivate,
    required this.child,
  });

  final String label;
  final bool selected;
  final Color focusRingColor;
  final VoidCallback onActivate;
  final Widget child;

  @override
  State<_LiquidGlassSegmentTrigger> createState() =>
      _LiquidGlassSegmentTriggerState();
}

class _LiquidGlassSegmentTriggerState
    extends State<_LiquidGlassSegmentTrigger> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final pillRadius = BorderRadius.circular(999);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: pillRadius,
          border: _focused
              ? Border.all(color: widget.focusRingColor, width: 1.5)
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: pillRadius,
          child: InkWell(
            borderRadius: pillRadius,
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            focusColor: widget.focusRingColor.withValues(alpha: 0.16),
            hoverColor: Colors.transparent,
            mouseCursor: SystemMouseCursors.click,
            onFocusChange: (focused) {
              if (_focused != focused) setState(() => _focused = focused);
            },
            onTap: widget.onActivate,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// 全平台统一光学画布背景层（零紫蓝霓虹光斑）：
/// - macOS 原生透明窗口下透出柔和窗口底色融合桌面；
/// - iOS / Android / Windows / Web 非透明窗口端呈现极克制的自然灰阶环境光梯度
///   （冷雾瓷白或深邃曜石石墨微渐变），为悬浮液态玻璃胶囊与磨砂降级提供真实光学层次；
/// - 激活时自动为子树覆写 `scaffoldBackgroundColor: Colors.transparent` 让所有页面共享纯净画布。
class LiquidGlassAmbientBackdrop extends StatelessWidget {
  const LiquidGlassAmbientBackdrop({
    super.key,
    required this.child,
    this.enabled,
    this.transparentForNativeWindow = false,
  });

  final Widget child;
  final bool? enabled;
  final bool transparentForNativeWindow;

  @override
  Widget build(BuildContext context) {
    final isActive = enabled ?? context.isLiquidGlassEnabled;
    if (!isActive) return child;

    final theme = Theme.of(context);
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final reducedEffects = glass.reducedEffects || !motion.isEnabled;

    if (highContrast) {
      return ColoredBox(
        color: glass.highContrastFill,
        child: child,
      );
    }

    final themedChild = Theme(
      data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
      child: child,
    );

    if (transparentForNativeWindow) {
      final Color bgColor = reducedEffects
          ? glass.backdropBase
          : glass.backdropBase.withValues(alpha: glass.isDark ? 0.84 : 0.82);
      return ColoredBox(color: bgColor, child: themedChild);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            glass.backdropTop,
            glass.backdropMid,
            glass.backdropBottom,
          ],
          stops: const <double>[0.0, 0.52, 1.0],
        ),
      ),
      child: themedChild,
    );
  }
}

/// 全平台统一液态玻璃无硬框胶囊筛选芯片（替代原生 Material ChoiceChip，120fps 零模糊开销）。
class LiquidGlassChoicePill extends StatelessWidget {
  const LiquidGlassChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final cl = context.clColors;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    final Color bg = selected
        ? (highContrast
            ? glass.primaryInk
            : glass.accent.withValues(alpha: glass.isDark ? 0.22 : 0.12))
        : (highContrast ? glass.highContrastFill : glass.fillTertiary);
    final Color fg = selected
        ? (highContrast ? glass.onPrimaryInk : glass.accent)
        : cl.textSecondary;

    return MotionPressable(
      pressedScale: 0.96,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: motion.isEnabled ? motion.fast : Duration.zero,
              curve: motion.enterCurve,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 5 : 6.5,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(glass.radiusPill),
                border: highContrast
                    ? Border.all(
                        color:
                            selected ? glass.primaryInk : glass.highContrastBorder,
                        width: 1.0,
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: compact ? 12.5 : 13.5, color: fg),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 12 : 12.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                        fontFeatures: CourseLensTheme.tabularFeatures,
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
