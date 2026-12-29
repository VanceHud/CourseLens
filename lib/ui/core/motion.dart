import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'theme.dart';

/// 应用内界面动效档位偏好：
/// - [standard]：标准（110–200ms 利落 shadcn/Linear 风，含微位移、滑动指示器与按压反馈）；
/// - [reduced]：精简（仅保留轻淡入淡出，禁用位移、缩放与数字滚动）；
/// - [off]：关闭（全部零时长直切，零额外动画节点开销）。
enum MotionPreference {
  standard,
  reduced,
  off;

  static MotionPreference fromStorageKey(String? raw) {
    return switch (raw?.trim()) {
      'reduced' => MotionPreference.reduced,
      'off' => MotionPreference.off,
      _ => MotionPreference.standard,
    };
  }
}

/// 经操作系统无障碍设置（`MediaQuery.disableAnimationsOf`）解析后的运行时动效规格。
@immutable
class CourseLensMotionSpec {
  const CourseLensMotionSpec._({
    required this.preference,
    required this.effectivePreference,
    required this.fast,
    required this.normal,
    required this.medium,
  });

  factory CourseLensMotionSpec.resolve({
    required MotionPreference preference,
    required bool systemDisableAnimations,
  }) {
    final effective = systemDisableAnimations ||
            preference == MotionPreference.off
        ? MotionPreference.off
        : preference;
    return switch (effective) {
      MotionPreference.standard => CourseLensMotionSpec._(
          preference: preference,
          effectivePreference: effective,
          fast: const Duration(milliseconds: 110),
          normal: const Duration(milliseconds: 160),
          medium: const Duration(milliseconds: 200),
        ),
      MotionPreference.reduced => CourseLensMotionSpec._(
          preference: preference,
          effectivePreference: effective,
          fast: const Duration(milliseconds: 80),
          normal: const Duration(milliseconds: 110),
          medium: const Duration(milliseconds: 130),
        ),
      MotionPreference.off => CourseLensMotionSpec._(
          preference: preference,
          effectivePreference: effective,
          fast: Duration.zero,
          normal: Duration.zero,
          medium: Duration.zero,
        ),
    };
  }

  /// 用户在设置页选定的原始偏好。
  final MotionPreference preference;

  /// 结合系统「减弱动态效果」后的实际生效档位。
  final MotionPreference effectivePreference;

  /// 微交互时长（胶囊高亮、按压反馈、图标轻切换）。
  final Duration fast;

  /// 常规过渡时长（Tab 切换、子视图淡入、滑动分段指示器、旋转箭头）。
  final Duration normal;

  /// 中等过渡时长（翻周、折叠展开、指标数值与分布条过渡）。
  final Duration medium;

  bool get isEnabled => effectivePreference != MotionPreference.off;

  /// 仅标准模式允许位移、缩放与数值滚动；精简/关闭模式退化为纯淡入或直切。
  bool get allowsTransform => effectivePreference == MotionPreference.standard;

  Curve get enterCurve => Curves.easeOutCubic;
  Curve get moveCurve => Curves.easeInOutCubic;
  Curve get fadeCurve => Curves.easeOut;

  AnimationStyle get sheetAnimationStyle => switch (effectivePreference) {
        MotionPreference.standard => const AnimationStyle(
            duration: Duration(milliseconds: 220),
            reverseDuration: Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        MotionPreference.reduced => const AnimationStyle(
            duration: Duration(milliseconds: 120),
            reverseDuration: Duration(milliseconds: 100),
            curve: Curves.easeOut,
            reverseCurve: Curves.easeIn,
          ),
        MotionPreference.off => AnimationStyle.noAnimation,
      };

  @override
  bool operator ==(Object other) {
    return other is CourseLensMotionSpec &&
        other.preference == preference &&
        other.effectivePreference == effectivePreference &&
        other.fast == fast &&
        other.normal == normal &&
        other.medium == medium;
  }

  @override
  int get hashCode =>
      Object.hash(preference, effectivePreference, fast, normal, medium);
}

/// 独立于 [ThemeData] 的轻量动效上下文（修改动效偏好不会触发整树主题色插值重绘）。
class CourseLensMotionScope extends InheritedWidget {
  const CourseLensMotionScope({
    super.key,
    required this.preference,
    required super.child,
  });

