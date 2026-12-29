import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../shadcn/shadcn.dart';
import 'theme.dart';

/// 卡片视觉层级变体。
enum SectionCardVariant {
  /// 标准瓷白/深石墨内容卡片。
  standard,

  /// 强调内容卡片。
  hero,

  /// 柔和凹槽容器（低视觉权重，用于筛选区或辅助信息）。
  subtle,
}

/// 内联提示条语义级别。
enum InfoBannerTone { info, success, warning, danger }

/// 统一克制玻璃轻提示（替代高饱和红绿全底 Material SnackBar）。
void showCourseLensSnackBar(
  BuildContext context,
  String message, {
  InfoBannerTone? tone,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final glass = context.liquidGlass;
  final Color? dotColor = switch (tone) {
    InfoBannerTone.success => glass.systemGreen,
    InfoBannerTone.warning => glass.systemOrange,
    InfoBannerTone.danger => glass.systemRed,
    InfoBannerTone.info => glass.accent,
    null => null,
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        content: Row(
          children: <Widget>[
            if (dotColor != null) ...<Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1.38,
                ),
              ),
            ),
          ],
        ),
      ),
    );
}

/// 区块标题（委托给 [ShadSectionHeading]）。
class EditorialSectionHeader extends StatelessWidget {
  const EditorialSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.only(bottom: 10),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ShadSectionHeading(
      title: title,
      description: subtitle,
      trailing: trailing,
      padding: padding,
    );
  }
}

/// 统一分组卡片容器（内部子项自动以 0.5pt [ShadSeparator] 分隔）。
class PaperGroup extends StatelessWidget {
  const PaperGroup({
    super.key,
    this.child,
    this.children,
    this.padding,
    this.dividerIndent = 0,
    this.subtle = false,
    this.elevated = false,
    this.borderRadius,
  }) : assert(
          child != null || children != null,
          'PaperGroup requires either child or children',
        );

  final Widget? child;
  final List<Widget>? children;
  final EdgeInsetsGeometry? padding;
  final double dividerIndent;
  final bool subtle;
  final bool elevated;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    return ShadCard(
      padding: padding,
      dividerIndent: dividerIndent,
      muted: subtle,
      elevated: elevated,
      borderRadius: borderRadius,
      children: children,
      child: child,
    );
  }
}

/// 分段切换项模型。
class EditorialSegmentOption<T> {
  const EditorialSegmentOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 统一液态玻璃分段切换器（委托给 [ShadTabs]）。
class EditorialSegmentedControl<T> extends StatelessWidget {
  const EditorialSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.expand = true,
    this.compact = false,
  });

  final List<EditorialSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ShadTabs<T>(
      selected: selected,
      onChanged: onChanged,
      expand: expand,
      compact: compact,
      options: <ShadTabOption<T>>[
        for (final opt in options)
          ShadTabOption<T>(
            value: opt.value,
            label: opt.label,
            icon: opt.icon,
          ),
      ],
    );
  }
}

/// 轻量化行内元数据文本（以 `·` 分隔）。
class InlineMetaText extends StatelessWidget {
  const InlineMetaText({
    super.key,
    required this.parts,
    this.maxLines = 2,
    this.fontSize = 12,
    this.color,
  });

  final List<String> parts;
  final int maxLines;
  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cleaned =
        parts.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleaned.isEmpty) return const SizedBox.shrink();
    final shad = context.shad;
    return Text(
      cleaned.join(' · '),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        height: 1.4,
        color: color ?? shad.mutedForeground,
        fontFeatures: CourseLensTheme.tabularFeatures,
      ),
    );
  }
}

/// 统一内容区块卡片容器。
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.leadingIcon,
    this.leadingIconColor,
    this.trailing,
    this.variant = SectionCardVariant.standard,
    this.padding = const EdgeInsets.all(ShadMetrics.space5),
    required this.child,
  });

  final String? title;
  final String? subtitle;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final Widget? trailing;
  final SectionCardVariant variant;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    final (iconFg, _, _) = CourseLensTheme.resolveSemanticTint(
      context,
      leadingIconColor,
    );

    return ShadCard(
      muted: variant == SectionCardVariant.subtle,
      elevated: variant == SectionCardVariant.hero,
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null || trailing != null) ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (leadingIcon != null) ...<Widget>[
                  Icon(
                    leadingIcon,
                    size: 16,
                    color: leadingIconColor == null
                        ? shad.mutedForeground
                        : iconFg,
                  ),
                  const SizedBox(width: 8),
                ],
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
                          ),
                        ),
                      if (subtitle != null &&
                          subtitle!.trim().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: 10),
                  trailing!,
                ],
              ],
            ),
            const SizedBox(height: ShadMetrics.space4),
          ],
          SizedBox(width: double.infinity, child: child),
        ],
      ),
    );
  }
}

