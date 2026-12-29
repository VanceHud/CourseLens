import 'dart:async';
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
import '../courses/grab_enqueue_sheet.dart';
import '../courses/schedule_sandbox_sheet.dart';
import '../schedule/free_slot_matcher_sheet.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'apple_glass.dart';
import 'apple_glass_shell.dart';

enum _AppleCoursesSubView { selection, enrolled, classrooms }

/// Apple Liquid Glass 专属「课程」工作台：
/// 完整共享 [AppController] 状态与弹窗（自主选课、已选名单 N255010、空教室查询 N2155），
/// 遵循 Apple HIG：悬浮顶栏、分段切换器、概览头卡与检索坞采用液态玻璃，列表卡片保持轻盈高对比通透底。
class AppleCoursesScreen extends StatefulWidget {
  const AppleCoursesScreen({super.key});

  @override
  State<AppleCoursesScreen> createState() => _AppleCoursesScreenState();
}

class _AppleCoursesScreenState extends State<AppleCoursesScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);

  _AppleCoursesSubView _subView = _AppleCoursesSubView.selection;
  int _subViewSlideDirection = 0;

  // 自主选课过滤状态
  final TextEditingController _keywordCtrl = TextEditingController();
  final TextEditingController _teacherCtrl = TextEditingController();
  bool _onlyAvailable = false;
  final Set<String> _expandedCourseIds = <String>{};

  // 已选名单学期选择
  String? _selectedEnrolledTerm;

  // 空教室查询参数状态
  String _campusId = '';
  int? _customQueryWeek;
  int? _customQueryWeekday;
  int _startPeriod = 1;
  int _endPeriod = 2;
  String _roomTypeId = '';
  final TextEditingController _buildingCtrl = TextEditingController();

  // 刷新按钮单次旋转计数
  double _refreshTurns = 0;

  static const List<(String, int, int)> _periodPresets = <(String, int, int)>[
    ('1-2节', 1, 2),
    ('3-4节', 3, 4),
    ('5-6节', 5, 6),
    ('7-8节', 7, 8),
    ('9-11节', 9, 11),
  ];

  static const List<String> _weekdayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_handleScroll);
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients) return;
    final offset = _scrollCtrl.offset;
    final current = _isScrolledNotifier.value;
    final next = current ? offset > 4.0 : offset > 22.0;
    if (next != current) {
      _isScrolledNotifier.value = next;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_handleScroll);
    _scrollCtrl.dispose();
    _isScrolledNotifier.dispose();
    _keywordCtrl.dispose();
    _teacherCtrl.dispose();
    _buildingCtrl.dispose();
    super.dispose();
  }

  Future<void> _triggerSearch(AppController controller) async {
    await controller.searchCourses(
      keyword: _keywordCtrl.text,
      teacher: _teacherCtrl.text,
      onlyAvailable: _onlyAvailable,
    );
  }

  Future<void> _confirmSelect(
    BuildContext context,
    AppController controller,
    CourseOffer offer,
    CourseSection section,
  ) async {
    final confirmed = await showGlassConfirmDialog(
      context: context,
      icon: LucideIcons.bookPlus,
      title: '确认提交选课？',
      message:
          '课程：${offer.name}\n'
          '教学班：${section.name.isEmpty ? section.id : section.name}\n'
          '教师：${section.teacher.isEmpty ? offer.teacher : section.teacher}\n'
          '时间：${section.time.isEmpty ? offer.time : section.time}\n\n'
          '${controller.isDemoMode ? '演示模式：仅在本地沙盒中模拟选课，不会向教务系统发送请求。' : '确认后将向教务系统正式发起选课请求。'}',
      confirmLabel: '确认选课',
    );
    if (confirmed == true && context.mounted) {
      final outcome = await controller.selectCourseConfirmed(offer, section);
      if (context.mounted) {
        showCourseLensSnackBar(
          context,
          outcome.message.isEmpty
              ? '选课结果：${outcome.status.name}'
              : outcome.message,
          tone: outcome.isSuccess
              ? InfoBannerTone.success
              : InfoBannerTone.danger,
        );
      }
    }
  }

  Future<void> _confirmDrop(
    BuildContext context,
    AppController controller,
    SelectedCourse item,
  ) async {
    final confirmed = await showGlassConfirmDialog(
      context: context,
      icon: LucideIcons.triangleAlert,
      title: '二次确认：确定退选该课程？',
      message:
          '即将退选「${item.name}」${item.teacher.isEmpty ? '' : '（${item.teacher}）'}。\n\n'
          '热门课程退选后余量可能立即被其他同学抢占且无法恢复，请谨慎确认。',
      cancelLabel: '保留课程',
      confirmLabel: '确认退课',
      destructive: true,
    );
    if (confirmed == true && context.mounted) {
      final outcome = await controller.dropCourseConfirmed(item);
      if (context.mounted) {
        showCourseLensSnackBar(
          context,
          outcome.message.isEmpty
              ? '退课结果：${outcome.status.name}'
              : outcome.message,
          tone: outcome.isSuccess
              ? InfoBannerTone.success
              : InfoBannerTone.danger,
        );
      }
    }
  }

  String _resolveCampusId(AppController controller) {
    final campuses = controller.effectiveCampuses;
    if (campuses.isEmpty) return _campusId;
    if (campuses.any((c) => c.id == _campusId)) return _campusId;
    return campuses.first.id;
  }

  String _resolveRoomTypeId(AppController controller) {
    final types = controller.effectiveRoomTypes;
    if (types.isEmpty) return _roomTypeId;
    if (types.any((r) => r.id == _roomTypeId)) return _roomTypeId;
    return types.first.id;
  }

  Future<void> _executeClassroomQuery(
    AppController controller, {
    bool forceRefresh = false,
  }) async {
    final maxWeeks = math.max<int>(20, controller.totalWeeks);
    final week = (_customQueryWeek ?? controller.currentWeek).clamp(1, maxWeeks);
    final dayOfWeek =
        (_customQueryWeekday ?? controller.now.weekday).clamp(1, 7);
    await controller.searchEmptyClassrooms(
      EmptyClassroomQuery(
        campusId: _resolveCampusId(controller),
        termId:
            controller.scheduleTermId.isEmpty ? null : controller.scheduleTermId,
        week: week,
        dayOfWeek: dayOfWeek,
        startPeriod: _startPeriod,
        endPeriod: _endPeriod < _startPeriod ? _startPeriod : _endPeriod,
        roomTypeId: _resolveRoomTypeId(controller),
        roomNameKeyword: _buildingCtrl.text.trim(),
      ),
      forceRefresh: forceRefresh,
    );
  }

  void _switchSubView(AppController controller, _AppleCoursesSubView next) {
    if (next == _subView && controller.coursesSubViewIndex == next.index) {
      return;
    }
    setState(() {
      _subViewSlideDirection = next.index.compareTo(_subView.index);
      _subView = next;
    });
    controller.setCoursesSubViewIndex(
      next.index,
      enrolledTermId: _selectedEnrolledTerm ?? controller.scheduleTermId,
    );
  }

  void _handleRefresh(AppController controller) {
    if (controller.isBusy) return;
    if (CourseLensMotion.of(context).allowsTransform) {
      setState(() => _refreshTurns += 1.0);
    }
    switch (_subView) {
      case _AppleCoursesSubView.selection:
        controller.loadCourseCatalog(forceRefresh: true);
      case _AppleCoursesSubView.enrolled:
        controller.loadEnrolledCourses(
          termId: _selectedEnrolledTerm ?? controller.scheduleTermId,
          forceRefresh: true,
        );
      case _AppleCoursesSubView.classrooms:
        _executeClassroomQuery(controller, forceRefresh: true);
    }
  }

  double _computeTotalCredits(AppController controller) {
    double sum = 0;
    if (controller.enrolledCourses.isNotEmpty) {
      for (final e in controller.enrolledCourses) {
        final v = double.tryParse(e.credits.trim());
        if (v != null && v.isFinite) sum += v;
      }
      return sum;
    }
    final seenCodes = <String>{};
    for (final s in controller.schedule.entries) {
      final key =
          s.courseCode.trim().isNotEmpty ? s.courseCode.trim() : s.name.trim();
      if (!seenCodes.add(key)) continue;
      final v = double.tryParse(s.credits.trim());
      if (v != null && v.isFinite) sum += v;
    }
    return sum;
  }

  String _computeNextClassSummary(AppController controller) {
    final actualWeek = controller.actualCurrentWeek;
    if (actualWeek == null) return '当前处于非教学周，可在课表查看全学期安排';
    final now = controller.now;
    final todayDay = now.weekday.clamp(1, 7);
    final activeItems = controller
        .activeDisplayItemsForWeek(actualWeek)
        .where((e) => e.ics.day == todayDay)
        .toList(growable: false)
      ..sort((a, b) => a.ics.startPeriod.compareTo(b.ics.startPeriod));

    if (activeItems.isEmpty) return '今日暂无排课，适合专注选课或自习';

    final periodMap = <int, PeriodTime>{
      for (final p in controller.periodTimes) p.period: p,
    };
    final nowMin = now.hour * 60 + now.minute;
    for (final item in activeItems) {
      final startClock = periodMap[item.ics.startPeriod]?.start ?? '';
      final endClock = periodMap[item.ics.endPeriod]?.end ?? '';
      final startMin = ClockText.parseMinutes(startClock);
      final endMin = ClockText.parseMinutes(endClock);
      if (startMin != null &&
          endMin != null &&
          nowMin >= startMin &&
          nowMin <= endMin) {
        final loc = item.ics.location.trim();
        return '正在上课 · ${item.ics.name}${loc.isEmpty ? '' : ' · $loc'}';
      }
      if (startMin != null && nowMin < startMin) {
        final loc = item.ics.location.trim();
        return '下节 $startClock · ${item.ics.name}${loc.isEmpty ? '' : ' · $loc'}';
      }
    }
    return '今日 ${activeItems.length} 节课已全部结束';
  }

  Widget _buildLoadingCard(BuildContext context, String label) {
    final cl = context.clColors;
    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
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
            label,
            style: TextStyle(fontSize: 13.5, color: cl.textSecondary),
          ),
        ],
      ),
    );
  }

  /// Apple HIG 无描边胶囊筛选芯片（零 BackdropFilter，120fps 顺滑渲染）。
  Widget _buildGlassChoicePill({
    required BuildContext context,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(glass.radiusPill),
                border: highContrast
                    ? Border.all(
                        color:
                            selected ? glass.accent : glass.highContrastBorder,
                        width: 1.0,
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 13.5, color: fg),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        final theme = Theme.of(context);
        final cl = context.clColors;
        final glass = context.liquidGlass;
        final motion = CourseLensMotion.of(context);

        final syncedSubView = _AppleCoursesSubView.values[controller
            .coursesSubViewIndex
            .clamp(0, _AppleCoursesSubView.values.length - 1)];
        if (_subView != syncedSubView) {
          _subViewSlideDirection = syncedSubView.index.compareTo(_subView.index);
          _subView = syncedSubView;
        }

        final prefill = controller.consumePendingClassroomPrefill();
        if (prefill != null) {
          _subView = _AppleCoursesSubView.classrooms;
          if (prefill.campusId.isNotEmpty) {
            _campusId = prefill.campusId;
          }
          _customQueryWeek = prefill.week;
          _customQueryWeekday = prefill.dayOfWeek;
          _startPeriod = prefill.startPeriod;
          _endPeriod = prefill.endPeriod;
          if (prefill.autoSearch) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                unawaited(_executeClassroomQuery(controller));
              }
            });
          }
        }

        final effectiveTerm = (_selectedEnrolledTerm != null &&
                (controller.terms.isEmpty ||
                    controller.terms.contains(_selectedEnrolledTerm)))
            ? _selectedEnrolledTerm!
            : controller.scheduleTermId;
        final enrolledCacheAge = controller.formatCacheAgeLabel(
          AcademicCacheKind.enrolledCourses,
          subKey: effectiveTerm,
        );

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isSplitDesktop =
                  width >= CourseLensMetrics.splitViewBreakpoint;
              final isDesktop = width > CourseLensMetrics.desktopBreakpoint;
              final isNarrow = width < CourseLensMetrics.narrowBreakpoint;
              final horizontalPad = isNarrow ? 16.0 : 24.0;
              final bottomPad = isDesktop
                  ? 36.0
                  : AppleGlassBottomBar.listBottomClearance +
                      MediaQuery.paddingOf(context).bottom;
              final showTransientStatus = controller.isBusy ||
                  controller.statusMessage.trim().isNotEmpty;
              final useToolbarSegment = isDesktop && width >= 860;

              final segmentedOptions =
                  <LiquidGlassSegmentOption<_AppleCoursesSubView>>[
                LiquidGlassSegmentOption<_AppleCoursesSubView>(
                  value: _AppleCoursesSubView.selection,
                  icon: (isNarrow || useToolbarSegment)
                      ? null
                      : LucideIcons.layers,
                  label: '自主选课',
                ),
                LiquidGlassSegmentOption<_AppleCoursesSubView>(
                  value: _AppleCoursesSubView.enrolled,
                  icon: (isNarrow || useToolbarSegment)
                      ? null
                      : LucideIcons.clipboardCheck,
                  label: '已选名单',
                  badgeText: controller.enrolledCourses.isEmpty
                      ? null
                      : '${controller.enrolledCourses.length}',
                ),
                LiquidGlassSegmentOption<_AppleCoursesSubView>(
                  value: _AppleCoursesSubView.classrooms,
                  icon: (isNarrow || useToolbarSegment)
                      ? null
                      : LucideIcons.doorOpen,
                  label: '空教室查询',
                ),
              ];

              final header = _buildScrollReactiveTopHeader(
                context,
                controller,
                cl: cl,
                glass: glass,
                motion: motion,
                effectiveTerm: effectiveTerm,
                enrolledCacheAge: enrolledCacheAge,
                isDesktop: isDesktop,
                isNarrow: isNarrow,
                horizontalPad: horizontalPad,
                centerControl: useToolbarSegment
                    ? LiquidGlassSegmentedControl<_AppleCoursesSubView>(
                        key: const Key('apple-courses-segmented-control'),
                        selected: _subView,
                        expand: false,
                        compact: true,
                        toolbarStyle: true,
                        height: 36.0,
                        onChanged: (next) => _switchSubView(controller, next),
                        options: segmentedOptions,
                      )
                    : null,
              );

              final Widget scrollView = RepaintBoundary(
                child: RefreshIndicator.adaptive(
                  onRefresh: () async => _handleRefresh(controller),
                  child: ListView(
                    controller: _scrollCtrl,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      4,
                      horizontalPad,
                      bottomPad,
                    ),
                    children: <Widget>[
                      if (showTransientStatus)
                        StatusHeaderBanner(
                          isDemoMode: false,
                          schoolName: controller.schoolName,
                          studentName: controller.identity.name,
                          studentId: controller.identity.studentId,
                          department: controller.identity.department,
                          className: controller.identity.className,
                          statusMessage: controller.statusMessage,
                          isBusy: controller.isBusy,
                        ),
                      _buildHeroOverviewCard(
                        context,
                        controller,
                        isNarrow: isNarrow,
                      ),
                      if (!useToolbarSegment) ...<Widget>[
                        const SizedBox(height: 14),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isDesktop ? 420 : double.infinity,
                            ),
                            child: LiquidGlassSegmentedControl<
                                _AppleCoursesSubView>(
                              key: const Key('apple-courses-segmented-control'),
                              selected: _subView,
                              compact: isNarrow,
                              onChanged: (next) =>
                                  _switchSubView(controller, next),
                              options: segmentedOptions,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      MotionContentSwitcher(
                        direction: _subViewSlideDirection,
                        clipBehavior: Clip.hardEdge,
                        child: RepaintBoundary(
                          key: ValueKey<_AppleCoursesSubView>(_subView),
                          child: switch (_subView) {
                            _AppleCoursesSubView.selection =>
                              _buildSelectionSubView(
                                context,
                                controller,
                                theme,
                                isSplitDesktop: isSplitDesktop,
                                isNarrow: isNarrow,
                              ),
                            _AppleCoursesSubView.enrolled =>
                              _buildEnrolledSubView(
                                context,
                                controller,
                                theme,
                                effectiveTerm: effectiveTerm,
                              ),
                            _AppleCoursesSubView.classrooms =>
                              _buildClassroomsSubView(
                                context,
                                controller,
                                theme,
                                isSplitDesktop: isSplitDesktop,
                              ),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  header,
                  Expanded(
                    child: !isDesktop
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

  /// Apple iOS 26 / macOS Tahoe 统一顶栏：采用 [ApplePageHeader] + 合并式 [AppleToolbarGlassCluster]。
  Widget _buildScrollReactiveTopHeader(
    BuildContext context,
    AppController controller, {
    required CourseLensColors cl,
    required LiquidGlassTheme glass,
    required CourseLensMotionSpec motion,
    required String effectiveTerm,
    required String? enrolledCacheAge,
    required bool isDesktop,
    required bool isNarrow,
    required double horizontalPad,
    Widget? centerControl,
  }) {
    final grabCount = controller.grabSnapshot.taskCount;
    final refreshTooltip = switch (_subView) {
      _AppleCoursesSubView.selection => '刷新选课轮次',
      _AppleCoursesSubView.enrolled => enrolledCacheAge == null
          ? '刷新已选名单'
          : '刷新已选名单 · $enrolledCacheAge',
      _AppleCoursesSubView.classrooms => '重新查询空教室',
    };

    final subtitle = <String>[
      controller.isDemoMode
          ? '演示沙盒'
          : (controller.schoolName.trim().isEmpty
              ? '教务工作台'
              : controller.schoolName),
      if (effectiveTerm.isNotEmpty) effectiveTerm,
      if (!controller.isDemoMode &&
          (controller.isOfflineReadOnly || controller.isServerUnreachable) &&
          _subView == _AppleCoursesSubView.enrolled &&
          enrolledCacheAge != null)
        '缓存 · $enrolledCacheAge',
    ].join(' · ');

    final pillHeight = AppleToolbarMetrics.pillHeight(isNarrow: !isDesktop);

    Widget? termTrigger;
    if (controller.terms.isNotEmpty) {
      termTrigger = AppleGlassPopupMenu<String>(
        tooltip: '切换学期',
        nativeSfSymbol: isNarrow ? 'calendar' : null,
        nativeForegroundColor: cl.textPrimary,
        nativeSymbolSize: 16.5,
        nativeSize: const Size(36, 36),
        onSelected: (term) {
          setState(() => _selectedEnrolledTerm = term);
          controller.loadEnrolledCourses(termId: term);
        },
        entries: <AppleGlassMenuEntry<String>>[
          for (final t in controller.terms)
            AppleGlassMenuItem<String>(
              value: t,
              label: '$t 学期',
              sfSymbol: 'calendar',
              checked: t == effectiveTerm,
            ),
        ],
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 7 : 9,
            vertical: 6,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                LucideIcons.calendarRange,
                size: isNarrow ? 15.5 : 14,
                color: cl.textPrimary,
              ),
              if (!isNarrow) ...<Widget>[
                const SizedBox(width: 5),
                Text(
                  effectiveTerm.isEmpty ? '学期' : effectiveTerm,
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

    final refreshItem = AppleToolbarActionItem(
      key: const Key('apple-courses-refresh-button'),
      tooltip: refreshTooltip,
      onPressed: controller.isBusy ? null : () => _handleRefresh(controller),
      child: AnimatedRotation(
        turns: _refreshTurns,
        duration: motion.allowsTransform
            ? const Duration(milliseconds: 320)
            : Duration.zero,
        curve: motion.enterCurve,
        child: Icon(
          LucideIcons.refreshCw,
          size: !isDesktop ? 16.5 : 15,
          color: cl.textPrimary,
        ),
      ),
    );

    final grabEnabled = controller.isGrabFeatureEnabled;
    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (grabEnabled && grabCount > 0) ...<Widget>[
          LiquidGlassButton(
            key: const Key('apple-courses-grab-shortcut'),
            tooltip: '抢课队列（$grabCount 项）',
            compact: true,
            height: pillHeight,
            style: LiquidGlassButtonStyle.prominent,
            tintColor: glass.accent,
            foregroundColor: Colors.white,
            allowNativeGlass: true,
            useNativeControl: true,
            enableBlur: false,
            enableShader: false,
            icon: LucideIcons.zap,
            sfSymbol: 'bolt.fill',
            label: '抢课 $grabCount',
            onPressed: () => controller.selectTab(CourseLensTabs.grab),
          ),
          const SizedBox(width: 6),
        ],
        AppleToolbarGlassCluster(
          height: pillHeight,
          children: <Widget>[
            if (termTrigger != null) ...<Widget>[
              termTrigger,
              const AppleToolbarDivider(),
            ],
            if (isDesktop) ...<Widget>[
              const QuickAiToolbarButton(
                tooltip: 'AI 智能选课助手',
                currentPageLabel: '课程与选课页',
                appleToolbarStyle: true,
              ),
              const AppleToolbarDivider(),
            ],
            if (grabEnabled && grabCount == 0)
              AppleToolbarActionItem(
                key: const Key('apple-courses-grab-shortcut'),
                tooltip: '打开抢课队列',
                onPressed: () => controller.selectTab(CourseLensTabs.grab),
                icon: LucideIcons.zap,
                label: isNarrow ? null : '抢课',
              ),
            refreshItem,
            if (!isDesktop) ...<Widget>[
              const AppleToolbarDivider(),
              const FoldedSettingsToolbarButton(appleToolbarStyle: true),
            ],
          ],
        ),
      ],
    );

    if (isDesktop) {
      return ApplePageHeader(
        title: '课程',
        subtitle: subtitle,
        center: centerControl,
        isScrolled: false,
        isWide: true,
        showScrolledHairline: false,
        horizontalPadding: horizontalPad,
        trailing: trailing,
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: _isScrolledNotifier,
      builder: (_, isScrolled, _) => ApplePageHeader(
        title: '课程',
        subtitle: subtitle,
        center: centerControl,
        isScrolled: isScrolled,
        isWide: false,
        showScrolledHairline: true,
        horizontalPadding: horizontalPad,
        trailing: trailing,
      ),
    );
  }

  /// 开放排版 Apple 概览卡（`LiquidGlassVariant.card`）：3 列 KPI + 0.5pt 发丝分隔，彻底告别卡片套卡片。
  Widget _buildHeroOverviewCard(
    BuildContext context,
    AppController controller, {
    required bool isNarrow,
  }) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final enrolledCount = controller.enrolledCourses.isNotEmpty
        ? controller.enrolledCourses.length
        : controller.selectedCourses.length;
    final totalCredits = _computeTotalCredits(controller);
    final creditsText = totalCredits == totalCredits.roundToDouble()
        ? totalCredits.toStringAsFixed(0)
        : totalCredits.toStringAsFixed(1);
    final offersCount = controller.courseOffers.length;
    final nextClassLine = _computeNextClassSummary(controller);

    Widget statColumn({
      required String label,
      required String value,
      required String unit,
      required Color accent,
    }) {
      return Expanded(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isNarrow ? 6 : 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: cl.textSecondary,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Flexible(
                    child: MotionNumberText(
                      text: value,
                      style: TextStyle(
                        fontSize: isNarrow ? 21 : 23,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    unit,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: cl.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return LiquidGlassSurface(
      key: const Key('apple-courses-hero-card'),
      variant: LiquidGlassVariant.card,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 10 : 12,
              14,
              isNarrow ? 10 : 12,
              13,
            ),
            child: IntrinsicHeight(
              child: Row(
                children: <Widget>[
                  statColumn(
                    label: '已选课程',
                    value: '$enrolledCount',
                    unit: '门',
                    accent: cl.textPrimary,
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    indent: 4,
                    endIndent: 4,
                    color: glass.separator,
                  ),
                  statColumn(
                    label: '已修学分',
                    value: creditsText,
                    unit: '学分',
                    accent: cl.textPrimary,
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    indent: 4,
                    endIndent: 4,
                    color: glass.separator,
                  ),
                  statColumn(
                    label: '本轮可选',
                    value: '$offersCount',
                    unit: '门',
                    accent: offersCount > 0 ? glass.accent : cl.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.5,
            indent: 16,
            endIndent: 16,
            color: glass.separator,
          ),
          InkWell(
            onTap: () => controller.selectTab(1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.clock,
                    size: 14,
                    color: glass.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      nextClassLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: cl.textPrimary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '看课表',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: glass.accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: glass.accent,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===================== 1. 自主选课视图 =====================

  Widget _buildSelectionSubView(
    BuildContext context,
    AppController controller,
    ThemeData theme, {
    required bool isSplitDesktop,
    required bool isNarrow,
  }) {
    if (!controller.canSelectCourses) {
      return LiquidGlassSurface(
        variant: LiquidGlassVariant.card,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EditorialSectionHeader(
              title: '当前教务仅开放只读查询',
              subtitle:
                  '已识别系统：${controller.studySystemId.toUpperCase()}（课表、成绩与考试正常同步）',
            ),
            InfoBanner(
              tone: InfoBannerTone.info,
              message: controller.isGrabFeatureEnabled
                  ? '当前版本选课/抢课写接口已适配新版正方（ZF）与离线演示沙盒；强智/金智/URP 系统默认保持只读安全模式。'
                  : '当前版本选课写接口已适配新版正方（ZF）与离线演示沙盒；强智/金智/URP 系统默认保持只读安全模式。',
            ),
          ],
        ),
      );
    }

    if (controller.isLoadingCourseCatalog &&
        !controller.hasLoadedCourseCatalog) {
      return _buildLoadingCard(context, '正在按需加载自主选课目录...');
    }

    if (!controller.hasLoadedCourseCatalog &&
        (controller.isOfflineReadOnly || controller.isServerUnreachable)) {
      return LiquidGlassSurface(
        key: const Key('courses-selection-offline-empty'),
        variant: LiquidGlassVariant.card,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: CourseLensEmptyState(
          icon: LucideIcons.wifiOff,
          title: '当前无法连接教务获取实时选课目录',
          subtitle:
              '自主选课需实时连接学校教务系统读取可选课程与名额余量。\n离线期间，你仍可随时查看本地已缓存的本学期「已选名单」。',
          action: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              if (controller.isOfflineReadOnly)
                LiquidGlassButton(
                  enableBlur: false,
                  enableShader: false,
                  onPressed: () => controller.openSettings(
                    section: SettingsSectionTarget.login,
                  ),
                  icon: LucideIcons.logIn,
                  label: '去连接登录',
                )
              else
                LiquidGlassButton(
                  enableBlur: false,
                  enableShader: false,
                  onPressed: controller.isBusy
                      ? null
                      : () => controller.loadCourseCatalog(forceRefresh: true),
                  icon: LucideIcons.refreshCw,
                  label: '重试连接选课中心',
                ),
              LiquidGlassButton(
                style: LiquidGlassButtonStyle.prominent,
                enableBlur: false,
                enableShader: false,
                onPressed: () =>
                    _switchSubView(controller, _AppleCoursesSubView.enrolled),
                icon: LucideIcons.clipboardCheck,
                label: '查看本地已选名单',
              ),
            ],
          ),
        ),
      );
    }

    if (controller.selectionRoundClosed) {
      final reason = controller.selectionClosedMessage.trim().isEmpty
          ? '教务系统当前未开放自主选课轮次'
          : controller.selectionClosedMessage.trim();
      return LiquidGlassSurface(
        variant: LiquidGlassVariant.card,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: CourseLensEmptyState(
          icon: LucideIcons.calendarDays,
          title: '当前非选课阶段',
          subtitle: '$reason\n非选课期间仍可全天候查看本学期官方配课与已选课程名单。',
          action: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              LiquidGlassButton(
                enableBlur: false,
                enableShader: false,
                onPressed: controller.isBusy
                    ? null
                    : () => controller.loadCourseCatalog(forceRefresh: true),
                icon: LucideIcons.refreshCw,
                label: '重新检测选课轮次',
              ),
              LiquidGlassButton(
                style: LiquidGlassButtonStyle.prominent,
                enableBlur: false,
                enableShader: false,
                onPressed: () =>
                    _switchSubView(controller, _AppleCoursesSubView.enrolled),
                icon: LucideIcons.clipboardCheck,
                label: '查看已选名单',
              ),
            ],
          ),
        ),
      );
    }

    final filterSection = _buildGlassFilterDock(
      context,
      controller,
      isNarrow: isNarrow,
    );
    final sandboxBanner = controller.sandboxCourses.isEmpty
        ? null
        : _buildSandboxSummaryBanner(context, controller);
    final selectedSection = _buildSelectedCoursesSection(
      context,
      controller,
      theme,
    );
    final offersSection = _buildCourseOffersSection(
      context,
      controller,
      theme,
    );

    if (isSplitDesktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          filterSection,
          if (sandboxBanner != null) ...<Widget>[
            const SizedBox(height: 12),
            sandboxBanner,
          ],
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(flex: 7, child: offersSection),
              const SizedBox(width: 18),
              SizedBox(width: 340, child: selectedSection),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        filterSection,
        if (sandboxBanner != null) ...<Widget>[
          const SizedBox(height: 12),
          sandboxBanner,
        ],
        const SizedBox(height: 18),
        selectedSection,
        const SizedBox(height: 18),
        offersSection,
      ],
    );
  }

  /// Apple HIG 检索坞（课程范围胶囊 + 无边框 fillTertiary 搜索框 + 仅看有余量过滤胶囊 + 检索按钮）。
  Widget _buildGlassFilterDock(
    BuildContext context,
    AppController controller, {
    required bool isNarrow,
  }) {
    final glass = context.liquidGlass;
    final cl = context.clColors;

    InputDecoration appleSearchDecoration({
      required String hint,
      required IconData icon,
    }) {
      return InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13.5, color: cl.textTertiary),
        prefixIcon: Icon(icon, size: 15, color: cl.textSecondary),
        prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        filled: true,
        fillColor: glass.fillTertiary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(
            color: glass.accent.withValues(alpha: 0.72),
            width: 1.5,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (controller.courseScopes.isNotEmpty) ...<Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final scope in controller.courseScopes)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildGlassChoicePill(
                      context: context,
                      label: scope.name,
                      selected: controller.selectedScopeId == scope.id,
                      onTap: () {
                        setState(_expandedCourseIds.clear);
                        controller.selectCourseScope(scope.id);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        LiquidGlassSurface(
          key: const Key('apple-courses-search-bar'),
          variant: LiquidGlassVariant.card,
          borderRadius: BorderRadius.circular(glass.radiusCard),
          padding: EdgeInsets.all(isNarrow ? 12 : 14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stackInputs =
                  constraints.maxWidth < CourseLensMetrics.narrowBreakpoint;
              final keywordField = TextField(
                controller: _keywordCtrl,
                decoration: appleSearchDecoration(
                  hint: '课程名 / 课程号',
                  icon: LucideIcons.search,
                ),
                onSubmitted: (_) => _triggerSearch(controller),
              );
              final teacherField = TextField(
                controller: _teacherCtrl,
                decoration: appleSearchDecoration(
                  hint: '任课教师',
                  icon: LucideIcons.user,
                ),
                onSubmitted: (_) => _triggerSearch(controller),
              );
              final availablePill = _buildGlassChoicePill(
                context: context,
                label: '仅看有余量',
                icon: _onlyAvailable
                    ? LucideIcons.check
                    : LucideIcons.slidersHorizontal,
                selected: _onlyAvailable,
                onTap: () {
                  setState(() => _onlyAvailable = !_onlyAvailable);
                  _triggerSearch(controller);
                },
              );
              final searchBtn = LiquidGlassButton(
                style: LiquidGlassButtonStyle.prominent,
                compact: true,
                height: 36,
                enableBlur: false,
                enableShader: false,
                onPressed: () => _triggerSearch(controller),
                icon: LucideIcons.search,
                label: '检索',
              );

              if (stackInputs) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    keywordField,
                    const SizedBox(height: 8),
                    teacherField,
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        availablePill,
                        const Spacer(),
                        searchBtn,
                      ],
                    ),
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  Expanded(flex: 12, child: keywordField),
                  const SizedBox(width: 10),
                  Expanded(flex: 9, child: teacherField),
                  const SizedBox(width: 10),
                  availablePill,
                  const SizedBox(width: 10),
                  searchBtn,
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedCoursesSection(
    BuildContext context,
    AppController controller,
    ThemeData theme,
  ) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final items = controller.selectedCourses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '本轮已选课程（${items.length}）',
          subtitle: '退选均需二次确认，防止误触丢课',
        ),
        if (items.isEmpty)
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            padding: const EdgeInsets.all(16),
            child: Text(
              '当前轮次暂无已选课程。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cl.textSecondary,
              ),
            ),
          )
        else
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < items.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      thickness: 0.5,
                      color: glass.separator,
                    ),
                  _buildSelectedCourseRow(context, controller, theme, items[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSelectedCourseRow(
    BuildContext context,
    AppController controller,
    ThemeData theme,
    SelectedCourse item,
  ) {
    final cl = context.clColors;
    final tileStyle =
        CourseLensTheme.courseStyleFor(item.name, theme.brightness);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: tileStyle.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: cl.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                InlineMetaText(
                  parts: <String>[
                    item.teacher,
                    item.time,
                    item.location,
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          LiquidGlassButton(
            style: LiquidGlassButtonStyle.destructive,
            compact: true,
            height: 30,
            enableBlur: false,
            enableShader: false,
            onPressed: controller.isBusy
                ? null
                : () => _confirmDrop(context, controller, item),
            icon: LucideIcons.x,
            label: '退课',
          ),
        ],
      ),
    );
  }

  Widget _buildCourseOffersSection(
    BuildContext context,
    AppController controller,
    ThemeData theme,
  ) {
    final offers = controller.courseOffers;
    if (offers.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const EditorialSectionHeader(title: '可选课程列表'),
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: CourseLensEmptyState(
              icon: LucideIcons.bookOpen,
              title: '未找到匹配课程',
              subtitle: '请调整关键词或切换选课轮次后重新检索',
              action: LiquidGlassButton(
                enableBlur: false,
                enableShader: false,
                onPressed: () {
                  _keywordCtrl.clear();
                  _teacherCtrl.clear();
                  setState(() => _onlyAvailable = false);
                  _triggerSearch(controller);
                },
                label: '重置过滤条件',
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '可选课程（${offers.length}）',
          subtitle: controller.isGrabFeatureEnabled
              ? '点击课程展开教学班，支持直接确认选课或加入抢课队列'
              : '点击课程展开教学班，支持加入选课沙盘或直接确认选课',
        ),
        for (var i = 0; i < offers.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 10),
          _buildOfferCard(context, controller, theme, offers[i]),
        ],
      ],
    );
  }

  /// 高可读苹果液态玻璃卡片（`LiquidGlassVariant.card`：零 BackdropFilter 损耗，丝滑滚动）。
  Widget _buildOfferCard(
    BuildContext context,
    AppController controller,
    ThemeData theme,
    CourseOffer offer,
  ) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final expanded = _expandedCourseIds.contains(offer.id);
    final sections = controller.sectionsByCourse[offer.id];
    final isLoadingSections =
        controller.loadingSectionCourseIds.contains(offer.id);
    final sectionError = controller.sectionLoadErrorsByCourse[offer.id];
    final tileStyle =
        CourseLensTheme.courseStyleFor(offer.name, theme.brightness);

    final rem = offer.remaining;
    final remColor = rem == null
        ? cl.textTertiary
        : (rem > 0 ? cl.successOnSubtle : cl.dangerOnSubtle);
    final remLabel = rem == null
        ? '余量未知'
        : (rem > 0 ? '余 $rem / ${offer.capacity}' : '满员 0 / ${offer.capacity}');

    final cap = offer.capacity;
    double? occupiedRatio;
    if (rem != null && cap != null && cap > 0) {
      occupiedRatio = ((cap - rem) / cap).clamp(0.0, 1.0);
    }

    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedCourseIds.remove(offer.id);
                } else {
                  _expandedCourseIds.add(offer.id);
                  controller.loadSectionsForCourse(offer.id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 4,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tileStyle.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                offer.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cl.textPrimary,
                                ),
                              ),
                            ),
                            if (offer.credit.isNotEmpty) ...<Widget>[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tileStyle.fill,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${offer.credit} 学分',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tileStyle.titleColor,
                                    fontFeatures:
                                        CourseLensTheme.tabularFeatures,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        InlineMetaText(
                          parts: <String>[
                            offer.id,
                            offer.teacher,
                            offer.time,
                            offer.location,
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        remLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: remColor,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                      if (occupiedRatio != null) ...<Widget>[
                        const SizedBox(height: 5),
                        SizedBox(
                          width: 72,
                          child: MotionProgressBar(
                            value: occupiedRatio,
                            minHeight: 4,
                            backgroundColor: cl.surfaceSubtle,
                            color: rem! > 0 ? cl.success : cl.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0.0,
                    duration: CourseLensMotion.of(context).normal,
                    curve: CourseLensMotion.of(context).enterCurve,
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 16,
                      color: cl.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          MotionExpandable(
            expanded: expanded,
            child: expanded
                ? Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    decoration: BoxDecoration(
                      color: glass.isDark
                          ? Colors.white.withValues(alpha: 0.03)
                          : glass.fillTertiary.withValues(alpha: 0.45),
                      border: Border(
                        top: BorderSide(
                          color: glass.separator,
                          width: 0.5,
                        ),
                      ),
                    ),
                    child: isLoadingSections
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : sections == null
                            ? Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  Icon(
                                    LucideIcons.wifiOff,
                                    size: 14.5,
                                    color: glass.systemOrange,
                                  ),
                                  Text(
                                    sectionError ?? '尚未加载教学班列表',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cl.textSecondary,
                                    ),
                                  ),
                                  LiquidGlassButton(
                                    key: Key('retry-sections-${offer.id}'),
                                    style: LiquidGlassButtonStyle.regular,
                                    compact: true,
                                    height: 30,
                                    enableBlur: false,
                                    enableShader: false,
                                    onPressed: () =>
                                        controller.loadSectionsForCourse(
                                      offer.id,
                                      forceRefresh: true,
                                    ),
                                    icon: LucideIcons.refreshCw,
                                    label: '重试加载教学班',
                                  ),
                                ],
                              )
                            : sections.isEmpty
                            ? Text(
                                '暂无教学班数据',
                                style: theme.textTheme.bodySmall,
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  for (var sIdx = 0;
                                      sIdx < sections.length;
                                      sIdx++) ...<Widget>[
                                    if (sIdx > 0)
                                      Divider(
                                        height: 18,
                                        thickness: 0.5,
                                        color: glass.separator,
                                      ),
                                    _buildSectionRow(
                                      context,
                                      controller,
                                      theme,
                                      offer,
                                      sections[sIdx],
                                    ),
                                  ],
                                ],
                              ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionRow(
    BuildContext context,
    AppController controller,
    ThemeData theme,
    CourseOffer offer,
    CourseSection section,
  ) {
    final cl = context.clColors;
    final already = controller.selectedCourses.any(
      (s) => s.sectionId == section.id,
    );
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                section.name.isEmpty ? section.id : section.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cl.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              InlineMetaText(
                parts: <String>[
                  section.teacher,
                  section.time,
                  section.location,
                  '余量: ${section.remainingText}',
                ],
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            Builder(
              builder: (_) {
                final secId =
                    section.id.trim().isNotEmpty ? section.id : offer.id;
                final inSandbox = controller.isInSandbox(offer.id, secId);
                return LiquidGlassButton(
                  key: Key('course-sandbox-toggle-${offer.id}-$secId'),
                  style: LiquidGlassButtonStyle.regular,
                  compact: true,
                  height: 32,
                  enableBlur: false,
                  enableShader: false,
                  onPressed: () => controller.toggleSandboxCandidate(
                    offer: offer,
                    section: section,
                  ),
                  icon: inSandbox ? LucideIcons.check : LucideIcons.layers,
                  label: inSandbox ? '移出沙盘' : '加入沙盘',
                );
              },
            ),
            if (controller.isGrabFeatureEnabled)
              LiquidGlassButton(
                style: LiquidGlassButtonStyle.regular,
                compact: true,
                height: 32,
                enableBlur: false,
                enableShader: false,
                onPressed: () => showGrabEnqueueSheet(
                  context,
                  offer: offer,
                  section: section,
                ),
                icon: LucideIcons.zap,
                label: section.isFull ? '满员捡漏' : '加入抢课',
              ),
            LiquidGlassButton(
              style: LiquidGlassButtonStyle.prominent,
              compact: true,
              height: 32,
              enableBlur: false,
              enableShader: false,
              onPressed: already || controller.isBusy
                  ? null
                  : () => _confirmSelect(context, controller, offer, section),
              label: already ? '已选' : '选课',
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSandboxSummaryBanner(
    BuildContext context,
    AppController controller,
  ) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final report = controller.sandboxReport;
    return LiquidGlassSurface(
      key: const Key('courses-sandbox-summary-banner'),
      variant: LiquidGlassVariant.card,
      enableBlur: false,
      enableShader: false,
      elevationShadow: false,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(LucideIcons.layers, size: 16, color: cl.brand),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '选课沙盘已加入 ${report.totalCandidates} 门（${GradeMath.formatFixed(report.totalCredits, 1)} 学分'
                  '${report.hasAnyConflict ? " · 存在撞课预警" : " · 零冲突"}）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cl.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              LiquidGlassButton(
                key: const Key('courses-open-sandbox-sheet-btn'),
                style: LiquidGlassButtonStyle.regular,
                compact: true,
                height: 30,
                enableBlur: false,
                enableShader: false,
                icon: LucideIcons.eye,
                label: '打开沙盘详情',
                onPressed: () => showScheduleSandboxSheet(context),
              ),
              LiquidGlassButton(
                key: const Key('courses-open-free-slot-btn'),
                style: LiquidGlassButtonStyle.regular,
                compact: true,
                height: 30,
                enableBlur: false,
                enableShader: false,
                icon: LucideIcons.users,
                label: '多人空课比对',
                onPressed: () => showFreeSlotMatcherSheet(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===================== 2. 已选名单视图 (N255010) =====================

  Widget _buildEnrolledSubView(
    BuildContext context,
    AppController controller,
    ThemeData theme, {
    required String effectiveTerm,
  }) {
    final glass = context.liquidGlass;
    final items = controller.enrolledCourses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (controller.terms.isNotEmpty) ...<Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final t in controller.terms)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildGlassChoicePill(
                      context: context,
                      label: t,
                      selected: effectiveTerm == t,
                      onTap: () {
                        setState(() => _selectedEnrolledTerm = t);
                        controller.loadEnrolledCourses(termId: t);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        EditorialSectionHeader(
          title:
              '${effectiveTerm.isEmpty ? "当前" : effectiveTerm} 学期已选/配课名单（${items.length}）',
          subtitle: '来自正方选课名单查询（N255010），非选课期间同样全天候可查',
          trailing: LiquidGlassButton(
            tooltip: '重新拉取已选名单',
            circular: true,
            compact: true,
            height: 30,
            enableBlur: false,
            enableShader: false,
            onPressed: controller.isBusy
                ? null
                : () => controller.loadEnrolledCourses(
                      termId: effectiveTerm,
                      forceRefresh: true,
                    ),
            icon: LucideIcons.refreshCw,
          ),
        ),
        if (controller.isLoadingEnrolledCourses && items.isEmpty)
          _buildLoadingCard(context, '正在按需加载已选名单...')
        else if (items.isEmpty)
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: (!controller.hasLoadedEnrolledCourses &&
                    (controller.isOfflineReadOnly ||
                        controller.isServerUnreachable))
                ? CourseLensEmptyState(
                    key: const Key('enrolled-offline-empty'),
                    icon: LucideIcons.wifiOff,
                    title: '当前无法连接教务获取已选名单',
                    subtitle: controller.isOfflineReadOnly
                        ? '当前处于离线只读状态且本机暂无该学期已选名单缓存，连接教务后即可同步'
                        : '本学期已选名单尚未缓存至本机，请检查网络连接或校园网 VPN 后点击重试',
                    action: LiquidGlassButton(
                      enableBlur: false,
                      enableShader: false,
                      onPressed: controller.isBusy
                          ? null
                          : (controller.isOfflineReadOnly
                              ? () => controller.openSettings(
                                    section: SettingsSectionTarget.login,
                                  )
                              : () => controller.loadEnrolledCourses(
                                    termId: effectiveTerm,
                                    forceRefresh: true,
                                  )),
                      icon: controller.isOfflineReadOnly
                          ? LucideIcons.logIn
                          : LucideIcons.refreshCw,
                      label:
                          controller.isOfflineReadOnly ? '去连接登录' : '重试拉取名单',
                    ),
                  )
                : CourseLensEmptyState(
                    icon: LucideIcons.clipboardCheck,
                    title: '暂无已选课程记录',
                    subtitle: '可切换其他学期或点击右上角同步最新教务配课名单',
                    action: LiquidGlassButton(
                      enableBlur: false,
                      enableShader: false,
                      onPressed: controller.isBusy
                          ? null
                          : () => controller.loadEnrolledCourses(
                                termId: effectiveTerm,
                                forceRefresh: true,
                              ),
                      icon: LucideIcons.refreshCw,
                      label: '刷新名单',
                    ),
                  ),
          )
        else
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < items.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      thickness: 0.5,
                      color: glass.separator,
                    ),
                  _buildEnrolledCourseRow(context, theme, items[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildEnrolledCourseRow(
    BuildContext context,
    ThemeData theme,
    EnrolledCourseEntry entry,
  ) {
    final cl = context.clColors;
    final tileStyle = CourseLensTheme.courseStyleFor(
      entry.courseName,
      theme.brightness,
    );
    final statusLabel = entry.selectionStatus.trim().isEmpty
        ? '已选'
        : entry.selectionStatus.trim();
    final categoryLabel = entry.category.trim().isNotEmpty
        ? entry.category.trim()
        : entry.courseType.trim();

    final codeAndTeacher = <String>[
      if (entry.courseCode.trim().isNotEmpty) '课程号 ${entry.courseCode.trim()}',
      if (entry.teachingClass.trim().isNotEmpty)
        '教学班 ${entry.teachingClass.trim()}',
      if (entry.teacher.trim().isNotEmpty) '教师 ${entry.teacher.trim()}',
    ];

    final timeAndPlace = <String>[
      if (entry.scheduleText.trim().isNotEmpty) entry.scheduleText.trim(),
      if (entry.weeksText.trim().isNotEmpty &&
          !entry.scheduleText.contains(entry.weeksText.trim()))
        entry.weeksText.trim(),
      if (entry.campus.trim().isNotEmpty) entry.campus.trim(),
      if (entry.location.trim().isNotEmpty) entry.location.trim(),
    ];

    final subtitleChips = <String>[
      if (entry.credits.trim().isNotEmpty) '${entry.credits.trim()} 学分',
      if (categoryLabel.isNotEmpty) categoryLabel,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: tileStyle.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      entry.courseName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cl.textPrimary,
                      ),
                    ),
                    if (entry.isRetake)
                      const StatusPill(
                        label: '重修',
                        color: CourseLensTheme.warningAmber,
                        compact: true,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: statusLabel,
                color: CourseLensTheme.successGreen,
                compact: true,
              ),
            ],
          ),
          if (subtitleChips.isNotEmpty || codeAndTeacher.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            Padding(
              padding: const EdgeInsets.only(left: 18),
              child: InlineMetaText(
                parts: <String>[...subtitleChips, ...codeAndTeacher],
              ),
            ),
          ],
          if (timeAndPlace.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.only(left: 18),
              child: InlineMetaText(
                parts: timeAndPlace,
                color: cl.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===================== 3. 空教室查询视图 (N2155) =====================

  Widget _buildClassroomsSubView(
    BuildContext context,
    AppController controller,
    ThemeData theme, {
    required bool isSplitDesktop,
  }) {
    final filterPanel = _buildClassroomsFilterPanel(
      context,
      controller,
      theme,
      compactColumns: isSplitDesktop,
    );
    final resultPanel = _buildClassroomsResultSection(
      context,
      controller,
      theme,
    );

    if (isSplitDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 360, child: filterPanel),
          const SizedBox(width: 18),
          Expanded(child: resultPanel),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        filterPanel,
        const SizedBox(height: 18),
        resultPanel,
      ],
    );
  }

  Widget _buildClassroomsFilterPanel(
    BuildContext context,
    AppController controller,
    ThemeData theme, {
    required bool compactColumns,
  }) {
    final cl = context.clColors;
    final campuses = controller.effectiveCampuses;
    final roomTypes = controller.effectiveRoomTypes;
    final activeCampusId = _resolveCampusId(controller);
    final activeRoomTypeId = _resolveRoomTypeId(controller);
    final maxWeeks = math.max(20, controller.totalWeeks);
    final effectiveWeek =
        (_customQueryWeek ?? controller.currentWeek).clamp(1, maxWeeks);
    final effectiveWeekday =
        (_customQueryWeekday ?? controller.now.weekday).clamp(1, 7);
    final maxPeriod = math.max(12, controller.periodTimes.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EditorialSectionHeader(
          title: '空教室检索条件（N2155）',
          subtitle: '默认定位当前周次与今日星期，自动适配本校校区列表',
        ),
        LiquidGlassSurface(
          variant: LiquidGlassVariant.card,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '校区选择',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cl.textSecondary,
                    ),
                  ),
                  if (controller.isLoadingClassroomFilters) ...<Widget>[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final campus in campuses)
                    _buildGlassChoicePill(
                      context: context,
                      label: campus.name,
                      selected: activeCampusId == campus.id,
                      onTap: () => setState(() => _campusId = campus.id),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stackBuilding = compactColumns ||
                      constraints.maxWidth < CourseLensMetrics.narrowBreakpoint;
                  final weekDropdown = StyledDropdownField<int>(
                    value: effectiveWeek,
                    labelText: '教学周',
                    prefixIcon: const Icon(LucideIcons.calendarDays, size: 15.5),
                    items: <DropdownMenuItem<int>>[
                      for (var w = 1; w <= maxWeeks; w++)
                        DropdownMenuItem<int>(
                          value: w,
                          child: Text(
                            w == controller.actualCurrentWeek
                                ? '第 $w 周(本周)'
                                : '第 $w 周',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _customQueryWeek = v);
                    },
                  );
                  final weekdayDropdown = StyledDropdownField<int>(
                    value: effectiveWeekday,
                    labelText: '星期',
                    prefixIcon: const Icon(LucideIcons.calendar, size: 15.5),
                    items: <DropdownMenuItem<int>>[
                      for (var d = 1; d <= 7; d++)
                        DropdownMenuItem<int>(
                          value: d,
                          child: Text(
                            d == controller.now.weekday
                                ? '${_weekdayLabels[d - 1]}(今日)'
                                : _weekdayLabels[d - 1],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _customQueryWeekday = v);
                    },
                  );
                  final buildingField = TextField(
                    controller: _buildingCtrl,
                    decoration: const InputDecoration(
                      labelText: '教学楼 / 教室号（可选）',
                      hintText: '如：明德楼 / 博学楼 / 教室编号',
                      prefixIcon: Icon(LucideIcons.building2, size: 15.5),
                    ),
                    onSubmitted: (_) => _executeClassroomQuery(controller),
                  );

                  if (stackBuilding) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(child: weekDropdown),
                            const SizedBox(width: 10),
                            Expanded(child: weekdayDropdown),
                          ],
                        ),
                        const SizedBox(height: 10),
                        buildingField,
                      ],
                    );
                  }

                  return Row(
                    children: <Widget>[
                      Expanded(flex: 10, child: weekDropdown),
                      const SizedBox(width: 10),
                      Expanded(flex: 9, child: weekdayDropdown),
                      const SizedBox(width: 10),
                      Expanded(flex: 12, child: buildingField),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                '节次区间',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cl.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final preset in _periodPresets)
                    _buildGlassChoicePill(
                      context: context,
                      label: preset.$1,
                      selected: _startPeriod == preset.$2 &&
                          _endPeriod == preset.$3,
                      onTap: () => setState(() {
                        _startPeriod = preset.$2;
                        _endPeriod = preset.$3;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StyledDropdownField<int>(
                      value: _startPeriod.clamp(1, maxPeriod),
                      labelText: '起始节',
                      items: <DropdownMenuItem<int>>[
                        for (var p = 1; p <= maxPeriod; p++)
                          DropdownMenuItem<int>(
                            value: p,
                            child: Text(
                              '第 $p 节',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _startPeriod = v;
                          if (_endPeriod < _startPeriod) {
                            _endPeriod = _startPeriod;
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StyledDropdownField<int>(
                      value: _endPeriod.clamp(_startPeriod, maxPeriod),
                      labelText: '结束节',
                      items: <DropdownMenuItem<int>>[
                        for (var p = _startPeriod; p <= maxPeriod; p++)
                          DropdownMenuItem<int>(
                            value: p,
                            child: Text(
                              '第 $p 节',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _endPeriod = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '场地类别',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cl.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final rt in roomTypes)
                    _buildGlassChoicePill(
                      context: context,
                      label: rt.name,
                      selected: activeRoomTypeId == rt.id,
                      onTap: () => setState(() => _roomTypeId = rt.id),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: LiquidGlassButton(
                  style: LiquidGlassButtonStyle.prominent,
                  height: 40,
                  enableBlur: false,
                  enableShader: false,
                  onPressed: controller.isBusy
                      ? null
                      : () => _executeClassroomQuery(controller),
                  icon: LucideIcons.search,
                  label: '查询空闲教室',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClassroomsResultSection(
    BuildContext context,
    AppController controller,
    ThemeData theme,
  ) {
    final glass = context.liquidGlass;
    if (!controller.hasSearchedEmptyClassrooms) {
      final isOffline =
          controller.isOfflineReadOnly || controller.isServerUnreachable;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const EditorialSectionHeader(title: '空闲教室列表'),
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: CourseLensEmptyState(
              key: isOffline ? const Key('classrooms-offline-empty') : null,
              icon: isOffline ? LucideIcons.wifiOff : LucideIcons.doorOpen,
              title: isOffline
                  ? '当前离线，无法实时检索空闲教室'
                  : '点击「查询空闲教室」开始检索',
              subtitle: isOffline
                  ? '空闲教室属于教务实时动态数据（不在本机落盘缓存），请连接网络或接入校园网 VPN 后查询'
                  : '支持按校区、周次、节次与场地类别实时检索各教学楼空闲教室与自习室',
              action: LiquidGlassButton(
                style: LiquidGlassButtonStyle.prominent,
                enableBlur: false,
                enableShader: false,
                onPressed: controller.isBusy
                    ? null
                    : (controller.isOfflineReadOnly
                        ? () => controller.openSettings(
                              section: SettingsSectionTarget.login,
                            )
                        : () => _executeClassroomQuery(controller)),
                icon: controller.isOfflineReadOnly
                    ? LucideIcons.logIn
                    : LucideIcons.search,
                label: controller.isOfflineReadOnly
                    ? '去连接登录'
                    : (isOffline ? '重试查询空教室' : '立即查询今日空教室'),
              ),
            ),
          ),
        ],
      );
    }

    final rooms = controller.emptyClassrooms;
    if (rooms.isEmpty) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          EditorialSectionHeader(title: '空闲教室列表（0）'),
          LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            child: CourseLensEmptyState(
              icon: LucideIcons.searchX,
              title: '未找到符合条件的空闲教室',
              subtitle: '请尝试放宽节次区间、场地类别或更换教学楼重新检索',
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '空闲教室列表（${rooms.length}）',
          subtitle: '教室名称、所属楼宇、场地类型与上课/考试座位数',
        ),
        LiquidGlassSurface(
          variant: LiquidGlassVariant.card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < rooms.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    thickness: 0.5,
                    color: glass.separator,
                  ),
                _buildClassroomRow(context, theme, rooms[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClassroomRow(
    BuildContext context,
    ThemeData theme,
    EmptyClassroom room,
  ) {
    final cl = context.clColors;
    final seatSummary = <String>[
      if (room.seats != null) '座位 ${room.seats}',
      if (room.examSeats != null) '考位 ${room.examSeats}',
    ].join(' / ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      room.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cl.textPrimary,
                      ),
                    ),
                    if (room.type.trim().isNotEmpty)
                      StatusPill(
                        label: room.type.trim(),
                        color: CourseLensTheme.brandBlue,
                        compact: true,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                InlineMetaText(
                  parts: <String>[
                    if (room.campus.trim().isNotEmpty) room.campus.trim(),
                    if (room.building.trim().isNotEmpty) room.building.trim(),
                    if (room.code.trim().isNotEmpty && room.code != room.name)
                      '编号 ${room.code.trim()}',
                  ],
                ),
              ],
            ),
          ),
          if (seatSummary.isNotEmpty) ...<Widget>[
            const SizedBox(width: 10),
            StatusPill(
              label: seatSummary,
              color: CourseLensTheme.successGreen,
              compact: true,
            ),
          ],
        ],
      ),
    );
  }
}
