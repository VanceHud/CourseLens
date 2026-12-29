import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/motion.dart';
import '../core/theme.dart';
import 'liquid_glass_surface.dart';
import 'liquid_glass_theme.dart';

/// Apple 顶栏胶囊统一尺寸规范：
/// - 移动端窄屏采用 40pt 胶囊（匹配 iOS 26 顶栏触控比例与原生 UITabBar 视觉均衡）；
/// - 桌面宽屏保持 36pt 紧致 macOS Tahoe Toolbar 基线。
abstract final class AppleToolbarMetrics {
  static const double desktopPillHeight = 36.0;
  static const double mobilePillHeight = 40.0;

  static double pillHeight({required bool isNarrow}) =>
      isNarrow ? mobilePillHeight : desktopPillHeight;

  static double actionItemSize({required bool isNarrow}) =>
      isNarrow ? 36.0 : 32.0;

  static double dividerHeight({required bool isNarrow}) =>
      isNarrow ? 18.0 : 16.0;
}

class _AppleToolbarClusterScope extends InheritedWidget {
  const _AppleToolbarClusterScope({
    required this.clusterHeight,
    required super.child,
  });

  final double clusterHeight;

  static double? maybeClusterHeightOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_AppleToolbarClusterScope>()
        ?.clusterHeight;
  }

  static double actionMinSizeOf(BuildContext context) {
    final h = maybeClusterHeightOf(context);
    if (h != null && h >= 40.0) return 36.0;
    return 32.0;
  }

  static double dividerHeightOf(BuildContext context) {
    final h = maybeClusterHeightOf(context);
    if (h != null && h >= 40.0) return 18.0;
    return 16.0;
  }

  @override
  bool updateShouldNotify(_AppleToolbarClusterScope oldWidget) =>
      oldWidget.clusterHeight != clusterHeight;
}

/// Apple iOS 26 / macOS Tahoe 统一页面顶栏原语：
/// - **iOS 窄屏**：默认展示简洁大标题（26-28pt Bold）+ 可选副标题 + 独立悬浮液态玻璃操作胶囊；
///   当 [isScrolled] 为 `true` 时平滑过渡为紧致内联顶栏，绝不再用外层玻璃套娃包裹内部玻璃胶囊，
///   消除双层玻璃发浑、水平内缩跳动与 PlatformView 反复重建闪烁；
/// - **macOS 宽屏**：统一单行 macOS Tahoe Toolbar（左标题、中可选居中控件、右操作组），
///   与左侧悬浮 `NSGlassEffectView` 侧边栏保持同一视觉基线。
class ApplePageHeader extends StatelessWidget {
  const ApplePageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.center,
    this.trailing,
    this.isScrolled = false,
    this.isWide = false,
    this.showScrolledHairline = false,
    this.horizontalPadding = 16.0,
    this.topPadding,
    this.bottomPadding,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? center;
  final Widget? trailing;
  final bool isScrolled;
  final bool isWide;
  final bool showScrolledHairline;
  final double horizontalPadding;
  final double? topPadding;
  final double? bottomPadding;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);

    if (isWide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          topPadding ?? 10.0,
          horizontalPadding,
          bottomPadding ?? 10.0,
        ),
        child: AppleWideToolbarRow(
          height: 40,
          leading: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.45,
                  height: 1.12,
                  color: cl.textPrimary,
                ),
              ),
              if (subtitle != null &&
                  subtitle!.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 1),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: cl.textSecondary,
                    fontFeatures: CourseLensTheme.tabularFeatures,
                  ),
                ),
              ],
            ],
          ),
          center: center,
          trailing: trailing,
        ),
      );
    }

    final hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final headerRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (leading != null) ...<Widget>[
          leading!,
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedDefaultTextStyle(
                duration: motion.isEnabled ? motion.fast : Duration.zero,
                curve: motion.enterCurve,
                style: TextStyle(
                  fontSize: isScrolled ? 18 : 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: isScrolled ? -0.35 : -0.6,
                  height: 1.14,
                  color: cl.textPrimary,
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasSubtitle)
                ClipRect(
                  child: AnimatedAlign(
                    duration: motion.isEnabled ? motion.fast : Duration.zero,
                    curve: motion.enterCurve,
                    alignment: Alignment.topLeft,
                    heightFactor: isScrolled ? 0.0 : 1.0,
                    child: AnimatedOpacity(
                      duration: motion.isEnabled ? motion.fast : Duration.zero,
                      curve: motion.fadeCurve,
                      opacity: isScrolled ? 0.0 : 1.0,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: cl.textSecondary,
                            fontFeatures: CourseLensTheme.tabularFeatures,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: 10),
          trailing!,
        ],
      ],
    );

    return AnimatedContainer(
      duration: motion.isEnabled ? motion.fast : Duration.zero,
      curve: motion.enterCurve,
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        topPadding ?? (isScrolled ? 6.0 : 8.0),
        horizontalPadding,
        bottomPadding ?? (isScrolled ? 8.0 : 8.0),
      ),
      decoration: showScrolledHairline
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isScrolled
                      ? glass.separator.withValues(alpha: 0.7)
                      : Colors.transparent,
                  width: 0.5,
                ),
              ),
            )
          : null,
      child: headerRow,
    );
  }
}