  final MotionPreference preference;

  static MotionPreference? maybePreferenceOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<CourseLensMotionScope>()
        ?.preference;
  }

  @override
  bool updateShouldNotify(CourseLensMotionScope oldWidget) {
    return preference != oldWidget.preference;
  }
}

/// 统一读取当前生效的 [CourseLensMotionSpec]（缺失 Scope 时自动安全回退为标准模式）。
abstract final class CourseLensMotion {
  static CourseLensMotionSpec of(BuildContext context) {
    final pref = CourseLensMotionScope.maybePreferenceOf(context) ??
        MotionPreference.standard;
    final systemDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return CourseLensMotionSpec.resolve(
      preference: pref,
      systemDisableAnimations: systemDisable,
    );
  }
}

/// 保留 [IndexedStack] 状态的高性能 Tab 切换容器：
/// - 不销毁非当前页，保留滚动位置与表单草稿；
/// - 仅在 [index] 变化时对目标页执行单次 160ms GPU 合成层微淡入与微升位移；
/// - 使用 [RepaintBoundary] 隔离页面重绘，空闲状态 0 Ticker 消耗。
class MotionTabStack extends StatefulWidget {
  const MotionTabStack({
    super.key,
    required this.index,
    required this.children,
    this.enableOpacityTransition = true,
    this.enableSlideTransition = true,
  });

  final int index;
  final List<Widget> children;

  /// 是否在切页时叠加不透明度过渡。
  ///
  /// Apple Liquid Glass 外壳内含透明画布与多处 `BackdropFilter` 液态玻璃控件，
  /// `FadeTransition` 在 `opacity < 1.0` 时会引入隔离型 `OpacityLayer`（`saveLayer`），
  /// 阻断底层画布采样并在过渡结束瞬间产生明显闪白/闪烁；因此液态玻璃壳应关闭该项。
  final bool enableOpacityTransition;

  /// 是否在切页时叠加整体微位移过渡。
  final bool enableSlideTransition;

  @override
  State<MotionTabStack> createState() => _MotionTabStackState();
}

class _MotionTabStackState extends State<MotionTabStack>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _opacity;
  Animation<Offset>? _offset;

  AnimationController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final ctrl = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 160),
    );
    _controller = ctrl;
    _opacity = Tween<double>(begin: 0.86, end: 1.0).animate(
      CurvedAnimation(parent: ctrl, curve: Curves.easeOut),
    );
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.012),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: ctrl, curve: Curves.easeOutCubic),
    );
    return ctrl;
  }

  @override
  void didUpdateWidget(covariant MotionTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = CourseLensMotion.of(context);
    final animateOpacity = motion.isEnabled && widget.enableOpacityTransition;
    final animateSlide = motion.allowsTransform && widget.enableSlideTransition;
    if (oldWidget.index != widget.index) {
      if (!animateOpacity && !animateSlide) {
        _controller?.value = 1.0;
      } else {
        final ctrl = _ensureController();
        ctrl.duration = motion.normal;
        ctrl.forward(from: 0.0);
      }
    } else if (!animateOpacity && !animateSlide) {
      _controller?.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    _opacity = null;
    _offset = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    final animateSlide = motion.allowsTransform && widget.enableSlideTransition;
    final animateOpacity = motion.isEnabled && widget.enableOpacityTransition;
    if (animateSlide || animateOpacity) {
      _ensureController();
    }
    return SlideTransition(
      position: animateSlide
          ? _offset!
          : const AlwaysStoppedAnimation<Offset>(Offset.zero),
      child: FadeTransition(
        opacity: animateOpacity
            ? _opacity!
            : const AlwaysStoppedAnimation<double>(1.0),
        child: RepaintBoundary(
          child: IndexedStack(
            index: widget.index,
            children: widget.children,
          ),
        ),
      ),
    );
  }
}

