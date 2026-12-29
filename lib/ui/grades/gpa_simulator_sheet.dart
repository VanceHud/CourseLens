import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showGpaSimulatorSheet(BuildContext context) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => const GpaSimulatorSheet(),
  );
}

enum _SimulatorMode { courses, reverseTarget }

/// 交互式 GPA 推演与多标准绩点换算工作台（纯本地离线确定性计算，无需配置 AI Key）。
class GpaSimulatorSheet extends StatefulWidget {
  const GpaSimulatorSheet({super.key});

  @override
  State<GpaSimulatorSheet> createState() => _GpaSimulatorSheetState();
}

class _GpaSimulatorSheetState extends State<GpaSimulatorSheet> {
  _SimulatorMode _mode = _SimulatorMode.courses;
  final List<GpaSimulationCourse> _draftCourses = <GpaSimulationCourse>[];

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _creditsCtrl = TextEditingController(text: '3.0');
  double _newCourseScore = 88;

  double _targetGpa = 3.60;
  double _plannedCredits = 18.0;
  bool _initializedTarget = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _creditsCtrl.dispose();
    super.dispose();
  }

  void _addCustomHypothetical() {
    final credits = double.tryParse(_creditsCtrl.text.trim()) ?? 0.0;
    if (credits <= 0 || credits > 30) {
      showCourseLensSnackBar(
        context,
        '请输入 0.5–30 之间的有效学分',
        tone: InfoBannerTone.warning,
      );
      return;
    }
    final rawName = _nameCtrl.text.trim();
    final name = rawName.isEmpty
        ? '模拟新修课 #${_draftCourses.length + 1}'
        : rawName;
    setState(() {
      _draftCourses.add(
        GpaSimulationCourse(
          name: name,
          credits: credits,
          score: _newCourseScore.roundToDouble(),
        ),
      );
      _nameCtrl.clear();
    });
  }

  void _toggleRetakeCourse(GradeEntry entry) {
    final code = entry.courseCode.trim();
    final existingIdx = _draftCourses.indexWhere(
      (c) =>
          c.isRetake &&
          ((code.isNotEmpty && c.courseCode == code) || c.name == entry.name),
    );
    setState(() {
      if (existingIdx >= 0) {
        _draftCourses.removeAt(existingIdx);
      } else {
        final credits = double.tryParse(entry.credits.trim()) ?? 2.0;
        _draftCourses.add(
          GpaSimulationCourse(
            name: entry.name,
            courseCode: code.isEmpty ? null : code,
            credits: credits > 0 ? credits : 2.0,
            score: 88.0,
            isRetake: true,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cl = context.clColors;
    final shad = context.shad;
    final activeScale = controller.gpaScale;
    final report = controller.gradeReport;
    final allScaleSnaps = GpaScaleCalculator.computeAllScales(report);
    final activeSnap = allScaleSnaps.firstWhere(
      (s) => s.scale == activeScale,
      orElse: () => allScaleSnaps.first,
    );
    final maxScale = activeSnap.maxScale;

    if (!_initializedTarget) {
      _initializedTarget = true;
      final base = activeSnap.overallGpa > 0
          ? (activeSnap.overallGpa + 0.15).clamp(1.5, maxScale)
          : (maxScale >= 4.9 ? 4.0 : 3.5);
      _targetGpa = (base * 20).round() / 20.0;
    } else if (_targetGpa > maxScale) {
      _targetGpa = maxScale;
    }

    final sim = GpaScaleCalculator.simulateWithScale(
      report: report,
      scale: activeScale,
      hypotheticalCourses: _draftCourses,
      targetGpa: _mode == _SimulatorMode.reverseTarget ? _targetGpa : null,
      plannedCredits:
          _mode == _SimulatorMode.reverseTarget ? _plannedCredits : null,
    );
    final delta = sim.simulatedGpa - sim.currentGpa;

    final retakeCandidates = GradeMath.deduplicateCourses(report.grades)
        .where((g) {
          final s = GradeMath.effectiveScore(g);
          return s != null && s < 85.0 && (double.tryParse(g.credits.trim()) ?? 0) > 0;
        })
        .toList()
      ..sort((a, b) =>
          (GradeMath.effectiveScore(a) ?? 100).compareTo(GradeMath.effectiveScore(b) ?? 100));

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      minChildSize: 0.52,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: 'GPA 模拟推演与多标准换算',
        subtitle: '纯本地确定性计算 · 支持重修替换、新课估分与保研/毕业目标反推',
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            ShadMetrics.space5,
            ShadMetrics.space4,
            ShadMetrics.space5,
            MediaQuery.viewInsetsOf(context).bottom + ShadMetrics.space6,
          ),
          children: <Widget>[
            // 1. 核心对比看板
            PaperGroup(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '当前换算标准：${activeScale.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cl.textSecondary,
                          ),
                        ),
                      ),
                      if (_draftCourses.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(_draftCourses.clear),
                          child: const Text('清空模拟项'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '当前实际 GPA',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cl.textTertiary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              GradeMath.formatFixed(sim.currentGpa, 3),
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                color: cl.textSecondary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, right: 12),
                        child: Icon(
                          LucideIcons.arrowRight,
                          size: 18,
                          color: cl.textTertiary,
                        ),
                      ),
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
                                  '模拟推演 GPA',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: cl.textSecondary,
                                  ),
                                ),
                                if (delta.abs() >= 0.0005)
                                  StatusPill(
                                    label:
                                        '${delta >= 0 ? "+" : ""}${GradeMath.formatFixed(delta, 3)}',
                                    color: delta >= 0
                                        ? CourseLensTheme.successGreen
                                        : CourseLensTheme.dangerRed,
                                    compact: true,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            MotionNumberText(
                              text: GradeMath.formatFixed(sim.simulatedGpa, 3),
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w700,
                                color: cl.brand,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '计入绩点学分：${GradeMath.formatFixed(sim.currentGpaCredits, 1)} -> ${GradeMath.formatFixed(sim.simulatedTotalCredits, 1)} 学分（满绩 ${GradeMath.formatFixed(maxScale, 1)}）',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cl.textSecondary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),

            // 2. 五种常用高校 GPA 标准一键横评切换
            const SectionGroupLabel(label: '多标准绩点横评（点击切换全局默认算法）'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final snap in allScaleSnaps)
                  LiquidGlassChoicePill(
                    key: Key('gpa-scale-pill-${snap.scale.name}'),
                    compact: true,
                    selected: snap.scale == activeScale,
                    label: '${snap.scale.label} · ${snap.overallGpaText}',
                    onTap: () => controller.setGpaScale(snap.scale),
                  ),
              ],
            ),
            const SizedBox(height: ShadMetrics.space4),

            // 3. 模式切换
            EditorialSegmentedControl<_SimulatorMode>(
              selected: _mode,
              options: const <EditorialSegmentOption<_SimulatorMode>>[
                EditorialSegmentOption(
                  value: _SimulatorMode.courses,
                  label: '重修替换 / 新课估分',
                  icon: LucideIcons.calculator,
                ),
                EditorialSegmentOption(
                  value: _SimulatorMode.reverseTarget,
                  label: '目标 GPA 反推',
                  icon: LucideIcons.target,
                ),
              ],
              onChanged: (next) => setState(() => _mode = next),
            ),
            const SizedBox(height: ShadMetrics.space4),

            if (_mode == _SimulatorMode.courses) ...<Widget>[
              if (retakeCandidates.isNotEmpty) ...<Widget>[
                const SectionGroupLabel(
                  label: '从已有成绩单点选模拟重修/刷分（自动替换原学分，不重复累加）',
                ),
                ShadCard(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final g in retakeCandidates.take(12))
                        Builder(
                          builder: (_) {
                            final code = g.courseCode.trim();
                            final selected = _draftCourses.any(
                              (c) =>
                                  c.isRetake &&
                                  ((code.isNotEmpty && c.courseCode == code) ||
                                      c.name == g.name),
                            );
                            return LiquidGlassChoicePill(
                              compact: true,
                              selected: selected,
                              icon: selected
                                  ? LucideIcons.check
                                  : LucideIcons.rotateCcw,
                              label: '${g.name} (${g.score}分 · ${g.credits}学分)',
                              onTap: () => _toggleRetakeCourse(g),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: ShadMetrics.space4),
              ],

              const SectionGroupLabel(label: '添加模拟新修课程'),
              ShadCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: '课程名称',
                              hintText: '可留空自动编号',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 92,
                          child: TextField(
                            controller: _creditsCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '学分',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '预期成绩：${_newCourseScore.round()} 分 '
                      '（折合绩点 ${GradeMath.formatFixed(GpaScaleCalculator.pointFromScore(_newCourseScore, activeScale), 2)}）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: shad.foreground,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                    AppleGlassSlider(
                      value: _newCourseScore,
                      min: 55,
                      max: 100,
                      divisions: 45,
                      label: '${_newCourseScore.round()} 分',
                      onChanged: (v) => setState(() => _newCourseScore = v),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        key: const Key('gpa-sim-add-course-btn'),
                        onPressed: _addCustomHypothetical,
                        icon: const Icon(LucideIcons.plus, size: 15),
                        label: const Text('加入推演列表'),
                      ),
                    ),
                  ],
                ),
              ),

              if (_draftCourses.isNotEmpty) ...<Widget>[
                const SizedBox(height: ShadMetrics.space4),
                SectionGroupLabel(
                  label: '当前推演课程列表（${_draftCourses.length} 门）',
                ),
                PaperGroup(
                  children: <Widget>[
                    for (var i = 0; i < _draftCourses.length; i++)
                      Builder(
                        builder: (_) {
                          final item = _draftCourses[i];
                          final curScore = (item.score ?? 85.0).clamp(55.0, 100.0);
                          final gp = GpaScaleCalculator.pointFromScore(
                            curScore,
                            activeScale,
                          );
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    StatusPill(
                                      label: item.isRetake ? '重修替换' : '新修叠加',
                                      color: item.isRetake
                                          ? CourseLensTheme.warningAmber
                                          : CourseLensTheme.tealAccent,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: cl.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: '移除此模拟课程',
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 28,
                                        minHeight: 28,
                                      ),
                                      icon: Icon(
                                        LucideIcons.x,
                                        size: 15,
                                        color: cl.textSecondary,
                                      ),
                                      onPressed: () => setState(
                                        () => _draftCourses.removeAt(i),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: <Widget>[
                                    Text(
                                      '${GradeMath.formatFixed(item.credits, 1)} 学分',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: cl.textSecondary,
                                        fontFeatures:
                                            CourseLensTheme.tabularFeatures,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '预期 ${curScore.round()} 分 · GP ${GradeMath.formatFixed(gp, 2)}',
                                        textAlign: TextAlign.right,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: cl.brand,
                                          fontFeatures:
                                              CourseLensTheme.tabularFeatures,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                AppleGlassSlider(
                                  value: curScore,
                                  min: 55,
                                  max: 100,
                                  divisions: 45,
                                  onChanged: (v) => setState(() {
                                    _draftCourses[i] = GpaSimulationCourse(
                                      name: item.name,
                                      credits: item.credits,
                                      courseCode: item.courseCode,
                                      isRetake: item.isRetake,
                                      score: v.roundToDouble(),
                                    );
                                  }),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ] else ...<Widget>[
              const SectionGroupLabel(label: '设定目标总 GPA 与剩余计划修读学分'),
              ShadCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '目标总 GPA：${GradeMath.formatFixed(_targetGpa, 2)} / ${GradeMath.formatFixed(maxScale, 1)}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: cl.textPrimary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                    AppleGlassSlider(
                      value: _targetGpa.clamp(1.0, maxScale),
                      min: 1.0,
                      max: maxScale,
                      divisions: ((maxScale - 1.0) * 20).round(),
                      onChanged: (v) => setState(() => _targetGpa = v),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '未来计划修读学分：${GradeMath.formatFixed(_plannedCredits, 0)} 学分',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: cl.textPrimary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                    AppleGlassSlider(
                      value: _plannedCredits.clamp(2.0, 80.0),
                      min: 2.0,
                      max: 80.0,
                      divisions: 78,
                      onChanged: (v) =>
                          setState(() => _plannedCredits = v.roundToDouble()),
                    ),
                    const SizedBox(height: 10),
                    InfoBanner(
                      tone: sim.targetReachable == false
                          ? InfoBannerTone.danger
                          : InfoBannerTone.success,
                      icon: sim.targetReachable == false
                          ? LucideIcons.triangleAlert
                          : LucideIcons.sparkles,
                      message: sim.summary,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
