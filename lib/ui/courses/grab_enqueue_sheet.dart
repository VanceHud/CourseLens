import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../grab/grab_schedule_dialog.dart';
import '../grab/grab_ui_helpers.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showGrabEnqueueSheet(
  BuildContext context, {
  required CourseOffer offer,
  required CourseSection section,
}) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => GrabEnqueueSheet(offer: offer, section: section),
  );
}

/// 将教学班加入抢课队列的模式配置弹窗（立即 / 定时 / 满员捡漏）。
/// 与抢课页定时弹窗共享快捷时间预设与语义视觉体系。
class GrabEnqueueSheet extends StatefulWidget {
  const GrabEnqueueSheet({
    super.key,
    required this.offer,
    required this.section,
  });

  final CourseOffer offer;
  final CourseSection section;

  @override
  State<GrabEnqueueSheet> createState() => _GrabEnqueueSheetState();
}

class _GrabEnqueueSheetState extends State<GrabEnqueueSheet> {
  late GrabMode _mode;
  late DateTime _refNow;
  late DateTime _scheduledTime;

  @override
  void initState() {
    super.initState();
    _mode = widget.section.isFull ? GrabMode.SCAVENGE : GrabMode.IMMEDIATE;
    final controller = context.read<AppController>();
    _refNow = controller.now;
    _scheduledTime = _refNow.add(const Duration(minutes: 30)).copyWith(
          second: 0,
          millisecond: 0,
          microsecond: 0,
        );
  }

  Future<void> _pickScheduleDateTime() async {
    final firstDate = _refNow.isBefore(_scheduledTime)
        ? _refNow
        : _scheduledTime;
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledTime,
      firstDate: firstDate,
      lastDate: _refNow.add(const Duration(days: 180)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _scheduledTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sec = widget.section;
    final tileStyle =
        CourseLensTheme.courseStyleFor(widget.offer.name, theme.brightness);
    final modeVis = grabModeVisual(_mode);
    final remaining = sec.remaining;
    final String? seatBadge = remaining == null
        ? null
        : (sec.isFull ? '已满员 · 建议捡漏' : '余量 $remaining 人');

    return SheetScaffold(
      title: '加入抢课队列',
      subtitle: '选择抢课策略后将自动加入当前账号的候选队列',
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          CourseLensMetrics.space5,
          CourseLensMetrics.space4,
          CourseLensMetrics.space5,
          MediaQuery.viewInsetsOf(context).bottom + CourseLensMetrics.space5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // 课程与教学班摘要卡片
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: tileStyle.fill,
                borderRadius:
                    BorderRadius.circular(CourseLensMetrics.radiusMedium),
                border: Border.all(
                  color: tileStyle.border,
                  width: CourseLensMetrics.hairline,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 6, right: 10),
                    decoration: BoxDecoration(
                      color: tileStyle.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${widget.offer.name} · ${sec.name.isEmpty ? sec.id : sec.name}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: tileStyle.titleColor,
                          ),
                        ),
                        if (sec.teacher.isNotEmpty ||
                            sec.time.isNotEmpty ||
                            sec.location.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            <String>[sec.teacher, sec.time, sec.location]
                                .where((s) => s.trim().isNotEmpty)
                                .join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tileStyle.subtitleColor,
                            ),
                          ),
                        ],
                        if (seatBadge != null) ...<Widget>[
                          const SizedBox(height: 7),
                          StatusPill(
                            label: seatBadge,
                            icon: sec.isFull
                                ? LucideIcons.radar
                                : LucideIcons.users,
                            color: sec.isFull
                                ? CourseLensTheme.warningAmber
                                : CourseLensTheme.successGreen,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CourseLensMetrics.space4),
            EditorialSegmentedControl<GrabMode>(
              selected: _mode,
              onChanged: (next) => setState(() => _mode = next),
              options: const <EditorialSegmentOption<GrabMode>>[
                EditorialSegmentOption(
                  value: GrabMode.IMMEDIATE,
                  icon: LucideIcons.zap,
                  label: '立即执行',
                ),
                EditorialSegmentOption(
                  value: GrabMode.SCHEDULED,
                  icon: LucideIcons.clock,
                  label: '定时开抢',
                ),
                EditorialSegmentOption(
                  value: GrabMode.SCAVENGE,
                  icon: LucideIcons.radar,
                  label: '满员捡漏',
                ),
              ],
            ),
            const SizedBox(height: CourseLensMetrics.space4),
            InfoBanner(
              tone: switch (_mode) {
                GrabMode.IMMEDIATE => InfoBannerTone.info,
                GrabMode.SCHEDULED => InfoBannerTone.warning,
                GrabMode.SCAVENGE => InfoBannerTone.success,
              },
              icon: modeVis.icon,
              title: modeVis.label,
              message: modeVis.description,
            ),
            MotionExpandable(
              expanded: _mode == GrabMode.SCHEDULED,
              child: Padding(
                padding: const EdgeInsets.only(top: CourseLensMetrics.space4),
                child: PaperGroup(
                  subtle: true,
                  padding: const EdgeInsets.all(12),
                  child: GrabSchedulePresetPanel(
                    refNow: _refNow,
                    selectedTime: _scheduledTime,
                    compactHeader: true,
                    onSelectedTimeChanged: (next) =>
                        setState(() => _scheduledTime = next),
                    onPickCustomDateTime: _pickScheduleDateTime,
                  ),
                ),
              ),
            ),
            const SizedBox(height: CourseLensMetrics.space5),
            FilledButton.icon(
              onPressed: () async {
                final controller = context.read<AppController>();
                final startAt = _mode == GrabMode.SCHEDULED
                    ? _scheduledTime.millisecondsSinceEpoch ~/ 1000
                    : null;
                await controller.enqueueGrab(
                  offer: widget.offer,
                  section: widget.section,
                  mode: _mode,
                  startAtEpochSeconds: startAt,
                );
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(LucideIcons.listChecks, size: 16),
              label: const Text('确认加入抢课队列'),
            ),
          ],
        ),
      ),
    );
  }
}
