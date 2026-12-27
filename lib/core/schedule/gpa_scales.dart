import '../ai/ai_academic_analytics.dart';
import '../model/grades.dart';
import '../parse/grade_math.dart';

/// 高校常用 GPA 绩点换算标准。
enum GpaScaleKind {
  /// 教务系统原始绩点（保留学校原始返回及补考封顶等特殊守卫）。
  portalNative,

  /// 标准 4.0 分段（90=4.0, 80=3.0, 70=2.0, 60=1.0）。
  standard4,

  /// 北大 4.0 分段（90=4.0, 85=3.7, 82=3.3, 78=3.0, 75=2.7, 72=2.3, 68=2.0, 64=1.5, 60=1.0）。
  pku4,

  /// WES 4.0 算法（留学申请常用：85=4.0, 75=3.0, 60=2.0）。
  wes4,

  /// 通用 5.0 线性算法（>=60: `(score - 50) / 10`，最高 5.0）。
  fivePoint;

  String get label => switch (this) {
        GpaScaleKind.portalNative => '本校教务原值',
        GpaScaleKind.standard4 => '标准 4.0',
        GpaScaleKind.pku4 => '北大 4.0',
        GpaScaleKind.wes4 => 'WES 4.0 (留学)',
        GpaScaleKind.fivePoint => '五分制 5.0',
      };

  String get subtitle => switch (this) {
        GpaScaleKind.portalNative => '采用教务成绩单返回的原始绩点字段',
        GpaScaleKind.standard4 => '90/80/70/60 对应 4/3/2/1',
        GpaScaleKind.pku4 => '国内保研常用九档 4.0 细分标准',
        GpaScaleKind.wes4 => '85+=4.0 · 75-84=3.0 · 60-74=2.0',
        GpaScaleKind.fivePoint => '(分数 - 50) / 10 线性折算',
      };

  double maxScale({double detectedNativeScale = 4.0}) => switch (this) {
        GpaScaleKind.portalNative => detectedNativeScale,
        GpaScaleKind.fivePoint => 5.0,
        _ => 4.0,
      };
}

/// 单个 GPA 换算标准下的统计快照。
class GpaScaleSnapshot {
  const GpaScaleSnapshot({
    required this.scale,
    required this.maxScale,
    required this.overallGpa,
    required this.compulsoryGpa,
    required this.countedCredits,
    required this.countedCourses,
  });

  final GpaScaleKind scale;
  final double maxScale;
  final double overallGpa;
  final double? compulsoryGpa;
  final double countedCredits;
  final int countedCourses;

  String get overallGpaText =>
      countedCredits > 0 ? GradeMath.formatFixed(overallGpa, 2) : '--';

  String get overallGpaPreciseText =>
      countedCredits > 0 ? GradeMath.formatFixed(overallGpa, 3) : '--';

  String get compulsoryGpaText => compulsoryGpa != null
      ? GradeMath.formatFixed(compulsoryGpa!, 2)
      : '--';
}

/// 纯 Dart 多标准 GPA 换算与假设推演计算器（零 AI Key 离线可用）。
abstract final class GpaScaleCalculator {
  /// 将百分制分数换算为指定标准的绩点（含补考及格 1.0 封顶守卫可选开关）。
  static double? pointForEntry(
    GradeEntry entry,
    GpaScaleKind scale, {
    bool capMakeupAtOne = true,
  }) {
    if (scale == GpaScaleKind.portalNative) {
      return double.tryParse(entry.gradePoint.trim());
    }
    final score = GradeMath.effectiveScore(entry);
    if (score == null) {
      return double.tryParse(entry.gradePoint.trim());
    }
    if (score < 60.0) return 0.0;
    if (capMakeupAtOne && entry.isMakeup) {
      return 1.0;
    }
    return pointFromScore(score, scale);
  }

