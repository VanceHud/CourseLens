import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'schedule_overrides_sheet.dart';

Future<void> showScheduleSettingsSheet(BuildContext context) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => const ScheduleSettingsSheet(),
  );
}

/// 学期起始周、总周数、通用高校作息预设与官方教务作息同步抽屉。
class ScheduleSettingsSheet extends StatefulWidget {
  const ScheduleSettingsSheet({super.key});

  @override
  State<ScheduleSettingsSheet> createState() => _ScheduleSettingsSheetState();
}

class _ScheduleSettingsSheetState extends State<ScheduleSettingsSheet> {
  late SemesterStart _start;
  late int _totalWeeks;
  late List<PeriodTime> _periods;

  final TextEditingController _firstStartCtrl =
      TextEditingController(text: '08:00');
  int _lessonMinutes = 45;
  int _breakMinutes = 10;
  bool _bigMorningBreak = true;
  String _syncCampusId = '1';

  @override
  void initState() {
    super.initState();
    final ctrl = context.read<AppController>();
    _start = ctrl.semesterStart;
    _totalWeeks = ctrl.totalWeeks;
    _periods = List<PeriodTime>.of(ctrl.periodTimes);
    if (_periods.isNotEmpty) {
      _firstStartCtrl.text = _periods.first.start;
    }
    final numberedCampuses = ctrl.effectiveCampuses
        .where((c) => c.id.trim().isNotEmpty)
        .toList(growable: false);
    if (numberedCampuses.isNotEmpty) {
      _syncCampusId = numberedCampuses.first.id;
    }
    if (!ctrl.isDemoMode && ctrl.studySystemId.toLowerCase() == 'zf') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(context.read<AppController>().loadEmptyClassroomFilters());
      });
    }
  }

  @override
  void dispose() {
    _firstStartCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate() async {
    final initial = DateTime(_start.year, _start.month, _start.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035, 12, 31),
      helpText: '选择第一周星期一日期',
    );
    if (picked != null) {
      setState(() {
        _start = SemesterStart(picked.year, picked.month, picked.day);
      });
    }
  }

  void _applyPeriods(List<PeriodTime> preset, {String? campusId}) {
    if (preset.isEmpty) return;
    setState(() {
      _periods = List<PeriodTime>.of(preset);
      _firstStartCtrl.text = preset.first.start;
      if (campusId != null && campusId.trim().isNotEmpty) {
        _syncCampusId = campusId.trim();
      }
    });
  }

  Future<void> _syncFromServer(AppController controller) async {
    final synced = await controller.syncCampusBellSchedule(_syncCampusId);
    if (!mounted) return;
    if (synced.isNotEmpty) {
      setState(() {
        _periods = List<PeriodTime>.of(synced);
        _firstStartCtrl.text = synced.first.start;
      });
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(controller.statusMessage)));
  }

  void _applyQuickBuild(AppController controller) {
    final built = controller.buildQuickPeriods(
      PeriodScheduleSpec(
        firstStart: _firstStartCtrl.text.trim(),
        lessonMinutes: _lessonMinutes,
        breakMinutes: _breakMinutes,
        morningPeriods: 4,
        noonBreakMinutes: 120,
        afternoonPeriods: 4,
        eveningBreakMinutes: 90,
        periodCount: 12,
        breakOverrides: _bigMorningBreak
            ? const <PeriodBreakOverride>[
                PeriodBreakOverride(afterPeriod: 2, breakMinutes: 20),
                PeriodBreakOverride(afterPeriod: 6, breakMinutes: 20),
              ]
            : const <PeriodBreakOverride>[],
      ),
    );
    if (built.isNotEmpty) {
      setState(() => _periods = built);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final shad = context.shad;
    final activePreset = controller.activeSchoolPreset;

    final rawCampuses = controller.effectiveCampuses
        .where((c) => c.id.trim().isNotEmpty)
        .toList(growable: false);
    final campusItems = rawCampuses.isNotEmpty
        ? rawCampuses
        : const <CampusOption>[
            CampusOption(id: '1', name: '默认主校区 (1)'),
            CampusOption(id: '2', name: '分校区 (2)'),
            CampusOption(id: '3', name: '分校区 (3)'),
          ];
    final effectiveSyncCampusId = campusItems.any((c) => c.id == _syncCampusId)
        ? _syncCampusId
        : campusItems.first.id;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '学期与作息时间设置',
        subtitle: controller.scheduleTermId.isEmpty
            ? '设置开学首周周一与全天节次时刻表'
            : '当前学期：${controller.scheduleTermId}',
        isBusy: controller.isBusy,
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            ShadMetrics.space5,
            ShadMetrics.space4,
            ShadMetrics.space5,
            MediaQuery.viewInsetsOf(context).bottom + ShadMetrics.space6,
          ),
          children: <Widget>[
            if (controller.supportsLiveActivities) ...<Widget>[
              Builder(
                builder: (_) {
                  final status = controller.liveActivityStatus;
                  final (String statusLabel, Color statusColor) =
                      !status.activitiesEnabled
                          ? ('系统未授权', CourseLensTheme.warningAmber)
                          : (status.courseActivityActive
                              ? ('运行中', CourseLensTheme.successGreen)
                              : ('待命', Colors.blueGrey));
                  return ShadCard(
                    key: const Key('schedule-sheet-live-activity-row'),
                    muted: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.activity,
                          size: 17,
                          color: status.courseActivityActive
                              ? CourseLensTheme.successGreen
                              : shad.foreground,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  Text(
                                    '课表灵动岛',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: shad.foreground,
                                    ),
                                  ),
                                  StatusPill(
                                    label: statusLabel,
                                    color: statusColor,
                                    compact: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                status.courseActivityActive
                                    ? '今日课程正在灵动岛与锁屏实时倒计时'
                                    : '一键上岛显示今日课程倒计时，支持锁屏切课',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: shad.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppleGlassSwitch(
                          key: const Key('schedule-sheet-live-activity-switch'),
                          value: status.courseActivityActive,
                          semanticLabel: '今日课表灵动岛',
                          onChanged: (_) async {
                            await controller.toggleCourseLiveActivity();
                            if (!context.mounted) return;
                            final msg = controller.statusMessage.trim();
                            if (msg.isEmpty) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(content: Text(msg)));
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: ShadMetrics.space4),
            ],
            ShadCard(
              muted: true,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              controller.scheduleTermId.isEmpty
                                  ? '开学第一周周一'
                                  : '开学第一周周一（${controller.scheduleTermId}）',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: shad.mutedForeground,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _start.toString(),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: shad.foreground,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _pickStartDate,
                        icon: const Icon(LucideIcons.calendar, size: 14.5),
                        label: const Text('选择日期'),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: ShadSeparator(),
                  ),
                  Row(
                    children: <Widget>[
                      Text(
                        '学期总周数：$_totalWeeks 周',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: shad.foreground,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppleGlassSlider(
                          key: const Key('schedule-sheet-total-weeks-slider'),
                          value: _totalWeeks.clamp(12, 25).toDouble(),
                          min: 12,
                          max: 25,
                          divisions: 13,
                          label: '$_totalWeeks 周',
                          onChanged: (v) =>
                              setState(() => _totalWeeks = v.round()),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),
            ShadCard(
              muted: true,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.calendarSync,
                    size: 17,
                    color: shad.foreground,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '节假日放假与调休补课映射',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                          ),
                        ),
                        Text(
                          controller.scheduleOverrides.isEmpty
                              ? '配置国庆/五一停课或“周六补周三课”调休映射'
                              : '已配置 ${controller.scheduleOverrides.length} 条放假/调休规则',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('schedule-settings-open-overrides-btn'),
                    onPressed: () => showScheduleOverridesSheet(context),
                    icon: const Icon(LucideIcons.slidersHorizontal, size: 14),
                    label: const Text('配置'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),
            const SectionGroupLabel(
              label: '官方作息同步与常用高校预设',
            ),
            ShadCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: <Widget>[
                      LiquidGlassChoicePill(
                        compact: true,
                        icon: LucideIcons.clock,
                        label: '通用早八 12 节 (08:00)',
                        selected: false,
                        onTap: () => _applyPeriods(
                          PeriodScheduleBuilder.standard12Preset(),
                        ),
                      ),
                      LiquidGlassChoicePill(
                        compact: true,
                        icon: LucideIcons.clock,
                        label: '08:30 起 12 节',
                        selected: false,
                        onTap: () => _applyPeriods(
                          PeriodScheduleBuilder.morning830Preset(),
                        ),
                      ),
                      LiquidGlassChoicePill(
                        compact: true,
                        icon: LucideIcons.clock,
                        label: '早八 11 节紧凑',
                        selected: false,
                        onTap: () => _applyPeriods(
                          PeriodScheduleBuilder.standard11Preset(),
                        ),
                      ),
                      if (activePreset != null)
                        for (final bell in activePreset.bellPresets)
                          LiquidGlassChoicePill(
                            compact: true,
                            icon: LucideIcons.school,
                            label: bell.label,
                            selected: false,
                            onTap: () => _applyPeriods(
                              bell.buildPeriods(),
                              campusId: bell.campusIds.isNotEmpty
                                  ? bell.campusIds.first
                                  : null,
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: StyledDropdownField<String>(
                          labelText: '同步校区',
                          value: effectiveSyncCampusId,
                          items: <DropdownMenuItem<String>>[
                            for (final c in campusItems)
                              DropdownMenuItem<String>(
                                value: c.id,
                                child: Text(
                                  c.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _syncCampusId = v);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonalIcon(
                        onPressed: controller.isBusy
                            ? null
                            : () => _syncFromServer(controller),
                        icon: const Icon(LucideIcons.cloud, size: 15),
                        label: const Text('从教务同步作息'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),
            const SectionGroupLabel(
              label: '自定义一键推算全天作息表',
            ),
            ShadCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      SizedBox(
                        width: 112,
                        child: TextField(
                          controller: _firstStartCtrl,
                          decoration: const InputDecoration(
                            labelText: '首节上课',
                            hintText: '08:00',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StyledDropdownField<int>(
                          labelText: '单节时长',
                          value: _lessonMinutes,
                          items: const <DropdownMenuItem<int>>[
                            DropdownMenuItem(value: 40, child: Text('40 分钟')),
                            DropdownMenuItem(value: 45, child: Text('45 分钟')),
                            DropdownMenuItem(value: 50, child: Text('50 分钟')),
                          ],
                          onChanged: (v) =>
                              setState(() => _lessonMinutes = v ?? 45),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StyledDropdownField<int>(
                          labelText: '课间休息',
                          value: _breakMinutes,
                          items: const <DropdownMenuItem<int>>[
                            DropdownMenuItem(value: 5, child: Text('5 分钟')),
                            DropdownMenuItem(value: 10, child: Text('10 分钟')),
                            DropdownMenuItem(value: 15, child: Text('15 分钟')),
                          ],
                          onChanged: (v) =>
                              setState(() => _breakMinutes = v ?? 10),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      FilterChip(
                        label: const Text('2/6 节后 20 分钟大课间'),
                        selected: _bigMorningBreak,
                        onSelected: (v) =>
                            setState(() => _bigMorningBreak = v),
                      ),
                      FilledButton.tonal(
                        onPressed: () => _applyQuickBuild(controller),
                        child: const Text('推算 12 节时间'),
                      ),
                      TextButton(
                        onPressed: () => setState(
                          () => _periods = IcsExport.defaultPeriodTimes,
                        ),
                        child: const Text('恢复默认'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final p in _periods)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.5,
                            vertical: 4.5,
                          ),
                          decoration: BoxDecoration(
                            color: shad.muted,
                            borderRadius:
                                BorderRadius.circular(ShadMetrics.radiusSm),
                            border: Border.all(
                              color: shad.border,
                              width: ShadMetrics.borderWidth,
                            ),
                          ),
                          child: Text(
                            '第${p.period}节 ${p.start}-${p.end}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: shad.foreground,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space5),
            if (controller.isWorkerSessionActive &&
                controller.cloudCalendarConfig?.enabled == true) ...<Widget>[
              const InfoBanner(
                tone: InfoBannerTone.info,
                message: '已开启云端 WebCAL 日历订阅：保存开学日期或作息后将自动同步云端订阅源。',
              ),
              const SizedBox(height: ShadMetrics.space3),
            ],
            FilledButton.icon(
              onPressed: () async {
                await controller.saveScheduleSettings(
                  start: _start,
                  weeks: _totalWeeks,
                  periods: _periods,
                );
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(LucideIcons.check, size: 16),
              label: const Text('保存设置并重排提醒'),
            ),
          ],
        ),
      ),
    );
  }
}
