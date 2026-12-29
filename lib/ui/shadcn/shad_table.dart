import 'package:material_ui/material_ui.dart';

import '../apple/apple_glass.dart';
import 'shadcn_theme.dart';

/// 统一液态玻璃分组指标卡片（用于核心 KPI 数值展示）。
class ShadMetricCard extends StatelessWidget {
  const ShadMetricCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.icon,
    this.valueColor,
    this.compact = false,
  });

  final String label;
  final String value;
  final String? caption;
  final IconData? icon;
  final Color? valueColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      padding: EdgeInsets.all(compact ? 12 : 15),
      enableBlur: false,
      enableShader: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: shad.mutedForeground,
                  ),
                ),
              ),
              if (icon != null)
                Icon(icon, size: 14, color: shad.mutedForeground),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 20 : 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              height: 1.1,
              color: valueColor ?? shad.foreground,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          if (caption != null && caption!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: shad.mutedForeground,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 统一表格表头行（轻柔凹槽底色 + 0.5pt 发丝底边）。
class ShadTableHeaderRow extends StatelessWidget {
  const ShadTableHeaderRow({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: glass.fillTertiary.withValues(alpha: glass.isDark ? 0.55 : 0.45),
        border: Border(
          bottom: BorderSide(
            color: glass.separator,
            width: 0.5,
          ),
        ),
      ),
      child: child,
    );
  }
}
