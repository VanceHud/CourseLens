import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';

/// 设置页分区容器：统一节眉（可选右侧操作）+ 卡片本体 + 卡片下方轻柔注脚。
///
/// 消除卡片内外双重标题噪音，在 Apple Liquid Glass 与 shadcn/ui Zinc 两种视觉体系下
/// 自动适配分隔线内缩与留白节奏。
class SettingsSectionBlock extends StatelessWidget {
  const SettingsSectionBlock({
    super.key,
    this.anchorKey,
    this.title,
    this.trailing,
    this.footnote,
    this.child,
    this.children,
    this.padding,
    this.dividerIndent,
    this.elevated = false,
  }) : assert(
          child != null || children != null,
          'SettingsSectionBlock requires either child or children',
        );

  final Key? anchorKey;
  final String? title;
  final Widget? trailing;
  final String? footnote;
  final Widget? child;
  final List<Widget>? children;
  final EdgeInsetsGeometry? padding;
  final double? dividerIndent;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final isGlass = context.isLiquidGlassEnabled;
    final shad = context.shad;
    final effectiveIndent =
        dividerIndent ?? (children != null ? (isGlass ? 56.0 : 0.0) : 0.0);

    return KeyedSubtree(
      key: anchorKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null || trailing != null)
            SectionGroupLabel(
              label: title ?? '',
              trailing: trailing,
            ),
          PaperGroup(
            padding: padding,
            dividerIndent: effectiveIndent,
            elevated: elevated,
            children: children,
            child: child,
          ),
          if (footnote != null && footnote!.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                isGlass ? 14 : 4,
                7,
                isGlass ? 14 : 4,
                0,
              ),
              child: Text(
                footnote!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: shad.mutedForeground,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 设置行统一前缀图标徽章：
/// 采用克制的单色石墨柔底连续超椭圆微标（消除五颜六色的马卡龙视觉噪音），仅危险操作保留低饱和朱砂红。
class SettingsIconBadge extends StatelessWidget {
  const SettingsIconBadge({
    super.key,
    required this.icon,
    this.tint,
    this.isDanger = false,
    this.size = 28,
    this.iconSize = 14.5,
  });

  final IconData icon;
  final Color? tint;
  final bool isDanger;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final shad = context.shad;

    final Color bg = isDanger
        ? glass.systemRed.withValues(alpha: glass.isDark ? 0.20 : 0.11)
        : glass.fillTertiary;
    final Color fg = isDanger
        ? glass.systemRed
        : shad.foreground.withValues(alpha: glass.isDark ? 0.86 : 0.80);

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: CourseLensTheme.adaptiveRoundedShape(
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
      ),
      child: Icon(icon, size: iconSize, color: fg),
    );
  }
}

/// 统一设置列表行：图标格 + 标题（可选状态徽标）+ 精炼副文 + 右侧控件或箭头。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconTint,
    this.isDanger = false,
    this.titleBadge,
    this.trailing,
    this.showChevron = false,
    this.tabularSubtitle = false,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconTint;
  final bool isDanger;
  final Widget? titleBadge;
  final Widget? trailing;
  final bool showChevron;
  final bool tabularSubtitle;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final isGlass = context.isLiquidGlassEnabled;
    final titleColor = isDanger
        ? (isGlass ? context.liquidGlass.systemRed : shad.destructiveForeground)
        : shad.foreground;

    final content = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            SettingsIconBadge(
              icon: icon!,
              tint: iconTint,
              isDanger: isDanger,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.32,
                          color: titleColor,
                        ),
                      ),
                    ),
                    if (titleBadge != null) ...<Widget>[
                      const SizedBox(width: 8),
                      titleBadge!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: shad.mutedForeground,
                      fontFeatures: tabularSubtitle
                          ? CourseLensTheme.tabularFeatures
                          : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ],
          if (showChevron) ...<Widget>[
            SizedBox(width: trailing != null ? 6 : 10),
            Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: shad.textTertiary,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// 统一开关设置行（整行可点，替代留白不齐的原生 [SwitchListTile]）。
class SettingsToggleRow extends StatelessWidget {
  const SettingsToggleRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconTint,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconTint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
      iconTint: iconTint,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      trailing: AppleGlassSwitch(
        value: value,
        onChanged: onChanged,
        semanticLabel: title,
      ),
    );
  }
}

/// 响应式设置控件行：
/// - 宽容器（`>= 520px`）：左图标+标题、右对齐紧凑分段/选择控件，一行完成；
/// - 窄屏（`< 520px`）：上方图标+标题，下方全宽控件，避免文字挤压与截断。
class SettingsControlRow extends StatelessWidget {
  const SettingsControlRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconTint,
    this.titleBadge,
    required this.control,
    this.wideControlMaxWidth = 286,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconTint;
  final Widget? titleBadge;
  final Widget control;
  final double wideControlMaxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;

