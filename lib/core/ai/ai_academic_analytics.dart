import '../model/grades.dart';
import '../model/qust_modules.dart';
import '../model/selection.dart';
import '../model/study.dart';
import '../parse/civil_date.dart';
import '../parse/grade_math.dart';
import '../parse/schedule_text.dart';
import '../schedule/exam_dates.dart';
import '../schedule/ics_export.dart';
import '../schedule/schedule_conflicts.dart';
import '../schedule/schedule_overrides.dart';

/// GPA 推演输入的单门假设课程（支持新修叠加或按 `courseCode` 重修替换）。
class GpaSimulationCourse {
  const GpaSimulationCourse({
    required this.name,
    required this.credits,
    this.gpa,
    this.score,
    this.courseCode,
    this.isRetake = false,
  });

  final String name;
  final double credits;
  final double? gpa;
  final double? score;
  final String? courseCode;
  final bool isRetake;
}

/// 确定性 GPA 模拟与目标反推结果。
class GpaSimulationResult {
  const GpaSimulationResult({
    required this.currentGpa,
    required this.currentGpaCredits,
    required this.simulatedGpa,
    required this.simulatedTotalCredits,
    required this.detectedScale,
    this.targetGpa,
    this.plannedCredits,
    this.requiredAverageGpa,
    this.targetReachable,
    required this.summary,
  });

  final double currentGpa;
  final double currentGpaCredits;
  final double simulatedGpa;
  final double simulatedTotalCredits;
  final double detectedScale;
  final double? targetGpa;
  final double? plannedCredits;
  final double? requiredAverageGpa;
  final bool? targetReachable;
  final String summary;

  Map<String, Object?> toJson() => <String, Object?>{
        'currentGpa': GradeMath.formatFixed(currentGpa, 3),
        'currentGpaCredits': GradeMath.formatFixed(currentGpaCredits, 1),
        'simulatedGpa': GradeMath.formatFixed(simulatedGpa, 3),
        'simulatedTotalCredits': GradeMath.formatFixed(simulatedTotalCredits, 1),
        'detectedScale': GradeMath.formatFixed(detectedScale, 1),
        if (targetGpa != null) 'targetGpa': GradeMath.formatFixed(targetGpa!, 3),
        if (plannedCredits != null)
          'plannedCredits': GradeMath.formatFixed(plannedCredits!, 1),
        if (requiredAverageGpa != null)
          'requiredAverageGpa': GradeMath.formatFixed(requiredAverageGpa!, 3),
        if (targetReachable != null) 'targetReachable': targetReachable,
        'summary': summary,
      };
}

/// 候选教学班与当前课表的冲突诊断详情。
class SectionConflictReport {
  SectionConflictReport({
    required this.courseId,
    required this.courseName,
    required this.sectionId,
    required this.sectionName,
    required this.teacher,
    required this.time,
    required this.location,
    required this.credits,
    required this.capacity,
    required this.selected,
    required this.remaining,
    required this.isFull,
    required this.parsedSlotCount,
    required List<String> conflictDescriptions,
    required this.inUnstudiedPlan,
    required this.isEarlyMorning,
    required this.isEvening,
  }) : conflictDescriptions = List.unmodifiable(conflictDescriptions);

  final String courseId;
  final String courseName;
  final String sectionId;
  final String sectionName;
  final String teacher;
  final String time;
  final String location;
  final String credits;
  final int? capacity;
  final int? selected;
  final int? remaining;
  final bool isFull;
  final int parsedSlotCount;
  final List<String> conflictDescriptions;
  final bool inUnstudiedPlan;
  final bool isEarlyMorning;
  final bool isEvening;

  bool get hasConflict => conflictDescriptions.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'courseId': courseId,
        'courseName': courseName,
        'sectionId': sectionId,
        'sectionName': sectionName,
        'teacher': teacher,
        'time': time,
        'location': location,
        'credits': credits,
        'capacity': capacity,
        'selected': selected,
        'remaining': remaining,
        'isFull': isFull,
        'hasConflict': hasConflict,
        'conflicts': conflictDescriptions,
        'parsedTimeKnown': parsedSlotCount > 0,
        'inUnstudiedPlan': inUnstudiedPlan,
        'isEarlyMorning': isEarlyMorning,
        'isEvening': isEvening,
      };
}

