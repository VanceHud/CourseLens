import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../core/active_tab_controller.dart';
import '../core/folded_settings_button.dart';
import '../core/motion.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../courses/schedule_sandbox_sheet.dart';
import '../schedule/custom_course_sheet.dart';
import '../schedule/free_slot_matcher_sheet.dart';
import '../schedule/schedule_overrides_sheet.dart';
import '../schedule/schedule_settings_sheet.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'apple_glass.dart';

enum _AppleScheduleViewMode { week, day, list }

enum _AppleClassPulseKind { ongoing, upcoming, finished, empty }

class _AppleTodayClassPulse {
  const _AppleTodayClassPulse({
    required this.kind,
    required this.headline,
    required this.subline,
    this.item,
    this.isConflicting = false,
  });

  final _AppleClassPulseKind kind;
  final String headline;
  final String subline;
  final ScheduleDisplayItem? item;
  final bool isConflicting;
}

class _AppleUpcomingExamPulse {
  const _AppleUpcomingExamPulse({
    required this.exam,
    required this.daysLeft,
    required this.countdownText,
  });

  final ExamEntry exam;
  final int daysLeft;
  final String countdownText;
}

String _formatAppleDetailLocation(String campusRaw, String locationRaw) {
  final campus = campusRaw.trim();
  final loc = locationRaw.trim();
  if (campus.isEmpty) return loc;
  if (loc.isEmpty) return campus;
  if (loc.startsWith(campus) || loc.contains(campus)) return loc;
  return '$campus · $loc';
}

/// Apple Liquid Glass 专属「课表」主屏幕：
/// - 悬浮液态玻璃周次控制胶囊、视图分段切换（周视图 / 日视图 / 列表视图）、快捷操作胶囊与今日概览条；
/// - 严格遵循 Apple Liquid Glass HIG：课表网格与单个课程块采用轻盈半透明着色与锐利排版，
///   绝不在网格单元格内堆叠重度 `BackdropFilter`，保障 120fps 丝滑滚动与高对比度可读性；
/// - 100% 复用 [AppController]、[CustomCourseSheet]、[ScheduleSettingsSheet] 与 `.ics` 导出流程。
class AppleScheduleScreen extends StatefulWidget {
  const AppleScheduleScreen({super.key});

  @override
  State<AppleScheduleScreen> createState() => _AppleScheduleScreenState();
}

