import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<CustomCourseItem?> showCustomCourseSheet(
  BuildContext context, {
  CustomCourseItem? existing,
  bool draftOnly = false,
}) {
  return showShadSheet<CustomCourseItem>(
    context: context,
    builder: (_) => CustomCourseSheet(
      existing: existing,
      draftOnly: draftOnly,
    ),
  );
}

/// 添加 / 编辑自定义课程抽屉（支持单双周解析、动态节次上限与实时时间冲突预演）。
class CustomCourseSheet extends StatefulWidget {
  const CustomCourseSheet({
    super.key,
    this.existing,
    this.draftOnly = false,
  });

  final CustomCourseItem? existing;

  /// 为 `true` 时仅编辑并返回草稿，不直接写入课表（用于 AI 提案卡片确认前的编辑）。
  final bool draftOnly;

  @override
  State<CustomCourseSheet> createState() => _CustomCourseSheetState();
}

class _CustomCourseSheetState extends State<CustomCourseSheet> {
  static const List<String> _dayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  late final TextEditingController _nameCtrl =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _teacherCtrl =
      TextEditingController(text: widget.existing?.teacher ?? '');
  late final TextEditingController _locationCtrl =
      TextEditingController(text: widget.existing?.location ?? '');
  late final TextEditingController _weeksCtrl =
      TextEditingController(text: widget.existing?.weeksText ?? '1-16周');

  late int _day = widget.existing?.day ?? 1;
  late int _startPeriod = widget.existing?.startPeriod ?? 1;
  late int _endPeriod = widget.existing?.endPeriod ?? 2;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _teacherCtrl.dispose();
    _locationCtrl.dispose();
    _weeksCtrl.dispose();
    super.dispose();
  }

  CustomCourseItem _buildDraft() {
    return CustomCourseItem(
      id: widget.existing?.id ??
          'custom-${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtrl.text.trim().isEmpty ? '未命名课程' : _nameCtrl.text.trim(),
      teacher: _teacherCtrl.text.trim(),
      location: _locationCtrl.text.trim(),
      day: _day,
      startPeriod: _startPeriod,
      endPeriod: _endPeriod < _startPeriod ? _startPeriod : _endPeriod,
      weeksText:
          _weeksCtrl.text.trim().isEmpty ? '1-16周' : _weeksCtrl.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cl = context.clColors;
    final maxPeriod = math
        .max(
          12,
          math.max(
            controller.periodTimes.isEmpty
                ? 12
                : controller.periodTimes.last.period,
            _endPeriod,
          ),
        )
        .clamp(1, PeriodSpan.maxPeriod);
    final draft = _buildDraft();
    final parsedWeeks = ScheduleText.parseWeeks(draft.weeksText);
    final conflicts = controller.previewCustomCourseConflicts(draft);

    return SheetScaffold(
      title: widget.draftOnly
          ? '编辑自定义课程提案'
          : (widget.existing == null ? '添加自定义课程' : '编辑自定义课程'),
      subtitle: widget.draftOnly
          ? '修改后将更新聊天中的确认卡片，点击卡片确认后才写入课表'
          : '支持单双周解析与实时课表冲突预演',
      trailing: (widget.existing == null || widget.draftOnly)
          ? null
          : TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cl.danger),
              onPressed: () async {
                await controller.removeCustomCourse(widget.existing!.id);
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(LucideIcons.trash2, size: 15),
              label: const Text('删除'),
            ),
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
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: '课程名称 *',
                prefixIcon: Icon(LucideIcons.bookOpen, size: 15.5),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final stack = constraints.maxWidth < 400;
                final teacherField = TextField(
                  controller: _teacherCtrl,
                  decoration: const InputDecoration(
                    labelText: '任课教师（选填）',
                    prefixIcon: Icon(LucideIcons.user, size: 15.5),
                  ),
                  onChanged: (_) => setState(() {}),
                );
                final locField = TextField(
                  controller: _locationCtrl,
                  decoration: const InputDecoration(
                    labelText: '上课教室（选填）',
                    prefixIcon: Icon(LucideIcons.mapPin, size: 15.5),
                  ),
                  onChanged: (_) => setState(() {}),
                );
                if (stack) {
                  return Column(
                    children: <Widget>[
                      teacherField,
                      const SizedBox(height: 10),
                      locField,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: teacherField),
                    const SizedBox(width: 10),
                    Expanded(child: locField),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: StyledDropdownField<int>(
                    labelText: '星期',
                    value: _day.clamp(1, 7),
                    items: <DropdownMenuItem<int>>[
                      for (var d = 1; d <= 7; d++)
                        DropdownMenuItem(
                          value: d,
                          child: Text(_dayLabels[d - 1]),
                        ),
                    ],
                    onChanged: (v) => setState(() => _day = v ?? 1),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StyledDropdownField<int>(
                    labelText: '开始',
                    value: _startPeriod.clamp(1, maxPeriod),
                    items: <DropdownMenuItem<int>>[
                      for (var p = 1; p <= maxPeriod; p++)
                        DropdownMenuItem(
                          value: p,
                          child: Text(
                            '第 $p 节起',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      final next = v ?? 1;
                      setState(() {
                        _startPeriod = next;
                        if (_endPeriod < next) _endPeriod = next;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StyledDropdownField<int>(
                    labelText: '结束',
                    value: _endPeriod.clamp(_startPeriod, maxPeriod),
                    items: <DropdownMenuItem<int>>[
                      for (var p = _startPeriod; p <= maxPeriod; p++)
                        DropdownMenuItem(
                          value: p,
                          child: Text(
                            '至第 $p 节',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => _endPeriod = v ?? _startPeriod),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _weeksCtrl,
              decoration: InputDecoration(
                labelText: '上课周次（如 1-16周、1-15周(单)、2,4,6-10周）',
                prefixIcon: const Icon(LucideIcons.calendarRange, size: 15.5),
                helperText: parsedWeeks == null
                    ? '未识别格式，将按 1-16 周回退'
                    : '已解析 ${parsedWeeks.weeks.length} 个上课周：${(parsedWeeks.weeks.toList()..sort()).join(", ")}',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (conflicts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              InfoBanner(
                tone: InfoBannerTone.danger,
                message:
                    '检测到 ${conflicts.length} 处课表冲突（${conflicts.first.weeksText}），保存后将在周视图中并排泳道标红提醒。',
              ),
            ],
            const SizedBox(height: CourseLensMetrics.space5),
            FilledButton.icon(
              onPressed: _nameCtrl.text.trim().isEmpty
                  ? null
                  : () async {
                      final latestDraft = _buildDraft();
                      if (widget.draftOnly) {
                        if (context.mounted) {
                          Navigator.of(context).pop(latestDraft);
                        }
                        return;
                      }
                      await controller.upsertCustomCourse(latestDraft);
                      if (context.mounted) {
                        Navigator.of(context).pop(latestDraft);
                      }
                    },
              icon: const Icon(LucideIcons.check, size: 16),
              label: Text(widget.draftOnly ? '更新提案草稿' : '保存至课表'),
            ),
          ],
        ),
      ),
    );
  }
}
