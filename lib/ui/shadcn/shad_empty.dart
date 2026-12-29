import 'package:material_ui/material_ui.dart';

import '../apple/apple_glass.dart';
import 'shadcn_theme.dart';

/// 统一纯净空态组件（克制单色圆底图标 + 清晰排印）。
class ShadEmptyState extends StatelessWidget {
  const ShadEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: context.liquidGlass.fillTertiary,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: shad.mutedForeground),
            ),
            const SizedBox(height: ShadMetrics.space4),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 16.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: shad.foreground,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  height: 1.48,
                  color: shad.mutedForeground,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