enum _AppleWideToolbarSlot { leading, center, trailing }

/// macOS 26 Tahoe 统一三区顶栏容器（左标题/周次、中可选居中分段、右贴边操作组）：
/// - `trailing` 始终以自然宽度贴紧右边缘；
/// - `center` 在左右空间充足时保持数学绝对居中，仅在任一侧较宽时平滑微调；
/// - `leading` 获得左侧全部剩余可用宽度，避免 `Flexible + Spacer` 竞争导致过早截断。
class AppleWideToolbarRow extends StatelessWidget {
  const AppleWideToolbarRow({
    super.key,
    this.leading,
    this.center,
    this.trailing,
    this.height = 40.0,
    this.spacing = 12.0,
  });

  final Widget? leading;
  final Widget? center;
  final Widget? trailing;
  final double height;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomMultiChildLayout(
        delegate: _AppleWideToolbarLayoutDelegate(spacing: spacing),
        children: <Widget>[
          if (leading != null)
            LayoutId(id: _AppleWideToolbarSlot.leading, child: leading!),
          if (center != null)
            LayoutId(id: _AppleWideToolbarSlot.center, child: center!),
          if (trailing != null)
            LayoutId(id: _AppleWideToolbarSlot.trailing, child: trailing!),
        ],
      ),
    );
  }
}

class _AppleWideToolbarLayoutDelegate extends MultiChildLayoutDelegate {
  _AppleWideToolbarLayoutDelegate({this.spacing = 12.0});

  final double spacing;

  @override
  void performLayout(Size size) {
    final hasLeading = hasChild(_AppleWideToolbarSlot.leading);
    final hasCenter = hasChild(_AppleWideToolbarSlot.center);
    final hasTrailing = hasChild(_AppleWideToolbarSlot.trailing);

    var trailingSize = Size.zero;
    if (hasTrailing) {
      trailingSize = layoutChild(
        _AppleWideToolbarSlot.trailing,
        BoxConstraints.loose(size),
      );
    }

    final trailingX = (size.width - trailingSize.width).clamp(0.0, size.width);
    if (hasTrailing) {
      positionChild(
        _AppleWideToolbarSlot.trailing,
        Offset(trailingX, (size.height - trailingSize.height) / 2),
      );
    }

    if (!hasCenter) {
      if (hasLeading) {
        final maxLeadingWidth = (trailingX - (hasTrailing ? spacing : 0.0))
            .clamp(0.0, size.width);
        final leadingSize = layoutChild(
          _AppleWideToolbarSlot.leading,
          BoxConstraints.loose(Size(maxLeadingWidth, size.height)),
        );
        positionChild(
          _AppleWideToolbarSlot.leading,
          Offset(0.0, (size.height - leadingSize.height) / 2),
        );
      }
      return;
    }

    final centerMaxWidth = (trailingX - (hasTrailing ? spacing : 0.0))
        .clamp(0.0, size.width);
    final centerSize = layoutChild(
      _AppleWideToolbarSlot.center,
      BoxConstraints.loose(Size(centerMaxWidth, size.height)),
    );

    final maxCenterX = (trailingX -
            (hasTrailing ? spacing : 0.0) -
            centerSize.width)
        .clamp(0.0, size.width);

    if (!hasLeading) {
      final centerX = ((size.width - centerSize.width) / 2)
          .clamp(0.0, maxCenterX);
      positionChild(
        _AppleWideToolbarSlot.center,
        Offset(centerX, (size.height - centerSize.height) / 2),
      );
      return;
    }

    final maxLeadingWidth = (maxCenterX - spacing).clamp(0.0, size.width);
    final leadingSize = layoutChild(
      _AppleWideToolbarSlot.leading,
      BoxConstraints.loose(Size(maxLeadingWidth, size.height)),
    );

    final minCenterX = (leadingSize.width + spacing).clamp(0.0, maxCenterX);
    final idealCenterX = (size.width - centerSize.width) / 2;
    final centerX = idealCenterX.clamp(minCenterX, maxCenterX);

    positionChild(
      _AppleWideToolbarSlot.leading,
      Offset(0.0, (size.height - leadingSize.height) / 2),
    );
    positionChild(
      _AppleWideToolbarSlot.center,
      Offset(centerX, (size.height - centerSize.height) / 2),
    );
  }

