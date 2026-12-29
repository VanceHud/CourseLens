import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'shadcn_theme.dart';

enum ShadAlertVariant { neutral, info, success, warning, destructive }

/// 统一无硬框连续超椭圆语义内联提示条。
class ShadAlert extends StatelessWidget {
  const ShadAlert({
    super.key,
    required this.description,
    this.title,
    this.variant = ShadAlertVariant.info,
    this.icon,
    this.action,
  });

  final String description;
  final String? title;
  final ShadAlertVariant variant;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;

    final (Color fg, Color bg, IconData defaultIcon) = switch (variant) {
      ShadAlertVariant.neutral => (
          shad.foreground,
          shad.muted,
          LucideIcons.info,
        ),
      ShadAlertVariant.info => (
          shad.infoForeground,
          shad.infoSubtle,
          LucideIcons.info,
        ),
      ShadAlertVariant.success => (
          shad.successForeground,
          shad.successSubtle,
          LucideIcons.circleCheck,
        ),
      ShadAlertVariant.warning => (
          shad.warningForeground,
          shad.warningSubtle,
          LucideIcons.triangleAlert,
        ),
      ShadAlertVariant.destructive => (
          shad.destructiveForeground,
          shad.destructiveSubtle,
          LucideIcons.circleAlert,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: ShapeDecoration(
        color: bg,
        shape: kIsWeb
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))
            : RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(14),
              ),
      ),
      child: Row(
        crossAxisAlignment:
            title != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(top: title != null ? 1 : 0),
            child: Icon(icon ?? defaultIcon, size: 15.5, color: fg),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (title != null) ...<Widget>[
                  Text(
                    title!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: variant == ShadAlertVariant.destructive
                        ? fg
                        : shad.foreground,
                    fontWeight: variant == ShadAlertVariant.destructive
                        ? FontWeight.w500
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          if (action != null) ...<Widget>[
            const SizedBox(width: 8),
            action!,
          ],
        ],
      ),
    );
  }
}