/// 纯 Dart 确定性教务分析算法库（供 AI 工具直接调用，杜绝 LLM 算数或排课冲突幻觉）。
abstract final class AiAcademicAnalytics {
  static const List<String> weekdayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  static final RegExp _weekdayPattern = RegExp(
    r'(?:星期|周)([一二三四五六日天1-7])',
  );

  /// 精确模拟 GPA 变化，或给定 `targetGpa + plannedCredits` 反推所需平均绩点。
  static GpaSimulationResult simulateGpa({
    required GradeReport report,
    List<GpaSimulationCourse> hypotheticalCourses =
        const <GpaSimulationCourse>[],
    double? targetGpa,
    double? plannedCredits,
  }) {
    final deduped = GradeMath.deduplicateCourses(report.grades);
    var baseCredits = 0.0;
    var baseWeightedPoints = 0.0;
    var maxObservedGpa = 0.0;

    for (final entry in deduped) {
      final credits = double.tryParse(entry.credits.trim());
      final gp = double.tryParse(entry.gradePoint.trim());
      if (credits != null && credits > 0 && gp != null) {
        baseCredits += credits;
        baseWeightedPoints += credits * gp;
        if (gp > maxObservedGpa) maxObservedGpa = gp;
      }
    }

    final detectedScale = maxObservedGpa > 4.05 ? 5.0 : 4.0;
    final currentGpa = baseCredits > 0 ? baseWeightedPoints / baseCredits : 0.0;

    // 与正式成绩单完全对齐：通过 GradeMath.deduplicateCourses 按 courseCode 取最优有效尝试，
    // 使重修模拟替换原记录而非重复叠加学分；未指定 courseCode 的新增假设课程保持叠加路径。
    final combinedGrades = List<GradeEntry>.of(report.grades);
    final dedupedByExactName = <String, List<GradeEntry>>{};
    final creditsByCode = <String, double>{};
    for (final entry in deduped) {
      final nameKey = entry.name.trim();
      if (nameKey.isNotEmpty) {
        (dedupedByExactName[nameKey] ??= <GradeEntry>[]).add(entry);
      }
      final code = entry.courseCode.trim();
      if (code.isEmpty) continue;
      final parsedCredits = double.tryParse(entry.credits.trim());
      if (parsedCredits != null && parsedCredits > 0) {
        creditsByCode[code] = parsedCredits;
      }
    }

    var effectiveCourseCount = 0;
    final unmatchedRetakes = <String>[];
    for (final item in hypotheticalCourses) {
      var resolvedCode = (item.courseCode ?? '').trim();
      double? matchedCredits;
      if (resolvedCode.isEmpty && item.isRetake) {
        // 显式重修必须按课程名唯一匹配到原成绩记录（含无 courseCode 的 HTML 成绩行），
        // 匹配失败或存在歧义时不计入，避免重修被当作新课重复叠加学分。
        final matches =
            dedupedByExactName[item.name.trim()] ?? const <GradeEntry>[];
        if (matches.length != 1) {
          unmatchedRetakes.add(item.name.trim());
          continue;
        }
        final original = matches.single;
        matchedCredits = double.tryParse(original.credits.trim());
        resolvedCode = original.courseCode.trim();
        if (resolvedCode.isEmpty) {
          resolvedCode = '\u0000ai-sim-retake:${item.name.trim()}';
          final idx = combinedGrades.indexWhere((g) => identical(g, original));
          if (idx >= 0) {
            combinedGrades[idx] = original.copyWith(courseCode: resolvedCode);
          }
        }
      }
      final effectiveCredits = item.credits > 0
          ? item.credits
          : (matchedCredits != null && matchedCredits > 0
              ? matchedCredits
              : (resolvedCode.isNotEmpty
                  ? (creditsByCode[resolvedCode] ?? 0.0)
                  : 0.0));
      if (effectiveCredits <= 0) continue;

      final effectiveGp = item.gpa ??
          (item.score != null
              ? _estimateGpaFromScore(item.score!, detectedScale)
              : null);
      if (effectiveGp == null) continue;

      effectiveCourseCount += 1;
      combinedGrades.add(
        GradeEntry(
          name: item.name,
          courseCode: resolvedCode,
          score: item.score != null ? item.score!.toString() : '',
          numericScore: item.score != null ? item.score!.toString() : '',
          credits: effectiveCredits.toString(),
          gradePoint: effectiveGp.toString(),
          term: '模拟',
          examNature: item.isRetake ? '重修' : '模拟',
        ),
      );
    }

    final simulatedDeduped = GradeMath.deduplicateCourses(combinedGrades);
    var simCredits = 0.0;
    var simWeighted = 0.0;
    for (final entry in simulatedDeduped) {
      final credits = double.tryParse(entry.credits.trim());
      final gp = double.tryParse(entry.gradePoint.trim());
      if (credits != null && credits > 0 && gp != null) {
        simCredits += credits;
        simWeighted += credits * gp;
      }
    }
    final simulatedGpa = simCredits > 0 ? simWeighted / simCredits : 0.0;

    double? requiredAvg;
    bool? reachable;
    final buf = StringBuffer()
      ..write(
        '当前计入绩点学分 ${GradeMath.formatFixed(baseCredits, 1)}，'
        '当前加权 GPA ${GradeMath.formatFixed(currentGpa, 3)}（识别为 ${GradeMath.formatFixed(detectedScale, 1)} 分制）',
      );

    if (effectiveCourseCount > 0) {
      buf.write(
        '；纳入 $effectiveCourseCount 门假设课程后总学分 '
        '${GradeMath.formatFixed(simCredits, 1)}，模拟 GPA 为 '
        '${GradeMath.formatFixed(simulatedGpa, 3)}',
      );
    }

    if (unmatchedRetakes.isNotEmpty) {
      buf.write(
        '；以下重修课程未能在成绩单中按课程名唯一匹配原记录，未计入模拟（请提供 courseCode 或准确课程名）：'
        '${unmatchedRetakes.join('、')}',
      );
    }

    if (targetGpa != null && plannedCredits != null && plannedCredits > 0) {
      final neededWeighted =
          targetGpa * (simCredits + plannedCredits) - simWeighted;
      requiredAvg = neededWeighted / plannedCredits;
      reachable = requiredAvg <= detectedScale + 1e-6;
      if (requiredAvg <= 0) {
        buf.write(
          '；按计划再修 ${GradeMath.formatFixed(plannedCredits, 1)} 学分即可轻松达成目标 GPA '
          '${GradeMath.formatFixed(targetGpa, 3)}',
        );
      } else if (reachable) {
        buf.write(
          '；若未来再修 ${GradeMath.formatFixed(plannedCredits, 1)} 学分达到目标 GPA '
          '${GradeMath.formatFixed(targetGpa, 3)}，这批课程平均绩点需达到 '
          '${GradeMath.formatFixed(requiredAvg, 3)}',
        );
      } else {
        buf.write(
          '；仅靠未来 ${GradeMath.formatFixed(plannedCredits, 1)} 学分要达到目标 GPA '
          '${GradeMath.formatFixed(targetGpa, 3)} 需平均绩点 '
          '${GradeMath.formatFixed(requiredAvg, 3)}，超出 ${GradeMath.formatFixed(detectedScale, 1)} 满绩上限，需增加学分或调整目标',
        );
      }
    }

    return GpaSimulationResult(
      currentGpa: currentGpa,
      currentGpaCredits: baseCredits,
      simulatedGpa: simulatedGpa,
      simulatedTotalCredits: simCredits,
      detectedScale: detectedScale,
      targetGpa: targetGpa,
      plannedCredits: plannedCredits,
      requiredAverageGpa: requiredAvg,
      targetReachable: reachable,
      summary: buf.toString(),
    );
  }