    Widget buildLabelHeader() {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            SettingsIconBadge(icon: icon!, tint: iconTint),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.32,
                          color: shad.foreground,
                        ),
                      ),
                    ),
                    if (titleBadge != null) ...<Widget>[
                      const SizedBox(width: 8),
                      titleBadge!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.38,
                      color: shad.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isInlineWide = constraints.maxWidth >= 520;
        if (isInlineWide) {
          return Padding(
            padding: padding,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(child: buildLabelHeader()),
                const SizedBox(width: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wideControlMaxWidth),
                  child: control,
                ),
              ],
            ),
          );
        }

        return Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              buildLabelHeader(),
              const SizedBox(height: 10),
              control,
            ],
          ),
        );
      },
    );
  }
}

/// 登录协议模式三段切换条：
/// - 宽容器（`>= 500px`）：复用标准 [EditorialSegmentedControl] 单行滑块；
/// - 手机窄屏（`< 500px`）：同风格等宽滑块轨道 + 柔和双行居中排版，
///   保留完整协议名称，彻底替代参差换行的 [ChoiceChip]。
class SettingsProtocolBar<T> extends StatelessWidget {
  const SettingsProtocolBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<EditorialSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  void _handleSelect(T value) {
    if (value == selected) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      unawaited(HapticFeedback.selectionClick());
    }
    onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 500) {
          return EditorialSegmentedControl<T>(
            selected: selected,
            onChanged: onChanged,
            options: options,
          );
        }

        final isGlass = context.isLiquidGlassEnabled;
        final glass = context.liquidGlass;
        final shad = context.shad;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final motion = CourseLensMotion.of(context);
        final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
        final selectedIndex = options.indexWhere((o) => o.value == selected);
        final alignX = (selectedIndex >= 0 && options.length > 1)
            ? -1.0 + (2.0 * selectedIndex / (options.length - 1))
            : -1.0;

        final BoxDecoration trackDecoration = isGlass
            ? BoxDecoration(
                color: highContrast ? glass.highContrastFill : glass.fillTertiary,
                borderRadius: BorderRadius.circular(glass.radiusControl + 2),
                border: Border.all(
                  color: highContrast
                      ? glass.highContrastBorder
                      : glass.hairlineBorder
                          .withValues(alpha: glass.isDark ? 0.10 : 0.08),
                  width: highContrast ? 1.0 : 0.5,
                ),
              )
            : BoxDecoration(
                color: shad.muted,
                borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
                border: Border.all(
                  color: shad.border.withValues(alpha: isDark ? 0.85 : 0.7),
                  width: ShadMetrics.borderWidth,
                ),
              );

        final BoxDecoration thumbDecoration = isGlass
            ? BoxDecoration(
                color: highContrast
                    ? (glass.isDark ? const Color(0xFF3A3A3C) : Colors.white)
                    : (glass.isDark ? const Color(0xFF3E3E42) : Colors.white),
                borderRadius: BorderRadius.circular(glass.radiusControl - 1),
                border: highContrast
                    ? Border.all(color: glass.highContrastBorder, width: 1.15)
                    : (glass.isDark
                        ? Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                            width: 0.5,
                          )
                        : null),
                boxShadow: highContrast
                    ? null
                    : <BoxShadow>[
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: glass.isDark ? 0.22 : 0.08),
                          blurRadius: 6,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
              )
            : BoxDecoration(
                color: isDark ? shad.background : shad.card,
                borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                border: Border.all(
                  color: isDark ? shad.input : shad.border,
                  width: ShadMetrics.borderWidth,
                ),
                boxShadow: !isDark
                    ? <BoxShadow>[
                        BoxShadow(
                          color: shad.cardShadow,
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              );

        final thumbRadius = BorderRadius.circular(
          isGlass ? glass.radiusControl - 1 : ShadMetrics.radiusSm,
        );
        final focusRingColor = isGlass ? glass.accent : shad.ring;
        final useSlidingThumb = options.length > 1 && motion.allowsTransform;

        final BoxDecoration transparentThumbDecoration = BoxDecoration(
          color: (isGlass
                  ? (glass.isDark ? const Color(0xFF3E3E42) : Colors.white)
                  : (isDark ? shad.background : shad.card))
              .withValues(alpha: 0),
          borderRadius: thumbRadius,
        );

        Widget buildLabel(EditorialSegmentOption<T> opt) {
          final isSelected = opt.value == selected;
          return AnimatedDefaultTextStyle(
            duration: motion.isEnabled ? motion.fast : Duration.zero,
            curve: motion.fadeCurve,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.24,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected ? shad.foreground : shad.mutedForeground,
            ),
            child: Text(
              opt.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          );
        }

        final Widget inner = Stack(
          children: <Widget>[
            if (useSlidingThumb && selectedIndex >= 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedAlign(
                    alignment: Alignment(alignX, 0),
                    duration: motion.normal,
                    curve: motion.moveCurve,
                    child: FractionallySizedBox(
                      widthFactor: 1.0 / options.length,
                      heightFactor: 1.0,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: DecoratedBox(decoration: thumbDecoration),
                      ),
                    ),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            Row(
              key: const ValueKey<String>('protocol-segments-row'),
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                for (final opt in options)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: _FocusableSegmentTrigger(
                        label: opt.label,
                        selected: opt.value == selected,
                        borderRadius: thumbRadius,
                        focusRingColor: focusRingColor,
                        onActivate: () => _handleSelect(opt.value),
                        child: AnimatedContainer(
                          duration: (!useSlidingThumb && motion.isEnabled)
                              ? motion.fast
                              : Duration.zero,
                          curve: motion.fadeCurve,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 7,
                          ),
                          decoration:
                              (!useSlidingThumb && opt.value == selected)
                                  ? thumbDecoration
                                  : transparentThumbDecoration,
                          child: buildLabel(opt),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );

        return Container(
          padding: const EdgeInsets.all(3),
          decoration: trackDecoration,
          child: inner,
        );
      },
    );
  }
}

class _FocusableSegmentTrigger extends StatefulWidget {
  const _FocusableSegmentTrigger({
    required this.label,
    required this.selected,
    required this.borderRadius,
    required this.focusRingColor,
    required this.onActivate,
    required this.child,
  });

  final String label;
  final bool selected;
  final BorderRadius borderRadius;
  final Color focusRingColor;
  final VoidCallback onActivate;
  final Widget child;

  @override
  State<_FocusableSegmentTrigger> createState() =>
      _FocusableSegmentTriggerState();
}

class _FocusableSegmentTriggerState extends State<_FocusableSegmentTrigger> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: _focused
              ? Border.all(color: widget.focusRingColor, width: 1.5)
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: widget.borderRadius,
          child: InkWell(
            borderRadius: widget.borderRadius,
            focusColor: widget.focusRingColor.withValues(alpha: 0.14),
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

/// 桌面端左侧锚点目录条目数据模型。
class SettingsNavItem<T> {
  const SettingsNavItem({
    required this.id,
    required this.label,
    required this.icon,
  });

  final T id;
  final String label;
  final IconData icon;
}

/// 桌面端（`>= 980px`）极简无框左侧分区锚点导航栏：
/// 避免在主侧边栏旁叠出第二层厚重边框，仅以克制的文字与柔和胶囊呈现当前位置并一键平滑定位。
class SettingsSectionRail<T> extends StatelessWidget {
  const SettingsSectionRail({
    super.key,
    required this.items,
    required this.activeId,
    required this.onSelect,
    this.width = 168,
  });

  final List<SettingsNavItem<T>> items;
  final T activeId;
  final ValueChanged<T> onSelect;
  final double width;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Text(
              '目录',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.4,
                color: shad.textTertiary,
              ),
            ),
          ),
          for (var i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 2),
            Builder(
              builder: (_) {
                final item = items[i];
                final selected = item.id == activeId;
                final activeBg = isGlass ? glass.accentTint : shad.accent;
                final activeFg = isGlass ? glass.accent : shad.foreground;
                final fg = selected ? activeFg : shad.mutedForeground;
                final radius = BorderRadius.circular(
                  isGlass ? glass.radiusControl - 2 : ShadMetrics.radiusSm,
                );

                return Semantics(
                  button: true,
                  selected: selected,
                  label: item.label,
                  child: MotionPressable(
                    pressedScale: 0.985,
                    child: AnimatedContainer(
                      duration: motion.isEnabled ? motion.fast : Duration.zero,
                      curve: motion.enterCurve,
                      decoration: BoxDecoration(
                        color:
                            selected ? activeBg : activeBg.withValues(alpha: 0),
                        borderRadius: radius,
                      ),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: radius,
                        child: InkWell(
                          borderRadius: radius,
                          focusColor: (isGlass ? glass.accent : shad.ring)
                              .withValues(alpha: 0.14),
                          onTap: () => onSelect(item.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              children: <Widget>[
                                Icon(item.icon, size: 15, color: fg),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