/// 子视图、周次与日程联动切换器：
/// - 顶对齐布局（[Alignment.topCenter]），避免不等高子视图切换时上下跳动；
/// - 支持水平方向提示（[direction]: `-1` 左入 / `0` 无位移 / `+1` 右入）；
/// - 离场子树包裹 [IgnorePointer] 防止过渡期间误触；`off` 模式直接短路返回 [child]。
class MotionContentSwitcher extends StatelessWidget {
  const MotionContentSwitcher({
    super.key,
    required this.child,
    this.direction = 0,
    this.slideFraction = 0.028,
    this.useMediumDuration = false,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final int direction;
  final double slideFraction;
  final bool useMediumDuration;
  final AlignmentGeometry alignment;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    if (!motion.isEnabled) {
      return child;
    }
    final duration = useMediumDuration ? motion.medium : motion.normal;
    final reverseDuration = Duration(
      milliseconds: (duration.inMilliseconds * 0.65).round(),
    );
    final dirSign = direction.sign.toDouble();

    Widget switcher = AnimatedSwitcher(
      duration: duration,
      reverseDuration: reverseDuration,
      switchInCurve: motion.enterCurve,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: alignment,
          clipBehavior: clipBehavior,
          children: <Widget>[
            for (final prev in previousChildren) IgnorePointer(child: prev),
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (widget, animation) {
        final isIncoming = widget.key == child.key;
        Widget result = FadeTransition(
          opacity: animation,
          child: widget,
        );
        if (motion.allowsTransform && dirSign != 0) {
          final dx = isIncoming ? dirSign * slideFraction : -dirSign * slideFraction * 0.5;
          result = SlideTransition(
            position: Tween<Offset>(
              begin: Offset(dx, 0),
              end: Offset.zero,
            ).animate(animation),
            child: result,
          );
        }
        return result;
      },
      child: child,
    );

    if (clipBehavior != Clip.none) {
      switcher = ClipRect(clipBehavior: clipBehavior, child: switcher);
    }
    return switcher;
  }
}

/// 统一折叠展开容器（替代裸 `AnimatedSize`，组合尺寸平滑展开 + 轻淡入并尊重动效偏好）。
class MotionExpandable extends StatelessWidget {
  const MotionExpandable({
    super.key,
    required this.expanded,
    required this.child,
    this.alignment = Alignment.topCenter,
    this.useFastDuration = false,
  });

  final bool expanded;
  final Widget child;
  final AlignmentGeometry alignment;
  final bool useFastDuration;

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    if (!motion.isEnabled) {
      return expanded ? child : const SizedBox.shrink();
    }
    final duration = useFastDuration ? motion.fast : motion.normal;
    return ClipRect(
      child: AnimatedSize(
        duration: duration,
        reverseDuration: duration,
        curve: motion.enterCurve,
        alignment: alignment,
        child: expanded ? child : const SizedBox.shrink(),
      ),
    );
  }
}

/// 零手势冲突轻按压触感反馈（基于原始 [Listener] 监听指针，绝不抢占 `InkWell` 或 `ListView` 滚动）。
/// 仅在标准动效模式下生效，精简/关闭模式零额外节点开销。
class MotionPressable extends StatefulWidget {
  const MotionPressable({
    super.key,
    required this.child,
    this.pressedScale = 0.975,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<MotionPressable> createState() => _MotionPressableState();
}

class _MotionPressableState extends State<MotionPressable> {
  bool _pressed = false;
  Offset? _downPosition;

  void _setPressed(bool next) {
    if (_pressed == next || !mounted) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    if (!widget.enabled || !motion.allowsTransform) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _downPosition = event.position;
        _setPressed(true);
      },
      onPointerMove: (event) {
        if (!_pressed || _downPosition == null) return;
        if ((event.position - _downPosition!).distanceSquared > 64) {
          _setPressed(false);
        }
      },
      onPointerUp: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      onPointerCancel: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: motion.fast,
        curve: motion.enterCurve,
        child: widget.child,
      ),
    );
  }
}

/// 确定值进度条平滑过渡（基于 [TweenAnimationBuilder]，不改动不确定态加载条）。
class MotionProgressBar extends StatelessWidget {
  const MotionProgressBar({
    super.key,
    required this.value,
    required this.color,
    required this.backgroundColor,
    this.minHeight = 4,
    this.borderRadius = 999,
  });

