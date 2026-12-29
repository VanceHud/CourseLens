import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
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
  late GrabMode _mode =
      widget.section.isFull ? GrabMode.SCAVENGE : GrabMode.IMMEDIATE;
  late DateTime _scheduledTime = DateTime.now()
      .add(const Duration(minutes: 30))
      .copyWith(second: 0, millisecond: 0, microsecond: 0);

  Future<void> _pickScheduleDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledTime,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 120)),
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

  String _formatDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final sec = widget.section;
    final tileStyle =
        CourseLensTheme.courseStyleFor(widget.offer.name, theme.brightness);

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
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: tileStyle.fill,
                borderRadius:
                    BorderRadius.circular(CourseLensMetrics.radiusSmall),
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
                    margin: const EdgeInsets.only(top: 5, right: 9),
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
              icon: switch (_mode) {
                GrabMode.IMMEDIATE => LucideIcons.zap,
                GrabMode.SCHEDULED => LucideIcons.clock,
                GrabMode.SCAVENGE => LucideIcons.radar,
              },
              message: switch (_mode) {
                GrabMode.IMMEDIATE =>
                  '启动队列后立即提交选课；若网络超时落入 RESULT_UNKNOWN，状态机将自动只查已选名单而不盲目重发写包。',
                GrabMode.SCHEDULED => '到达设定时刻前静默倒计时，到点自动发起首轮提交。',
                GrabMode.SCAVENGE =>
                  '针对当前满员教学班低频礼貌轮询（默认间隔 10 秒），一旦有人退课释放余量立即补位。',
              },
            ),
            if (_mode == GrabMode.SCHEDULED) ...<Widget>[
              const SizedBox(height: CourseLensMetrics.space4),
              PaperGroup(
                subtle: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.calendarClock,
                      size: 16,
                      color: cl.brandOnSubtle,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '开抢时间：${_formatDateTime(_scheduledTime)}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _pickScheduleDateTime,
                      child: const Text('修改'),
                    ),
                  ],
                ),
              ),
            ],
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
