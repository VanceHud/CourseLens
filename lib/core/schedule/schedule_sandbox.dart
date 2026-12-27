import 'dart:convert';

import '../ai/ai_academic_analytics.dart';
import '../model/selection.dart';
import 'ics_export.dart';
import 'schedule_conflicts.dart';

/// 选课沙盘中的一条候选教学班（在正式选课开放前叠加到课表进行排课对比，零网络发包）。
class SandboxCandidate {
  SandboxCandidate({
    required this.id,
    required this.courseId,
    required this.courseName,
    required this.sectionId,
    this.sectionName = '',
    this.scopeId = '',
    this.teacher = '',
    this.location = '',
    this.rawTime = '',
    this.credits = '',
    List<IcsEntry> explicitSlots = const <IcsEntry>[],
    this.enabled = true,
  }) : explicitSlots = List.unmodifiable(explicitSlots);

  factory SandboxCandidate.fromOfferAndSection({
    required CourseOffer offer,
    CourseSection? section,
    String scopeId = '',
  }) {
    final secId = (section?.id.trim().isNotEmpty ?? false)
        ? section!.id.trim()
        : offer.id.trim();
    final secName = (section?.name.trim().isNotEmpty ?? false)
        ? section!.name.trim()
        : secId;
    final teacher = (section?.teacher.trim().isNotEmpty ?? false)
        ? section!.teacher.trim()
        : offer.teacher.trim();
    final location = (section?.location.trim().isNotEmpty ?? false)
        ? section!.location.trim()
        : offer.location.trim();
    final time = (section?.time.trim().isNotEmpty ?? false)
        ? section!.time.trim()
        : offer.time.trim();
    return SandboxCandidate(
      id: '${offer.id.trim()}::$secId',
      courseId: offer.id.trim(),
      courseName: offer.name.trim(),
      sectionId: secId,
      sectionName: secName,
      scopeId: scopeId.trim(),
      teacher: teacher,
      location: location,
      rawTime: time,
      credits: offer.credit.trim(),
    );
  }

  final String id;
  final String courseId;
  final String courseName;
  final String sectionId;
  final String sectionName;
  final String scopeId;
  final String teacher;
  final String location;
  final String rawTime;
  final String credits;
  final List<IcsEntry> explicitSlots;
  final bool enabled;

  /// 是否拥有真实教务 `courseId`（可一键转入 `GrabEngine` 抢课队列）。
  bool get canExportToGrab =>
      courseId.trim().isNotEmpty && !courseId.startsWith('manual:');

  /// 解析为标准 [IcsEntry] 课表排课块。
  List<IcsEntry> toIcsEntries({int defaultTotalWeeks = 16}) {
    if (explicitSlots.isNotEmpty) return explicitSlots;
    return AiAcademicAnalytics.parseSectionTimeSlots(
      courseName: courseName,
      teacher: teacher,
      location: location,
      rawTime: rawTime,
      defaultTotalWeeks: defaultTotalWeeks,
    );
  }

  SandboxCandidate copyWith({
    bool? enabled,
    String? scopeId,
  }) =>
      SandboxCandidate(
        id: id,
        courseId: courseId,
        courseName: courseName,
        sectionId: sectionId,
        sectionName: sectionName,
        scopeId: scopeId ?? this.scopeId,
        teacher: teacher,
        location: location,
        rawTime: rawTime,
        credits: credits,
        explicitSlots: explicitSlots,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'courseId': courseId,
        'courseName': courseName,
        'sectionId': sectionId,
        'sectionName': sectionName,
        'scopeId': scopeId,
        'teacher': teacher,
        'location': location,
        'rawTime': rawTime,
        'credits': credits,
        if (explicitSlots.isNotEmpty)
          'explicitSlots':
              explicitSlots.map((s) => s.toJson()).toList(growable: false),
        'enabled': enabled,
      };

