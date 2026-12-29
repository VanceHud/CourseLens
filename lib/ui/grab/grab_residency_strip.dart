import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../state/app_controller.dart';

/// 平台常驻安全边界声明条（含 RESULT_UNKNOWN 硬红线说明与 iOS 抢课灵动岛快捷开关）。
class GrabResidencyStrip extends StatefulWidget {
  const GrabResidencyStrip({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<GrabResidencyStrip> createState() => _GrabResidencyStripState();
}

class _GrabResidencyStripState extends State<GrabResidencyStrip> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final cl = context.clColors;
    final theme = Theme.of(context);
    final motion = CourseLensMotion.of(context);
    final showLiveActivityRow = controller.supportsLiveActivities;
    final liveStatus = controller.liveActivityStatus;

    final (String liveLabel, Color liveColor) = !liveStatus.activitiesEnabled
        ? ('系统未授权', CourseLensTheme.warningAmber)
        : (liveStatus.grabActivityActive
            ? ('上岛运行中', CourseLensTheme.successGreen)
            : (controller.grabLiveActivityEnabled
                ? ('已启用', CourseLensTheme.brandBlue)
                : ('已关闭', Colors.blueGrey)));

    return PaperGroup(
      subtle: true,
      borderRadius:
          context.isLiquidGlassEnabled ? null : CourseLensMetrics.radiusSmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.shieldCheck,
                        size: 14.5,
                        color: cl.brandOnSubtle,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '当前平台常驻与安全边界 · 超时仅查已选禁重发',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _expanded ? '收起' : '详情',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cl.brandOnSubtle,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0.0,
                        duration: motion.normal,
                        curve: motion.enterCurve,
                        child: Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: cl.brandOnSubtle,
                        ),
                      ),
                    ],
                  ),
                  MotionExpandable(
                    expanded: _expanded,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '硬红线保护：网络超时落入 RESULT_UNKNOWN 时只查询已选列表核实，连续 4 次未决即停机。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            controller.residencyDescription,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showLiveActivityRow) ...<Widget>[
            Divider(
              height: 1,
              thickness: CourseLensMetrics.hairline,
              color: cl.border,
            ),
            Padding(
              key: const Key('grab-live-activity-strip'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.activity,
                    size: 14.5,
                    color: liveStatus.grabActivityActive
                        ? CourseLensTheme.successGreen
                        : cl.brandOnSubtle,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '抢课灵动岛实时进度',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        StatusPill(
                          key: const Key('grab-live-activity-status-pill'),
                          label: liveLabel,
                          color: liveColor,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppleGlassSwitch(
                    key: const Key('grab-live-activity-switch'),
                    value: controller.grabLiveActivityEnabled,
                    onChanged: controller.setGrabLiveActivityEnabled,
                    semanticLabel: '抢课灵动岛实时进度',
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