  static double _estimateGpaFromScore(double score, double scale) {
    if (score < 60) return 0.0;
    if (scale >= 4.9) {
      return ((score - 50.0) / 10.0).clamp(1.0, 5.0);
    }
    if (score >= 90) return 4.0;
    return (4.0 - 3.0 * (100.0 - score) * (100.0 - score) / 1600.0)
        .clamp(1.0, 4.0);
  }

  /// 将教学班时间文本解析为可供 [ScheduleConflicts] 检测的标准 [IcsEntry] 列表。
  ///
  /// 示例输入：`星期二第3-4节{1-16周};星期四第5-6节{1-8周(单)}` 或 `周三第7-8节`（缺省周次默认 1-16 周）。
  static List<IcsEntry> parseSectionTimeSlots({
    required String courseName,
    required String teacher,
    required String location,
    required String rawTime,
    int defaultTotalWeeks = 16,
  }) {
    final trimmed = rawTime.trim();
    if (trimmed.isEmpty) return const <IcsEntry>[];

    final segments = trimmed
        .split(RegExp(r'[;；\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final entries = <IcsEntry>[];

    for (final seg in segments) {
      final dayMatch = _weekdayPattern.firstMatch(seg);
      if (dayMatch == null) continue;
      final day = _parseWeekdayToken(dayMatch.group(1) ?? '');
      if (day == null) continue;

      final periods = ScheduleText.parsePeriodsFromAnywhere(seg);
      if (periods.isEmpty) continue;

      final parsedWeeks = ScheduleText.parseWeeks(seg);
      final weeks = parsedWeeks != null && !parsedWeeks.isEmpty
          ? (parsedWeeks.weeks.toList()..sort())
          : List<int>.generate(defaultTotalWeeks.clamp(1, 30), (i) => i + 1);

      for (final span in periods) {
        entries.add(
          IcsEntry(
            name: courseName,
            teacher: teacher,
            location: location,
            day: day,
            startPeriod: span.start,
            endPeriod: span.end,
            weeks: weeks,
            weeksText: parsedWeeks?.text ?? '1-$defaultTotalWeeks周',
          ),
        );
      }
    }
    return entries;
  }

  static int? _parseWeekdayToken(String token) => switch (token) {
        '一' || '1' => 1,
        '二' || '2' => 2,
        '三' || '3' => 3,
        '四' || '4' => 4,
        '五' || '5' => 5,
        '六' || '6' => 6,
        '日' || '天' || '7' => 7,
        _ => null,
      };

  /// 检测单个教学班与当前课表（教务课表 + 自定义课程）的时间冲突。
  static SectionConflictReport inspectSection({
    required CourseOffer offer,
    required CourseSection section,
    required List<IcsEntry> existingSchedule,
    Set<String> unstudiedPlanCourseCodes = const <String>{},
    Set<String> unstudiedPlanCourseNames = const <String>{},
    int defaultTotalWeeks = 16,
  }) {
    final effectiveTime =
        section.time.trim().isNotEmpty ? section.time.trim() : offer.time.trim();
    final effectiveTeacher = section.teacher.trim().isNotEmpty
        ? section.teacher.trim()
        : offer.teacher.trim();
    final effectiveLocation = section.location.trim().isNotEmpty
        ? section.location.trim()
        : offer.location.trim();

    final slots = parseSectionTimeSlots(
      courseName: offer.name,
      teacher: effectiveTeacher,
      location: effectiveLocation,
      rawTime: effectiveTime,
      defaultTotalWeeks: defaultTotalWeeks,
    );

    final conflictDescriptions = <String>[];
    var isEarlyMorning = false;
    var isEvening = false;

    for (final slot in slots) {
      if (slot.startPeriod <= 2) isEarlyMorning = true;
      if (slot.endPeriod >= 9) isEvening = true;

      final combined = <IcsEntry>[...existingSchedule, slot];
      final candidateIdx = existingSchedule.length;
      final conflicts = ScheduleConflicts.find(combined);
      for (final c in conflicts) {
        if (c.firstIndex != candidateIdx && c.secondIndex != candidateIdx) {
          continue;
        }
        final otherIdx =
            c.firstIndex == candidateIdx ? c.secondIndex : c.firstIndex;
        final other = existingSchedule[otherIdx];
        final dayLabel = weekdayLabels[(c.day - 1).clamp(0, 6)];
        conflictDescriptions.add(
          '与「${other.name}」在 $dayLabel 第${slot.startPeriod}-${slot.endPeriod}节（${c.weeksText}）冲突',
        );
      }
    }

    final inPlan = unstudiedPlanCourseCodes.contains(offer.id.trim()) ||
        unstudiedPlanCourseNames.contains(offer.name.trim());

    return SectionConflictReport(
      courseId: offer.id,
      courseName: offer.name,
      sectionId: section.id,
      sectionName: section.name.isEmpty ? section.id : section.name,
      teacher: effectiveTeacher,
      time: effectiveTime,
      location: effectiveLocation,
      credits: offer.credit,
      capacity: section.capacity ?? offer.capacity,
      selected: section.selected ?? offer.selected,
      remaining: section.remaining ?? offer.remaining,
      isFull: section.remaining != null ? section.isFull : offer.isFull,
      parsedSlotCount: slots.length,
      conflictDescriptions: conflictDescriptions.toSet().toList(growable: false),
      inUnstudiedPlan: inPlan,
      isEarlyMorning: isEarlyMorning,
      isEvening: isEvening,
    );
  }

  /// 基于当前课表、培养方案未修课程与排课偏好，推荐无时间冲突（含彼此不冲突）的候选教学班。
  static List<SectionConflictReport> recommendConflictFreeCourses({
    required List<CourseOffer> offers,
    required Map<String, List<CourseSection>> sectionsByCourse,
    required List<IcsEntry> existingSchedule,
    required Map<String, List<PlanCourseEntry>> planCoursesByCategory,
    Set<String> alreadySelectedCourseIds = const <String>{},
    bool avoidEarlyMorning = false,
    bool avoidEvening = false,
    bool onlyAvailable = false,
    int maxRecommendations = 5,
    int defaultTotalWeeks = 16,
  }) {
    final unstudiedCodes = <String>{};
    final unstudiedNames = <String>{};
    for (final list in planCoursesByCategory.values) {
      for (final p in list) {
        if (p.status == PlanCourseStatus.unstudied ||
            p.status == PlanCourseStatus.failed) {
          if (p.courseCode.trim().isNotEmpty) {
            unstudiedCodes.add(p.courseCode.trim());
          }
          if (p.courseName.trim().isNotEmpty) {
            unstudiedNames.add(p.courseName.trim());
          }
        }
      }
    }

    final candidates = <SectionConflictReport>[];
    for (final offer in offers) {
      if (alreadySelectedCourseIds.contains(offer.id)) continue;
      final sections = sectionsByCourse[offer.id];
      final effectiveSections = (sections != null && sections.isNotEmpty)
          ? sections
          : <CourseSection>[
              CourseSection(
                id: offer.id,
                courseId: offer.id,
                name: offer.name,
                teacher: offer.teacher,
                time: offer.time,
                location: offer.location,
                capacity: offer.capacity,
                selected: offer.selected,
              ),
            ];
      for (final section in effectiveSections) {
        final report = inspectSection(
          offer: offer,
          section: section,
          existingSchedule: existingSchedule,
          unstudiedPlanCourseCodes: unstudiedCodes,
          unstudiedPlanCourseNames: unstudiedNames,
          defaultTotalWeeks: defaultTotalWeeks,
        );
        if (report.hasConflict) continue;
        if (onlyAvailable && report.isFull) continue;
        if (avoidEarlyMorning && report.isEarlyMorning) continue;
        if (avoidEvening && report.isEvening) continue;
        candidates.add(report);
      }
    }

    int scoreCandidate(SectionConflictReport r) {
      var score = 0;
      if (r.inUnstudiedPlan) score += 40;
      if (!r.isFull) score += 25;
      if (!r.isEarlyMorning) score += 10;
      if (!r.isEvening) score += 8;
      if (r.parsedSlotCount > 0) score += 5;
      return score;
    }

    candidates.sort((a, b) => scoreCandidate(b).compareTo(scoreCandidate(a)));

    // 贪心选出彼此亦不冲突、且同课程不重复的推荐组合。
    final chosen = <SectionConflictReport>[];
    final chosenCourseIds = <String>{};
    final occupied = List<IcsEntry>.of(existingSchedule);

    for (final cand in candidates) {
      if (chosen.length >= maxRecommendations) break;
      if (chosenCourseIds.contains(cand.courseId)) continue;
      final candSlots = parseSectionTimeSlots(
        courseName: cand.courseName,
        teacher: cand.teacher,
        location: cand.location,
        rawTime: cand.time,
        defaultTotalWeeks: defaultTotalWeeks,
      );
      var mutualConflict = false;
      for (final slot in candSlots) {
        final idx = occupied.length;
        final conflicts = ScheduleConflicts.find(<IcsEntry>[...occupied, slot]);
        if (conflicts.any((c) => c.firstIndex == idx || c.secondIndex == idx)) {
          mutualConflict = true;
          break;
        }
      }
      if (mutualConflict) continue;
      chosen.add(cand);
      chosenCourseIds.add(cand.courseId);
      occupied.addAll(candSlots);
    }

    return chosen;
  }

  /// 生成精确的今日与明日日程简报（含上课时间、空闲时段与近期考试倒计时）。
  static Map<String, Object?> buildDailyBriefing({
    required DateTime now,
    required SemesterStart semesterStart,
    required int totalWeeks,
    required List<IcsEntry> allEntries,
    required List<PeriodTime> periodTimes,
    required List<ExamEntry> exams,
    List<ScheduleDateOverride> dateOverrides = const <ScheduleDateOverride>[],
  }) {
    final periodMap = <int, PeriodTime>{
      for (final p in periodTimes) p.period: p,
    };
    final maxPeriod = periodTimes.isEmpty
        ? 12
        : periodTimes.map((p) => p.period).reduce((a, b) => a > b ? a : b);
    final resolver = ScheduleOverrideResolver(
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      overrides: dateOverrides,
    );

    Map<String, Object?> buildDaySnapshot(DateTime date) {
      final resolved = resolver.resolveCivil(date.year, date.month, date.day);
      final weekday = date.weekday; // 1=Mon..7=Sun
      final inTerm = resolved.nominalInTerm || resolved.hasActiveClasses;
      final displayWeek =
          resolved.effectiveTeachingWeek ?? resolved.nominalTeachingWeek;

      final classes = resolved.hasActiveClasses &&
              resolved.effectiveTeachingWeek != null &&
              resolved.effectiveWeekday != null
          ? (allEntries
              .where(
                (e) =>
                    e.day == resolved.effectiveWeekday &&
                    e.weeks.contains(resolved.effectiveTeachingWeek!),
              )
              .toList()
            ..sort((a, b) => a.startPeriod.compareTo(b.startPeriod)))
          : const <IcsEntry>[];

      final busyPeriods = <int>{};
      for (final c in classes) {
        for (var p = c.startPeriod; p <= c.endPeriod; p++) {
          busyPeriods.add(p);
        }
      }

      // 合并连续空闲节次区间（仅看白天与晚间常规 1..maxPeriod）。
      final freeRanges = <String>[];
      var rangeStart = -1;
      for (var p = 1; p <= maxPeriod; p++) {
        if (!busyPeriods.contains(p)) {
          if (rangeStart < 0) rangeStart = p;
        } else if (rangeStart > 0) {
          freeRanges.add(_formatPeriodRange(rangeStart, p - 1, periodMap));
          rangeStart = -1;
        }
      }
      if (rangeStart > 0) {
        freeRanges.add(_formatPeriodRange(rangeStart, maxPeriod, periodMap));
      }

      return <String, Object?>{
        'date': _isoDate(date),
        'weekday': weekdayLabels[(weekday - 1).clamp(0, 6)],
        'teachingWeek': inTerm ? displayWeek : null,
        'inTerm': inTerm,
        if (resolved.isHolidayCancelled) 'isHoliday': true,
        if (resolved.isMakeup) 'isMakeup': true,
        if (resolved.overrideLabel.isNotEmpty)
          'scheduleOverride': resolved.overrideLabel,
        'classCount': classes.length,
        'classes': <Map<String, Object?>>[
          for (final c in classes)
            <String, Object?>{
              'name': c.name,
              'periods': '${c.startPeriod}-${c.endPeriod}节',
              'clock': _formatPeriodRange(c.startPeriod, c.endPeriod, periodMap),
              'location': c.location,
              'teacher': c.teacher,
            },
        ],
        'freeSlots': resolved.isHolidayCancelled
            ? <String>['节假日停课（${resolved.overrideLabel}）']
            : (inTerm ? freeRanges : const <String>['非教学周（全天空闲）']),
      };
    }

    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final todayDays = CivilDate.daysFromCivil(today.year, today.month, today.day);

    final upcomingExams = <Map<String, Object?>>[];
    for (final exam in exams) {
      final parsed = ExamDates.of(exam);
      if (parsed == null) continue;
      final examDays = CivilDate.daysFromCivil(parsed.$1, parsed.$2, parsed.$3);
      final daysLeft = examDays - todayDays;
      if (daysLeft < 0) continue;
      upcomingExams.add(<String, Object?>{
        'name': exam.name,
        'time': exam.time,
        'location': exam.location,
        'seat': exam.seat,
        'daysLeft': daysLeft,
      });
    }
    upcomingExams.sort(
      (a, b) => (a['daysLeft'] as int).compareTo(b['daysLeft'] as int),
    );

    return <String, Object?>{
      'now':
          '${_isoDate(now)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
      'today': buildDaySnapshot(today),
      'tomorrow': buildDaySnapshot(tomorrow),
      'upcomingExams': upcomingExams.take(6).toList(growable: false),
    };
  }

  static String _formatPeriodRange(
    int start,
    int end,
    Map<int, PeriodTime> periodMap,
  ) {
    final s = periodMap[start]?.start;
    final e = periodMap[end]?.end;
    final label = start == end ? '第$start节' : '第$start-$end节';
    if (s != null && e != null) {
      return '$label ($s-$e)';
    }
    return label;
  }

  static String _isoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';
}