  factory SandboxCandidate.fromJson(Map<String, dynamic> json) {
    final rawExplicit = json['explicitSlots'];
    final explicit = <IcsEntry>[];
    if (rawExplicit is List) {
      for (final item in rawExplicit) {
        if (item is Map) {
          explicit.add(IcsEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final cid = (json['courseId'] as String? ?? '').trim();
    final sid = (json['sectionId'] as String? ?? '').trim();
    final rawId = (json['id'] as String? ?? '').trim();
    return SandboxCandidate(
      id: rawId.isNotEmpty ? rawId : '$cid::$sid',
      courseId: cid,
      courseName: (json['courseName'] as String? ?? '').trim(),
      sectionId: sid,
      sectionName: (json['sectionName'] as String? ?? '').trim(),
      scopeId: (json['scopeId'] as String? ?? '').trim(),
      teacher: (json['teacher'] as String? ?? '').trim(),
      location: (json['location'] as String? ?? '').trim(),
      rawTime: (json['rawTime'] as String? ?? '').trim(),
      credits: (json['credits'] as String? ?? '').trim(),
      explicitSlots: explicit,
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  static List<SandboxCandidate> decodeList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const <SandboxCandidate>[];
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const <SandboxCandidate>[];
      final out = <SandboxCandidate>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = SandboxCandidate.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed.courseName.isNotEmpty) {
            out.add(parsed);
          }
        }
      }
      return out;
    } on FormatException {
      return const <SandboxCandidate>[];
    }
  }

  static String encodeList(Iterable<SandboxCandidate> items) => jsonEncode(
        items.map((e) => e.toJson()).toList(growable: false),
      );
}

/// 选课沙盘组合的冲突、早八/晚课负载与学分统计摘要。
class SandboxReport {
  SandboxReport({
    required this.totalCandidates,
    required this.enabledCandidates,
    required this.totalCredits,
    required this.earlyMorningCount,
    required this.eveningCount,
    required List<String> baseConflicts,
    required List<String> mutualConflicts,
    required List<String> unparsedCandidates,
  })  : baseConflicts = List.unmodifiable(baseConflicts),
        mutualConflicts = List.unmodifiable(mutualConflicts),
        unparsedCandidates = List.unmodifiable(unparsedCandidates);

  final int totalCandidates;
  final int enabledCandidates;
  final double totalCredits;
  final int earlyMorningCount;
  final int eveningCount;
  final List<String> baseConflicts;
  final List<String> mutualConflicts;
  final List<String> unparsedCandidates;

  bool get hasAnyConflict =>
      baseConflicts.isNotEmpty || mutualConflicts.isNotEmpty;
}

/// 选课沙盘纯函数评估器。
abstract final class ScheduleSandboxPlanner {
  static SandboxReport analyze({
    required List<IcsEntry> baseSchedule,
    required List<SandboxCandidate> candidates,
    int defaultTotalWeeks = 16,
  }) {
    var enabledCount = 0;
    var credits = 0.0;
    var earlyCount = 0;
    var eveningCount = 0;
    final baseConflicts = <String>[];
    final mutualConflicts = <String>[];
    final unparsed = <String>[];

    final materialized = <(SandboxCandidate, IcsEntry)>[];
    for (final cand in candidates) {
      if (!cand.enabled) continue;
      enabledCount += 1;
      final c = double.tryParse(cand.credits.trim());
      if (c != null && c > 0) credits += c;

      final slots = cand.toIcsEntries(defaultTotalWeeks: defaultTotalWeeks);
      if (slots.isEmpty) {
        unparsed.add(cand.courseName);
        continue;
      }
      for (final slot in slots) {
        if (slot.startPeriod <= 2) earlyCount += 1;
        if (slot.endPeriod >= 9) eveningCount += 1;
        materialized.add((cand, slot));

        final idx = baseSchedule.length;
        final conflicts =
            ScheduleConflicts.find(<IcsEntry>[...baseSchedule, slot]);
        for (final conflict in conflicts) {
          if (conflict.firstIndex != idx && conflict.secondIndex != idx) {
            continue;
          }
          final otherIdx = conflict.firstIndex == idx
              ? conflict.secondIndex
              : conflict.firstIndex;
          final other = baseSchedule[otherIdx];
          final dayLabel =
              AiAcademicAnalytics.weekdayLabels[(conflict.day - 1).clamp(0, 6)];
          baseConflicts.add(
            '沙盘「${cand.courseName}」与现有「${other.name}」在 $dayLabel 第${slot.startPeriod}-${slot.endPeriod}节（${conflict.weeksText}）冲突',
          );
        }
      }
    }

    if (materialized.length >= 2) {
      final sandboxOnly = materialized.map((pair) => pair.$2).toList();
      final internalConflicts = ScheduleConflicts.find(sandboxOnly);
      for (final conflict in internalConflicts) {
        final first = materialized[conflict.firstIndex].$1;
        final second = materialized[conflict.secondIndex].$1;
        if (first.id == second.id) continue;
        final dayLabel =
            AiAcademicAnalytics.weekdayLabels[(conflict.day - 1).clamp(0, 6)];
        mutualConflicts.add(
          '沙盘内部冲突：「${first.courseName}」与「${second.courseName}」在 $dayLabel（${conflict.weeksText}）重叠',
        );
      }
    }

    return SandboxReport(
      totalCandidates: candidates.length,
      enabledCandidates: enabledCount,
      totalCredits: credits,
      earlyMorningCount: earlyCount,
      eveningCount: eveningCount,
      baseConflicts: baseConflicts.toSet().toList(growable: false),
      mutualConflicts: mutualConflicts.toSet().toList(growable: false),
      unparsedCandidates: unparsed.toSet().toList(growable: false),
    );
  }
}
