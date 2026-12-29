import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showScheduleOverridesSheet(BuildContext context) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => const ScheduleOverridesSheet(),
  );
}

/// 法定节假日放假停课与周末调休补课映射配置抽屉（同步作用于周课表、小组件、灵动岛、课前提醒与 `.ics`/WebCAL）。
class ScheduleOverridesSheet extends StatefulWidget {
  const ScheduleOverridesSheet({super.key});

  @override
  State<ScheduleOverridesSheet> createState() => _ScheduleOverridesSheetState();
}

class _ScheduleOverridesSheetState extends State<ScheduleOverridesSheet> {
  static const List<String> _dayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  ScheduleDateOverrideKind _kind = ScheduleDateOverrideKind.holiday;
  DateTime? _pickedTargetDate;
  int _sourceWeek = 5;
  int _sourceWeekday = 3;
  final TextEditingController _labelCtrl = TextEditingController();

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime dt) =>
      ScheduleOverrideResolver.formatIsoDate(dt.year, dt.month, dt.day);

  Future<void> _pickDate(AppController controller) async {
    final now = controller.now;
    final initial = _pickedTargetDate ?? DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(controller.semesterStart.year - 1, 1, 1),
      lastDate: DateTime(controller.semesterStart.year + 2, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() => _pickedTargetDate = picked);
    }
  }

  Future<void> _saveRule(AppController controller) async {
    final dt = _pickedTargetDate ?? controller.now;
    final iso = _formatDate(dt);
    final customLabel = _labelCtrl.text.trim();
    final defaultLabel = _kind == ScheduleDateOverrideKind.holiday
        ? '节假日放假停课'
        : '调休补第$_sourceWeek周${_dayLabels[_sourceWeekday - 1]}课';
    final rule = ScheduleDateOverride(
      id: 'ovr_${iso}_${_kind.name}',
      date: iso,
      kind: _kind,
      label: customLabel.isEmpty ? defaultLabel : customLabel,
      sourceWeek:
          _kind == ScheduleDateOverrideKind.makeup ? _sourceWeek : null,
      sourceWeekday:
          _kind == ScheduleDateOverrideKind.makeup ? _sourceWeekday : null,
      enabled: true,
    );
    await controller.upsertScheduleOverride(rule);
    if (!mounted) return;
    _labelCtrl.clear();
    showCourseLensSnackBar(
      context,
      '已保存日期规则：$iso（${rule.label}）',
      tone: InfoBannerTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cl = context.clColors;
    final shad = context.shad;
    final targetDate = _pickedTargetDate ?? controller.now;
    final presets =
        HolidayPresetTemplates.presetsForSemester(controller.semesterStart);
    final rules = controller.scheduleOverrides;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.84,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '节假日放假与调休补课映射',
        subtitle: '规则自动同步至周/日视图、桌面菜单栏、小组件、灵动岛、本地闹钟与日历导出',
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            ShadMetrics.space5,
            ShadMetrics.space4,
            ShadMetrics.space5,
            MediaQuery.viewInsetsOf(context).bottom + ShadMetrics.space6,
          ),
          children: <Widget>[
            const SectionGroupLabel(label: '本学期常见法定节假日模板（一键导入停课日）'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final preset in presets)
                  LiquidGlassChoicePill(
                    key: Key('holiday-preset-${preset.id}'),
                    compact: true,
                    icon: LucideIcons.calendarOff,
                    label: preset.title,
                    selected: false,
                    onTap: () async {
                      await controller.applyScheduleOverridePreset(preset.rules);
                      if (!context.mounted) return;
                      showCourseLensSnackBar(
                        context,
                        '已应用「${preset.title}」，如需周末补课可在下方添加调休映射',
                        tone: InfoBannerTone.success,
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: ShadMetrics.space4),

            const SectionGroupLabel(label: '新增单日放假停课 / 周末调休补课规则'),
            ShadCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EditorialSegmentedControl<ScheduleDateOverrideKind>(
                    selected: _kind,
                    options: const <EditorialSegmentOption<ScheduleDateOverrideKind>>[
                      EditorialSegmentOption(
                        value: ScheduleDateOverrideKind.holiday,
                        label: '放假停课',
                        icon: LucideIcons.calendarOff,
                      ),
                      EditorialSegmentOption(
                        value: ScheduleDateOverrideKind.makeup,
                        label: '调休补课',
                        icon: LucideIcons.calendarSync,
                      ),
                    ],
                    onChanged: (v) => setState(() => _kind = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _kind == ScheduleDateOverrideKind.holiday
                                  ? '放假停课公历日期'
                                  : '实际调休上课公历日期（如补课周六）',
                              style: TextStyle(
                                fontSize: 12,
                                color: shad.mutedForeground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_formatDate(targetDate)}（${_dayLabels[targetDate.weekday - 1]}）',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: shad.foreground,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('override-pick-date-btn'),
                        onPressed: () => _pickDate(controller),
                        icon: const Icon(LucideIcons.calendar, size: 14.5),
                        label: const Text('选择日期'),
                      ),
                    ],
                  ),
                  if (_kind == ScheduleDateOverrideKind.makeup) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      '该日改按哪一天的课表上课（原当日课程自动停上）：',
                      style: TextStyle(
                        fontSize: 12,
                        color: cl.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: StyledDropdownField<int>(
                            labelText: '来源教学周',
                            value: _sourceWeek.clamp(1, controller.totalWeeks),
                            items: <DropdownMenuItem<int>>[
                              for (var w = 1; w <= controller.totalWeeks; w++)
                                DropdownMenuItem<int>(
                                  value: w,
                                  child: Text('第 $w 周'),
                                ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _sourceWeek = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: StyledDropdownField<int>(
                            labelText: '来源星期',
                            value: _sourceWeekday,
                            items: <DropdownMenuItem<int>>[
                              for (var d = 1; d <= 7; d++)
                                DropdownMenuItem<int>(
                                  value: d,
                                  child: Text(_dayLabels[d - 1]),
                                ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _sourceWeekday = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _labelCtrl,
                    decoration: InputDecoration(
                      labelText: '规则备注（选填）',
                      hintText: _kind == ScheduleDateOverrideKind.holiday
                          ? '例如：国庆节放假 / 运动会停课'
                          : '例如：国庆调休补周三课',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const Key('override-save-rule-btn'),
                      onPressed: () => _saveRule(controller),
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text('添加日期规则'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),

            Row(
              children: <Widget>[
                Expanded(
                  child: SectionGroupLabel(
                    label: '已配置的放假与调休规则（${rules.length} 条）',
                  ),
                ),
                if (rules.isNotEmpty)
                  TextButton(
                    onPressed: controller.clearScheduleOverrides,
                    child: const Text('清空全部'),
                  ),
              ],
            ),
            if (rules.isEmpty)
              PaperGroup(
                subtle: true,
                padding: const EdgeInsets.all(14),
                child: Text(
                  '当前暂无调休或停课覆盖规则，课表按标准自然教学周排布。',
                  style: TextStyle(fontSize: 12.5, color: cl.textSecondary),
                ),
              )
            else
              PaperGroup(
                children: <Widget>[
                  for (final r in rules)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          StatusPill(
                            label: r.kind == ScheduleDateOverrideKind.holiday
                                ? '停课'
                                : '补课',
                            color: r.kind == ScheduleDateOverrideKind.holiday
                                ? CourseLensTheme.dangerRed
                                : CourseLensTheme.warningAmber,
                            compact: true,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${r.date} · ${r.label.isEmpty ? (r.kind == ScheduleDateOverrideKind.holiday ? "放假停课" : "调休补课") : r.label}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                    fontFeatures:
                                        CourseLensTheme.tabularFeatures,
                                  ),
                                ),
                                if (r.kind == ScheduleDateOverrideKind.makeup &&
                                    r.sourceWeek != null &&
                                    r.sourceWeekday != null)
                                  Text(
                                    '改上第 ${r.sourceWeek} 周${_dayLabels[(r.sourceWeekday! - 1).clamp(0, 6)]}的课程',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: cl.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          AppleGlassSwitch(
                            value: r.enabled,
                            semanticLabel: '启用调休规则 ${r.date}',
                            onChanged: (val) => controller.upsertScheduleOverride(
                              r.copyWith(enabled: val),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(LucideIcons.trash2, size: 15),
                            onPressed: () =>
                                controller.removeScheduleOverride(r.id),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