class _AppleScheduleScreenState extends State<AppleScheduleScreen> {
  static const List<String> _weekdayNames = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  static const List<String> _weekdayShort = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);
  _AppleScheduleViewMode _viewMode = _AppleScheduleViewMode.week;
  int? _focusedDayOfWeek;
  bool _showWeekStrip = false;
  int? _lastRenderedWeek;
  int _weekSlideDirection = 0;
  int _daySlideDirection = 0;
  int _viewModeSlideDirection = 0;
  double _refreshTurns = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_handleScroll);
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients) return;
    final offset = _scrollCtrl.offset;
    final current = _isScrolledNotifier.value;
    final next = current ? offset > 4.0 : offset > 18.0;
    if (next != current) {
      _isScrolledNotifier.value = next;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_handleScroll);
    _scrollCtrl.dispose();
    _isScrolledNotifier.dispose();
    super.dispose();
  }

  void _selectFocusedDay(int nextDay, int fallbackCurrentDay) {
    final prevDay = (_focusedDayOfWeek ?? fallbackCurrentDay).clamp(1, 7);
    _daySlideDirection = nextDay.compareTo(prevDay);
    _focusedDayOfWeek = nextDay;
  }

  DateTime _dateForCell(SemesterStart start, int week, int dayOfWeek) {
    return DateTime.utc(
      start.year,
      start.month,
      start.day + (week - 1) * 7 + (dayOfWeek - 1),
    );
  }

  bool _isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  double? _computeCurrentTimeOffsetY({
    required DateTime now,
    required List<PeriodTime> periods,
    required double rowHeight,
    required int maxPeriod,
  }) {
    if (periods.isEmpty) return null;
    final sorted = List<PeriodTime>.of(periods)
      ..sort((a, b) => a.period.compareTo(b.period));
    final firstStart = ClockText.parseMinutes(sorted.first.start);
    final lastEnd = ClockText.parseMinutes(sorted.last.end);
    if (firstStart == null || lastEnd == null) return null;

    final nowMin = now.hour * 60 + now.minute;
    if (nowMin < firstStart || nowMin > lastEnd) return null;

    for (var i = 0; i < sorted.length; i++) {
      final p = sorted[i];
      if (p.period > maxPeriod) break;
      final startMin = ClockText.parseMinutes(p.start);
      final endMin = ClockText.parseMinutes(p.end);
      if (startMin == null || endMin == null || endMin <= startMin) continue;

      if (nowMin >= startMin && nowMin <= endMin) {
        final fraction = (nowMin - startMin) / (endMin - startMin);
        return ((p.period - 1) + fraction) * rowHeight;
      }
      if (i + 1 < sorted.length) {
        final nextStart = ClockText.parseMinutes(sorted[i + 1].start);
        if (nextStart != null && nowMin > endMin && nowMin < nextStart) {
          return p.period * rowHeight;
        }
      }
    }
    return null;
  }

  _AppleTodayClassPulse _computeTodayPulse(
    AppController controller,
    Map<int, PeriodTime> periodMap,
  ) {
    final now = controller.now;
    final targetWeek = controller.actualCurrentWeek;
    if (targetWeek == null) {
      return const _AppleTodayClassPulse(
        kind: _AppleClassPulseKind.empty,
        headline: '今日不在本学期教学周内',
        subline: '可自由浏览各周课表或切换学期',
      );
    }
    final activeItems = controller.activeDisplayItemsForWeek(targetWeek);
    final conflicts = controller.conflictingIndicesForWeek(targetWeek);
    final todayDay = now.weekday.clamp(1, 7);

    final todayItems = <(int index, ScheduleDisplayItem item)>[];
    for (var i = 0; i < activeItems.length; i++) {
      if (activeItems[i].ics.day == todayDay) {
        todayItems.add((i, activeItems[i]));
      }
    }
    todayItems.sort(
      (a, b) => a.$2.ics.startPeriod.compareTo(b.$2.ics.startPeriod),
    );

    if (todayItems.isEmpty) {
      return const _AppleTodayClassPulse(
        kind: _AppleClassPulseKind.empty,
        headline: '今日无排课',
        subline: '留给自习、阅读或自由安排',
      );
    }

    final nowMin = now.hour * 60 + now.minute;
    for (final (idx, item) in todayItems) {
      final startClock = periodMap[item.ics.startPeriod]?.start ?? '';
      final endClock = periodMap[item.ics.endPeriod]?.end ?? '';
      final startMin = ClockText.parseMinutes(startClock);
      final endMin = ClockText.parseMinutes(endClock);

      if (startMin != null &&
          endMin != null &&
          nowMin >= startMin &&
          nowMin <= endMin) {
        final remain = endMin - nowMin;
        final loc = item.ics.location.trim();
        return _AppleTodayClassPulse(
          kind: _AppleClassPulseKind.ongoing,
          headline: '正在上课 · ${item.ics.name}',
          subline: <String>[
            '剩余 $remain 分钟（至 $endClock）',
            if (loc.isNotEmpty) loc,
          ].join(' · '),
          item: item,
          isConflicting: conflicts.contains(idx),
        );
      }

      if (startMin != null && nowMin < startMin) {
        final loc = item.ics.location.trim();
        return _AppleTodayClassPulse(
          kind: _AppleClassPulseKind.upcoming,
          headline: '下节 · ${item.ics.name}',
          subline: <String>[
            '$startClock–${endClock.isEmpty ? '--:--' : endClock}',
            '第 ${item.ics.startPeriod}-${item.ics.endPeriod} 节',
            if (loc.isNotEmpty) loc,
          ].join(' · '),
          item: item,
          isConflicting: conflicts.contains(idx),
        );
      }
    }

    return _AppleTodayClassPulse(
      kind: _AppleClassPulseKind.finished,
      headline: '今日 ${todayItems.length} 节课已全部结束',
      subline: '可提前浏览明日排课或近期考试安排',
    );
  }

  _AppleUpcomingExamPulse? _findNearestUpcomingExam(AppController controller) {
    final now = controller.now;
    final todayDays = CivilDate.daysFromCivil(now.year, now.month, now.day);
    _AppleUpcomingExamPulse? best;
    for (final exam in controller.exams) {
      final date = ExamDates.of(exam);
      if (date == null) continue;
      final (y, m, d) = date;
      final diff = CivilDate.daysFromCivil(y, m, d) - todayDays;
      if (diff < 0) continue;
      if (best == null || diff < best.daysLeft) {
        best = _AppleUpcomingExamPulse(
          exam: exam,
          daysLeft: diff,
          countdownText: diff == 0 ? '今天开考' : '$diff 天后',
        );
      }
    }
    return best;
  }

  Future<void> _confirmAndExportIcs(
    BuildContext context,
    AppController controller,
  ) async {
    final preview = controller.previewScheduleIcsExport();
    if (!preview.hasClasses && !preview.hasExams) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('当前课表为空，暂无可导出的排课条目')),
        );
      return;
    }

    final firstClock = controller.periodTimes.firstOrNull?.start ?? '08:00';
    final termLabel = controller.scheduleTermId.isEmpty
        ? '当前学期'
        : controller.scheduleTermId;
    var includeExams = preview.hasExams;
    var includeAlarms = true;

    final action = await showShadGlassDialog<String>(
      context: context,
      maxWidth: 460,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final cl = dialogCtx.clColors;
          final totalEvents =
              preview.totalEventCount(includeExams: includeExams);
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '确认导出 .ics 日历文件',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: cl.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '请核对开学首周日期与作息节次，避免导入系统日历后日期偏移。',
                  style: TextStyle(
                    fontSize: 12.8,
                    height: 1.48,
                    color: cl.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                LabeledValueRow(
                  label: '导出学期',
                  value: termLabel,
                  tabular: true,
                ),
                LabeledValueRow(
                  label: '第 1 周周一',
                  value: controller.semesterStart.toString(),
                  tabular: true,
                ),
                LabeledValueRow(
                  label: '总周数 / 作息',
                  value:
                      '${controller.totalWeeks} 周 · ${controller.periodTimes.length} 节（首节 $firstClock）',
                  tabular: true,
                ),
                LabeledValueRow(
                  label: '课程日程',
                  value:
                      '${preview.classEntryCount} 门次（${preview.classEventCount} 节）',
                  tabular: true,
                ),
                LabeledValueRow(
                  label: '考试日程',
                  value: preview.hasExams
                      ? (includeExams
                          ? '${preview.examEventCount} 场考试'
                          : '已排除（共 ${preview.examEventCount} 场）')
                      : '暂无已同步考期',
                  tabular: true,
                ),
                LabeledValueRow(
                  label: '预计写入总计',
                  value: '$totalEvents 条日历事件',
                  tabular: true,
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('ics-include-exams-checkbox'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('包含考试安排'),
                  subtitle: Text(
                    preview.hasExams
                        ? '将 ${preview.examEventCount} 场考试时间、考场与座位写入日历'
                        : '当前暂无已同步的考试安排',
                  ),
                  value: includeExams,
                  onChanged: preview.hasExams
                      ? (v) => setDialogState(() => includeExams = v ?? false)
                      : null,
                ),
                CheckboxListTile(
                  key: const Key('ics-include-alarms-checkbox'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('写入日历提醒（VALARM）'),
                  subtitle: Text(
                    '课前 ${controller.reminderLeadMinutes} 分钟 · 考前 1 天与 1 小时提醒',
                  ),
                  value: includeAlarms,
                  onChanged: (v) =>
                      setDialogState(() => includeAlarms = v ?? true),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(dialogCtx).pop('settings'),
                      child: const Text('调整开学日期/作息'),
                    ),
                    LiquidGlassButton(
                      compact: true,
                      height: 36,
                      style: LiquidGlassButtonStyle.clear,
                      enableBlur: false,
                      enableShader: false,
                      label: '取消',
                      onPressed: () => Navigator.of(dialogCtx).pop('cancel'),
                    ),
                    LiquidGlassButton(
                      compact: true,
                      height: 36,
                      style: LiquidGlassButtonStyle.prominent,
                      enableBlur: false,
                      enableShader: false,
                      icon: LucideIcons.share,
                      label: '确认导出 .ics',
                      onPressed: () => Navigator.of(dialogCtx).pop('export'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    if (!context.mounted) return;
    if (action == 'settings') {
      await showScheduleSettingsSheet(context);
      return;
    }
    if (action == 'export') {
      final saved = await controller.exportScheduleIcs(
        includeExams: includeExams,
        includeAlarms: includeAlarms,
        classAlarmLeadMinutes: controller.reminderLeadMinutes,
      );
      if (saved != null && context.mounted) {
        showCourseLensSnackBar(
          context,
          '已成功导出日历：$saved',
          tone: InfoBannerTone.success,
        );
      }
    }
  }

  Future<void> _toggleCourseLiveActivity(
    BuildContext context,
    AppController controller,
  ) async {
    await controller.toggleCourseLiveActivity();
    if (!context.mounted) return;
    final msg = controller.statusMessage.trim();
    if (msg.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 课程详情液态玻璃抽屉（完整保留属性明细与自定义课程编辑/删除能力）。
  void _showEntryDetail(
    BuildContext context,
    AppController controller,
    ScheduleDisplayItem item,
    bool isConflicting,
  ) {
    final entry = item.ics;
    final src = item.scheduleEntry;
    final matchingCustom = item.customCourse;
    final startClock = controller.periodTimes
        .where((p) => p.period == entry.startPeriod)
        .firstOrNull
        ?.start;
    final endClock = controller.periodTimes
        .where((p) => p.period == entry.endPeriod)
        .firstOrNull
        ?.end;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      sheetAnimationStyle: CourseLensMotion.of(context).sheetAnimationStyle,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final cl = sheetCtx.clColors;
        final glass = sheetCtx.liquidGlass;
        final tileStyle = CourseLensTheme.courseStyleFor(
          entry.name,
          theme.brightness,
          isActive: item.isCurrentWeek,
        );

        final detailRows = <Widget>[
          if (item.isSandbox)
            const LabeledValueRow(
              icon: LucideIcons.layers,
              label: '图层状态',
              value: '选课沙盘候选（仅本地预演，未提交教务）',
            ),
          if (item.isMakeup)
            LabeledValueRow(
              icon: LucideIcons.calendarSync,
              label: '调休安排',
              value: item.makeupLabel,
            ),
          LabeledValueRow(
            icon: LucideIcons.clock,
            label: '星期与节次',
            value:
                '${_weekdayNames[(entry.day - 1).clamp(0, 6)]} · 第 ${entry.startPeriod}-${entry.endPeriod} 节'
                '${startClock != null && endClock != null ? ' ($startClock-$endClock)' : ''}',
            tabular: true,
          ),
          if (entry.location.isNotEmpty ||
              (src?.campus ?? '').trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.mapPin,
              label: '上课地点',
              value: _formatAppleDetailLocation(
                src?.campus ?? '',
                entry.location,
              ),
            ),
          if (entry.teacher.isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.user,
              label: '任课教师',
              value: entry.teacher,
            ),
          LabeledValueRow(
            icon: LucideIcons.calendarRange,
            label: '上课周次',
            value: entry.weeksText.isEmpty
                ? '第 ${entry.weeks.join(", ")} 周'
                : entry.weeksText,
          ),
          if (src != null && src.courseCode.trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.tag,
              label: '课程代码',
              value: src.courseCode,
              tabular: true,
            ),
          if (src != null && src.credits.trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.graduationCap,
              label: '学分',
              value: src.credits,
              tabular: true,
            ),
          if (src != null && src.courseCategory.trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.layers,
              label: '课程性质',
              value: src.courseCategory,
            ),
          if (src != null && src.assessment.trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.clipboardCheck,
              label: '考核方式',
              value: src.assessment,
            ),
          if (src != null && src.teachingClass.trim().isNotEmpty)
            LabeledValueRow(
              icon: LucideIcons.users,
              label: '教学班',
              value: src.teachingClass,
            ),
        ];

        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: CourseLensMetrics.sheetMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: LiquidGlassSurface(
                variant: LiquidGlassVariant.regular,
                blurSigma: glass.modalBlurSigma,
                tintColor: glass.elevatedTint,
                borderRadius: BorderRadius.circular(glass.radiusSheet),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 38,
                          height: 4.5,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: cl.textTertiary.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: ShapeDecoration(
                          color: tileStyle.fill.withValues(
                            alpha: glass.isDark ? 0.72 : 0.88,
                          ),
                          shape: CourseLensTheme.adaptiveRoundedShape(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Container(
                                  width: 3.5,
                                  height: 22,
                                  margin: const EdgeInsets.only(top: 2),
                                  decoration: BoxDecoration(
                                    color: tileStyle.accent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    entry.name,
                                    style:
                                        theme.textTheme.titleLarge?.copyWith(
                                      fontSize: 18.5,
                                      fontWeight: FontWeight.w700,
                                      color: tileStyle.titleColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (src != null && src.credits.trim().isNotEmpty ||
                                src?.isRetake == true ||
                                !item.isCurrentWeek ||
                                isConflicting) ...<Widget>[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: <Widget>[
                                  if (src != null &&
                                      src.credits.trim().isNotEmpty)
                                    StatusPill(
                                      label: '${src.credits} 学分',
                                      color: glass.accent,
                                      compact: true,
                                    ),
                                  if (src?.isRetake == true)
                                    StatusPill(
                                      label: '重修',
                                      color: glass.systemOrange,
                                      compact: true,
                                    ),
                                  if (!item.isCurrentWeek)
                                    const StatusPill(
                                      label: '非本周',
                                      color: Colors.blueGrey,
                                      compact: true,
                                    ),
                                  if (isConflicting)
                                    StatusPill(
                                      label: '时段冲突',
                                      color: glass.systemRed,
                                      icon: LucideIcons.circleAlert,
                                      compact: true,
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      LiquidGlassSurface(
                        variant: LiquidGlassVariant.card,
                        elevationShadow: false,
                        borderRadius: BorderRadius.circular(14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        child: Column(
                          children: <Widget>[
                            for (var i = 0; i < detailRows.length; i++) ...<Widget>[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.5,
                                  color: glass.separator,
                                ),
                              detailRows[i],
                            ],
                          ],
                        ),
                      ),
                      if (matchingCustom != null) ...<Widget>[
                        const SizedBox(height: 16),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: LiquidGlassButton(
                                style: LiquidGlassButtonStyle.prominent,
                                enableBlur: false,
                                enableShader: false,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  showCustomCourseSheet(
                                    context,
                                    existing: matchingCustom,
                                  );
                                },
                                icon: LucideIcons.pencil,
                                label: '编辑自定义课程',
                              ),
                            ),
                            const SizedBox(width: 10),
                            LiquidGlassButton(
                              style: LiquidGlassButtonStyle.destructive,
                              enableBlur: false,
                              enableShader: false,
                              onPressed: () async {
                                Navigator.of(sheetCtx).pop();
                                await controller
                                    .removeCustomCourse(matchingCustom.id);
                              },
                              icon: LucideIcons.trash2,
                              label: '删除',
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleRefresh(AppController controller) {
    if (controller.isBusy) return;
    if (CourseLensMotion.of(context).allowsTransform) {
      setState(() => _refreshTurns += 1.0);
    }
    controller.loadSchedule(forceRefresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        if (_lastRenderedWeek != null &&
            _lastRenderedWeek != controller.currentWeek) {
          _weekSlideDirection =
              controller.currentWeek.compareTo(_lastRenderedWeek!);
        }
        _lastRenderedWeek = controller.currentWeek;

        final activeEntries = controller.entriesForWeek(controller.currentWeek);
        final gridItems =
            controller.gridDisplayItemsForWeek(controller.currentWeek);
        final placements = controller.weekPlacements(controller.currentWeek);
        final conflicts = controller.conflictsForWeek(controller.currentWeek);
        final conflictingSet =
            controller.conflictingIndicesForWeek(controller.currentWeek);
        final periodMap = <int, PeriodTime>{
          for (final p in controller.periodTimes) p.period: p,
        };
        final todayPulse = _computeTodayPulse(controller, periodMap);
        final examPulse = _findNearestUpcomingExam(controller);
        final cl = context.clColors;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isSplitDesktop =
                  width >= CourseLensMetrics.splitViewBreakpoint;
              final isDesktop = width > CourseLensMetrics.desktopBreakpoint;
              final isNarrow = width < CourseLensMetrics.narrowBreakpoint;
              final horizontalPad = isNarrow ? 14.0 : 24.0;
              final bottomPad = isDesktop
                  ? 36.0
                  : 112.0 + MediaQuery.paddingOf(context).bottom;
              final Widget scrollView = RepaintBoundary(
                child: RefreshIndicator.adaptive(
                  onRefresh: () => controller.loadSchedule(forceRefresh: true),
                  child: ListView(
                    controller: _scrollCtrl,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      2,
                      horizontalPad,
                      bottomPad,
                    ),
                    children: <Widget>[
                      if (controller.isLoadingSchedule &&
                          controller.schedule.entries.isEmpty &&
                          controller.customCourses.isEmpty) ...<Widget>[
                        LiquidGlassSurface(
                          variant: LiquidGlassVariant.card,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 26,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                '正在按需加载课表...',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: cl.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ] else if (!controller.isDemoMode &&
                          !controller.hasLoadedSchedule &&
                          controller.schedule.entries.isEmpty &&
                          controller.customCourses.isEmpty &&
                          (controller.isOfflineReadOnly ||
                              controller.isServerUnreachable)) ...<Widget>[
                        LiquidGlassSurface(
                          key: const Key('apple-schedule-offline-uncached-card'),
                          variant: LiquidGlassVariant.card,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 24,
                          ),
                          child: CourseLensEmptyState(
                            icon: LucideIcons.wifiOff,
                            title: '当前无法连接教务拉取课表',
                            subtitle:
                                '本学期尚未在本机保存课表缓存。你仍可先添加自定义课程，或连接网络 / 校园网 VPN 后点击重试同步。',
                            action: Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: <Widget>[
                                LiquidGlassButton(
                                  style: LiquidGlassButtonStyle.prominent,
                                  enableBlur: false,
                                  enableShader: false,
                                  onPressed: controller.isBusy
                                      ? null
                                      : (controller.isOfflineReadOnly
                                          ? () => controller.openSettings(
                                                section:
                                                    SettingsSectionTarget.login,
                                              )
                                          : () => _handleRefresh(controller)),
                                  icon: controller.isOfflineReadOnly
                                      ? LucideIcons.logIn
                                      : LucideIcons.refreshCw,
                                  label: controller.isOfflineReadOnly
                                      ? '去连接登录'
                                      : '重试同步课表',
                                ),
                                LiquidGlassButton(
                                  enableBlur: false,
                                  enableShader: false,
                                  onPressed: () =>
                                      showCustomCourseSheet(context),
                                  icon: LucideIcons.plus,
                                  label: '添加自定义课程',
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (conflicts.isNotEmpty) ...<Widget>[
                        _buildConflictAlert(activeEntries, conflicts),
                        const SizedBox(height: 10),
                      ],
                      if (!isSplitDesktop) ...<Widget>[
                        _buildMobileTodayGlanceStrip(
                          context,
                          controller,
                          todayPulse: todayPulse,
                          examPulse: examPulse,
                        ),
                        const SizedBox(height: 8),
                      ],
                      MotionContentSwitcher(
                        direction: _viewModeSlideDirection,
                        clipBehavior: Clip.hardEdge,
                        child: KeyedSubtree(
                          key: ValueKey<String>('${isSplitDesktop}_$_viewMode'),
                          child: switch (_viewMode) {
                            _AppleScheduleViewMode.week => isSplitDesktop
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Expanded(
                                        child: _buildTimetableSurface(
                                          context,
                                          controller,
                                          gridItems: gridItems,
                                          placements: placements,
                                          conflictingSet: conflictingSet,
                                          activeCount: activeEntries.length,
                                          isSplitDesktop: true,
                                        ),
                                      ),
                                      const SizedBox(width: 18),
                                      SizedBox(
                                        width: 324,
                                        child: _buildDesktopTodayRail(
                                          context,
                                          controller,
                                          gridItems: gridItems,
                                          conflictingSet: conflictingSet,
                                          activeCount: activeEntries.length,
                                          periodMap: periodMap,
                                          todayPulse: todayPulse,
                                          examPulse: examPulse,
                                        ),
                                      ),
                                    ],
                                  )
                                : _buildTimetableSurface(
                                    context,
                                    controller,
                                    gridItems: gridItems,
                                    placements: placements,
                                    conflictingSet: conflictingSet,
                                    activeCount: activeEntries.length,
                                    isSplitDesktop: false,
                                  ),
                            _AppleScheduleViewMode.day => _buildDayAgendaView(
                                context,
                                controller,
                                gridItems,
                                conflictingSet,
                                activeEntries.length,
                              ),
                            _AppleScheduleViewMode.list => _buildWeekListView(
                                context,
                                controller,
                                gridItems,
                                conflictingSet,
                                activeEntries.length,
                                periodMap,
                              ),
                          },
                        ),
                      ),
                      if (controller.practicalCourses.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 16),
                        _buildPracticalCoursesSection(
                          context,
                          controller.practicalCourses,
                        ),
                      ],
                    ],
                  ),
                ),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      isNarrow ? 6 : 10,
                      horizontalPad,
                      isNarrow ? 4 : 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        StatusHeaderBanner(
                          isDemoMode: controller.isDemoMode,
                          schoolName: controller.schoolName,
                          studentName: controller.identity.name,
                          studentId: controller.identity.studentId,
                          statusMessage: controller.statusMessage,
                          isBusy: controller.isBusy,
                          showIdentityStrip: false,
                        ),
                        _buildLiquidGlassToolbar(
                          context,
                          controller,
                          isNarrow: isNarrow,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: isNarrow
                        ? ValueListenableBuilder<bool>(
                            valueListenable: _isScrolledNotifier,
                            child: scrollView,
                            builder: (_, isScrolled, child) =>
                                AppleScrollEdgeContainer(
                              isScrolled: isScrolled,
                              child: child!,
                            ),
                          )
                        : scrollView,
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  /// Apple Calendar 风格课表顶栏：
  /// - iOS 窄屏：统一 40pt 液态玻璃主控制行（周次胶囊 + 回到本周胶囊 + `[ + | ⚙ | ••• ]` 合并胶囊）+ 完整净空分段条；
  /// - macOS 宽屏：统一单行 36pt Toolbar（左周次、中分段、右非本周/学期/操作胶囊组）。
  Widget _buildLiquidGlassToolbar(
    BuildContext context,
    AppController controller, {
    required bool isNarrow,
  }) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final actualWeek = controller.actualCurrentWeek;
    final isOnActualWeek =
        actualWeek != null && controller.currentWeek == actualWeek;
    final cacheAge = controller.formatCacheAgeLabel(
      AcademicCacheKind.schedule,
      subKey: controller.scheduleTermId,
    );
    final showOfflineCacheBadge = !controller.isDemoMode &&
        cacheAge != null &&
        (controller.isOfflineReadOnly || controller.isServerUnreachable);
    final pillHeight = AppleToolbarMetrics.pillHeight(isNarrow: isNarrow);
    final stepSize = isNarrow ? 34.0 : 30.0;

    final weekCapsule = LiquidGlassPill(
      key: const Key('apple-schedule-week-capsule'),
      variant: LiquidGlassVariant.regular,
      allowNativeGlass: true,
      interactive: false,
      padding: EdgeInsets.symmetric(horizontal: isNarrow ? 3 : 3, vertical: 2),
      height: pillHeight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _CapsuleIconStepButton(
            key: const Key('apple-schedule-prev-week'),
            tooltip: '上一周',
            icon: LucideIcons.chevronLeft,
            size: stepSize,
            onPressed: controller.currentWeek > 1
                ? () => controller.setCurrentWeek(controller.currentWeek - 1)
                : null,
          ),
          Flexible(
            child: Semantics(
              button: true,
              label: '展开或收起周次选择',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('apple-schedule-week-selector'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _showWeekStrip = !_showWeekStrip),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isNarrow ? 4 : 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: MotionContentSwitcher(
                            direction: _weekSlideDirection,
                            slideFraction: 0.08,
                            alignment: Alignment.center,
                            clipBehavior: Clip.hardEdge,
                            child: Text(
                              isNarrow
                                  ? '第 ${controller.currentWeek} 周'
                                  : '第 ${controller.currentWeek} / ${controller.totalWeeks} 周',
                              key: ValueKey<int>(controller.currentWeek),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isNarrow ? 14.5 : 14.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: cl.textPrimary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ),
                        ),
                        if (isOnActualWeek) ...<Widget>[
                          const SizedBox(width: 5),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: glass.systemGreen,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                        const SizedBox(width: 2.5),
                        AnimatedRotation(
                          turns: _showWeekStrip ? 0.5 : 0.0,
                          duration: motion.fast,
                          curve: motion.enterCurve,
                          child: Icon(
                            LucideIcons.chevronDown,
                            size: 13.5,
                            color: cl.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _CapsuleIconStepButton(
            key: const Key('apple-schedule-next-week'),
            tooltip: '下一周',
            icon: LucideIcons.chevronRight,
            size: stepSize,
            onPressed: controller.currentWeek < controller.totalWeeks
                ? () => controller.setCurrentWeek(controller.currentWeek + 1)
                : null,
          ),
        ],
      ),
    );

    final jumpToActualWeekPill = (actualWeek != null && !isOnActualWeek)
        ? LiquidGlassButton(
            key: const Key('apple-schedule-jump-today-week'),
            style: LiquidGlassButtonStyle.prominent,
            compact: true,
            height: pillHeight,
            minWidth: isNarrow ? pillHeight : null,
            tintColor: glass.accent,
            foregroundColor: Colors.white,
            allowNativeGlass: true,
            useNativeControl: true,
            enableBlur: false,
            enableShader: false,
            padding: EdgeInsets.symmetric(
              horizontal: isNarrow ? 10 : 12,
              vertical: 4,
            ),
            tooltip: '回到本周 (第$actualWeek周)',
            onPressed: controller.jumpToActualCurrentWeek,
            icon: isNarrow ? null : LucideIcons.calendarDays,
            sfSymbol: isNarrow ? null : 'calendar',
            label: isNarrow ? '今' : '本周',
          )
        : null;

    final viewSegmented = LiquidGlassSegmentedControl<_AppleScheduleViewMode>(
      key: const Key('apple-schedule-view-toggle'),
      expand: isNarrow,
      compact: true,
      toolbarStyle: !isNarrow,
      height: isNarrow ? null : 36.0,
      selected: _viewMode,
      onChanged: (mode) {
        setState(() {
          _viewModeSlideDirection = mode.index.compareTo(_viewMode.index);
          _viewMode = mode;
          if (mode == _AppleScheduleViewMode.day) {
            _focusedDayOfWeek ??= controller.now.weekday.clamp(1, 7);
          }
        });
      },
      options: const <LiquidGlassSegmentOption<_AppleScheduleViewMode>>[
        LiquidGlassSegmentOption<_AppleScheduleViewMode>(
          value: _AppleScheduleViewMode.week,
          label: '周视图',
        ),
        LiquidGlassSegmentOption<_AppleScheduleViewMode>(
          value: _AppleScheduleViewMode.day,
          label: '日视图',
        ),
        LiquidGlassSegmentOption<_AppleScheduleViewMode>(
          value: _AppleScheduleViewMode.list,
          label: '列表视图',
        ),
      ],
    );

    // 移动端合并式玻璃操作胶囊：`[ + | ⚙ | ••• ]`（把非本周、学期、刷新、作息、导出优雅收进 Apple Pull-Down 菜单）
    final narrowActionCluster = AppleToolbarGlassCluster(
      height: pillHeight,
      children: <Widget>[
        AppleToolbarActionItem(
          key: const Key('apple-schedule-add-custom'),
          tooltip: '添加自定义课',
          icon: LucideIcons.plus,
          onPressed: () => showCustomCourseSheet(context),
        ),
        if (MediaQuery.sizeOf(context).width <=
            CourseLensMetrics.desktopBreakpoint) ...<Widget>[
          const AppleToolbarDivider(),
          const FoldedSettingsToolbarButton(appleToolbarStyle: true),
        ],
        const AppleToolbarDivider(),
        AppleGlassPopupMenu<String>(
          key: const Key('apple-schedule-more-menu'),
          tooltip: '课表选项',
          nativeSfSymbol: 'ellipsis',
          nativeForegroundColor: cl.textPrimary,
          nativeSymbolSize: 17.0,
          nativeSize: const Size(36, 36),
          onSelected: (value) {
            if (value == 'toggle_non_current') {
              controller.setShowNonCurrentWeekCourses(
                !controller.showNonCurrentWeekCourses,
              );
            } else if (value == 'refresh') {
              _handleRefresh(controller);
            } else if (value == 'settings') {
              showScheduleSettingsSheet(context);
            } else if (value == 'schedule_overrides') {
              showScheduleOverridesSheet(context);
            } else if (value == 'free_slot_matcher') {
              showFreeSlotMatcherSheet(context);
            } else if (value == 'schedule_sandbox') {
              showScheduleSandboxSheet(context);
            } else if (value == 'export_ics') {
              _confirmAndExportIcs(context, controller);
            } else if (value == 'toggle_live_activity') {
              _toggleCourseLiveActivity(context, controller);
            } else if (value.startsWith('term:')) {
              controller.switchScheduleTerm(value.substring(5));
            }
          },
          entries: <AppleGlassMenuEntry<String>>[
            AppleGlassMenuItem<String>(
              value: 'toggle_non_current',
              label: '显示非本周课程',
              icon: LucideIcons.eye,
              sfSymbol: 'eye',
              checked: controller.showNonCurrentWeekCourses,
            ),
            AppleGlassMenuItem<String>(
              value: 'refresh',
              label: cacheAge == null ? '刷新课表' : '刷新课表 · $cacheAge',
              icon: LucideIcons.refreshCw,
              sfSymbol: 'arrow.clockwise',
              enabled: !controller.isBusy,
            ),
            const AppleGlassMenuItem<String>(
              value: 'settings',
              label: '作息与周数设置',
              icon: LucideIcons.clock,
              sfSymbol: 'clock',
            ),
            const AppleGlassMenuItem<String>(
              value: 'schedule_overrides',
              label: '节假日放假与调休',
              icon: LucideIcons.calendarSync,
              sfSymbol: 'calendar.badge.clock',
            ),
            const AppleGlassMenuItem<String>(
              value: 'free_slot_matcher',
              label: '多人空课比对约自习',
              icon: LucideIcons.users,
              sfSymbol: 'person.2',
            ),
            AppleGlassMenuItem<String>(
              value: 'schedule_sandbox',
              label: controller.sandboxCourses.isEmpty
                  ? '选课沙盘预览'
                  : '选课沙盘 (${controller.sandboxCourses.length})',
              icon: LucideIcons.layers,
              sfSymbol: 'square.stack.3d.up',
            ),
            if (controller.supportsLiveActivities)
              AppleGlassMenuItem<String>(
                itemKey: const Key('apple-schedule-menu-live-activity'),
                value: 'toggle_live_activity',
                label: controller.liveActivityStatus.courseActivityActive
                    ? '结束课表灵动岛'
                    : '开启今日课表灵动岛',
                icon: LucideIcons.activity,
                sfSymbol: 'waveform.path.ecg',
                checked: controller.liveActivityStatus.courseActivityActive,
              ),
            const AppleGlassMenuItem<String>(
              value: 'export_ics',
              label: '导出 .ics 日历',
              icon: LucideIcons.download,
              sfSymbol: 'square.and.arrow.down',
            ),
            if (controller.terms.isNotEmpty) ...<AppleGlassMenuEntry<String>>[
              const AppleGlassMenuDivider<String>(),
              for (final t in controller.terms)
                AppleGlassMenuItem<String>(
                  value: 'term:$t',
                  label: '$t 学期',
                  icon: LucideIcons.calendarRange,
                  sfSymbol: 'calendar',
                  checked: t == controller.scheduleTermId,
                ),
            ],
          ],
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: Icon(
                LucideIcons.ellipsis,
                size: 17.0,
                color: cl.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );

    final activeTerm = controller.terms.contains(controller.scheduleTermId)
        ? controller.scheduleTermId
        : (controller.terms.isEmpty ? '' : controller.terms.first);

    Widget buildDesktopActionCluster({
      required bool compactTermLabel,
      required bool foldSecondaryTools,
    }) {
      Widget? termTrigger;
      if (controller.terms.isNotEmpty) {
        termTrigger = AppleGlassPopupMenu<String>(
          tooltip: '切换学期',
          onSelected: controller.switchScheduleTerm,
          entries: <AppleGlassMenuEntry<String>>[
            for (final t in controller.terms)
              AppleGlassMenuItem<String>(
                value: t,
                label: '$t 学期',
                sfSymbol: 'calendar',
                checked: t == activeTerm,
              ),
          ],
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compactTermLabel ? 7 : 9,
              vertical: 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  LucideIcons.calendarRange,
                  size: 14,
                  color: cl.textPrimary,
                ),
                if (!compactTermLabel) ...<Widget>[
                  const SizedBox(width: 5),
                  Text(
                    activeTerm.isEmpty ? '学期' : activeTerm,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cl.textPrimary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
                const SizedBox(width: 2),
                Icon(
                  LucideIcons.chevronDown,
                  size: 12,
                  color: cl.textSecondary,
                ),
              ],
            ),
          ),
        );
      }

      return AppleToolbarGlassCluster(
        height: 36,
        children: <Widget>[
          const QuickAiToolbarButton(
            tooltip: 'AI 课表助手',
            currentPageLabel: '课表周视图',
            appleToolbarStyle: true,
          ),
          const AppleToolbarDivider(),
          if (termTrigger != null) ...<Widget>[
            termTrigger,
            const AppleToolbarDivider(),
          ],
          AppleToolbarActionItem(
            key: const Key('apple-schedule-add-custom'),
            tooltip: '添加自定义课',
            icon: LucideIcons.plus,
            onPressed: () => showCustomCourseSheet(context),
          ),
          if (controller.supportsLiveActivities)
            AppleToolbarActionItem(
              key: const Key('apple-schedule-live-activity-toggle'),
              tooltip: controller.liveActivityStatus.courseActivityActive
                  ? '结束课表灵动岛'
                  : '开启今日课表灵动岛',
              icon: LucideIcons.activity,
              onPressed: () => _toggleCourseLiveActivity(context, controller),
            ),
          if (!foldSecondaryTools) ...<Widget>[
            AppleToolbarActionItem(
              key: const Key('apple-schedule-free-slot-matcher'),
              tooltip: '多人空课比对约自习',
              icon: LucideIcons.users,
              onPressed: () => showFreeSlotMatcherSheet(context),
            ),
            AppleToolbarActionItem(
              key: const Key('apple-schedule-sandbox-sheet'),
              tooltip: controller.sandboxCourses.isEmpty
                  ? '选课沙盘预览'
                  : '选课沙盘（已选 ${controller.sandboxCourses.length} 门）',
              icon: LucideIcons.layers,
              onPressed: () => showScheduleSandboxSheet(context),
            ),
            AppleToolbarActionItem(
              key: const Key('apple-schedule-export-ics'),
              tooltip: '导出 .ics 日历',
              icon: LucideIcons.download,
              onPressed: () => _confirmAndExportIcs(context, controller),
            ),
            AppleToolbarActionItem(
              key: const Key('apple-schedule-settings'),
              tooltip: '作息与周数设置',
              icon: LucideIcons.clock,
              onPressed: () => showScheduleSettingsSheet(context),
            ),
          ] else
            AppleGlassPopupMenu<String>(
              key: const Key('apple-schedule-desktop-more-menu'),
              tooltip: '更多课表工具',
              nativeSfSymbol: 'ellipsis',
              nativeForegroundColor: cl.textPrimary,
              nativeSymbolSize: 16.0,
              nativeSize: const Size(34, 34),
              onSelected: (value) {
                if (value == 'settings') {
                  showScheduleSettingsSheet(context);
                } else if (value == 'schedule_overrides') {
                  showScheduleOverridesSheet(context);
                } else if (value == 'free_slot_matcher') {
                  showFreeSlotMatcherSheet(context);
                } else if (value == 'schedule_sandbox') {
                  showScheduleSandboxSheet(context);
                } else if (value == 'export_ics') {
                  _confirmAndExportIcs(context, controller);
                }
              },
              entries: <AppleGlassMenuEntry<String>>[
                const AppleGlassMenuItem<String>(
                  value: 'free_slot_matcher',
                  label: '多人空课比对约自习',
                  icon: LucideIcons.users,
                  sfSymbol: 'person.2',
                ),
                AppleGlassMenuItem<String>(
                  value: 'schedule_sandbox',
                  label: controller.sandboxCourses.isEmpty
                      ? '选课沙盘预览'
                      : '选课沙盘 (${controller.sandboxCourses.length})',
                  icon: LucideIcons.layers,
                  sfSymbol: 'square.stack.3d.up',
                ),
                const AppleGlassMenuItem<String>(
                  value: 'schedule_overrides',
                  label: '节假日放假与调休',
                  icon: LucideIcons.calendarSync,
                  sfSymbol: 'calendar.badge.clock',
                ),
                const AppleGlassMenuItem<String>(
                  value: 'export_ics',
                  label: '导出 .ics 日历',
                  icon: LucideIcons.download,
                  sfSymbol: 'square.and.arrow.down',
                ),
                const AppleGlassMenuItem<String>(
                  value: 'settings',
                  label: '作息与周数设置',
                  icon: LucideIcons.clock,
                  sfSymbol: 'clock',
                ),
              ],
              child: SizedBox(
                width: 34,
                height: 34,
                child: Center(
                  child: Icon(
                    LucideIcons.ellipsis,
                    size: 15.5,
                    color: cl.textPrimary,
                  ),
                ),
              ),
            ),
          AppleToolbarActionItem(
            key: const Key('apple-schedule-refresh'),
            tooltip: cacheAge == null ? '刷新课表' : '刷新课表 · $cacheAge',
            onPressed:
                controller.isBusy ? null : () => _handleRefresh(controller),
            child: AnimatedRotation(
              turns: _refreshTurns,
              duration: motion.allowsTransform
                  ? const Duration(milliseconds: 320)
                  : Duration.zero,
              curve: motion.enterCurve,
              child: Icon(
                LucideIcons.refreshCw,
                size: 15,
                color: cl.textPrimary,
              ),
            ),
          ),
        ],
      );
    }

    Widget buildDesktopNonCurrentGlassPill({double height = 36.0}) {
      final active = controller.showNonCurrentWeekCourses;
      final fg = active
          ? (glass.isDark ? const Color(0xFF64B5FF) : glass.accent)
          : cl.textSecondary;
      return Semantics(
        button: true,
        selected: active,
        label: '显示非本周课程',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => controller.setShowNonCurrentWeekCourses(!active),
            child: LiquidGlassPill(
              variant: LiquidGlassVariant.regular,
              allowNativeGlass: true,
              interactive: true,
              height: height,
              tintColor: active
                  ? glass.accent.withValues(alpha: glass.isDark ? 0.24 : 0.14)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    active ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 13.5,
                    color: fg,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '显示非本周课程',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (isNarrow) ...<Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.max,
                  children: <Widget>[
                    Flexible(child: weekCapsule),
                    if (jumpToActualWeekPill != null) ...<Widget>[
                      const SizedBox(width: 6),
                      jumpToActualWeekPill,
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              narrowActionCluster,
            ],
          ),
          const SizedBox(height: 4),
          viewSegmented,
        ] else
          LayoutBuilder(
            builder: (context, tbConstraints) {
              final minInlineWidth =
                  jumpToActualWeekPill != null ? 1040.0 : 960.0;
              final inlineNonCurrent = tbConstraints.maxWidth >= minInlineWidth;
              final compactTermLabel = tbConstraints.maxWidth <
                  (jumpToActualWeekPill != null ? 860.0 : 760.0);
              final foldSecondaryTools = tbConstraints.maxWidth <
                  (jumpToActualWeekPill != null ? 880.0 : 800.0);
              final desktopActionCluster = buildDesktopActionCluster(
                compactTermLabel: compactTermLabel,
                foldSecondaryTools: foldSecondaryTools,
              );
              final leadingControls = Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(child: weekCapsule),
                  if (jumpToActualWeekPill != null) ...<Widget>[
                    const SizedBox(width: 8),
                    jumpToActualWeekPill,
                  ],
                ],
              );
              final trailingControls = Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (inlineNonCurrent) ...<Widget>[
                    buildDesktopNonCurrentGlassPill(height: 36.0),
                    const SizedBox(width: 8),
                  ],
                  desktopActionCluster,
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppleWideToolbarRow(
                    height: 40,
                    leading: leadingControls,
                    center: viewSegmented,
                    trailing: trailingControls,
                  ),
                  if (!inlineNonCurrent) ...<Widget>[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: buildDesktopNonCurrentGlassPill(height: 32.0),
                    ),
                  ],
                ],
              );
            },
          ),
        // 离线缓存徽标与折叠式周次速选条
        if (showOfflineCacheBadge)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusPill(
                key: const Key('schedule-cache-age-pill'),
                label: '离线缓存 · $cacheAge',
                color: glass.systemOrange,
                icon: LucideIcons.cloudOff,
                compact: true,
              ),
            ),
          ),
        _buildExpandableWeekStrip(context, controller),
      ],
    );
  }

  Widget _buildExpandableWeekStrip(
    BuildContext context,
    AppController controller,
  ) {
    final actualWeek = controller.actualCurrentWeek;
    return MotionExpandable(
      expanded: _showWeekStrip,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LiquidGlassSurface(
          key: const Key('apple-schedule-week-strip'),
          variant: LiquidGlassVariant.card,
          elevationShadow: true,
          borderRadius: BorderRadius.circular(14),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (var w = 1; w <= controller.totalWeeks; w++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _buildCompactGlassChip(
                      context: context,
                      label: actualWeek == w ? '$w周·本周' : '$w周',
                      selected: controller.currentWeek == w,
                      onTap: () => controller.setCurrentWeek(w),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactGlassChip({
    required BuildContext context,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final glass = context.liquidGlass;
    final cl = context.clColors;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    final bg = selected
        ? (highContrast
            ? glass.accent
            : glass.accent.withValues(alpha: glass.isDark ? 0.24 : 0.14))
        : (highContrast ? glass.highContrastFill : glass.fillTertiary);
    final fg = selected
        ? (highContrast
            ? Colors.white
            : (glass.isDark ? const Color(0xFF64B5FF) : glass.accent))
        : cl.textSecondary;

    return MotionPressable(
      pressedScale: 0.96,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: motion.isEnabled ? motion.fast : Duration.zero,
              curve: motion.enterCurve,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(glass.radiusPill),
                border: highContrast
                    ? Border.all(
                        color: selected ? glass.accent : glass.highContrastBorder,
                        width: 1.0,
                      )
                    : null,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                  fontFeatures: CourseLensTheme.tabularFeatures,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 移动端极简单行「今日状态条」（36pt 高，随滚动区自然滑走，零重描边）。
  Widget _buildMobileTodayGlanceStrip(
    BuildContext context,
    AppController controller, {
    required _AppleTodayClassPulse todayPulse,
    required _AppleUpcomingExamPulse? examPulse,
  }) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final dotColor = switch (todayPulse.kind) {
      _AppleClassPulseKind.ongoing => glass.systemGreen,
      _AppleClassPulseKind.upcoming => glass.accent,
      _AppleClassPulseKind.finished => cl.textTertiary,
      _AppleClassPulseKind.empty => cl.textTertiary,
    };
    final isActivePulse = todayPulse.kind == _AppleClassPulseKind.ongoing ||
        todayPulse.kind == _AppleClassPulseKind.upcoming;
    final lineText = isActivePulse
        ? '${todayPulse.headline} · ${todayPulse.subline}'
        : todayPulse.headline;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (todayPulse.item != null) {
            _showEntryDetail(
              context,
              controller,
              todayPulse.item!,
              todayPulse.isConflicting,
            );
          } else {
            setState(() {
              _focusedDayOfWeek = controller.now.weekday.clamp(1, 7);
              _viewModeSlideDirection =
                  _AppleScheduleViewMode.day.index.compareTo(_viewMode.index);
              _viewMode = _AppleScheduleViewMode.day;
            });
          }
        },
        child: LiquidGlassSurface(
          key: const Key('apple-mobile-today-glance-strip'),
          variant: LiquidGlassVariant.card,
          interactive: true,
          elevationShadow: false,
          borderRadius: BorderRadius.circular(13),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: <Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  lineText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isActivePulse ? FontWeight.w600 : FontWeight.w500,
                    color: isActivePulse ? cl.textPrimary : cl.textSecondary,
                    fontFeatures: CourseLensTheme.tabularFeatures,
                  ),
                ),
              ),
              if (examPulse != null) ...<Widget>[
                const SizedBox(width: 6),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: controller.openExamsTab,
                  child: StatusPill(
                    label: '考期 ${examPulse.countdownText}',
                    color: examPulse.daysLeft <= 7
                        ? glass.systemOrange
                        : glass.accent,
                    compact: true,
                  ),
                ),
              ] else ...<Widget>[
                const SizedBox(width: 4),
                Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: cl.textTertiary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// macOS 宽屏右侧液态玻璃联动栏（今日概览 Hero + 聚焦日议程 + 近期考期）。
  Widget _buildDesktopTodayRail(
    BuildContext context,
    AppController controller, {
    required List<ScheduleDisplayItem> gridItems,
    required Set<int> conflictingSet,
    required int activeCount,
    required Map<int, PeriodTime> periodMap,
    required _AppleTodayClassPulse todayPulse,
    required _AppleUpcomingExamPulse? examPulse,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final today = controller.now;
    final todayWeekday = today.weekday.clamp(1, 7);
    final focusedDay = (_focusedDayOfWeek ?? todayWeekday).clamp(1, 7);
    final focusedDate = _dateForCell(
      controller.semesterStart,
      controller.currentWeek,
      focusedDay,
    );
    final isFocusedToday = _isSameCalendarDay(focusedDate, today);

    final dayEntries = <(int index, ScheduleDisplayItem item)>[];
    for (var i = 0; i < gridItems.length; i++) {
      if (gridItems[i].ics.day.clamp(1, 7) == focusedDay) {
        dayEntries.add((i, gridItems[i]));
      }
    }
    dayEntries.sort(
      (a, b) => a.$2.ics.startPeriod.compareTo(b.$2.ics.startPeriod),
    );

    final dotColor = switch (todayPulse.kind) {
      _AppleClassPulseKind.ongoing => glass.systemGreen,
      _AppleClassPulseKind.upcoming => glass.accent,
      _AppleClassPulseKind.finished => cl.textTertiary,
      _AppleClassPulseKind.empty => cl.textTertiary,
    };

    return Column(
      key: const Key('apple-desktop-today-rail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. 「今日概览」焦点卡（遵循 Apple HIG：内容卡采用干净不透明层级，不堆叠液态玻璃）
        LiquidGlassSurface(
          variant: LiquidGlassVariant.card,
          borderRadius: BorderRadius.circular(glass.radiusCard),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '今日概览 · ${today.month}月${today.day}日 ${_weekdayNames[todayWeekday - 1]}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: cl.textSecondary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(glass.radiusControl),
                onTap: todayPulse.item == null
                    ? null
                    : () => _showEntryDetail(
                          context,
                          controller,
                          todayPulse.item!,
                          todayPulse.isConflicting,
                        ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      todayPulse.headline,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: cl.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      todayPulse.subline,
                      style: TextStyle(
                        fontSize: 12,
                        color: cl.textSecondary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  StatusPill(
                    label: '本周 $activeCount 门次',
                    color: glass.accent,
                    compact: true,
                  ),
                  const SizedBox(width: 6),
                  StatusPill(
                    label: '全学期 ${controller.allDisplayItems.length} 门次',
                    color: cl.neutral,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. 聚焦日时间轴（点击周表列头联动切换）
        EditorialSectionHeader(
          title:
              '${focusedDate.month}月${focusedDate.day}日 · ${_weekdayNames[focusedDay - 1]}',
          subtitle: dayEntries.isEmpty
              ? '当日暂无排课'
              : '共 ${dayEntries.length} 节排课 · 点击课表列头切换',
          trailing: !isFocusedToday && controller.actualCurrentWeek != null
              ? TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () {
                    setState(
                      () => _selectFocusedDay(todayWeekday, todayWeekday),
                    );
                    controller.jumpToActualCurrentWeek();
                  },
                  child: const Text('回今日'),
                )
              : null,
          padding: const EdgeInsets.only(left: 2, bottom: 8),
        ),
        MotionContentSwitcher(
          direction: _daySlideDirection,
          clipBehavior: Clip.hardEdge,
          child: LiquidGlassSurface(
            key: ValueKey<String>('${controller.currentWeek}_$focusedDay'),
            variant: LiquidGlassVariant.card,
            padding: dayEntries.isEmpty
                ? const EdgeInsets.symmetric(vertical: 22, horizontal: 14)
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: dayEntries.isEmpty
                ? Text(
                    '这一天没有排课安排。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: cl.textTertiary),
                  )
                : Column(
                    children: <Widget>[
                      for (var i = 0; i < dayEntries.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.5,
                            color: glass.separator,
                          ),
                        _buildCompactRailAgendaRow(
                          context,
                          controller,
                          dayEntries[i].$2,
                          periodMap: periodMap,
                          isConflicting: dayEntries[i].$1 < activeCount &&
                              conflictingSet.contains(dayEntries[i].$1),
                        ),
                      ],
                    ],
                  ),
          ),
        ),

        // 3. 近期考期微卡片
        if (examPulse != null) ...<Widget>[
          const SizedBox(height: 16),
          EditorialSectionHeader(
            title: '近期考期',
            trailing: TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: controller.openExamsTab,
              child: const Text('全部考期'),
            ),
            padding: const EdgeInsets.only(left: 2, bottom: 6),
          ),
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            child: InkWell(
              onTap: controller.openExamsTab,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            examPulse.exam.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: cl.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          InlineMetaText(
                            parts: <String>[
                              examPulse.exam.time.trim().isNotEmpty
                                  ? examPulse.exam.time
                                  : examPulse.exam.examDate,
                              if (examPulse.exam.location.trim().isNotEmpty)
                                examPulse.exam.location,
                            ],
                            maxLines: 1,
                            fontSize: 11.5,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: examPulse.countdownText,
                      color: examPulse.daysLeft <= 7
                          ? glass.systemOrange
                          : glass.accent,
                      compact: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCompactRailAgendaRow(
    BuildContext context,
    AppController controller,
    ScheduleDisplayItem item, {
    required Map<int, PeriodTime> periodMap,
    required bool isConflicting,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final entry = item.ics;
    final style = CourseLensTheme.courseStyleFor(
      entry.name,
      theme.brightness,
      isActive: item.isCurrentWeek,
    );
    final startClock = periodMap[entry.startPeriod]?.start ?? '--:--';
    final endClock = periodMap[entry.endPeriod]?.end ?? '--:--';

    return InkWell(
      onTap: () => _showEntryDetail(context, controller, item, isConflicting),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 46,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    startClock,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: cl.textPrimary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                  Text(
                    endClock,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: cl.textTertiary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: isConflicting ? cl.danger : style.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: item.isCurrentWeek
                          ? cl.textPrimary
                          : cl.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  InlineMetaText(
                    parts: <String>[
                      '${entry.startPeriod}-${entry.endPeriod}节',
                      if (entry.location.isNotEmpty) entry.location,
                      if (entry.teacher.isNotEmpty) entry.teacher,
                      if (!item.isCurrentWeek) '非本周',
                    ],
                    maxLines: 1,
                    fontSize: 11,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConflictAlert(
    List<IcsEntry> weekEntries,
    List<ScheduleConflict> conflicts,
  ) {
    final first = conflicts.first;
    final a = weekEntries[first.firstIndex].name;
    final b = weekEntries[first.secondIndex].name;
    return InfoBanner(
      tone: InfoBannerTone.danger,
      icon: LucideIcons.triangleAlert,
      message:
          '本周存在 ${conflicts.length} 处时段重叠（如「$a」与「$b」），已按多泳道并排展示并加红框标注。',
    );
  }

  /// 7 日周课表网格：外框采用 `LiquidGlassVariant.card`（零 BackdropFilter），
  /// 单个课程块采用轻盈高对比彩色半透明色块，保障 120fps 滚动并支持手势左右切周。
  Widget _buildTimetableSurface(
    BuildContext context,
    AppController controller, {
    required List<ScheduleDisplayItem> gridItems,
    required List<WeekGridPlacement> placements,
    required Set<int> conflictingSet,
    required int activeCount,
    required bool isSplitDesktop,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final periods = controller.periodTimes;
    final defaultLastPeriod = periods.isEmpty ? 12 : periods.last.period;
    final maxPeriod = math.max(
      defaultLastPeriod,
      gridItems.fold<int>(
        defaultLastPeriod,
        (prev, item) => math.max(prev, item.ics.endPeriod),
      ),
    );
    final periodMap = <int, PeriodTime>{
      for (final p in periods) p.period: p,
    };
    final today = controller.now;
    final focusedDay = (_focusedDayOfWeek ?? today.weekday).clamp(1, 7);
    final isOnActualWeek = controller.actualCurrentWeek != null &&
        controller.currentWeek == controller.actualCurrentWeek;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -260 && controller.currentWeek < controller.totalWeeks) {
          controller.setCurrentWeek(controller.currentWeek + 1);
        } else if (vx > 260 && controller.currentWeek > 1) {
          controller.setCurrentWeek(controller.currentWeek - 1);
        }
      },
      child: LiquidGlassSurface(
        key: const Key('apple-schedule-timetable-grid'),
        variant: LiquidGlassVariant.card,
        enableBlur: false,
        enableShader: false,
        borderRadius: BorderRadius.circular(glass.radiusCard),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact =
                constraints.maxWidth < CourseLensMetrics.timetableFitBreakpoint;
            final timeRailWidth = isCompact ? 34.0 : 52.0;
            final periodRowHeight = isCompact ? 56.0 : 60.0;
            final totalWidth = constraints.maxWidth;
            final daysAreaWidth = math.max(140.0, totalWidth - timeRailWidth);
            final dayWidth = daysAreaWidth / 7;
            final bodyHeight = maxPeriod * periodRowHeight;
            final weekMonday = _dateForCell(
              controller.semesterStart,
              controller.currentWeek,
              1,
            );

            int? todayDayColumn;
            for (var d = 1; d <= 7; d++) {
              final cellDate = _dateForCell(
                controller.semesterStart,
                controller.currentWeek,
                d,
              );
              if (_isSameCalendarDay(cellDate, today)) {
                todayDayColumn = d;
                break;
              }
            }

            final currentTimeY = (isOnActualWeek && todayDayColumn != null)
                ? _computeCurrentTimeOffsetY(
                    now: today,
                    periods: periods,
                    rowHeight: periodRowHeight,
                    maxPeriod: maxPeriod,
                  )
                : null;

            final motion = CourseLensMotion.of(context);
            return MotionContentSwitcher(
              direction: _weekSlideDirection,
              useMediumDuration: true,
              clipBehavior: Clip.hardEdge,
              child: RepaintBoundary(
                key: ValueKey<String>(
                  '${controller.scheduleTermId}_${controller.currentWeek}_${controller.showNonCurrentWeekCourses}',
                ),
                child: Column(
                  children: <Widget>[
                    // 顶部星期与日期表头
                    Container(
                      height: isCompact ? 46 : 50,
                      color: glass.isDark
                          ? Colors.transparent
                          : glass.fillTertiary.withValues(alpha: 0.35),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: timeRailWidth,
                            child: Center(
                              child: Text(
                                '${weekMonday.month}月',
                                style: TextStyle(
                                  fontSize: isCompact ? 10 : 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: cl.textSecondary,
                                  fontFeatures: CourseLensTheme.tabularFeatures,
                                ),
                              ),
                            ),
                          ),
                          for (var day = 1; day <= 7; day++)
                            Builder(
                              builder: (_) {
                                final date = _dateForCell(
                                  controller.semesterStart,
                                  controller.currentWeek,
                                  day,
                                );
                                final resolvedDay =
                                    controller.resolveTeachingDayForWeek(
                                  controller.currentWeek,
                                  day,
                                );
                                final overrideSuffix =
                                    resolvedDay.isHolidayCancelled
                                        ? '·休'
                                        : (resolvedDay.isMakeup ? '·补' : '');
                                final isToday = _isSameCalendarDay(date, today);
                                final isFocused =
                                    isSplitDesktop && day == focusedDay;
                                final mm =
                                    date.month.toString().padLeft(2, '0');
                                final dd = date.day.toString().padLeft(2, '0');
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(() {
                                      _selectFocusedDay(day, today.weekday);
                                      if (!isSplitDesktop) {
                                        _viewModeSlideDirection = 1;
                                        _viewMode = _AppleScheduleViewMode.day;
                                      }
                                    });
                                  },
                                  child: AnimatedContainer(
                                    duration: motion.fast,
                                    curve: motion.enterCurve,
                                    width: dayWidth,
                                    decoration: !isCompact &&
                                            (isToday || isFocused)
                                        ? BoxDecoration(
                                            color: isToday
                                                ? glass.accent.withValues(
                                                    alpha: glass.isDark
                                                        ? 0.14
                                                        : 0.08,
                                                  )
                                                : glass.fillTertiary,
                                            border: Border(
                                              bottom: BorderSide(
                                                color: isToday
                                                    ? glass.accent
                                                    : glass.separator,
                                                width: isToday ? 2.0 : 1.0,
                                              ),
                                            ),
                                          )
                                        : const BoxDecoration(),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Text(
                                          isCompact
                                              ? '${_weekdayShort[day - 1]}$overrideSuffix'
                                              : (isToday
                                                  ? '${_weekdayNames[day - 1]}·今日$overrideSuffix'
                                                  : '${_weekdayNames[day - 1]}$overrideSuffix'),
                                          maxLines: 1,
                                          overflow: TextOverflow.clip,
                                          style: TextStyle(
                                            fontSize: isCompact ? 11 : 12,
                                            height: 1.15,
                                            fontWeight: isToday
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: isToday
                                                ? glass.accent
                                                : cl.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        if (isCompact && isToday)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: glass.accent,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '$mm/$dd',
                                              style: TextStyle(
                                                fontSize: 8.5,
                                                height: 1.15,
                                                fontWeight: FontWeight.w700,
                                                color: glass.isDark
                                                    ? glass.onPrimaryInk
                                                    : Colors.white,
                                                fontFeatures: CourseLensTheme
                                                    .tabularFeatures,
                                              ),
                                            ),
                                          )
                                        else
                                          Text(
                                            '$mm/$dd',
                                            style: TextStyle(
                                              fontSize: isCompact ? 8.5 : 10,
                                              height: 1.15,
                                              color: isToday
                                                  ? glass.accent
                                                  : cl.textTertiary,
                                              fontWeight: isToday
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              fontFeatures: CourseLensTheme
                                                  .tabularFeatures,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.5,
                      color: glass.separator,
                    ),
                    // 网格主体
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: timeRailWidth,
                          height: bodyHeight,
                          child: Column(
                            children: <Widget>[
                              for (var p = 1; p <= maxPeriod; p++)
                                Container(
                                  height: periodRowHeight,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: glass.separator.withValues(
                                          alpha: (glass.separator.a * 0.55)
                                              .clamp(0.0, 1.0),
                                        ),
                                        width: 0.5,
                                      ),
                                      right: BorderSide(
                                        color: glass.separator.withValues(
                                          alpha: (glass.separator.a * 0.72)
                                              .clamp(0.0, 1.0),
                                        ),
                                        width: 0.5,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        '$p',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: isCompact ? 10.5 : 11.5,
                                          color: cl.textSecondary,
                                          fontFeatures:
                                              CourseLensTheme.tabularFeatures,
                                        ),
                                      ),
                                      if (periodMap[p] != null) ...<Widget>[
                                        const SizedBox(height: 1),
                                        Text(
                                          periodMap[p]!.start,
                                          style: TextStyle(
                                            fontSize: isCompact ? 8 : 9,
                                            color: cl.textTertiary,
                                            fontFeatures:
                                                CourseLensTheme.tabularFeatures,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: daysAreaWidth,
                          height: bodyHeight,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              // 今日列柔和天蓝微润底
                              if (todayDayColumn != null)
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  left: (todayDayColumn - 1) * dayWidth,
                                  width: dayWidth,
                                  child: ColoredBox(
                                    color: glass.accent.withValues(
                                      alpha: theme.brightness == Brightness.dark
                                          ? 0.055
                                          : 0.036,
                                    ),
                                  ),
                                ),
                              // 水平节次辅助线（午休第 4 / 8 节后强调）
                              for (var p = 1; p <= maxPeriod; p++)
                                Positioned(
                                  top: p * periodRowHeight - 0.5,
                                  left: 0,
                                  right: 0,
                                  height: (p == 4 || p == 8) ? 0.85 : 0.5,
                                  child: ColoredBox(
                                    color: (p == 4 || p == 8)
                                        ? glass.separator
                                        : glass.separator.withValues(
                                            alpha: (glass.separator.a * 0.5)
                                                .clamp(0.0, 1.0),
                                          ),
                                  ),
                                ),
                              // 垂直星期发丝线
                              for (var d = 1; d < 7; d++)
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  left: d * dayWidth,
                                  width: 0.5,
                                  child: ColoredBox(
                                    color: glass.separator.withValues(
                                      alpha: (glass.separator.a * 0.48)
                                          .clamp(0.0, 1.0),
                                    ),
                                  ),
                                ),
                              // Apple Calendar 风格课程块（左 2.5pt 色条 + 柔润纯色底，零重描边）
                              for (final place in placements)
                                _buildPlacedCourseTile(
                                  context: context,
                                  controller: controller,
                                  item: gridItems[place.index],
                                  place: place,
                                  dayWidth: dayWidth,
                                  periodRowHeight: periodRowHeight,
                                  isCompact: isCompact,
                                  isConflicting: place.index < activeCount &&
                                      conflictingSet.contains(place.index),
                                ),
                              // 当前时刻红线指示
                              if (currentTimeY != null &&
                                  todayDayColumn != null)
                                Positioned(
                                  top: currentTimeY - 3,
                                  left: (todayDayColumn - 1) * dayWidth,
                                  width: dayWidth,
                                  height: 6,
                                  child: IgnorePointer(
                                    child: Row(
                                      children: <Widget>[
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: cl.danger,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        Expanded(
                                          child: Container(
                                            height: 1.4,
                                            color: cl.danger,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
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
          },
        ),
      ),
    );
  }

  /// Apple Calendar 风格课程块：超椭圆裁切 + 2.5pt 左侧强调色条 + 无多余四边线框。
  Widget _buildPlacedCourseTile({
    required BuildContext context,
    required AppController controller,
    required ScheduleDisplayItem item,
    required WeekGridPlacement place,
    required double dayWidth,
    required double periodRowHeight,
    required bool isCompact,
    required bool isConflicting,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final isDark = theme.brightness == Brightness.dark;
    final entry = item.ics;
    final laneWidth = dayWidth / place.laneCount;
    final inset = isCompact ? 1.5 : 2.5;
    final left = (place.day - 1) * dayWidth + place.lane * laneWidth + inset;
    final top = (place.startPeriod - 1) * periodRowHeight + inset;
    final span = math.max(1, place.endPeriod - place.startPeriod + 1);
    final height = span * periodRowHeight - inset * 2;
    final tileWidth = math.max(20.0, laneWidth - inset * 2);

    final style = CourseLensTheme.courseStyleFor(
      entry.name,
      theme.brightness,
      isActive: item.isCurrentWeek,
    );
    final titleText = item.isSandbox
        ? '[沙盘] ${entry.name}'
        : item.isMakeup
            ? '[调休] ${entry.name}'
            : (item.isCurrentWeek ? entry.name : '[非本周] ${entry.name}');
    final borderRadius = BorderRadius.circular(isCompact ? 7 : 9);

    final fillColor = item.isCurrentWeek
        ? style.accent.withValues(alpha: isDark ? 0.22 : 0.14)
        : (isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.045));
    final accentBarColor = item.isCurrentWeek
        ? (isConflicting ? cl.danger : style.accent)
        : cl.textTertiary.withValues(alpha: 0.55);

    return Positioned(
      left: left,
      top: top,
      width: tileWidth,
      height: math.max(24.0, height),
      child: MotionPressable(
        pressedScale: 0.97,
        child: CourseLensTheme.adaptiveClipRounded(
          borderRadius: borderRadius,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: borderRadius,
              onTap: () =>
                  _showEntryDetail(context, controller, item, isConflicting),
              child: Ink(
                decoration: ShapeDecoration(
                  color: fillColor,
                  shape: CourseLensTheme.adaptiveRoundedShape(
                    borderRadius: borderRadius,
                    side: isConflicting
                        ? BorderSide(color: cl.danger, width: 1.25)
                        : item.isSandbox
                            ? BorderSide(
                                color: style.accent.withValues(alpha: 0.72),
                                width: 1.0,
                              )
                            : BorderSide.none,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // Apple Calendar 标志性左侧 2.5pt 垂直强调色条
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: isCompact ? 2.5 : 3.0,
                      child: ColoredBox(color: accentBarColor),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        isCompact ? 6.0 : 8.5,
                        isCompact ? 4.0 : 5.5,
                        isCompact ? 3.5 : 6.0,
                        isCompact ? 3.5 : 5.0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  titleText,
                                  maxLines: span >= 2 ? 3 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isCompact ? 10 : 11.5,
                                    height: 1.2,
                                    fontWeight: item.isCurrentWeek
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: style.titleColor,
                                  ),
                                ),
                              ),
                              if (isConflicting)
                                Container(
                                  width: 5.5,
                                  height: 5.5,
                                  margin: const EdgeInsets.only(left: 2, top: 2),
                                  decoration: BoxDecoration(
                                    color: cl.danger,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                          if (span >= 2 &&
                              entry.location.isNotEmpty) ...<Widget>[
                            SizedBox(height: isCompact ? 2 : 3),
                            Text(
                              entry.location,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isCompact ? 8.5 : 10,
                                height: 1.18,
                                fontWeight: FontWeight.w500,
                                color: style.subtitleColor,
                              ),
                            ),
                          ],
                          if (!isCompact &&
                              span >= 2 &&
                              tileWidth >= 86 &&
                              entry.teacher.isNotEmpty) ...<Widget>[
                            const Spacer(),
                            Text(
                              entry.teacher,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                color:
                                    style.subtitleColor.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 日视图（Agenda 模式）：Apple 7 日日期条 + 垂直时间轴议程卡。
  Widget _buildDayAgendaView(
    BuildContext context,
    AppController controller,
    List<ScheduleDisplayItem> gridItems,
    Set<int> conflictingSet,
    int activeCount,
  ) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final today = controller.now;
    final selectedDay = (_focusedDayOfWeek ?? today.weekday).clamp(1, 7);
    final periodMap = <int, PeriodTime>{
      for (final p in controller.periodTimes) p.period: p,
    };

    final itemsByDay = <int, List<(int index, ScheduleDisplayItem item)>>{
      for (var d = 1; d <= 7; d++) d: <(int, ScheduleDisplayItem)>[],
    };
    for (var i = 0; i < gridItems.length; i++) {
      final item = gridItems[i];
      final d = item.ics.day.clamp(1, 7);
      itemsByDay[d]!.add((i, item));
    }
    for (final list in itemsByDay.values) {
      list.sort(
        (a, b) => a.$2.ics.startPeriod.compareTo(b.$2.ics.startPeriod),
      );
    }

    final dayEntries = itemsByDay[selectedDay]!;
    final selectedDate = _dateForCell(
      controller.semesterStart,
      controller.currentWeek,
      selectedDay,
    );

    return Column(
      key: const Key('apple-schedule-day-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        LiquidGlassSurface(
          variant: LiquidGlassVariant.card,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: <Widget>[
              for (var d = 1; d <= 7; d++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final date = _dateForCell(
                        controller.semesterStart,
                        controller.currentWeek,
                        d,
                      );
                      final isSelected = d == selectedDay;
                      final isToday = _isSameCalendarDay(date, today);
                      final hasCourses = itemsByDay[d]!.isNotEmpty;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _selectFocusedDay(d, today.weekday),
                        ),
                        child: AnimatedContainer(
                          duration: motion.fast,
                          curve: motion.enterCurve,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? glass.accent
                                : (isToday
                                    ? glass.accent.withValues(
                                        alpha: glass.isDark ? 0.20 : 0.12,
                                      )
                                    : null),
                            borderRadius:
                                BorderRadius.circular(glass.radiusControl),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                _weekdayShort[d - 1],
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected
                                      ? Colors.white.withValues(alpha: 0.9)
                                      : (isToday
                                          ? glass.accent
                                          : cl.textSecondary),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${date.day}',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected
                                      ? Colors.white
                                      : (isToday
                                          ? glass.accent
                                          : cl.textPrimary),
                                  fontFeatures: CourseLensTheme.tabularFeatures,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 4.5,
                                height: 4.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: hasCourses
                                      ? (isSelected
                                          ? Colors.white
                                          : glass.accent)
                                      : Colors.transparent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        MotionContentSwitcher(
          direction: _daySlideDirection,
          clipBehavior: Clip.hardEdge,
          child: Column(
            key: ValueKey<String>('${controller.currentWeek}_$selectedDay'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EditorialSectionHeader(
                title:
                    '${_weekdayNames[selectedDay - 1]} · ${selectedDate.month}月${selectedDate.day}日',
                subtitle: dayEntries.isEmpty
                    ? '当日暂无排课'
                    : '共 ${dayEntries.length} 门排课',
                padding: const EdgeInsets.only(left: 2, bottom: 8),
              ),
              if (dayEntries.isEmpty)
                const LiquidGlassSurface(
                  variant: LiquidGlassVariant.card,
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 24),
                  child: CourseLensEmptyState(
                    icon: LucideIcons.sun,
                    title: '这一天没有安排课程',
                    subtitle: '可以安排自习、复习计划，或点上方切换其他日期查看课表。',
                  ),
                )
              else
                LiquidGlassSurface(
                  variant: LiquidGlassVariant.card,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(
                    children: <Widget>[
                      for (var i = 0; i < dayEntries.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.5,
                            color: glass.separator,
                          ),
                        _buildAgendaItem(
                          context,
                          controller,
                          dayEntries[i].$2,
                          periodMap: periodMap,
                          isConflicting: dayEntries[i].$1 < activeCount &&
                              conflictingSet.contains(dayEntries[i].$1),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 列表视图：按周一至周日分组展示本周所有排课议程，适合快速通览与无障碍阅读。
  Widget _buildWeekListView(
    BuildContext context,
    AppController controller,
    List<ScheduleDisplayItem> gridItems,
    Set<int> conflictingSet,
    int activeCount,
    Map<int, PeriodTime> periodMap,
  ) {
    final glass = context.liquidGlass;
    final today = controller.now;

    final grouped = <int, List<(int index, ScheduleDisplayItem item)>>{
      for (var d = 1; d <= 7; d++) d: <(int, ScheduleDisplayItem)>[],
    };
    for (var i = 0; i < gridItems.length; i++) {
      final d = gridItems[i].ics.day.clamp(1, 7);
      grouped[d]!.add((i, gridItems[i]));
    }
    for (final list in grouped.values) {
      list.sort(
        (a, b) => a.$2.ics.startPeriod.compareTo(b.$2.ics.startPeriod),
      );
    }

    final nonEmptyDays = <int>[
      for (var d = 1; d <= 7; d++)
        if (grouped[d]!.isNotEmpty) d,
    ];

    if (nonEmptyDays.isEmpty) {
      return LiquidGlassSurface(
        key: const Key('apple-schedule-list-view'),
        variant: LiquidGlassVariant.card,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
        child: CourseLensEmptyState(
          icon: LucideIcons.calendarCheck2,
          title: '第 ${controller.currentWeek} 周暂无排课',
          subtitle: '可切换其他教学周、开启「显示非本周课程」，或点击右上角添加自定义课程。',
          action: LiquidGlassButton(
            style: LiquidGlassButtonStyle.prominent,
            enableBlur: false,
            enableShader: false,
            onPressed: () => showCustomCourseSheet(context),
            icon: LucideIcons.plus,
            label: '添加自定义课程',
          ),
        ),
      );
    }

    return Column(
      key: const Key('apple-schedule-list-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var idx = 0; idx < nonEmptyDays.length; idx++) ...<Widget>[
          if (idx > 0) const SizedBox(height: 14),
          Builder(
            builder: (_) {
              final day = nonEmptyDays[idx];
              final entries = grouped[day]!;
              final date = _dateForCell(
                controller.semesterStart,
                controller.currentWeek,
                day,
              );
              final isToday = _isSameCalendarDay(date, today);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EditorialSectionHeader(
                    title:
                        '${_weekdayNames[day - 1]} · ${date.month}月${date.day}日',
                    subtitle: '共 ${entries.length} 节排课',
                    trailing: isToday
                        ? StatusPill(
                            label: '今日',
                            color: glass.accent,
                            compact: true,
                          )
                        : null,
                    padding: const EdgeInsets.only(left: 2, bottom: 8),
                  ),
                  LiquidGlassSurface(
                    variant: LiquidGlassVariant.card,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < entries.length; i++) ...<Widget>[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.5,
                              color: glass.separator,
                            ),
                          _buildAgendaItem(
                            context,
                            controller,
                            entries[i].$2,
                            periodMap: periodMap,
                            isConflicting: entries[i].$1 < activeCount &&
                                conflictingSet.contains(entries[i].$1),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildAgendaItem(
    BuildContext context,
    AppController controller,
    ScheduleDisplayItem item, {
    required Map<int, PeriodTime> periodMap,
    required bool isConflicting,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final isDark = theme.brightness == Brightness.dark;
    final entry = item.ics;
    final style = CourseLensTheme.courseStyleFor(
      entry.name,
      theme.brightness,
      isActive: item.isCurrentWeek,
    );
    final startClock = periodMap[entry.startPeriod]?.start ?? '--:--';
    final endClock = periodMap[entry.endPeriod]?.end ?? '--:--';
    final fillColor = item.isCurrentWeek
        ? style.accent.withValues(alpha: isDark ? 0.18 : 0.12)
        : (isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04));

    return InkWell(
      onTap: () => _showEntryDetail(context, controller, item, isConflicting),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 58,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    startClock,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: cl.textPrimary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                  Text(
                    endClock,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cl.textTertiary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.startPeriod}-${entry.endPeriod}节',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: cl.textSecondary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CourseLensTheme.adaptiveClipRounded(
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  decoration: ShapeDecoration(
                    color: fillColor,
                    shape: CourseLensTheme.adaptiveRoundedShape(
                      borderRadius: BorderRadius.circular(11),
                      side: isConflicting
                          ? BorderSide(color: cl.danger, width: 1.25)
                          : BorderSide.none,
                    ),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Container(
                          width: 3,
                          color: isConflicting
                              ? cl.danger
                              : (item.isCurrentWeek
                                  ? style.accent
                                  : cl.textTertiary.withValues(alpha: 0.55)),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      entry.name,
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: style.titleColor,
                                      ),
                                    ),
                                    if (!item.isCurrentWeek)
                                      const StatusPill(
                                        label: '非本周',
                                        color: Colors.blueGrey,
                                        compact: true,
                                      ),
                                    if (isConflicting)
                                      StatusPill(
                                        label: '冲突',
                                        color: glass.systemRed,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                InlineMetaText(
                                  parts: <String>[
                                    if (entry.location.isNotEmpty)
                                      entry.location,
                                    if (entry.teacher.isNotEmpty) entry.teacher,
                                  ],
                                  fontSize: 12,
                                  color: style.subtitleColor,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPracticalCoursesSection(
    BuildContext context,
    List<PracticalCourse> courses,
  ) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final glass = context.liquidGlass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '实践与未排时间课程（${courses.length}）',
          subtitle: '集中实训、课程设计、网课或未排定星期节次的教学班',
          padding: const EdgeInsets.only(left: 2, bottom: 8),
        ),
        LiquidGlassSurface(
          variant: LiquidGlassVariant.card,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: <Widget>[
              for (var i = 0; i < courses.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 0.5,
                    color: glass.separator,
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Container(
                            width: 7.5,
                            height: 7.5,
                            decoration: BoxDecoration(
                              color: CourseLensTheme.courseStyleFor(
                                courses[i].name,
                                theme.brightness,
                              ).accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                Text(
                                  courses[i].name,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                  ),
                                ),
                                if (courses[i].isRetake)
                                  StatusPill(
                                    label: '重修',
                                    color: glass.systemOrange,
                                    compact: true,
                                  ),
                              ],
                            ),
                          ),
                          if (courses[i].credits.trim().isNotEmpty)
                            Text(
                              '${courses[i].credits} 学分',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: cl.textSecondary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(left: 16.5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            InlineMetaText(
                              parts: <String>[
                                if (courses[i].teacher.trim().isNotEmpty)
                                  courses[i].teacher,
                                if (courses[i].weeksText.trim().isNotEmpty)
                                  courses[i].weeksText,
                                if (courses[i].category.trim().isNotEmpty)
                                  courses[i].category,
                                if (courses[i].assessment.trim().isNotEmpty)
                                  courses[i].assessment,
                                if (courses[i].campus.trim().isNotEmpty)
                                  courses[i].campus,
                              ],
                            ),
                            if (courses[i].summary.trim().isNotEmpty &&
                                courses[i].summary.trim() !=
                                    courses[i].name.trim()) ...<Widget>[
                              const SizedBox(height: 3),
                              Text(
                                courses[i].summary,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cl.textTertiary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 周次胶囊内的轻量翻周图标按钮（独立按压反馈，避免整颗原生玻璃胶囊缩放抖动）。
class _CapsuleIconStepButton extends StatelessWidget {
  const _CapsuleIconStepButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.size = 30.0,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: MotionPressable(
              pressedScale: 0.86,
              enabled: enabled,
              child: SizedBox(
                width: size,
                height: size,
                child: Center(
                  child: Icon(
                    icon,
                    size: size >= 34.0 ? 17.0 : 16.0,
                    color: enabled
                        ? cl.textPrimary
                        : cl.textTertiary.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
