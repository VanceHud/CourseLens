import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import 'grab_ui_helpers.dart';

/// 共享的定时开抢快捷时间预设组件（被定时修改弹窗与 [GrabEnqueueSheet] 共同复用）。
class GrabSchedulePresetPanel extends StatelessWidget {
  const GrabSchedulePresetPanel({
    super.key,
    required this.refNow,
    required this.selectedTime,
    required this.onSelectedTimeChanged,
    required this.onPickCustomDateTime,
    this.compactHeader = false,
  });

  final DateTime refNow;
  final DateTime selectedTime;
  final ValueChanged<DateTime> onSelectedTimeChanged;
  final VoidCallback onPickCustomDateTime;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final theme = Theme.of(context);
    final presets = buildGrabSchedulePresets(refNow);
    final (countdownLabel, isReady) = formatGrabCountdown(
      selectedTime.millisecondsSinceEpoch ~/ 1000,
      refNow,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: compactHeader ? 10 : 12,
          ),
          decoration: ShapeDecoration(
            color: glass.fillTertiary,
            shape: CourseLensTheme.adaptiveRoundedShape(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Icon(
                LucideIcons.clock,
                size: 16,
                color: isReady ? cl.success : glass.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '目标时间：${formatGrabFullDateTime(selectedTime)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cl.textPrimary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      countdownLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isReady ? cl.successOnSubtle : cl.warningOnSubtle,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: isReady ? '就绪' : '倒计时',
                color: isReady
                    ? CourseLensTheme.successGreen
                    : CourseLensTheme.warningAmber,
                compact: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: <Widget>[
            for (final preset in presets)
              LiquidGlassChoicePill(
                compact: true,
                label: preset.label,
                selected: isSameGrabMinute(selectedTime, preset.targetTime),
                onTap: () => onSelectedTimeChanged(preset.targetTime),
              ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: onPickCustomDateTime,
          icon: const Icon(LucideIcons.calendarClock, size: 15),
          label: const Text('精确选择日期与时刻'),
        ),
      ],
    );
  }
}

/// 弹出统一的「设置定时开抢时刻」液态玻璃对话框。
Future<DateTime?> showGrabScheduleDialog(
  BuildContext context, {
  required DateTime refNow,
  required String taskName,
  DateTime? initialTime,
}) {
  var draft = initialTime ??
      refNow.add(const Duration(minutes: 30)).copyWith(
            second: 0,
            millisecond: 0,
            microsecond: 0,
          );

  return showShadGlassDialog<DateTime>(
    context: context,
    maxWidth: 420,
    padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final cl = ctx.clColors;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '设置定时开抢时刻',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: cl.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              taskName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: cl.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            GrabSchedulePresetPanel(
              refNow: refNow,
              selectedTime: draft,
              onSelectedTimeChanged: (next) =>
                  setDialogState(() => draft = next),
              onPickCustomDateTime: () async {
                final firstDate = refNow.isBefore(draft) ? refNow : draft;
                final date = await showDatePicker(
                  context: ctx,
                  initialDate: draft,
                  firstDate: firstDate,
                  lastDate: refNow.add(const Duration(days: 180)),
                );
                if (date == null || !ctx.mounted) return;
                final time = await showTimePicker(
                  context: ctx,
                  initialTime: TimeOfDay.fromDateTime(draft),
                );
                if (time == null || !ctx.mounted) return;
                setDialogState(() {
                  draft = DateTime(
                    date.year,
                    date.month,
                    date.day,
                    time.hour,
                    time.minute,
                  );
                });
              },
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                LiquidGlassButton(
                  compact: true,
                  height: 36,
                  style: LiquidGlassButtonStyle.clear,
                  enableBlur: false,
                  enableShader: false,
                  label: '取消',
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                ),
                const SizedBox(width: 8),
                LiquidGlassButton(
                  compact: true,
                  height: 36,
                  style: LiquidGlassButtonStyle.prominent,
                  enableBlur: false,
                  enableShader: false,
                  label: '保存定时开抢',
                  onPressed: () => Navigator.of(dialogCtx).pop(draft),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