  final double value;
  final Color color;
  final Color backgroundColor;
  final double minHeight;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    final motion = CourseLensMotion.of(context);
    if (!motion.isEnabled) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: LinearProgressIndicator(
          value: clamped,
          minHeight: minHeight,
          backgroundColor: backgroundColor,
          color: color,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: clamped),
        duration: motion.medium,
        curve: motion.enterCurve,
        builder: (context, animatedValue, _) {
          return LinearProgressIndicator(
            value: animatedValue,
            minHeight: minHeight,
            backgroundColor: backgroundColor,
            color: color,
          );
        },
      ),
    );
  }
}

/// 数据指标数值平滑插值文本（首屏直接渲染终值，仅在筛选切换导致数值变更时触发 200ms 缓出过渡）。
class MotionNumberText extends StatelessWidget {
  const MotionNumberText({
    super.key,
    required this.text,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  static int _decimalPlacesOf(String raw) {
    final dot = raw.indexOf('.');
    if (dot < 0) return 0;
    return raw.length - dot - 1;
  }

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    final trimmed = text.trim();
    final parsed = double.tryParse(trimmed);
    final effectiveStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: CourseLensTheme.tabularFeatures,
    );

    if (parsed == null || !parsed.isFinite || !motion.allowsTransform) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        style: effectiveStyle,
      );
    }

    final decimals = _decimalPlacesOf(trimmed).clamp(0, 4);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: parsed),
      duration: motion.medium,
      curve: motion.enterCurve,
      builder: (context, value, _) {
        final formatted = value.toStringAsFixed(decimals);
        return Text(
          formatted,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          style: effectiveStyle,
        );
      },
    );
  }
}

/// 分段占比条数据项。
@immutable
class SegmentedBarItem {
  const SegmentedBarItem({
    required this.weight,
    required this.color,
  });

  final double weight;
  final Color color;
}

/// 单次 Canvas 绘制的高性能分段占比条：
/// - 相比 `Row + Expanded` 布局插值，每帧 0 次 Flex 重排、0 次子 Widget 重建；
/// - 切换学期或筛选条件时，所有分段比例平滑过渡；空闲状态 0 Ticker 消耗。
class AnimatedSegmentedBar extends StatefulWidget {
  const AnimatedSegmentedBar({
    super.key,
    required this.segments,
    this.height = 5,
    this.gap = 2,
    this.radius = 999,
  });

  final List<SegmentedBarItem> segments;
  final double height;
  final double gap;
  final double radius;

  @override
  State<AnimatedSegmentedBar> createState() => _AnimatedSegmentedBarState();
}