  @override
  bool shouldRelayout(covariant _AppleWideToolbarLayoutDelegate oldDelegate) {
    return oldDelegate.spacing != spacing;
  }
}

/// 顶栏玻璃胶囊内的 0.5pt 竖向微分隔线，用于区分不同功能组（如学期切换与图标操作）。
class AppleToolbarDivider extends StatelessWidget {
  const AppleToolbarDivider({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final resolvedHeight =
        height ?? _AppleToolbarClusterScope.dividerHeightOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Container(
        width: 0.5,
        height: resolvedHeight,
        color: glass.separator.withValues(alpha: 0.5),
      ),
    );
  }
}

/// 顶栏统一液态玻璃状态胶囊（供「抢课」「设置」等页面右上角状态显示，与工具栏操作胶囊视觉完全一致）。
class AppleToolbarStatusPill extends StatelessWidget {
  const AppleToolbarStatusPill({
    super.key,
    required this.label,
    required this.dotColor,
    this.icon,
    this.height = 36.0,
    this.compact = false,
  });

  final String label;
  final Color dotColor;
  final IconData? icon;
  final double height;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    return LiquidGlassPill(
      variant: LiquidGlassVariant.regular,
      allowNativeGlass: true,
      height: height,
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13.5, color: dotColor),
            SizedBox(width: compact ? 5 : 6),
          ] else ...<Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            SizedBox(width: compact ? 6 : 7),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
              color: cl.textPrimary,
              fontFeatures: CourseLensTheme.tabularFeatures,
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS 26 / macOS Tahoe 合并式液态玻璃工具栏胶囊：
/// 遵循 Apple HIG「相邻工具栏操作共享同一块液态玻璃胶囊」规范，避免满屏零散圆圈；
/// 外层容器固定不缩放（由内部每个 [AppleToolbarActionItem] 独立呈现按压微弹），
/// 防止点击单项或 Pull-Down 菜单时整条原生 `UIGlassEffect` 胶囊抖动。
class AppleToolbarGlassCluster extends StatelessWidget {
  const AppleToolbarGlassCluster({
    super.key,
    required this.children,
    this.height = 36.0,
    this.padding,
    this.enableBlur = true,
  });

  final List<Widget> children;
  final double height;
  final EdgeInsetsGeometry? padding;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final effectivePadding =
        padding ?? EdgeInsets.symmetric(horizontal: height >= 40.0 ? 3.5 : 3.0);
    return LiquidGlassPill(
      variant: LiquidGlassVariant.regular,
      height: height,
      padding: effectivePadding,
      allowNativeGlass: enableBlur,
      interactive: false,
      elevationShadow: enableBlur,
      enableBlur: enableBlur,
      enableShader: enableBlur,
      child: _AppleToolbarClusterScope(
        clusterHeight: height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: children,
        ),
      ),
    );
  }
}

/// 放置于 [AppleToolbarGlassCluster] 内的紧凑图标/图文操作项（带悬停、轻缩放与 iOS 触感）。
class AppleToolbarActionItem extends StatefulWidget {
  const AppleToolbarActionItem({
    super.key,
    required this.onPressed,
    this.icon,
    this.label,
    this.child,
    this.tooltip,
    this.accent = false,
    this.minSize,
  }) : assert(
          icon != null || label != null || child != null,
          'AppleToolbarActionItem requires icon, label, or child',
        );