/// 统一分组节眉标签。
class SectionGroupLabel extends StatelessWidget {
  const SectionGroupLabel({
    super.key,
    required this.label,
    this.icon,
    this.trailing,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    return Padding(
      padding: const EdgeInsets.only(left: 14, right: 4, bottom: 8, top: 8),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: shad.mutedForeground),
            const SizedBox(width: 5),
          ],
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
                color: shad.mutedForeground,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 统一无硬框全胶囊语义微标。
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.compact = false,
    this.outlined = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool compact;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, _) = CourseLensTheme.resolveSemanticTint(context, color);
    final shad = context.shad;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8.5 : 10.5,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: outlined ? shad.secondary : bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: compact ? 11 : 12.5, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: fg,
                fontFeatures: CourseLensTheme.tabularFeatures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一语义内联提示条（委托给 [ShadAlert]）。
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = InfoBannerTone.info,
    this.icon,
    this.action,
  });

  final String message;
  final String? title;
  final InfoBannerTone tone;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final variant = switch (tone) {
      InfoBannerTone.info => ShadAlertVariant.info,
      InfoBannerTone.success => ShadAlertVariant.success,
      InfoBannerTone.warning => ShadAlertVariant.warning,
      InfoBannerTone.danger => ShadAlertVariant.destructive,
    };
    return ShadAlert(
      title: title,
      description: message,
      variant: variant,
      icon: icon,
      action: action,
    );
  }
}

/// 键值信息行（支持图标与等宽数字排版）。
class LabeledValueRow extends StatelessWidget {
  const LabeledValueRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.tabular = false,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 14, color: shad.mutedForeground),
            ),
            const SizedBox(width: 7),
          ],
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: shad.mutedForeground,
            ),
          ),
          const SizedBox(width: ShadMetrics.space4),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: shad.foreground,
                fontWeight: FontWeight.w500,
                fontFeatures: tabular ? CourseLensTheme.tabularFeatures : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一下拉选择器（超椭圆圆角 + 轻柔凹槽底 + Lucide 下拉箭头）。
class StyledDropdownField<T> extends StatelessWidget {
  const StyledDropdownField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.labelText,
    this.prefixIcon,
    this.isExpanded = true,
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? labelText;
  final Widget? prefixIcon;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: isExpanded,
      items: items,
      onChanged: onChanged,
      dropdownColor: glass.elevatedTint,
      borderRadius: BorderRadius.circular(glass.radiusControl + 2),
      icon: Icon(
        LucideIcons.chevronDown,
        size: 15,
        color: shad.mutedForeground,
      ),
      decoration: InputDecoration(
        labelText: labelText,
        prefixIcon: prefixIcon,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
      ),
    );
  }
}

/// 统一响应式弹窗抽屉外壳（委托给 [ShadSheetScaffold]）。
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.isBusy = false,
    this.maxWidth = CourseLensMetrics.sheetMaxWidth,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool isBusy;
  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShadSheetScaffold(
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      isBusy: isBusy,
      maxWidth: maxWidth,
      child: child,
    );
  }
}

/// 明文 HTTP 传输安全风险提示条（ADR-006）。
class PlainTextHttpWarning extends StatelessWidget {
  const PlainTextHttpWarning({
    super.key,
    this.subject = '学校口令与教务会话 Cookie',
  });

  final String subject;

  @override
  Widget build(BuildContext context) {
    return InfoBanner(
      tone: InfoBannerTone.warning,
      icon: LucideIcons.triangleAlert,
      message:
          '该地址使用明文 HTTP：$subject 将以明文经过网络，同一局域网/热点内可被窃听。若学校支持 HTTPS，请优先改用 https:// 地址。',
    );
  }
}

/// 统一空态视图（委托给 [ShadEmptyState]）。
class CourseLensEmptyState extends StatelessWidget {
  const CourseLensEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return ShadEmptyState(
      icon: icon,
      title: title,
      description: subtitle,
      action: action,
    );
  }
}
