import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/active_tab_controller.dart';
import '../core/folded_settings_button.dart';
import '../core/motion.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../state/app_controller.dart';
import 'gpa_simulator_sheet.dart';

enum _AcademicHubTab { grades, exams, progress }

enum _GradeCategoryFilter { all, compulsoryOnly, compulsoryAndMajorElective }

enum _GradeSortMode { byTerm, byScoreDesc, byGpaDesc, byCreditsDesc }

/// 「学业」中心标签页（shadcn/ui Zinc）：
/// - 成绩单：高对比排印 GPA 总览 + 宽屏双栏工作台 + 1px 分隔成绩表；
/// - 考试安排：清晰考期表（倒计时、考场与座位一目了然）；
/// - 学业进度：结构化培养方案学分树与修读状态清单。
class GradesScreen extends StatefulWidget {
  const GradesScreen({super.key});

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);
  _AcademicHubTab _activeTab = _AcademicHubTab.grades;
  int _tabSlideDirection = 0;

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  _GradeCategoryFilter _categoryFilter = _GradeCategoryFilter.all;
  bool _deduplicateRetakes = false;
  _GradeSortMode _sortMode = _GradeSortMode.byTerm;
  final Set<String> _expandedGradeKeys = <String>{};

  final Set<String> _expandedCategoryIds = <String>{};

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
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _scoreTint(String scoreText) {
    final trimmed = scoreText.trim();
    final n = double.tryParse(trimmed);
    if (n != null) {
      if (n >= 90) return CourseLensTheme.successGreen;
      if (n >= 80) return CourseLensTheme.tealAccent;
      if (n >= 60) return CourseLensTheme.warningAmber;
      return CourseLensTheme.dangerRed;
    }
    if (trimmed.contains('优') ||
        trimmed.contains('良') ||
        trimmed == '合格' ||
        trimmed == '通过') {
      return CourseLensTheme.successGreen;
    }
    if (trimmed.contains('不及格') ||
        trimmed.contains('不合格') ||
        trimmed.contains('未通过')) {
      return CourseLensTheme.dangerRed;
    }
    return CourseLensTheme.tealAccent;
  }

  bool _matchesCategoryFilter(GradeEntry entry) {
    final cat = entry.category.trim();
    return switch (_categoryFilter) {
      _GradeCategoryFilter.all => true,
      _GradeCategoryFilter.compulsoryOnly => cat.contains('必修'),
      _GradeCategoryFilter.compulsoryAndMajorElective => cat.contains('必修') ||
          (cat.contains('专') && cat.contains('选')) ||
          cat.contains('专业选修') ||
          cat.contains('专业限选') ||
          cat.contains('方向选修'),
    };
  }

  bool _matchesSearch(GradeEntry entry, String q) {
    if (q.isEmpty) return true;
    return entry.name.toLowerCase().contains(q) ||
        entry.courseCode.toLowerCase().contains(q) ||
        entry.teacher.toLowerCase().contains(q) ||
        entry.department.toLowerCase().contains(q) ||
        entry.category.toLowerCase().contains(q);
  }

  List<GradeEntry> _buildVisibleGrades(List<GradeEntry> baseGrades) {
    final q = _searchQuery.trim().toLowerCase();
    var working = baseGrades
        .where((g) => _matchesCategoryFilter(g) && _matchesSearch(g, q))
        .toList();
    if (_deduplicateRetakes) {
      working = GradeMath.deduplicateCourses(working).toList();
    }
    switch (_sortMode) {
      case _GradeSortMode.byTerm:
        working.sort((a, b) => b.term.compareTo(a.term));
      case _GradeSortMode.byScoreDesc:
        working.sort((a, b) {
          final sa = GradeMath.effectiveScore(a) ?? -1.0;
          final sb = GradeMath.effectiveScore(b) ?? -1.0;
          final cmp = sb.compareTo(sa);
          return cmp != 0 ? cmp : b.term.compareTo(a.term);
        });
      case _GradeSortMode.byGpaDesc:
        working.sort((a, b) {
          final ga = double.tryParse(a.gradePoint.trim()) ?? -1.0;
          final gb = double.tryParse(b.gradePoint.trim()) ?? -1.0;
          final cmp = gb.compareTo(ga);
          return cmp != 0 ? cmp : b.term.compareTo(a.term);
        });
      case _GradeSortMode.byCreditsDesc:
        working.sort((a, b) {
          final ca = double.tryParse(a.credits.trim()) ?? -1.0;
          final cb = double.tryParse(b.credits.trim()) ?? -1.0;
          final cmp = cb.compareTo(ca);
          return cmp != 0 ? cmp : b.term.compareTo(a.term);
        });
    }
    return working;
  }

  List<String> _unionTerms(Iterable<String> a, Iterable<String> b) {
    final set = <String>{
      for (final t in a)
        if (t.trim().isNotEmpty) t.trim(),
      for (final t in b)
        if (t.trim().isNotEmpty) t.trim(),
    };
    final list = set.toList()..sort((x, y) => y.compareTo(x));
    return list;
  }

  void _switchHubTab(AppController controller, _AcademicHubTab next) {
    if (next == _activeTab && controller.academicHubTabIndex == next.index) {
      return;
    }
    setState(() {
      _tabSlideDirection = next.index.compareTo(_activeTab.index);
      _activeTab = next;
    });
    controller.setAcademicHubTabIndex(next.index);
  }

  Widget _buildLoadingCard(BuildContext context, String label) {
    final cl = context.clColors;
    return PaperGroup(
      padding: const EdgeInsets.symmetric(
        horizontal: CourseLensMetrics.space4,
        vertical: CourseLensMetrics.space6,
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
            label,
            style: TextStyle(fontSize: 13.5, color: cl.textSecondary),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        final syncedTab = _AcademicHubTab.values[controller.academicHubTabIndex
            .clamp(0, _AcademicHubTab.values.length - 1)];
        if (_activeTab != syncedTab) {
          _tabSlideDirection = syncedTab.index.compareTo(_activeTab.index);
          _activeTab = syncedTab;
        }
        final activeCacheKind = switch (_activeTab) {
          _AcademicHubTab.grades => AcademicCacheKind.grades,
          _AcademicHubTab.exams => AcademicCacheKind.exams,
          _AcademicHubTab.progress => AcademicCacheKind.academicProgress,
        };
        final activeRefreshBaseLabel = switch (_activeTab) {
          _AcademicHubTab.grades => '刷新成绩单',
          _AcademicHubTab.exams => '刷新考试安排',
          _AcademicHubTab.progress => '刷新学业进度',
        };
        final activeCacheAge = controller.formatCacheAgeLabel(activeCacheKind);
        final isOfflineState = !controller.isDemoMode &&
            (controller.isOfflineReadOnly || controller.isServerUnreachable);
        final refreshTooltip = activeCacheAge == null
            ? activeRefreshBaseLabel
            : '$activeRefreshBaseLabel · $activeCacheAge';

        void triggerRefresh() {
          switch (_activeTab) {
            case _AcademicHubTab.grades:
              controller.loadGrades(forceRefresh: true);
            case _AcademicHubTab.exams:
              controller.loadExams(forceRefresh: true);
            case _AcademicHubTab.progress:
              controller.loadAcademicProgress(forceRefresh: true);
          }
        }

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

              final segmentedControl = Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isSplitDesktop ? 420 : double.infinity,
                  ),
                  child: EditorialSegmentedControl<_AcademicHubTab>(
                    selected: _activeTab,
                    onChanged: (next) => _switchHubTab(controller, next),
                    options: <EditorialSegmentOption<_AcademicHubTab>>[
                      const EditorialSegmentOption(
                        value: _AcademicHubTab.grades,
                        label: '成绩单',
                      ),
                      EditorialSegmentOption(
                        value: _AcademicHubTab.exams,
                        label: controller.exams.isEmpty
                            ? '考试安排'
                            : '考试安排(${controller.exams.length})',
                      ),
                      const EditorialSegmentOption(
                        value: _AcademicHubTab.progress,
                        label: '学业进度',
                      ),
                    ],
                  ),
                ),
              );

              final activeContent = MotionContentSwitcher(
                direction: _tabSlideDirection,
                clipBehavior: Clip.hardEdge,
                child: RepaintBoundary(
                  key: ValueKey<_AcademicHubTab>(_activeTab),
                  child: switch (_activeTab) {
                    _AcademicHubTab.grades => _buildGradesSection(
                        context,
                        controller,
                        isSplitDesktop: isSplitDesktop,
                      ),
                    _AcademicHubTab.exams =>
                      _buildExamsSection(context, controller),
                    _AcademicHubTab.progress => _buildProgressSection(
                        context,
                        controller,
                        isSplitDesktop: isSplitDesktop,
                      ),
                  },
                ),
              );

              final bottomPad = isDesktop
                  ? 36.0
                  : AppleGlassBottomBar.listBottomClearance +
                      MediaQuery.paddingOf(context).bottom;
              final showTransientStatus = controller.isBusy ||
                  controller.statusMessage.trim().isNotEmpty;
              final subtitleParts = <String>[
                if (controller.isDemoMode)
                  '演示沙盒'
                else if (controller.schoolName.trim().isNotEmpty)
                  controller.schoolName,
                if (isOfflineState && activeCacheAge != null)
                  '缓存 · $activeCacheAge',
              ];
              final headerSubtitle =
                  subtitleParts.isEmpty ? null : subtitleParts.join(' · ');
              final useToolbarSegment = isDesktop && width >= 760;

              final toolbarSegment =
                  LiquidGlassSegmentedControl<_AcademicHubTab>(
                key: const Key('apple-grades-segmented-control'),
                selected: _activeTab,
                expand: false,
                compact: true,
                toolbarStyle: true,
                height: 36.0,
                onChanged: (next) => _switchHubTab(controller, next),
                options: <LiquidGlassSegmentOption<_AcademicHubTab>>[
                  const LiquidGlassSegmentOption(
                    value: _AcademicHubTab.grades,
                    label: '成绩单',
                  ),
                  LiquidGlassSegmentOption(
                    value: _AcademicHubTab.exams,
                    label: controller.exams.isEmpty
                        ? '考试安排'
                        : '考试安排(${controller.exams.length})',
                  ),
                  const LiquidGlassSegmentOption(
                    value: _AcademicHubTab.progress,
                    label: '学业进度',
                  ),
                ],
              );

              final pillHeight =
                  AppleToolbarMetrics.pillHeight(isNarrow: !isDesktop);
              final trailingCluster = AppleToolbarGlassCluster(
                height: pillHeight,
                children: <Widget>[
                  const QuickAiToolbarButton(
                    tooltip: 'AI 学业与 GPA 诊断',
                    currentPageLabel: '学业与成绩页',
                    appleToolbarStyle: true,
                  ),
                  const AppleToolbarDivider(),
                  AppleToolbarActionItem(
                    key: const Key('apple-grades-refresh-button'),
                    tooltip: refreshTooltip,
                    onPressed: controller.isBusy ? null : triggerRefresh,
                    icon: LucideIcons.refreshCw,
                  ),
                  if (!isDesktop) ...<Widget>[
                    const AppleToolbarDivider(),
                    const FoldedSettingsToolbarButton(
                      appleToolbarStyle: true,
                    ),
                  ],
                ],
              );

              final Widget header = isDesktop
                  ? ApplePageHeader(
                      title: '学业与成绩',
                      subtitle: headerSubtitle,
                      isScrolled: false,
                      isWide: true,
                      showScrolledHairline: false,
                      horizontalPadding: horizontalPad,
                      center: useToolbarSegment ? toolbarSegment : null,
                      trailing: trailingCluster,
                    )
                  : ValueListenableBuilder<bool>(
                      valueListenable: _isScrolledNotifier,
                      builder: (_, isScrolled, _) => ApplePageHeader(
                        title: '学业与成绩',
                        subtitle: headerSubtitle,
                        isScrolled: isScrolled,
                        isWide: false,
                        showScrolledHairline: true,
                        horizontalPadding: horizontalPad,
                        center: useToolbarSegment ? toolbarSegment : null,
                        trailing: trailingCluster,
                      ),
                    );

              final Widget scrollView = RepaintBoundary(
                child: RefreshIndicator.adaptive(
                  onRefresh: () async => triggerRefresh(),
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
                      if (!useToolbarSegment) ...<Widget>[
                        segmentedControl,
                        const SizedBox(height: 16),
                      ],
                      activeContent,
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

  // ===================== 1. 成绩单视图 =====================

  Widget _buildGradesSection(
    BuildContext context,
    AppController controller, {
    required bool isSplitDesktop,
  }) {
    final hasCustomFilter = _searchQuery.trim().isNotEmpty ||
        _categoryFilter != _GradeCategoryFilter.all;
    final visibleGrades = _buildVisibleGrades(controller.filteredGrades);
    final summary = hasCustomFilter
        ? GradeMath.summarize(GradeReport(grades: visibleGrades))
        : controller.filteredGradeSummary;

    final gradeTerms = _unionTerms(
      controller.terms,
      controller.gradeReport.grades.map((g) => g.term),
    );

    if (isSplitDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 348,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildEditorialGpaOverview(
                  context,
                  controller: controller,
                  summary: summary,
                  visibleGrades: visibleGrades,
                  filterTerm: controller.gradesTermFilter,
                  hasCustomFilter: hasCustomFilter,
                  compactSidebar: true,
                ),
                if (gradeTerms.isNotEmpty) ...<Widget>[
                  const SizedBox(height: CourseLensMetrics.space4),
                  const SectionGroupLabel(label: '按学期筛选'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      LiquidGlassChoicePill(
                        compact: true,
                        label: '全部学期',
                        selected: controller.gradesTermFilter.isEmpty,
                        onTap: () => controller.setGradesTermFilter(''),
                      ),
                      for (final t in gradeTerms)
                        LiquidGlassChoicePill(
                          compact: true,
                          label: t,
                          selected: controller.gradesTermFilter == t,
                          onTap: () => controller.setGradesTermFilter(t),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: CourseLensMetrics.space4),
                _buildGradesFilterControls(context),
              ],
            ),
          ),
          const SizedBox(width: CourseLensMetrics.space5),
          Expanded(
            child: _buildGradesLedger(context, controller, visibleGrades),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildEditorialGpaOverview(
          context,
          controller: controller,
          summary: summary,
          visibleGrades: visibleGrades,
          filterTerm: controller.gradesTermFilter,
          hasCustomFilter: hasCustomFilter,
          compactSidebar: false,
        ),
        if (gradeTerms.isNotEmpty) ...<Widget>[
          const SizedBox(height: CourseLensMetrics.space4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: LiquidGlassChoicePill(
                    compact: true,
                    label: '全部学期',
                    selected: controller.gradesTermFilter.isEmpty,
                    onTap: () => controller.setGradesTermFilter(''),
                  ),
                ),
                for (final t in gradeTerms)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: LiquidGlassChoicePill(
                      compact: true,
                      label: t,
                      selected: controller.gradesTermFilter == t,
                      onTap: () => controller.setGradesTermFilter(t),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: CourseLensMetrics.space4),
        _buildGradesFilterControls(context),
        const SizedBox(height: CourseLensMetrics.space4),
        _buildGradesLedger(context, controller, visibleGrades),
      ],
    );
  }

  /// 开放式编辑风 GPA 概览（去除蓝光渐变 Hero 与套娃小卡片）。
  Widget _buildEditorialGpaOverview(
    BuildContext context, {
    required AppController controller,
    required GradeSummary summary,
    required List<GradeEntry> visibleGrades,
    required String filterTerm,
    required bool hasCustomFilter,
    required bool compactSidebar,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final separatorColor = isGlass ? context.liquidGlass.separator : cl.border;
    final separatorWidth = isGlass ? 0.5 : CourseLensMetrics.hairline;
    final buckets = <(String, int, Color)>[
      ('优', summary.excellent, cl.success),
      ('良', summary.good, cl.brand),
      ('中', summary.medium, cl.teal),
      ('及格', summary.pass, cl.warning),
      ('不及格', summary.failing < 0 ? 0 : summary.failing, cl.danger),
    ];
    final categoryEntries = summary.creditsByCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final creditsRatioText = summary.attemptedCredits > 0
        ? '${GradeMath.formatFixed(summary.earnedCredits, 1)} / ${GradeMath.formatFixed(summary.attemptedCredits, 1)}'
        : '--';

    final scopeEyebrow = filterTerm.isEmpty
        ? (hasCustomFilter ? '筛选范围统计' : '全学程成绩总览')
        : '$filterTerm 学期';

    final activeScale = controller.gpaScale;
    final scopedGrades = hasCustomFilter
        ? GradeReport(grades: visibleGrades)
        : (filterTerm.isEmpty
            ? controller.gradeReport
            : GradeReport(grades: controller.filteredGrades));
    final scaleSnap = GpaScaleCalculator.computeSnapshot(scopedGrades, activeScale);
    final displayedGpaText = activeScale == GpaScaleKind.portalNative
        ? summary.gpaText
        : scaleSnap.overallGpaText;
    final displayedCompulsoryGpa = activeScale == GpaScaleKind.portalNative
        ? summary.compulsoryGpa
        : scaleSnap.compulsoryGpaText;

    return PaperGroup(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  scopeEyebrow,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cl.textTertiary,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              AppleGlassPopupMenu<GpaScaleKind>(
                key: const Key('grades-gpa-scale-menu'),
                tooltip: '切换 GPA 绩点换算算法',
                onSelected: controller.setGpaScale,
                entries: <AppleGlassMenuEntry<GpaScaleKind>>[
                  for (final kind in GpaScaleKind.values)
                    AppleGlassMenuItem<GpaScaleKind>(
                      value: kind,
                      label: kind.label,
                      checked: kind == activeScale,
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(LucideIcons.scale, size: 12.5, color: cl.brand),
                      const SizedBox(width: 4),
                      Text(
                        activeScale.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cl.brand,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(LucideIcons.chevronDown, size: 12, color: cl.brand),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${summary.courseCount} 门课程',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cl.textSecondary,
                  fontFeatures: CourseLensTheme.tabularFeatures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 核心大字排印 GPA + 并排关键指标
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      activeScale == GpaScaleKind.portalNative
                          ? '平均学分绩点 (GPA)'
                          : '折算 GPA (${activeScale.label})',
                      style: TextStyle(
                        fontSize: 12,
                        color: cl.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    MotionNumberText(
                      text: displayedGpaText,
                      style: TextStyle(
                        fontSize: compactSidebar ? 40 : 44,
                        fontWeight: FontWeight.w700,
                        height: 1.05,
                        letterSpacing: -1.2,
                        color: isGlass ? cl.textPrimary : cl.brand,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    '加权平均分',
                    style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                  ),
                  MotionNumberText(
                    text: summary.weightedAverageScore,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: cl.textPrimary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(
            height: 1,
            thickness: separatorWidth,
            color: separatorColor,
          ),
          const SizedBox(height: 12),
          // 开放式发丝线三列指标
          Row(
            children: <Widget>[
              Expanded(
                child: _buildOpenMetric(
                  cl,
                  label: '必修绩点',
                  value: displayedCompulsoryGpa,
                ),
              ),
              Container(
                width: separatorWidth,
                height: 28,
                color: separatorColor,
              ),
              Expanded(
                child: _buildOpenMetric(
                  cl,
                  label: '统计修读学分',
                  value: summary.creditsText,
                  centered: true,
                ),
              ),
              Container(
                width: separatorWidth,
                height: 28,
                color: separatorColor,
              ),
              Expanded(
                child: _buildOpenMetric(
                  cl,
                  label: '已获 / 修读',
                  value: creditsRatioText,
                  alignEnd: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: LiquidGlassChoicePill(
              key: const Key('grades-open-gpa-simulator-btn'),
              compact: true,
              icon: LucideIcons.calculator,
              label: 'GPA 模拟推演 & 目标反推',
              selected: false,
              onTap: () => showGpaSimulatorSheet(context),
            ),
          ),
          if (summary.courseCount > 0) ...<Widget>[
            const SizedBox(height: 14),
            AnimatedSegmentedBar(
              segments: <SegmentedBarItem>[
                for (final b in buckets)
                  SegmentedBarItem(weight: b.$2.toDouble(), color: b.$3),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: <Widget>[
                for (final b in buckets)
                  if (b.$2 > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: b.$3,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${b.$1} ${b.$2}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: cl.textSecondary,
                            fontFeatures: CourseLensTheme.tabularFeatures,
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ],
          if (categoryEntries.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            InlineMetaText(
              parts: <String>[
                for (final e in categoryEntries)
                  '${e.key} ${GradeMath.formatFixed(e.value, 1)} 学分',
              ],
              fontSize: 11.5,
              color: cl.textTertiary,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOpenMetric(
    CourseLensColors cl, {
    required String label,
    required String value,
    bool centered = false,
    bool alignEnd = false,
  }) {
    final align = centered
        ? CrossAxisAlignment.center
        : (alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: align,
        children: <Widget>[
          MotionNumberText(
            text: value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: cl.textPrimary,
              fontFeatures: CourseLensTheme.tabularFeatures,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: cl.textTertiary),
          ),
        ],
      ),
    );
  }

  /// 轻量化无外盒筛选控件（直接落于画布上）。
  Widget _buildGradesFilterControls(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            prefixIcon: const Icon(LucideIcons.search, size: 15.5),
            hintText: '搜索课程名称 / 课程号 / 任课教师 / 课程性质',
            suffixIcon: _searchQuery.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _searchQuery = '');
                    },
                    icon: const Icon(LucideIcons.x, size: 15.5),
                  ),
          ),
          onChanged: (v) => setState(() => _searchQuery = v),
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            LiquidGlassChoicePill(
              compact: true,
              label: '全部性质',
              selected: _categoryFilter == _GradeCategoryFilter.all,
              onTap: () =>
                  setState(() => _categoryFilter = _GradeCategoryFilter.all),
            ),
            LiquidGlassChoicePill(
              compact: true,
              label: '仅必修',
              selected: _categoryFilter == _GradeCategoryFilter.compulsoryOnly,
              onTap: () => setState(
                () => _categoryFilter = _GradeCategoryFilter.compulsoryOnly,
              ),
            ),
            LiquidGlassChoicePill(
              compact: true,
              label: '必修+专选',
              selected: _categoryFilter ==
                  _GradeCategoryFilter.compulsoryAndMajorElective,
              onTap: () => setState(
                () => _categoryFilter =
                    _GradeCategoryFilter.compulsoryAndMajorElective,
              ),
            ),
            LiquidGlassChoicePill(
              compact: true,
              label: '重修/补考去重',
              selected: _deduplicateRetakes,
              onTap: () =>
                  setState(() => _deduplicateRetakes = !_deduplicateRetakes),
            ),
            AppleGlassPopupMenu<_GradeSortMode>(
              tooltip: '排序方式',
              onSelected: (mode) => setState(() => _sortMode = mode),
              entries: <AppleGlassMenuEntry<_GradeSortMode>>[
                AppleGlassMenuItem<_GradeSortMode>(
                  value: _GradeSortMode.byTerm,
                  label: '按学期倒序',
                  sfSymbol: 'calendar',
                  checked: _sortMode == _GradeSortMode.byTerm,
                ),
                AppleGlassMenuItem<_GradeSortMode>(
                  value: _GradeSortMode.byScoreDesc,
                  label: '按成绩从高到低',
                  sfSymbol: 'number',
                  checked: _sortMode == _GradeSortMode.byScoreDesc,
                ),
                AppleGlassMenuItem<_GradeSortMode>(
                  value: _GradeSortMode.byGpaDesc,
                  label: '按绩点从高到低',
                  sfSymbol: 'chart.bar',
                  checked: _sortMode == _GradeSortMode.byGpaDesc,
                ),
                AppleGlassMenuItem<_GradeSortMode>(
                  value: _GradeSortMode.byCreditsDesc,
                  label: '按学分从高到低',
                  sfSymbol: 'graduationcap',
                  checked: _sortMode == _GradeSortMode.byCreditsDesc,
                ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5.5,
                ),
                decoration: BoxDecoration(
                  color: glass.fillTertiary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      LucideIcons.arrowUpDown,
                      size: 13,
                      color: cl.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      switch (_sortMode) {
                        _GradeSortMode.byTerm => '按学期',
                        _GradeSortMode.byScoreDesc => '按成绩↓',
                        _GradeSortMode.byGpaDesc => '按绩点↓',
                        _GradeSortMode.byCreditsDesc => '按学分↓',
                      },
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: cl.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGradesLedger(
    BuildContext context,
    AppController controller,
    List<GradeEntry> grades,
  ) {
    final theme = Theme.of(context);
    if (controller.isLoadingGrades && controller.gradeReport.grades.isEmpty) {
      return _buildLoadingCard(context, '正在按需加载成绩单...');
    }
    if (grades.isEmpty) {
      final isOfflineUncached = !controller.hasLoadedGrades &&
          (controller.isOfflineReadOnly || controller.isServerUnreachable);
      if (isOfflineUncached) {
        return PaperGroup(
          child: CourseLensEmptyState(
            key: const Key('grades-offline-empty'),
            icon: LucideIcons.wifiOff,
            title: '当前无法连接教务获取成绩单',
            subtitle: controller.isOfflineReadOnly
                ? '当前处于离线只读模式且本机暂无成绩缓存，连接教务系统后即可同步完整成绩与 GPA'
                : '本机尚无已缓存成绩数据，请检查网络连接或校园网 VPN 后点击重试',
            action: FilledButton.tonalIcon(
              onPressed: controller.isBusy
                  ? null
                  : (controller.isOfflineReadOnly
                      ? () => controller.openSettings(
                            section: SettingsSectionTarget.login,
                          )
                      : () => controller.loadGrades(forceRefresh: true)),
              icon: Icon(
                controller.isOfflineReadOnly
                    ? LucideIcons.logIn
                    : LucideIcons.refreshCw,
                size: 15,
              ),
              label: Text(
                controller.isOfflineReadOnly ? '去连接登录' : '重试拉取成绩',
              ),
            ),
          ),
        );
      }
      final isTermEmpty = controller.gradesTermFilter.isNotEmpty &&
          controller.gradeReport.grades.isNotEmpty;
      return PaperGroup(
        child: CourseLensEmptyState(
          icon: LucideIcons.barChart3,
          title: isTermEmpty
              ? '${controller.gradesTermFilter} 学期暂无已出分课程'
              : '暂无匹配成绩记录',
          subtitle: isTermEmpty
              ? '本学期课程可能尚在修读或阅卷中，可切换「全部学期」查看历史成绩'
              : '请调整搜索或筛选条件，或刷新重新拉取',
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '课程成绩单（${grades.length}）',
          subtitle: '点击课程展开分项成绩明细',
          padding: const EdgeInsets.only(left: 2, bottom: 8),
        ),
        PaperGroup(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          children: <Widget>[
            for (final g in grades) _buildGradeRow(context, theme, controller, g),
          ],
        ),
      ],
    );
  }

  Widget _buildGradeRow(
    BuildContext context,
    ThemeData theme,
    AppController controller,
    GradeEntry entry,
  ) {
    final cl = context.clColors;
    final key = AppController.gradeEntryKey(entry);
    final expanded = _expandedGradeKeys.contains(key);
    final isLoadingSub = controller.loadingSubItemKeys.contains(key);
    final hasFetchedSub = controller.fetchedSubItemKeys.contains(key);
    final subError = controller.subItemErrorsByKey[key];
    final gpValue = double.tryParse(entry.gradePoint.trim());
    final hasMakeupCap = entry.isMakeup && gpValue == 1.0;

    final scoreLabel = entry.score.isEmpty ? '--' : entry.score;
    final (scoreFg, scoreBg, _) = CourseLensTheme.resolveSemanticTint(
      context,
      _scoreTint(entry.score),
    );

    return InkWell(
      key: ValueKey<String>('grade-row-$key'),
      onTap: () {
        setState(() {
          if (expanded) {
            _expandedGradeKeys.remove(key);
          } else {
            _expandedGradeKeys.add(key);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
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
                            entry.name,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cl.textPrimary,
                            ),
                          ),
                          if (entry.isMakeup)
                            const StatusPill(
                              label: '补考',
                              color: CourseLensTheme.warningAmber,
                              compact: true,
                            ),
                          if (entry.isRetake)
                            const StatusPill(
                              label: '重修',
                              color: CourseLensTheme.brandBlue,
                              compact: true,
                            ),
                          if (hasMakeupCap)
                            const StatusPill(
                              label: '补考绩点封顶 1.00',
                              color: CourseLensTheme.warningAmber,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      InlineMetaText(
                        parts: <String>[
                          if (entry.term.isNotEmpty) entry.term,
                          if (entry.courseCode.isNotEmpty) entry.courseCode,
                          if (entry.category.isNotEmpty) entry.category,
                          if (entry.credits.isNotEmpty) '${entry.credits} 学分',
                          if (entry.gradePoint.isNotEmpty)
                            '绩点 ${entry.gradePoint}',
                          if (entry.teacher.isNotEmpty) entry.teacher,
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  constraints: const BoxConstraints(minWidth: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scoreBg,
                    borderRadius: BorderRadius.circular(
                      context.isLiquidGlassEnabled
                          ? 8
                          : CourseLensMetrics.radiusXs,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    scoreLabel,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: scoreFg,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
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
            MotionExpandable(
              expanded: expanded,
              child: expanded
                  ? Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.isLiquidGlassEnabled
                            ? context.liquidGlass.fillTertiary
                            : cl.surfaceSubtle,
                        borderRadius: BorderRadius.circular(
                          context.isLiquidGlassEnabled
                              ? 12
                              : CourseLensMetrics.radiusSmall,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (entry.subItems.isNotEmpty) ...<Widget>[
                            Text(
                              '成绩分项明细',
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
                                for (final sub in entry.subItems)
                                  _buildSubItemChip(context, theme, cl, sub),
                              ],
                            ),
                          ] else ...<Widget>[
                            if (entry.detail.trim().isNotEmpty) ...<Widget>[
                              Text(
                                entry.detail,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cl.textPrimary,
                                  fontFeatures: CourseLensTheme.tabularFeatures,
                                ),
                              ),
                              if (!controller.isDemoMode ||
                                  entry.jxbId.trim().isNotEmpty)
                                const SizedBox(height: 8),
                            ],
                            if (!controller.isDemoMode ||
                                entry.jxbId.trim().isNotEmpty) ...<Widget>[
                              if (isLoadingSub)
                                Row(
                                  children: <Widget>[
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '正在查询平时/期末分项明细...',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                )
                              else if (subError != null)
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Icon(
                                      LucideIcons.wifiOff,
                                      size: 14,
                                      color: cl.warningOnSubtle,
                                    ),
                                    Text(
                                      subError,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cl.textSecondary,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: controller.isOfflineReadOnly
                                          ? () => controller.openSettings(
                                                section:
                                                    SettingsSectionTarget.login,
                                              )
                                          : () =>
                                              controller.loadGradeSubItems(entry),
                                      icon: Icon(
                                        controller.isOfflineReadOnly
                                            ? LucideIcons.logIn
                                            : LucideIcons.refreshCw,
                                        size: 13.5,
                                      ),
                                      label: Text(
                                        controller.isOfflineReadOnly
                                            ? '去连接'
                                            : '重试查询',
                                      ),
                                    ),
                                  ],
                                )
                              else if (hasFetchedSub)
                                Text(
                                  '教务暂未公布该课程的平时/期末分项明细。',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cl.textSecondary,
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      '可按需向教务查询分项组成：',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cl.textSecondary,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          controller.loadGradeSubItems(entry),
                                      icon: const Icon(
                                        LucideIcons.search,
                                        size: 14,
                                      ),
                                      label: const Text('查询平时/期末分项明细'),
                                    ),
                                  ],
                                ),
                            ] else if (entry.detail.trim().isEmpty)
                              Text(
                                '暂无平时/期末分项明细记录。',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cl.textSecondary,
                                ),
                              ),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubItemChip(
    BuildContext context,
    ThemeData theme,
    CourseLensColors cl,
    GradeSubItem sub,
  ) {
    final isGlass = context.isLiquidGlassEnabled;
    final numericScore = double.tryParse(sub.score.trim());
    final ratio =
        numericScore != null ? (numericScore / 100.0).clamp(0.0, 1.0) : null;
    final (accent, _, _) = CourseLensTheme.resolveSemanticTint(
      context,
      _scoreTint(sub.score),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: isGlass ? context.liquidGlass.cardTint : cl.surface,
        borderRadius: BorderRadius.circular(
          isGlass ? 10 : CourseLensMetrics.radiusXs,
        ),
        border: isGlass
            ? null
            : Border.all(
                color: cl.border,
                width: CourseLensMetrics.hairline,
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '${sub.name}：${sub.score}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cl.textPrimary,
              fontWeight: FontWeight.w600,
              fontFeatures: CourseLensTheme.tabularFeatures,
            ),
          ),
          if (ratio != null) ...<Widget>[
            const SizedBox(height: 4),
            SizedBox(
              width: 92,
              child: MotionProgressBar(
                value: ratio,
                minHeight: 3,
                backgroundColor: cl.surfaceSubtle,
                color: accent,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===================== 2. 考试安排视图 =====================

  (int?, String, Color) _evaluateExamCountdown(ExamEntry exam, DateTime now) {
    final date = ExamDates.of(exam);
    if (date == null) {
      return (null, '时间待定', CourseLensTheme.warningAmber);
    }
    final (year, month, day) = date;
    final examDays = CivilDate.daysFromCivil(year, month, day);
    final todayDays = CivilDate.daysFromCivil(now.year, now.month, now.day);
    final diff = examDays - todayDays;
    if (diff == 0) {
      return (0, '今天', CourseLensTheme.dangerRed);
    }
    if (diff > 0) {
      return (
        diff,
        '还有 $diff 天',
        diff <= 7 ? CourseLensTheme.warningAmber : CourseLensTheme.brandBlue,
      );
    }
    return (diff, '已结束', Colors.blueGrey);
  }

  String _formatExamVenue(ExamEntry exam) {
    final campus = exam.campus.trim();
    final loc = exam.location.trim();
    if (campus.isEmpty && loc.isEmpty) return '地点待定';
    if (campus.isEmpty) return loc;
    if (loc.isEmpty) return campus;
    if (loc.startsWith(campus)) return loc;
    return '$campus · $loc';
  }

  Widget _buildExamsSection(BuildContext context, AppController controller) {
    final examTerms = _unionTerms(
      controller.terms,
      controller.exams.map((e) => e.termId),
    );
    final filtered = controller.filteredExams;
    final refNow = controller.now;
    final currentRefTerm = controller.scheduleTermId.trim().isNotEmpty
        ? controller.scheduleTermId.trim()
        : (controller.terms.isNotEmpty ? controller.terms.first.trim() : '');

    final upcoming = <(ExamEntry, int?, String, Color)>[];
    final past = <(ExamEntry, int, String, Color)>[];

    for (final exam in filtered) {
      final (diff, pillText, color) = _evaluateExamCountdown(exam, refNow);
      final examTerm = exam.termId.trim();
      final isOlderHistoricalTerm = diff == null &&
          examTerm.isNotEmpty &&
          currentRefTerm.isNotEmpty &&
          examTerm.compareTo(currentRefTerm) < 0;
      if (diff != null && diff < 0) {
        past.add((exam, diff, pillText, color));
      } else if (isOlderHistoricalTerm) {
        past.add((exam, -999999, '历史归档', Colors.blueGrey));
      } else {
        upcoming.add((exam, diff, pillText, color));
      }
    }

    upcoming.sort((a, b) {
      final da = a.$2 ?? 999999;
      final db = b.$2 ?? 999999;
      return da.compareTo(db);
    });
    past.sort((a, b) => b.$2.compareTo(a.$2));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (examTerms.isNotEmpty) ...<Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: LiquidGlassChoicePill(
                    compact: true,
                    label: '全部学期',
                    selected: controller.examsTermFilter.isEmpty,
                    onTap: () => controller.setExamsTermFilter(''),
                  ),
                ),
                for (final t in examTerms)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: LiquidGlassChoicePill(
                      compact: true,
                      label: t,
                      selected: controller.examsTermFilter == t,
                      onTap: () => controller.setExamsTermFilter(t),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: CourseLensMetrics.space4),
        ],
        if (controller.isLoadingExams && controller.exams.isEmpty)
          _buildLoadingCard(context, '正在按需加载考试安排...')
        else if (filtered.isEmpty)
          PaperGroup(
            child: (!controller.hasLoadedExams &&
                    (controller.isOfflineReadOnly ||
                        controller.isServerUnreachable))
                ? CourseLensEmptyState(
                    key: const Key('exams-offline-empty'),
                    icon: LucideIcons.wifiOff,
                    title: '当前无法连接教务获取考试安排',
                    subtitle: controller.isOfflineReadOnly
                        ? '当前处于离线只读模式且本机暂无考试缓存，连接教务后可同步考场与座位号'
                        : '本机尚无已缓存考试记录，请检查网络连接或校园网 VPN 后点击重试',
                    action: FilledButton.tonalIcon(
                      onPressed: controller.isBusy
                          ? null
                          : (controller.isOfflineReadOnly
                              ? () => controller.openSettings(
                                    section: SettingsSectionTarget.login,
                                  )
                              : () => controller.loadExams(forceRefresh: true)),
                      icon: Icon(
                        controller.isOfflineReadOnly
                            ? LucideIcons.logIn
                            : LucideIcons.refreshCw,
                        size: 15,
                      ),
                      label: Text(
                        controller.isOfflineReadOnly ? '去连接登录' : '重试拉取考试',
                      ),
                    ),
                  )
                : CourseLensEmptyState(
                    icon: LucideIcons.calendarCheck,
                    title: controller.examsTermFilter.isEmpty
                        ? '暂无已公布的考试安排'
                        : '${controller.examsTermFilter} 学期暂无考试记录',
                    subtitle: '期末或集中考试排考公布后，点击右上角刷新即可查看考场与座位号',
                  ),
          )
        else ...<Widget>[
          if (upcoming.isNotEmpty) ...<Widget>[
            EditorialSectionHeader(
              title: '即将进行 / 待考安排（${upcoming.length}）',
              subtitle: '请提前核对校区、考场楼宇与座位号',
              padding: const EdgeInsets.only(left: 2, bottom: 8),
            ),
            PaperGroup(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: <Widget>[
                for (final item in upcoming)
                  _buildExamRow(
                    context,
                    item.$1,
                    countdownLabel: item.$3,
                    countdownColor: item.$4,
                    isPast: false,
                  ),
              ],
            ),
            if (past.isNotEmpty) const SizedBox(height: CourseLensMetrics.space5),
          ],
          if (past.isNotEmpty) ...<Widget>[
            EditorialSectionHeader(
              title: '历史已结束考试（${past.length}）',
              padding: const EdgeInsets.only(left: 2, bottom: 8),
            ),
            PaperGroup(
              subtle: true,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: <Widget>[
                for (final item in past)
                  _buildExamRow(
                    context,
                    item.$1,
                    countdownLabel: item.$3,
                    countdownColor: item.$4,
                    isPast: true,
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  /// 编辑风考试时间表行（去除 3.5px 左侧色条与嵌套圆角框）。
  Widget _buildExamRow(
    BuildContext context,
    ExamEntry exam, {
    required String countdownLabel,
    required Color countdownColor,
    required bool isPast,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final venue = _formatExamVenue(exam);
    final seatText =
        exam.seat.trim().isNotEmpty ? '座位 ${exam.seat.trim()}' : '座位待定';
    final (accentFg, accentBg, _) =
        CourseLensTheme.resolveSemanticTint(context, countdownColor);

    final metaParts = <String>[
      if (exam.examName.trim().isNotEmpty) exam.examName.trim(),
      if (exam.examMethod.trim().isNotEmpty) exam.examMethod.trim(),
      if (exam.termId.trim().isNotEmpty) exam.termId.trim(),
      if (exam.teacher.trim().isNotEmpty) exam.teacher.trim(),
      if (exam.credits.trim().isNotEmpty) '${exam.credits.trim()} 学分',
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      exam.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: isPast ? cl.textSecondary : cl.textPrimary,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      InlineMetaText(
                        parts: metaParts,
                        fontSize: 11.5,
                        color: cl.textTertiary,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: accentBg,
                  borderRadius:
                      BorderRadius.circular(CourseLensMetrics.radiusXs),
                ),
                child: Text(
                  countdownLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: accentFg,
                    fontFeatures: CourseLensTheme.tabularFeatures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.clock,
                    size: 13.5,
                    color: cl.textTertiary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    exam.time.trim().isEmpty ? '时间待定' : exam.time.trim(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isPast ? cl.textSecondary : cl.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.mapPin,
                    size: 13.5,
                    color: cl.textTertiary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    venue,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cl.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  StatusPill(
                    label: seatText,
                    color: exam.seat.trim().isNotEmpty
                        ? CourseLensTheme.successGreen
                        : Colors.blueGrey,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===================== 3. 学业进度视图 (N105515) =====================

  Widget _buildProgressSection(
    BuildContext context,
    AppController controller, {
    required bool isSplitDesktop,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final progress = controller.academicProgress;
    if (progress == null) {
      if (controller.isLoadingAcademicProgress) {
        return _buildLoadingCard(context, '正在按需加载学业进度...');
      }
      final isOffline =
          controller.isOfflineReadOnly || controller.isServerUnreachable;
      return PaperGroup(
        child: CourseLensEmptyState(
          key: isOffline ? const Key('progress-offline-empty') : null,
          icon: isOffline ? LucideIcons.wifiOff : LucideIcons.trendingUp,
          title: isOffline ? '当前无法连接教务获取学业进度' : '尚未加载学业修读进度',
          subtitle: isOffline
              ? '本机尚未缓存培养方案与毕业学分树，请检查网络连接或校园网 VPN 后重试'
              : '支持新版正方教务毕业学分要求树与培养方案课程明细查询',
          action: FilledButton.tonalIcon(
            onPressed: controller.isBusy
                ? null
                : (controller.isOfflineReadOnly
                    ? () => controller.openSettings(
                          section: SettingsSectionTarget.login,
                        )
                    : () =>
                        controller.loadAcademicProgress(forceRefresh: true)),
            icon: Icon(
              controller.isOfflineReadOnly
                  ? LucideIcons.logIn
                  : LucideIcons.refreshCw,
              size: 15,
            ),
            label: Text(
              controller.isOfflineReadOnly
                  ? '去连接登录'
                  : (isOffline ? '重试拉取进度' : '拉取学业进度'),
            ),
          ),
        ),
      );
    }

    final statusSegments = <(String, int, Color)>[
      ('已通过', progress.passedCourses, cl.success),
      ('修读中', progress.inProgressCourses, cl.brand),
      ('未修', progress.unstudiedCourses, cl.neutral),
      if (progress.failedCourses > 0)
        ('未通过', progress.failedCourses, cl.danger),
    ];
    final statusTotal =
        statusSegments.fold<int>(0, (sum, seg) => sum + seg.$2);

    final summaryPanel = PaperGroup(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '学校官方平均绩点',
            style: TextStyle(fontSize: 12, color: cl.textSecondary),
          ),
          const SizedBox(height: 2),
          MotionNumberText(
            text: progress.officialGpa.trim().isEmpty
                ? '--'
                : progress.officialGpa.trim(),
            style: TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w700,
              height: 1.05,
              letterSpacing: -1.1,
              color: cl.brand,
              fontFeatures: CourseLensTheme.tabularFeatures,
            ),
          ),
          const SizedBox(height: 14),
          Divider(
            height: 1,
            thickness: CourseLensMetrics.hairline,
            color: cl.border,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 12,
            children: <Widget>[
              _buildProgressNumber(cl, '计划总门数', '${progress.totalCourses}'),
              _buildProgressNumber(
                cl,
                '已通过',
                '${progress.passedCourses}',
                valueColor: cl.successOnSubtle,
              ),
              _buildProgressNumber(
                cl,
                '修读中',
                '${progress.inProgressCourses}',
                valueColor: cl.brandOnSubtle,
              ),
              _buildProgressNumber(cl, '未修', '${progress.unstudiedCourses}'),
              if (progress.failedCourses > 0)
                _buildProgressNumber(
                  cl,
                  '未通过',
                  '${progress.failedCourses}',
                  valueColor: cl.dangerOnSubtle,
                ),
              if (progress.outsidePlanPassedCourses > 0)
                _buildProgressNumber(
                  cl,
                  '计划外通过',
                  '${progress.outsidePlanPassedCourses}',
                ),
            ],
          ),
          if (statusTotal > 0) ...<Widget>[
            const SizedBox(height: 14),
            AnimatedSegmentedBar(
              segments: <SegmentedBarItem>[
                for (final seg in statusSegments)
                  SegmentedBarItem(weight: seg.$2.toDouble(), color: seg.$3),
              ],
            ),
          ],
        ],
      ),
    );

    final treePanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '培养方案模块学分进度（${progress.categories.length}）',
          subtitle: '点击末级模块展开培养方案课程明细',
          padding: const EdgeInsets.only(left: 2, bottom: 8),
        ),
        PaperGroup(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: progress.categories.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '暂无学分模块明细数据。',
                    style: theme.textTheme.bodySmall,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = 0; i < progress.categories.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: CourseLensMetrics.hairline,
                          color: cl.border,
                        ),
                      _buildCategoryNodeTile(
                        context,
                        controller,
                        progress.categories[i],
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );

    if (isSplitDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 336, child: summaryPanel),
          const SizedBox(width: CourseLensMetrics.space5),
          Expanded(child: treePanel),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        summaryPanel,
        const SizedBox(height: CourseLensMetrics.space5),
        treePanel,
      ],
    );
  }

  Widget _buildProgressNumber(
    CourseLensColors cl,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: valueColor ?? cl.textPrimary,
            fontFeatures: CourseLensTheme.tabularFeatures,
          ),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: cl.textTertiary),
        ),
      ],
    );
  }

  Widget _buildCategoryNodeTile(
    BuildContext context,
    AppController controller,
    CreditCategoryNode node,
  ) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final earned = node.earnedCredits;
    final req = node.requiredCredits;
    final rem = node.remainingCredits;
    final isMet =
        node.passed || (req != null && req > 0 && (rem ?? 1.0) <= 0.0);
    final isRoot = node.parentId.isEmpty;
    final expanded = _expandedCategoryIds.contains(node.id);
    final isLoading = controller.loadingPlanCategories.contains(node.id);
    final courses = controller.planCoursesByCategory[node.id];
    final catError = controller.planCategoryErrors[node.id];

    final creditLabel = (earned != null && req != null)
        ? '${GradeMath.formatFixed(earned, 1)} / ${GradeMath.formatFixed(req, 1)} 学分'
        : (earned != null
            ? '已获 ${GradeMath.formatFixed(earned, 1)} 学分'
            : '--');

    final pct = (node.completionRatio * 100).round().clamp(0, 100);
    final progressColor = isMet ? cl.success : cl.brand;

    final tileBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: node.isLeaf
              ? () {
                  setState(() {
                    if (expanded) {
                      _expandedCategoryIds.remove(node.id);
                    } else {
                      _expandedCategoryIds.add(node.id);
                      controller.loadAcademicProgressCourses(node.id);
                    }
                  });
                }
              : null,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: isRoot ? 12 : 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      node.name,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: isRoot ? FontWeight.w700 : FontWeight.w600,
                        color: cl.textPrimary,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          creditLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: CourseLensTheme.tabularFeatures,
                          ),
                        ),
                        if (isMet)
                          const StatusPill(
                            label: '已达标',
                            color: CourseLensTheme.successGreen,
                            compact: true,
                          )
                        else if (rem != null && rem > 0)
                          StatusPill(
                            label: '差 ${GradeMath.formatFixed(rem, 1)} 学分',
                            color: CourseLensTheme.warningAmber,
                            compact: true,
                          ),
                        if (node.isLeaf)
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
                  ],
                ),
                if (req != null && req > 0) ...<Widget>[
                  const SizedBox(height: 7),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: MotionProgressBar(
                          value: node.completionRatio,
                          minHeight: 4,
                          backgroundColor: cl.surfaceSubtle,
                          color: progressColor,
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '$pct%',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: cl.textTertiary,
                            fontFeatures: CourseLensTheme.tabularFeatures,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        MotionExpandable(
          expanded: node.isLeaf && expanded,
          child: (node.isLeaf && expanded)
              ? Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cl.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(CourseLensMetrics.radiusSmall),
                  ),
                  child: isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : (courses == null || courses.isEmpty)
                          ? (catError != null
                              ? Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Icon(
                                      LucideIcons.wifiOff,
                                      size: 14,
                                      color: cl.warningOnSubtle,
                                    ),
                                    Text(
                                      catError,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: cl.textSecondary,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: controller.isOfflineReadOnly
                                          ? () => controller.openSettings(
                                                section:
                                                    SettingsSectionTarget.login,
                                              )
                                          : () => controller
                                              .loadAcademicProgressCourses(
                                                node.id,
                                                forceRefresh: true,
                                              ),
                                      icon: Icon(
                                        controller.isOfflineReadOnly
                                            ? LucideIcons.logIn
                                            : LucideIcons.refreshCw,
                                        size: 13.5,
                                      ),
                                      label: Text(
                                        controller.isOfflineReadOnly
                                            ? '去连接'
                                            : '重试查询',
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  '该模块下暂无培养方案课程条目。',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cl.textSecondary,
                                  ),
                                ))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  '培养方案课程列表（${courses.length}）',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: cl.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (var cIdx = 0;
                                    cIdx < courses.length;
                                    cIdx++) ...<Widget>[
                                  if (cIdx > 0)
                                    Divider(
                                      height: 14,
                                      thickness: CourseLensMetrics.hairline,
                                      color: cl.border,
                                    ),
                                  _buildPlanCourseRow(
                                    theme,
                                    cl,
                                    courses[cIdx],
                                  ),
                                ],
                              ],
                            ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );

    if (isRoot) return tileBody;

    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              width: 1.25,
              margin: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
              color: cl.borderStrong,
            ),
            Expanded(child: tileBody),
          ],
        ),
      ),
    );
  }

  Widget _buildPlanCourseRow(
    ThemeData theme,
    CourseLensColors cl,
    PlanCourseEntry course,
  ) {
    final (statusLabel, statusColor) = switch (course.status) {
      PlanCourseStatus.passed => ('已通过', CourseLensTheme.successGreen),
      PlanCourseStatus.inProgress => ('修读中', CourseLensTheme.brandBlue),
      PlanCourseStatus.failed => ('未通过', CourseLensTheme.dangerRed),
      PlanCourseStatus.unstudied => ('未修', Colors.blueGrey),
      PlanCourseStatus.unknown => ('待确认', Colors.blueGrey),
    };

    final displayScore = course.maxScore.trim().isNotEmpty
        ? course.maxScore.trim()
        : course.score.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              course.courseName,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: cl.textPrimary,
              ),
            ),
            StatusPill(
              label: statusLabel,
              color: statusColor,
              compact: true,
            ),
          ],
        ),
        const SizedBox(height: 3),
        InlineMetaText(
          parts: <String>[
            if (course.courseCode.trim().isNotEmpty) course.courseCode.trim(),
            if (course.credits.trim().isNotEmpty)
              '${course.credits.trim()} 学分',
            if (course.recommendedTerm.trim().isNotEmpty)
              '建议学期 ${course.recommendedTerm.trim()}',
            if (displayScore.isNotEmpty) '最高成绩 $displayScore',
            if (course.gpa.trim().isNotEmpty) '绩点 ${course.gpa.trim()}',
          ],
          fontSize: 11.5,
        ),
      ],
    );
  }
}
