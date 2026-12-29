import 'package:material_ui/material_ui.dart';

import '../apple/apple_glass.dart';
import 'shadcn_theme.dart';

/// 统一 0.5pt 发丝分割线（横向或纵向）。
class ShadSeparator extends StatelessWidget {
  const ShadSeparator({
    super.key,
    this.indent = 0,
    this.endIndent = 0,
    this.vertical = false,
    this.length,
  });

  final double indent;
  final double endIndent;
  final bool vertical;
  final double? length;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    final bool highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final Color lineColor =
        highContrast ? glass.highContrastBorder : glass.separator;
    const double thickness = 0.5;

    if (vertical) {
      return SizedBox(
        height: length,
        child: VerticalDivider(
          width: 1,
          thickness: thickness,
          indent: indent,
          endIndent: endIndent,
          color: lineColor,
        ),
      );
    }
    return Divider(
      height: 1,
      thickness: thickness,
      indent: indent,
      endIndent: endIndent,
      color: lineColor,
    );
  }
}

/// 统一分组内容卡片容器（连续超椭圆圆角 + 柔和发丝边，内部子项自动以 0.5pt 发丝线分隔）。
class ShadCard extends StatelessWidget {
  const ShadCard({
    super.key,
    this.title,
    this.description,
    this.trailing,
    this.child,
    this.children,
    this.footer,
    this.padding,
    this.dividerIndent = 0,
    this.muted = false,
    this.elevated = false,
    this.borderRadius,
  }) : assert(
          child != null || children != null,
          'ShadCard requires either child or children',
        );

  final String? title;
  final String? description;
  final Widget? trailing;
  final Widget? child;
  final List<Widget>? children;
  final Widget? footer;
  final EdgeInsetsGeometry? padding;
  final double dividerIndent;
  final bool muted;
  final bool elevated;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    final glass = context.liquidGlass;

    Widget body;
    if (children != null) {
      final list = children!;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < list.length; i++) ...<Widget>[
            if (i > 0) ShadSeparator(indent: dividerIndent),
            list[i],
          ],
        ],
      );
    } else {
      body = child!;
    }

    final hasHeader = title != null || description != null || trailing != null;
    Widget inner = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (hasHeader) ...<Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (title != null)
                      Text(
                        title!,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: shad.foreground,
                          letterSpacing: -0.25,
                        ),
                      ),
                    if (description != null &&
                        description!.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        description!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: shad.mutedForeground,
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
            ],
          ),
          const SizedBox(height: ShadMetrics.space4),
        ],
        body,
        if (footer != null) ...<Widget>[
          const SizedBox(height: ShadMetrics.space4),
          const ShadSeparator(),
          const SizedBox(height: ShadMetrics.space3),
          footer!,
        ],
      ],
    );

    if (padding != null) {
      inner = Padding(padding: padding!, child: inner);
    }

    final glassRadius = borderRadius ??
        (muted ? glass.radiusControl + 2 : glass.radiusCard);
    final glassTint = muted
        ? shad.muted
        : (elevated ? glass.cardTint : glass.cardTint);

    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      borderRadius: BorderRadius.circular(glassRadius),
      tintColor: glassTint,
      elevationShadow: !muted,
      enableBlur: false,
      enableShader: false,
      child: inner,
    );
  }
}

/// 统一区块标题（清晰主标题 + muted 副文 + 右侧工具区）。
class ShadSectionHeading extends StatelessWidget {
  const ShadSectionHeading({
    super.key,
    required this.title,
    this.description,
    this.trailing,
    this.padding = const EdgeInsets.only(bottom: 10),
  });

  final String title;
  final String? description;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: shad.foreground,
                    letterSpacing: -0.25,
                  ),
                ),
                if (description != null &&
                    description!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    description!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: shad.mutedForeground,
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
        ],
      ),
    );
  }
}