  final VoidCallback? onPressed;
  final IconData? icon;
  final String? label;
  final Widget? child;
  final String? tooltip;
  final bool accent;
  final double? minSize;

  @override
  State<AppleToolbarActionItem> createState() => _AppleToolbarActionItemState();
}

class _AppleToolbarActionItemState extends State<AppleToolbarActionItem> {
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

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final enabled = widget.onPressed != null;
    final fg = widget.accent ? glass.accent : cl.textPrimary;
    final resolvedMinSize =
        widget.minSize ?? _AppleToolbarClusterScope.actionMinSizeOf(context);
    final iconSize = resolvedMinSize >= 36.0 ? 17.0 : 16.0;

    final Widget inner = widget.child ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (widget.icon != null)
              Icon(
                widget.icon,
                size: iconSize,
                color: fg,
              ),
            if (widget.icon != null && widget.label != null)
              const SizedBox(width: 4),
            if (widget.label != null)
              Text(
                widget.label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.15,
                  color: fg,
                  fontFeatures: CourseLensTheme.tabularFeatures,
                ),
              ),
          ],
        );

    final isIconOnly = widget.label == null && widget.child == null;

    Widget item = Opacity(
      opacity: enabled ? 1.0 : 0.36,
      child: MotionPressable(
        pressedScale: 0.88,
        enabled: enabled,
        child: Container(
          constraints: BoxConstraints(
            minWidth: resolvedMinSize,
            minHeight: resolvedMinSize,
          ),
          padding: isIconOnly
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hovered
                ? (glass.isDark ? Colors.white : Colors.black)
                    .withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: inner,
        ),
      ),
    );

    item = Semantics(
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
          child: item,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      item = Tooltip(message: widget.tooltip!, child: item);
    }
    return item;
  }
}

/// iOS 26 顶/底部滚动边缘渐进羽化层（位于悬浮顶栏或底栏背后，令通栏滚动内容自然融出屏幕边缘）。
class AppleScrollEdgeFade extends StatelessWidget {
  const AppleScrollEdgeFade({
    super.key,
    required this.height,
    this.isTop = false,
  });

  final double height;
  final bool isTop;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast) return const SizedBox.shrink();

    final base = glass.backdropBase;
    final colors = isTop
        ? <Color>[
            base.withValues(alpha: glass.isDark ? 0.96 : 0.94),
            base.withValues(alpha: glass.isDark ? 0.72 : 0.64),
            base.withValues(alpha: 0.0),
          ]
        : <Color>[
            base.withValues(alpha: 0.0),
            base.withValues(alpha: glass.isDark ? 0.52 : 0.42),
            base.withValues(alpha: glass.isDark ? 0.88 : 0.82),
          ];
    final stops = isTop
        ? const <double>[0.0, 0.62, 1.0]
        : const <double>[0.0, 0.55, 1.0];

    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
              stops: stops,
            ),
          ),
        ),
      ),
    );
  }
}

/// 移动端顶部滚动边缘渐进羽化容器（位于 [ApplePageHeader] / 课表顶栏下方）：
/// - 当内容向下滚动（[isScrolled] 为 `true`）时在列表顶部淡入 18pt 柔和羽化渐变，
///   消除卡片滚过顶栏边缘时的生硬硬切线；
/// - 保持独立滚动视口起点不变，确保 `TextField` 聚焦滚动与 `Scrollable.ensureVisible`
///   绝不会被顶部悬浮玻璃胶囊遮挡。
class AppleScrollEdgeContainer extends StatelessWidget {
  const AppleScrollEdgeContainer({
    super.key,
    required this.isScrolled,
    required this.child,
    this.fadeHeight = 18.0,
  });

  final bool isScrolled;
  final Widget child;
  final double fadeHeight;

  @override
  Widget build(BuildContext context) {
    final motion = CourseLensMotion.of(context);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: isScrolled ? 1.0 : 0.0,
              duration: motion.isEnabled ? motion.fast : Duration.zero,
              curve: motion.fadeCurve,
              child: AppleScrollEdgeFade(
                height: fadeHeight,
                isTop: true,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