class _AnimatedSegmentedBarState extends State<AnimatedSegmentedBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
    duration: const Duration(milliseconds: 200),
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  late List<double> _fromRatios = _normalize(widget.segments);
  late List<double> _toRatios = _fromRatios;

  static List<double> _normalize(List<SegmentedBarItem> items) {
    final total = items.fold<double>(
      0,
      (sum, item) => sum + (item.weight > 0 ? item.weight : 0),
    );
    if (total <= 0) {
      return List<double>.filled(items.length, 0);
    }
    return items
        .map((item) => item.weight > 0 ? item.weight / total : 0.0)
        .toList(growable: false);
  }

  List<double> _currentRatios() {
    final t = _curved.value;
    final len = _toRatios.length;
    return List<double>.generate(len, (i) {
      final a = i < _fromRatios.length ? _fromRatios[i] : 0.0;
      final b = _toRatios[i];
      return a + (b - a) * t;
    }, growable: false);
  }

  @override
  void didUpdateWidget(covariant AnimatedSegmentedBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextRatios = _normalize(widget.segments);
    var changed = nextRatios.length != _toRatios.length;
    if (!changed) {
      for (var i = 0; i < nextRatios.length; i++) {
        if ((nextRatios[i] - _toRatios[i]).abs() > 0.0005) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;

    final motion = CourseLensMotion.of(context);
    if (!motion.isEnabled) {
      _fromRatios = nextRatios;
      _toRatios = nextRatios;
      _controller.value = 1.0;
      return;
    }

    _fromRatios = _currentRatios();
    _toRatios = nextRatios;
    _controller.duration = motion.medium;
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.segments.map((e) => e.color).toList(growable: false);
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, _) {
            return CustomPaint(
              painter: _SegmentedBarPainter(
                ratios: _currentRatios(),
                colors: colors,
                gap: widget.gap,
                radius: widget.radius,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SegmentedBarPainter extends CustomPainter {
  const _SegmentedBarPainter({
    required this.ratios,
    required this.colors,
    required this.gap,
    required this.radius,
  });

  final List<double> ratios;
  final List<Color> colors;
  final double gap;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || ratios.isEmpty) return;

    final visibleIndices = <int>[];
    for (var i = 0; i < ratios.length && i < colors.length; i++) {
      if (ratios[i] > 0.0005) {
        visibleIndices.add(i);
      }
    }
    if (visibleIndices.isEmpty) return;

    final totalGap = gap * math.max(0, visibleIndices.length - 1);
    final availableWidth = math.max(0.0, size.width - totalGap);
    final totalRatio = visibleIndices.fold<double>(0, (s, i) => s + ratios[i]);
    if (totalRatio <= 0 || availableWidth <= 0) return;

    final r = Radius.circular(math.min(radius, size.height / 2));
    final paint = Paint()..style = PaintingStyle.fill;

    var x = 0.0;
    for (var idx = 0; idx < visibleIndices.length; idx++) {
      final segIndex = visibleIndices[idx];
      final w = idx == visibleIndices.length - 1
          ? math.max(0.0, size.width - x)
          : availableWidth * (ratios[segIndex] / totalRatio);
      if (w > 0.5) {
        paint.color = colors[segIndex];
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, w, size.height), r),
          paint,
        );
      }
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentedBarPainter oldDelegate) {
    if (oldDelegate.gap != gap ||
        oldDelegate.radius != radius ||
        oldDelegate.ratios.length != ratios.length ||
        oldDelegate.colors.length != colors.length) {
      return true;
    }
    for (var i = 0; i < ratios.length; i++) {
      if (oldDelegate.ratios[i] != ratios[i] ||
          oldDelegate.colors[i] != colors[i]) {
        return true;
      }
    }
    return false;
  }
}

/// 刷新图标按钮：点击时执行单次有限 360° 缓出旋转反馈（绝不无限循环，避免后台耗电与阻塞测试收敛）。
class MotionRefreshButton extends StatefulWidget {
  const MotionRefreshButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 17,
    this.color,
    this.constraints,
    this.padding,
    this.shrinkWrap = false,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final double iconSize;
  final Color? color;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final bool shrinkWrap;

  @override
  State<MotionRefreshButton> createState() => _MotionRefreshButtonState();
}

class _MotionRefreshButtonState extends State<MotionRefreshButton> {
  double _turns = 0;

  void _handleTap() {
    final cb = widget.onPressed;
    if (cb == null) return;
    if (CourseLensMotion.of(context).allowsTransform) {
      setState(() => _turns += 1.0);
    }
    cb();
  }

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    return IconButton(
      tooltip: widget.tooltip,
      style: widget.shrinkWrap
          ? IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      visualDensity: VisualDensity.compact,
      constraints: widget.constraints,
      padding: widget.padding,
      onPressed: widget.onPressed == null ? null : _handleTap,
      icon: AnimatedRotation(
        turns: _turns,
        duration: motion.allowsTransform
            ? const Duration(milliseconds: 320)
            : Duration.zero,
        curve: motion.enterCurve,
        child: Icon(
          LucideIcons.refreshCw,
          size: widget.iconSize,
          color: widget.color ?? context.clColors.textSecondary,
        ),
      ),
    );
  }
}

/// shadcn/ui 风格弹窗入口（150ms 淡入 + `0.96 → 1.0` 轻缩放；自动遵循系统与用户动效设置）。
Future<T?> showShadDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
}) {
  final motion = CourseLensMotion.of(context);
  final effectiveBarrierLabel = barrierLabel ??
      MaterialLocalizations.of(context).modalBarrierDismissLabel;
  final barrierColor = Theme.of(context).colorScheme.scrim;

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: effectiveBarrierLabel,
    barrierColor: barrierColor,
    transitionDuration: motion.normal,
    pageBuilder: (dialogContext, _, _) => builder(dialogContext),
    transitionBuilder: (dialogContext, animation, _, child) {
      if (!motion.isEnabled) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: motion.enterCurve,
        reverseCurve: Curves.easeIn,
      );
      Widget result = FadeTransition(opacity: curved, child: child);
      if (motion.allowsTransform) {
        result = ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: result,
        );
      }
      return result;
    },
  );
}