  static double pointFromScore(double score, GpaScaleKind scale) {
    if (score < 60.0) return 0.0;
    return switch (scale) {
      GpaScaleKind.portalNative =>
        score >= 90 ? 4.0 : ((score - 50.0) / 10.0).clamp(1.0, 4.0),
      GpaScaleKind.standard4 => score >= 90
          ? 4.0
          : score >= 80
              ? 3.0
              : score >= 70
                  ? 2.0
                  : 1.0,
      GpaScaleKind.pku4 => score >= 90
          ? 4.0
          : score >= 85
              ? 3.7
              : score >= 82
                  ? 3.3
                  : score >= 78
                      ? 3.0
                      : score >= 75
                          ? 2.7
                          : score >= 72
                              ? 2.3
                              : score >= 68
                                  ? 2.0
                                  : score >= 64
                                      ? 1.5
                                      : 1.0,
      GpaScaleKind.wes4 => score >= 85
          ? 4.0
          : score >= 75
              ? 3.0
              : 2.0,
      GpaScaleKind.fivePoint => ((score - 50.0) / 10.0).clamp(1.0, 5.0),
    };
  }

  /// 检测原生报告采用的是 4.0 还是 5.0 分制。
  static double detectNativeScale(GradeReport report) {
    var maxObserved = 0.0;
    for (final g in report.grades) {
      final gp = double.tryParse(g.gradePoint.trim());
      if (gp != null && gp > maxObserved) maxObserved = gp;
    }
    return maxObserved > 4.05 ? 5.0 : 4.0;
  }

  /// 计算单一标准下的总 GPA 与必修 GPA。
  static GpaScaleSnapshot computeSnapshot(
    GradeReport report,
    GpaScaleKind scale,
  ) {
    final deduped = GradeMath.deduplicateCourses(report.grades);
    final nativeMax = detectNativeScale(report);
    var totalCredits = 0.0;
    var weightedSum = 0.0;
    var compCredits = 0.0;
    var compWeightedSum = 0.0;
    var count = 0;

    for (final entry in deduped) {
      final credits = double.tryParse(entry.credits.trim());
      if (credits == null || credits <= 0) continue;
      final point = pointForEntry(entry, scale);
      if (point == null) continue;
      totalCredits += credits;
      weightedSum += credits * point;
      count += 1;
      if (entry.category.contains('必修')) {
        compCredits += credits;
        compWeightedSum += credits * point;
      }
    }

    return GpaScaleSnapshot(
      scale: scale,
      maxScale: scale.maxScale(detectedNativeScale: nativeMax),
      overallGpa: totalCredits > 0 ? weightedSum / totalCredits : 0.0,
      compulsoryGpa: compCredits > 0 ? compWeightedSum / compCredits : null,
      countedCredits: totalCredits,
      countedCourses: count,
    );
  }

  /// 一次性返回全部常用标准的对比列表。
  static List<GpaScaleSnapshot> computeAllScales(GradeReport report) =>
      GpaScaleKind.values
          .map((scale) => computeSnapshot(report, scale))
          .toList(growable: false);

  /// 在指定 GPA 换算标准下执行假设课程叠加/重修替换与目标绩点反推。
  static GpaSimulationResult simulateWithScale({
    required GradeReport report,
    GpaScaleKind scale = GpaScaleKind.portalNative,
    List<GpaSimulationCourse> hypotheticalCourses =
        const <GpaSimulationCourse>[],
    double? targetGpa,
    double? plannedCredits,
  }) {
    if (scale == GpaScaleKind.portalNative) {
      return AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: hypotheticalCourses,
        targetGpa: targetGpa,
        plannedCredits: plannedCredits,
      );
    }

    final reprojectedGrades = <GradeEntry>[
      for (final g in report.grades)
        g.copyWith(
          gradePoint: (pointForEntry(g, scale) ?? 0.0).toString(),
        ),
    ];
    final reprojectedHypo = <GpaSimulationCourse>[
      for (final h in hypotheticalCourses)
        GpaSimulationCourse(
          name: h.name,
          credits: h.credits,
          courseCode: h.courseCode,
          isRetake: h.isRetake,
          score: h.score,
          gpa: h.gpa ??
              (h.score != null ? pointFromScore(h.score!, scale) : null),
        ),
    ];
    return AiAcademicAnalytics.simulateGpa(
      report: GradeReport(grades: reprojectedGrades),
      hypotheticalCourses: reprojectedHypo,
      targetGpa: targetGpa,
      plannedCredits: plannedCredits,
    );
  }
}
