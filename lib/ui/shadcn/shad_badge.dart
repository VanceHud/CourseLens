import 'package:material_ui/material_ui.dart';

import 'shadcn_theme.dart';

enum ShadBadgeVariant {
  primary,
  secondary,
  outline,
  destructive,
  success,
  warning,
  info,
}

/// 统一无硬框全胶囊语义微标组件。
class ShadBadge extends StatelessWidget {
  const ShadBadge({
    super.key,
    required this.label,
    this.variant = ShadBadgeVariant.secondary,
    this.icon,
    this.compact = false,
  });

  final String label;
  final ShadBadgeVariant variant;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;

    final (Color bg, Color fg) = switch (variant) {
      ShadBadgeVariant.primary => (shad.primary, shad.primaryForeground),
      ShadBadgeVariant.secondary => (shad.secondary, shad.secondaryForeground),
      ShadBadgeVariant.outline => (shad.secondary, shad.foreground),
      ShadBadgeVariant.destructive => (
          shad.destructiveSubtle,
          shad.destructiveForeground,
        ),
      ShadBadgeVariant.success => (shad.successSubtle, shad.successForeground),
      ShadBadgeVariant.warning => (shad.warningSubtle, shad.warningForeground),
      ShadBadgeVariant.info => (shad.infoSubtle, shad.infoForeground),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 2.5 : 3.5,
      ),
      decoration: BoxDecoration(
        color: bg,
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
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
