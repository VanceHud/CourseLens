import 'dart:convert';

import '../model/study.dart';
import '../parse/civil_date.dart';
import 'clock_text.dart';
import 'exam_dates.dart';
import 'ics_export.dart';
import 'schedule_overrides.dart';

/// 抢课运行态的脱敏摘要（供菜单栏、小组件、桌面托盘展示）。
class GlanceGrabStatus {
  const GlanceGrabStatus({
    this.running = false,
    this.activeCount = 0,
    this.summary = '',
  });

  static const GlanceGrabStatus idle = GlanceGrabStatus();

  final bool running;
  final int activeCount;
  final String summary;

  Map<String, Object?> toJson() => <String, Object?>{
        'running': running,
        'activeCount': activeCount,
        'summary': summary,
      };

  factory GlanceGrabStatus.fromJson(Map<String, dynamic> json) =>
      GlanceGrabStatus(
        running: json['running'] == true,
        activeCount: (json['activeCount'] as num?)?.toInt() ?? 0,
        summary: json['summary'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceGrabStatus &&
          running == other.running &&
          activeCount == other.activeCount &&
          summary == other.summary;

  @override
  int get hashCode => Object.hash(running, activeCount, summary);
}

/// 某一天内物化展开的一节课程（包含精确 UTC epoch 起止时刻与时钟文本）。
class GlanceClassItem {
  const GlanceClassItem({
    required this.id,
    required this.name,
    required this.location,
    required this.teacher,
    required this.startPeriod,
    required this.endPeriod,
    required this.startEpochSec,
    required this.endEpochSec,
    required this.startClock,
    required this.endClock,
    required this.colorIndex,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String location;
  final String teacher;
  final int startPeriod;
  final int endPeriod;
  final int startEpochSec;
  final int endEpochSec;
  final String startClock;
  final String endClock;
  final int colorIndex;
  final bool isCustom;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'location': location,
        'teacher': teacher,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'startEpochSec': startEpochSec,
        'endEpochSec': endEpochSec,
        'startClock': startClock,
        'endClock': endClock,
        'colorIndex': colorIndex,
        'isCustom': isCustom,
      };

  factory GlanceClassItem.fromJson(Map<String, dynamic> json) =>
      GlanceClassItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        location: json['location'] as String? ?? '',
        teacher: json['teacher'] as String? ?? '',
        startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
        endPeriod: (json['endPeriod'] as num?)?.toInt() ?? 1,
        startEpochSec: (json['startEpochSec'] as num?)?.toInt() ?? 0,
        endEpochSec: (json['endEpochSec'] as num?)?.toInt() ?? 0,
        startClock: json['startClock'] as String? ?? '',
        endClock: json['endClock'] as String? ?? '',
        colorIndex: ((json['colorIndex'] as num?)?.toInt() ?? 0).clamp(0, 7),
        isCustom: json['isCustom'] == true,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceClassItem &&
          id == other.id &&
          name == other.name &&
          location == other.location &&
          teacher == other.teacher &&
          startPeriod == other.startPeriod &&
          endPeriod == other.endPeriod &&
          startEpochSec == other.startEpochSec &&
          endEpochSec == other.endEpochSec &&
          startClock == other.startClock &&
          endClock == other.endClock &&
          colorIndex == other.colorIndex &&
          isCustom == other.isCustom;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        location,
        teacher,
        startPeriod,
        endPeriod,
        startEpochSec,
        endEpochSec,
        startClock,
        endClock,
        colorIndex,
        isCustom,
      );
}

/// 连续 14 天物化课表中的单个公历日。
class GlanceDay {
  GlanceDay({
    required this.date,
    required this.weekday,
    required this.teachingWeek,
    required this.inTerm,
    required List<GlanceClassItem> classes,
  }) : classes = List.unmodifiable(classes);

  final String date;
  final int weekday;
  final int? teachingWeek;
  final bool inTerm;
  final List<GlanceClassItem> classes;

  Map<String, Object?> toJson() => <String, Object?>{
        'date': date,
        'weekday': weekday,
        'teachingWeek': teachingWeek,
        'inTerm': inTerm,
        'classes': classes.map((c) => c.toJson()).toList(growable: false),
      };

  factory GlanceDay.fromJson(Map<String, dynamic> json) {
    final rawClasses = json['classes'];
    final parsed = <GlanceClassItem>[];
    if (rawClasses is List) {
      for (final item in rawClasses) {
        if (item is Map) {
          parsed.add(
            GlanceClassItem.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return GlanceDay(
      date: json['date'] as String? ?? '',
      weekday: ((json['weekday'] as num?)?.toInt() ?? 1).clamp(1, 7),
      teachingWeek: (json['teachingWeek'] as num?)?.toInt(),
      inTerm: json['inTerm'] == true,
      classes: parsed,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceDay &&
          date == other.date &&
          weekday == other.weekday &&
          teachingWeek == other.teachingWeek &&
          inTerm == other.inTerm &&
          _listEquals(classes, other.classes);

  @override
  int get hashCode => Object.hash(
        date,
        weekday,
        teachingWeek,
        inTerm,
        Object.hashAll(classes),
      );
}

/// 周课表小组件网格中的单个课块。
class GlanceWeekSlot {
  const GlanceWeekSlot({
    required this.id,
    required this.name,
    required this.location,
    required this.day,
    required this.startPeriod,
    required this.endPeriod,
    required this.colorIndex,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String location;
  final int day;
  final int startPeriod;
  final int endPeriod;
  final int colorIndex;
  final bool isCustom;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'location': location,
        'day': day,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'colorIndex': colorIndex,
        'isCustom': isCustom,
      };

  factory GlanceWeekSlot.fromJson(Map<String, dynamic> json) => GlanceWeekSlot(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        location: json['location'] as String? ?? '',
        day: ((json['day'] as num?)?.toInt() ?? 1).clamp(1, 7),
        startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
        endPeriod: (json['endPeriod'] as num?)?.toInt() ?? 1,
        colorIndex: ((json['colorIndex'] as num?)?.toInt() ?? 0).clamp(0, 7),
        isCustom: json['isCustom'] == true,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceWeekSlot &&
          id == other.id &&
          name == other.name &&
          location == other.location &&
          day == other.day &&
          startPeriod == other.startPeriod &&
          endPeriod == other.endPeriod &&
          colorIndex == other.colorIndex &&
          isCustom == other.isCustom;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        location,
        day,
        startPeriod,
        endPeriod,
        colorIndex,
        isCustom,
      );
}

/// 当前教学周的周网格快照。
class GlanceWeekGrid {
  GlanceWeekGrid({
    required this.teachingWeek,
    required this.weekStartDate,
    required this.maxPeriod,
    required List<GlanceWeekSlot> slots,
  }) : slots = List.unmodifiable(slots);

  const GlanceWeekGrid.empty({
    this.teachingWeek = 0,
    this.weekStartDate = '',
    this.maxPeriod = 12,
  }) : slots = const <GlanceWeekSlot>[];

  final int teachingWeek;
  final String weekStartDate;
  final int maxPeriod;
  final List<GlanceWeekSlot> slots;

  Map<String, Object?> toJson() => <String, Object?>{
        'teachingWeek': teachingWeek,
        'weekStartDate': weekStartDate,
        'maxPeriod': maxPeriod,
        'slots': slots.map((s) => s.toJson()).toList(growable: false),
      };

  factory GlanceWeekGrid.fromJson(Map<String, dynamic> json) {
    final rawSlots = json['slots'];
    final parsed = <GlanceWeekSlot>[];
    if (rawSlots is List) {
      for (final item in rawSlots) {
        if (item is Map) {
          parsed.add(GlanceWeekSlot.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return GlanceWeekGrid(
      teachingWeek: (json['teachingWeek'] as num?)?.toInt() ?? 0,
      weekStartDate: json['weekStartDate'] as String? ?? '',
      maxPeriod: (json['maxPeriod'] as num?)?.toInt() ?? 12,
      slots: parsed,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceWeekGrid &&
          teachingWeek == other.teachingWeek &&
          weekStartDate == other.weekStartDate &&
          maxPeriod == other.maxPeriod &&
          _listEquals(slots, other.slots);

  @override
  int get hashCode => Object.hash(
        teachingWeek,
        weekStartDate,
        maxPeriod,
        Object.hashAll(slots),
      );
}

/// 未来待考条目（脱敏无 PII，`startEpochSec` / `endEpochSec` 在仅知日期时为 `null`）。
class GlanceExamItem {
  const GlanceExamItem({
    required this.id,
    required this.name,
    required this.examName,
    required this.date,
    required this.startEpochSec,
    required this.endEpochSec,
    required this.timeText,
    required this.location,
    required this.seat,
  });

  final String id;
  final String name;
  final String examName;
  final String date;
  final int? startEpochSec;
  final int? endEpochSec;
  final String timeText;
  final String location;
  final String seat;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'examName': examName,
        'date': date,
        'startEpochSec': startEpochSec,
        'endEpochSec': endEpochSec,
        'timeText': timeText,
        'location': location,
        'seat': seat,
      };

  factory GlanceExamItem.fromJson(Map<String, dynamic> json) => GlanceExamItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        examName: json['examName'] as String? ?? '',
        date: json['date'] as String? ?? '',
        startEpochSec: (json['startEpochSec'] as num?)?.toInt(),
        endEpochSec: (json['endEpochSec'] as num?)?.toInt(),
        timeText: json['timeText'] as String? ?? '',
        location: json['location'] as String? ?? '',
        seat: json['seat'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceExamItem &&
          id == other.id &&
          name == other.name &&
          examName == other.examName &&
          date == other.date &&
          startEpochSec == other.startEpochSec &&
          endEpochSec == other.endEpochSec &&
          timeText == other.timeText &&
          location == other.location &&
          seat == other.seat;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        examName,
        date,
        startEpochSec,
        endEpochSec,
        timeText,
        location,
        seat,
      );
}

/// 当日某一时刻的实时课程脉冲状态（供菜单栏、托盘、桌面端与移动端 UI 复用）。
enum GlancePulseState {
  ongoing,
  upcoming,
  finished,
  empty,
}

/// `GlanceSnapshot.pulseAt(nowEpochSec)` 的实时推导结果。
class GlancePulse {
  const GlancePulse({
    required this.state,
    this.day,
    this.currentClass,
    this.nextClass,
    this.remainingMinutes,
    this.startsInMinutes,
    this.progress,
    this.nextExam,
    this.nextExamDaysLeft,
    this.completedCount = 0,
    this.totalTodayCount = 0,
    this.tomorrowClasses = const <GlanceClassItem>[],
  });

  final GlancePulseState state;
  final GlanceDay? day;
  final GlanceClassItem? currentClass;
  final GlanceClassItem? nextClass;
  final int? remainingMinutes;
  final int? startsInMinutes;
  final double? progress;
  final GlanceExamItem? nextExam;
  final int? nextExamDaysLeft;
  final int completedCount;
  final int totalTodayCount;
  final List<GlanceClassItem> tomorrowClasses;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlancePulse &&
          state == other.state &&
          day == other.day &&
          currentClass == other.currentClass &&
          nextClass == other.nextClass &&
          remainingMinutes == other.remainingMinutes &&
          startsInMinutes == other.startsInMinutes &&
          progress == other.progress &&
          nextExam == other.nextExam &&
          nextExamDaysLeft == other.nextExamDaysLeft &&
          completedCount == other.completedCount &&
          totalTodayCount == other.totalTodayCount &&
          _listEquals(tomorrowClasses, other.tomorrowClasses);

  @override
  int get hashCode => Object.hash(
        state,
        day,
        currentClass,
        nextClass,
        remainingMinutes,
        startsInMinutes,
        progress,
        nextExam,
        nextExamDaysLeft,
        completedCount,
        totalTodayCount,
        Object.hashAll(tomorrowClasses),
      );
}

/// 跨 macOS / iOS / Android / Windows 共享的 14 天物化非 PII 课表快照（Schema v1）。
class GlanceSnapshot {
  GlanceSnapshot({
    this.schemaVersion = currentSchemaVersion,
    required this.generatedAtEpochSec,
    this.timezone = defaultTimezone,
    required this.mode,
    required this.schoolLabel,
    required this.termId,
    required this.semesterStart,
    required this.totalWeeks,
    this.grabStatus = GlanceGrabStatus.idle,
    required List<GlanceDay> days,
    required this.weekGrid,
    required List<GlanceExamItem> upcomingExams,
  })  : days = List.unmodifiable(days),
        upcomingExams = List.unmodifiable(upcomingExams);

  static const int currentSchemaVersion = 1;
  static const String defaultTimezone = 'Asia/Shanghai';
  static const int defaultUtcOffsetSeconds = 8 * 3600;
  static const int defaultHorizonDays = 14;

  static const String modeLive = 'live';
  static const String modeDemo = 'demo';
  static const String modeEmpty = 'empty';

  final int schemaVersion;
  final int generatedAtEpochSec;
  final String timezone;
  final String mode;
  final String schoolLabel;
  final String termId;
  final String semesterStart;
  final int totalWeeks;
  final GlanceGrabStatus grabStatus;
  final List<GlanceDay> days;
  final GlanceWeekGrid weekGrid;
  final List<GlanceExamItem> upcomingExams;

  /// 构造脱敏空态快照（退出登录或尚无课表时使用）。
  factory GlanceSnapshot.empty({
    int generatedAtEpochSec = 0,
    String timezone = defaultTimezone,
    String schoolLabel = '',
    String termId = '',
    String semesterStart = '',
    int totalWeeks = 20,
    GlanceGrabStatus grabStatus = GlanceGrabStatus.idle,
    int horizonDays = defaultHorizonDays,
    int utcOffsetSeconds = defaultUtcOffsetSeconds,
  }) {
    if (generatedAtEpochSec <= 0) {
      return GlanceSnapshot(
        schemaVersion: currentSchemaVersion,
        generatedAtEpochSec: generatedAtEpochSec,
        timezone: timezone,
        mode: modeEmpty,
        schoolLabel: schoolLabel,
        termId: termId,
        semesterStart: semesterStart,
        totalWeeks: totalWeeks,
        grabStatus: grabStatus,
        days: const <GlanceDay>[],
        weekGrid: const GlanceWeekGrid.empty(),
        upcomingExams: const <GlanceExamItem>[],
      );
    }

    final todaySerial = _localDaySerial(generatedAtEpochSec, utcOffsetSeconds);
    final emptyDays = <GlanceDay>[
      for (var i = 0; i < horizonDays; i++)
        GlanceDay(
          date: _isoDateFromSerial(todaySerial + i),
          weekday: _isoWeekdayFromSerial(todaySerial + i),
          teachingWeek: null,
          inTerm: false,
          classes: const <GlanceClassItem>[],
        ),
    ];
    final weekStartSerial =
        todaySerial - (_isoWeekdayFromSerial(todaySerial) - 1);
    return GlanceSnapshot(
      schemaVersion: currentSchemaVersion,
      generatedAtEpochSec: generatedAtEpochSec,
      timezone: timezone,
      mode: modeEmpty,
      schoolLabel: schoolLabel,
      termId: termId,
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      grabStatus: grabStatus,
      days: emptyDays,
      weekGrid: GlanceWeekGrid.empty(
        weekStartDate: _isoDateFromSerial(weekStartSerial),
      ),
      upcomingExams: const <GlanceExamItem>[],
    );
  }

  /// 基于物化快照纯离线计算任意时刻 [nowEpochSec] 的上课脉冲状态（不依赖网络）。
  GlancePulse pulseAt(
    int nowEpochSec, {
    int utcOffsetSeconds = defaultUtcOffsetSeconds,
  }) {
    final todaySerial = _localDaySerial(nowEpochSec, utcOffsetSeconds);
    final todayDate = _isoDateFromSerial(todaySerial);
    final tomorrowDate = _isoDateFromSerial(todaySerial + 1);

    GlanceDay? todayDay;
    GlanceDay? tomorrowDay;
    for (final day in days) {
      if (day.date == todayDate) {
        todayDay = day;
      } else if (day.date == tomorrowDate) {
        tomorrowDay = day;
      }
    }

    final (nextExam, nextExamDaysLeft) = _nearestExam(
      nowEpochSec,
      todaySerial,
    );
    final tomorrowClasses = tomorrowDay?.classes ?? const <GlanceClassItem>[];

    if (mode == modeEmpty || todayDay == null || todayDay.classes.isEmpty) {
      return GlancePulse(
        state: GlancePulseState.empty,
        day: todayDay,
        nextExam: nextExam,
        nextExamDaysLeft: nextExamDaysLeft,
        tomorrowClasses: tomorrowClasses,
      );
    }

    GlanceClassItem? ongoing;
    GlanceClassItem? next;
    var completedCount = 0;
    for (final cls in todayDay.classes) {
      if (cls.endEpochSec <= nowEpochSec) {
        completedCount++;
      } else if (cls.startEpochSec <= nowEpochSec &&
          nowEpochSec < cls.endEpochSec) {
        ongoing ??= cls;
      } else if (cls.startEpochSec > nowEpochSec) {
        next ??= cls;
      }
    }

    if (ongoing != null) {
      final remainingSeconds = ongoing.endEpochSec - nowEpochSec;
      final durationSeconds = ongoing.endEpochSec - ongoing.startEpochSec;
      final progress = durationSeconds > 0
          ? ((nowEpochSec - ongoing.startEpochSec) / durationSeconds)
              .clamp(0.0, 1.0)
          : 0.0;
      return GlancePulse(
        state: GlancePulseState.ongoing,
        day: todayDay,
        currentClass: ongoing,
        nextClass: next,
        remainingMinutes: _ceilMinutes(remainingSeconds),
        startsInMinutes:
            next == null ? null : _ceilMinutes(next.startEpochSec - nowEpochSec),
        progress: progress,
        nextExam: nextExam,
        nextExamDaysLeft: nextExamDaysLeft,
        completedCount: completedCount,
        totalTodayCount: todayDay.classes.length,
        tomorrowClasses: tomorrowClasses,
      );
    }

    if (next != null) {
      return GlancePulse(
        state: GlancePulseState.upcoming,
        day: todayDay,
        nextClass: next,
        startsInMinutes: _ceilMinutes(next.startEpochSec - nowEpochSec),
        nextExam: nextExam,
        nextExamDaysLeft: nextExamDaysLeft,
        completedCount: completedCount,
        totalTodayCount: todayDay.classes.length,
        tomorrowClasses: tomorrowClasses,
      );
    }

    return GlancePulse(
      state: GlancePulseState.finished,
      day: todayDay,
      nextExam: nextExam,
      nextExamDaysLeft: nextExamDaysLeft,
      completedCount: completedCount,
      totalTodayCount: todayDay.classes.length,
      tomorrowClasses: tomorrowClasses,
    );
  }

  (GlanceExamItem?, int?) _nearestExam(int nowEpochSec, int todaySerial) {
    for (final exam in upcomingExams) {
      final parsedDate = ExamDates.parse(exam.date);
      if (parsedDate == null) continue;
      final examSerial = CivilDate.daysFromCivil(
        parsedDate.$1,
        parsedDate.$2,
        parsedDate.$3,
      );
      if (examSerial < todaySerial) continue;
      if (exam.endEpochSec != null && exam.endEpochSec! <= nowEpochSec) {
        continue;
      }
      final daysLeft = examSerial - todaySerial;
      return (exam, daysLeft < 0 ? 0 : daysLeft);
    }
    return (null, null);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': schemaVersion,
        'generatedAtEpochSec': generatedAtEpochSec,
        'timezone': timezone,
        'mode': mode,
        'schoolLabel': schoolLabel,
        'termId': termId,
        'semesterStart': semesterStart,
        'totalWeeks': totalWeeks,
        'grabStatus': grabStatus.toJson(),
        'days': days.map((d) => d.toJson()).toList(growable: false),
        'weekGrid': weekGrid.toJson(),
        'upcomingExams':
            upcomingExams.map((e) => e.toJson()).toList(growable: false),
      };

  String toJsonString({bool pretty = false}) => pretty
      ? const JsonEncoder.withIndent('  ').convert(toJson())
      : jsonEncode(toJson());

  factory GlanceSnapshot.fromJson(Map<String, dynamic> json) {
    final rawGrab = json['grabStatus'];
    final grabStatus = rawGrab is Map
        ? GlanceGrabStatus.fromJson(Map<String, dynamic>.from(rawGrab))
        : GlanceGrabStatus.idle;

    final rawDays = json['days'];
    final days = <GlanceDay>[];
    if (rawDays is List) {
      for (final item in rawDays) {
        if (item is Map) {
          days.add(GlanceDay.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final rawWeekGrid = json['weekGrid'];
    final weekGrid = rawWeekGrid is Map
        ? GlanceWeekGrid.fromJson(Map<String, dynamic>.from(rawWeekGrid))
        : const GlanceWeekGrid.empty();

    final rawExams = json['upcomingExams'];
    final exams = <GlanceExamItem>[];
    if (rawExams is List) {
      for (final item in rawExams) {
        if (item is Map) {
          exams.add(GlanceExamItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    return GlanceSnapshot(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      generatedAtEpochSec: (json['generatedAtEpochSec'] as num?)?.toInt() ?? 0,
      timezone: json['timezone'] as String? ?? defaultTimezone,
      mode: json['mode'] as String? ?? modeEmpty,
      schoolLabel: json['schoolLabel'] as String? ?? '',
      termId: json['termId'] as String? ?? '',
      semesterStart: json['semesterStart'] as String? ?? '',
      totalWeeks: (json['totalWeeks'] as num?)?.toInt() ?? 20,
      grabStatus: grabStatus,
      days: days,
      weekGrid: weekGrid,
      upcomingExams: exams,
    );
  }

  static GlanceSnapshot? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return GlanceSnapshot.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlanceSnapshot &&
          schemaVersion == other.schemaVersion &&
          generatedAtEpochSec == other.generatedAtEpochSec &&
          timezone == other.timezone &&
          mode == other.mode &&
          schoolLabel == other.schoolLabel &&
          termId == other.termId &&
          semesterStart == other.semesterStart &&
          totalWeeks == other.totalWeeks &&
          grabStatus == other.grabStatus &&
          _listEquals(days, other.days) &&
          weekGrid == other.weekGrid &&
          _listEquals(upcomingExams, other.upcomingExams);

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        generatedAtEpochSec,
        timezone,
        mode,
        schoolLabel,
        termId,
        semesterStart,
        totalWeeks,
        grabStatus,
        Object.hashAll(days),
        weekGrid,
        Object.hashAll(upcomingExams),
      );
}

/// 14 天物化非 PII 课表快照纯函数构建器。
abstract final class GlanceSnapshotBuilder {
  /// 与 Flutter 主界面 `coursePalette` 对齐的确定性课程颜色索引（`0..7`）。
  static int courseColorIndex(String courseName) {
    var hash = 0;
    for (final unit in courseName.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return hash % 8;
  }

  /// 构建覆盖自 [nowEpochSec] 当天（东八区 `Asia/Shanghai`）起连续 [horizonDays] 天（默认 14 天）的快照。
  static GlanceSnapshot build({
    required int nowEpochSec,
    required SemesterStart semesterStart,
    int totalWeeks = 20,
    List<PeriodTime>? periodTimes,
    List<IcsEntry> entries = const <IcsEntry>[],
    List<IcsEntry> customEntries = const <IcsEntry>[],
    List<ExamEntry> exams = const <ExamEntry>[],
    String mode = GlanceSnapshot.modeLive,
    String schoolLabel = '',
    String termId = '',
    GlanceGrabStatus grabStatus = GlanceGrabStatus.idle,
    String timezone = GlanceSnapshot.defaultTimezone,
    int utcOffsetSeconds = GlanceSnapshot.defaultUtcOffsetSeconds,
    int horizonDays = GlanceSnapshot.defaultHorizonDays,
    int? weekGridTeachingWeek,
    List<ScheduleDateOverride> dateOverrides = const <ScheduleDateOverride>[],
  }) {
    final safeTotalWeeks = totalWeeks < 1 ? 1 : totalWeeks;
    final safeHorizon = horizonDays < 1 ? 1 : horizonDays;
    final activePeriods =
        (periodTimes == null || periodTimes.isEmpty)
            ? IcsExport.defaultPeriodTimes
            : periodTimes;
    final periodMap = <int, PeriodTime>{
      for (final p in activePeriods) p.period: p,
    };

    final startSerial = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final resolver = ScheduleOverrideResolver(
      semesterStart: semesterStart,
      totalWeeks: safeTotalWeeks,
      overrides: dateOverrides,
    );
    final todaySerial = _localDaySerial(nowEpochSec, utcOffsetSeconds);
    final taggedEntries = <(IcsEntry, bool)>[
      for (final e in entries) (e, false),
      for (final e in customEntries) (e, true),
    ];

    final days = <GlanceDay>[];
    for (var offset = 0; offset < safeHorizon; offset++) {
      final daySerial = todaySerial + offset;
      final (year, month, day) = CivilDate.civilFromDays(daySerial);
      final dateIso = _formatIsoDate(year, month, day);
      final weekday = _isoWeekdayFromSerial(daySerial);
      final resolved = resolver.resolveSerial(daySerial);
      final inTerm = resolved.nominalInTerm || resolved.hasActiveClasses;
      final teachingWeek =
          resolved.effectiveTeachingWeek ?? resolved.nominalTeachingWeek;

      final classes = <GlanceClassItem>[];
      if (resolved.hasActiveClasses &&
          resolved.effectiveTeachingWeek != null &&
          resolved.effectiveWeekday != null) {
        final effectiveWeek = resolved.effectiveTeachingWeek!;
        final termWeekday = resolved.effectiveWeekday!;
        for (final (entry, isCustom) in taggedEntries) {
          if (entry.day != termWeekday) continue;
          if (!entry.weeks.contains(effectiveWeek)) continue;
          final opening = periodMap[entry.startPeriod];
          final closing = periodMap[entry.endPeriod];
          if (opening == null || closing == null) continue;
          final startMins = ClockText.parseMinutes(opening.start);
          final endMins = ClockText.parseMinutes(closing.end);
          if (startMins == null || endMins == null) continue;

          final startEpoch = CivilDate.epochSecondsAt(
            year,
            month,
            day,
            startMins ~/ 60,
            startMins % 60,
            utcOffsetSeconds: utcOffsetSeconds,
          );
          final endEpoch = CivilDate.epochSecondsAt(
            year,
            month,
            day,
            endMins ~/ 60,
            endMins % 60,
            utcOffsetSeconds: utcOffsetSeconds,
          );

          final id = _classId(dateIso, entry, isCustom);
          classes.add(
            GlanceClassItem(
              id: id,
              name: entry.name.trim(),
              location: entry.location.trim(),
              teacher: entry.teacher.trim(),
              startPeriod: entry.startPeriod,
              endPeriod: entry.endPeriod,
              startEpochSec: startEpoch,
              endEpochSec: endEpoch,
              startClock: opening.start,
              endClock: closing.end,
              colorIndex: courseColorIndex(entry.name.trim()),
              isCustom: isCustom,
            ),
          );
        }
        classes.sort(_compareClasses);
      }

      days.add(
        GlanceDay(
          date: dateIso,
          weekday: weekday,
          teachingWeek: teachingWeek,
          inTerm: inTerm,
          classes: classes,
        ),
      );
    }

    final weekGrid = _buildWeekGrid(
      todaySerial: todaySerial,
      startSerial: startSerial,
      totalWeeks: safeTotalWeeks,
      activePeriods: activePeriods,
      taggedEntries: taggedEntries,
      overrideTeachingWeek: weekGridTeachingWeek,
    );

    final upcomingExams = _buildUpcomingExams(
      exams: exams,
      nowEpochSec: nowEpochSec,
      todaySerial: todaySerial,
      utcOffsetSeconds: utcOffsetSeconds,
    );

    return GlanceSnapshot(
      schemaVersion: GlanceSnapshot.currentSchemaVersion,
      generatedAtEpochSec: nowEpochSec,
      timezone: timezone,
      mode: mode,
      schoolLabel: schoolLabel.trim(),
      termId: termId.trim(),
      semesterStart: semesterStart.toString(),
      totalWeeks: safeTotalWeeks,
      grabStatus: grabStatus,
      days: days,
      weekGrid: weekGrid,
      upcomingExams: upcomingExams,
    );
  }

  static GlanceWeekGrid _buildWeekGrid({
    required int todaySerial,
    required int startSerial,
    required int totalWeeks,
    required List<PeriodTime> activePeriods,
    required List<(IcsEntry, bool)> taggedEntries,
    int? overrideTeachingWeek,
  }) {
    final diffToday = todaySerial - startSerial;
    final todayInTerm = diffToday >= 0 && diffToday < totalWeeks * 7;
    final resolvedWeek = overrideTeachingWeek != null
        ? overrideTeachingWeek.clamp(1, totalWeeks)
        : (todayInTerm ? (diffToday ~/ 7 + 1) : 0);

    var maxPeriod = activePeriods.isEmpty
        ? 12
        : activePeriods
            .map((p) => p.period)
            .reduce((a, b) => a > b ? a : b);

    if (resolvedWeek <= 0) {
      final weekStartSerial =
          todaySerial - (_isoWeekdayFromSerial(todaySerial) - 1);
      return GlanceWeekGrid.empty(
        teachingWeek: 0,
        weekStartDate: _isoDateFromSerial(weekStartSerial),
        maxPeriod: maxPeriod,
      );
    }

    final weekStartSerial = startSerial + (resolvedWeek - 1) * 7;
    final slots = <GlanceWeekSlot>[];
    for (final (entry, isCustom) in taggedEntries) {
      if (entry.day < 1 || entry.day > 7) continue;
      if (!entry.weeks.contains(resolvedWeek)) continue;
      if (entry.endPeriod > maxPeriod) maxPeriod = entry.endPeriod;
      final name = entry.name.trim();
      slots.add(
        GlanceWeekSlot(
          id: _slotId(resolvedWeek, entry, isCustom),
          name: name,
          location: entry.location.trim(),
          day: entry.day,
          startPeriod: entry.startPeriod,
          endPeriod: entry.endPeriod,
          colorIndex: courseColorIndex(name),
          isCustom: isCustom,
        ),
      );
    }
    slots.sort(_compareSlots);

    return GlanceWeekGrid(
      teachingWeek: resolvedWeek,
      weekStartDate: _isoDateFromSerial(weekStartSerial),
      maxPeriod: maxPeriod,
      slots: slots,
    );
  }

  static List<GlanceExamItem> _buildUpcomingExams({
    required List<ExamEntry> exams,
    required int nowEpochSec,
    required int todaySerial,
    required int utcOffsetSeconds,
  }) {
    final out = <GlanceExamItem>[];
    for (final exam in exams) {
      final parsedDate = ExamDates.of(exam);
      if (parsedDate == null) continue;
      final (year, month, day) = parsedDate;
      final examSerial = CivilDate.daysFromCivil(year, month, day);
      if (examSerial < todaySerial) continue;

      final dateIso = _formatIsoDate(year, month, day);
      final timeRange = ExamDates.parseTimeRange(exam);
      int? startEpoch;
      int? endEpoch;
      if (timeRange != null) {
        startEpoch = CivilDate.epochSecondsAt(
          year,
          month,
          day,
          timeRange.$1,
          timeRange.$2,
          utcOffsetSeconds: utcOffsetSeconds,
        );
        endEpoch = CivilDate.epochSecondsAt(
          year,
          month,
          day,
          timeRange.$3,
          timeRange.$4,
          utcOffsetSeconds: utcOffsetSeconds,
        );
        if (endEpoch <= nowEpochSec) continue;
      }

      final timeText = exam.time.trim().isNotEmpty
          ? exam.time.trim()
          : (timeRange != null
              ? '$dateIso ${_pad2(timeRange.$1)}:${_pad2(timeRange.$2)}-${_pad2(timeRange.$3)}:${_pad2(timeRange.$4)}'
              : dateIso);
      final location = _composeExamLocation(exam.campus, exam.location);
      final seat = exam.seat.trim();

      final id = IcsExport.fnv1a64Hex(
        [
          exam.termId.trim(),
          exam.name.trim(),
          exam.examName.trim(),
          dateIso,
          startEpoch?.toString() ?? '',
          location,
          seat,
        ].join('|'),
      );

      out.add(
        GlanceExamItem(
          id: id,
          name: exam.name.trim(),
          examName: exam.examName.trim(),
          date: dateIso,
          startEpochSec: startEpoch,
          endEpochSec: endEpoch,
          timeText: timeText,
          location: location,
          seat: seat,
        ),
      );
    }

    out.sort(_compareExams);
    return out;
  }

  static String _classId(String dateIso, IcsEntry entry, bool isCustom) =>
      IcsExport.fnv1a64Hex(
        [
          dateIso,
          entry.name.trim(),
          entry.teacher.trim(),
          entry.location.trim(),
          entry.day.toString(),
          entry.startPeriod.toString(),
          entry.endPeriod.toString(),
          isCustom ? '1' : '0',
        ].join('|'),
      );

  static String _slotId(int teachingWeek, IcsEntry entry, bool isCustom) =>
      IcsExport.fnv1a64Hex(
        [
          'grid',
          teachingWeek.toString(),
          entry.day.toString(),
          entry.startPeriod.toString(),
          entry.endPeriod.toString(),
          entry.name.trim(),
          entry.location.trim(),
          isCustom ? '1' : '0',
        ].join('|'),
      );

  static int _compareClasses(GlanceClassItem a, GlanceClassItem b) {
    final c1 = a.startEpochSec.compareTo(b.startEpochSec);
    if (c1 != 0) return c1;
    final c2 = a.endEpochSec.compareTo(b.endEpochSec);
    if (c2 != 0) return c2;
    final c3 = a.startPeriod.compareTo(b.startPeriod);
    if (c3 != 0) return c3;
    final c4 = a.name.compareTo(b.name);
    if (c4 != 0) return c4;
    return a.id.compareTo(b.id);
  }

  static int _compareSlots(GlanceWeekSlot a, GlanceWeekSlot b) {
    final c1 = a.day.compareTo(b.day);
    if (c1 != 0) return c1;
    final c2 = a.startPeriod.compareTo(b.startPeriod);
    if (c2 != 0) return c2;
    final c3 = a.endPeriod.compareTo(b.endPeriod);
    if (c3 != 0) return c3;
    final c4 = a.name.compareTo(b.name);
    if (c4 != 0) return c4;
    return a.id.compareTo(b.id);
  }

  static int _compareExams(GlanceExamItem a, GlanceExamItem b) {
    final c1 = a.date.compareTo(b.date);
    if (c1 != 0) return c1;
    final aStart = a.startEpochSec;
    final bStart = b.startEpochSec;
    if (aStart != null && bStart != null) {
      final c2 = aStart.compareTo(bStart);
      if (c2 != 0) return c2;
    } else if (aStart != null) {
      return -1;
    } else if (bStart != null) {
      return 1;
    }
    final aEnd = a.endEpochSec;
    final bEnd = b.endEpochSec;
    if (aEnd != null && bEnd != null) {
      final c3 = aEnd.compareTo(bEnd);
      if (c3 != 0) return c3;
    }
    final c4 = a.name.compareTo(b.name);
    if (c4 != 0) return c4;
    return a.id.compareTo(b.id);
  }
}

/// 同步至 Cloudflare Worker `PUT /v1/calendar/snapshot` 的纯 Dart 脱敏载荷模型（Schema v1）。
class CalendarSyncPayload {
  CalendarSyncPayload({
    this.schemaVersion = currentSchemaVersion,
    this.calendarName = 'CourseLens 课表',
    this.termId = '',
    required this.semesterStart,
    this.totalWeeks = 20,
    this.defaultAlarmsEnabled = true,
    this.defaultAlarmMinutes = 15,
    required List<PeriodTime> periodTimes,
    required List<IcsEntry> entries,
    List<ExamEntry> exams = const <ExamEntry>[],
    List<ScheduleDateOverride> dateOverrides = const <ScheduleDateOverride>[],
  })  : periodTimes = List.unmodifiable(periodTimes),
        entries = List.unmodifiable(entries),
        exams = List.unmodifiable(exams),
        dateOverrides = List.unmodifiable(dateOverrides);

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String calendarName;
  final String termId;
  final SemesterStart semesterStart;
  final int totalWeeks;
  final bool defaultAlarmsEnabled;
  final int defaultAlarmMinutes;
  final List<PeriodTime> periodTimes;
  final List<IcsEntry> entries;
  final List<ExamEntry> exams;
  final List<ScheduleDateOverride> dateOverrides;

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': schemaVersion,
        'calendarName': calendarName,
        'termId': termId,
        'semesterStart': semesterStart.toString(),
        'totalWeeks': totalWeeks,
        'defaultAlarmsEnabled': defaultAlarmsEnabled,
        'defaultAlarmMinutes': defaultAlarmMinutes,
        'periodTimes':
            periodTimes.map((p) => p.toJson()).toList(growable: false),
        'entries': entries.map((e) => e.toJson()).toList(growable: false),
        'exams': exams.map(_sanitizedExamToJson).toList(growable: false),
        if (dateOverrides.isNotEmpty)
          'dateOverrides':
              dateOverrides.map((o) => o.toJson()).toList(growable: false),
      };

  String toJsonString() => jsonEncode(toJson());

  factory CalendarSyncPayload.fromJson(Map<String, dynamic> json) {
    final rawStart = json['semesterStart'];
    SemesterStart semesterStart;
    if (rawStart is String) {
      final parsed = ExamDates.parse(rawStart);
      semesterStart = parsed == null
          ? SemesterStart(2025, 9, 1)
          : SemesterStart(parsed.$1, parsed.$2, parsed.$3);
    } else if (rawStart is Map) {
      semesterStart = SemesterStart.fromJson(
        Map<String, dynamic>.from(rawStart),
      );
    } else {
      semesterStart = SemesterStart(2025, 9, 1);
    }

    final rawPeriods = json['periodTimes'];
    final periods = <PeriodTime>[];
    if (rawPeriods is List) {
      for (final item in rawPeriods) {
        if (item is Map) {
          periods.add(PeriodTime.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final rawEntries = json['entries'];
    final entries = <IcsEntry>[];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        if (item is Map) {
          entries.add(IcsEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final rawExams = json['exams'];
    final exams = <ExamEntry>[];
    if (rawExams is List) {
      for (final item in rawExams) {
        if (item is Map) {
          exams.add(ExamEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final rawOverrides = json['dateOverrides'];
    final dateOverrides = <ScheduleDateOverride>[];
    if (rawOverrides is List) {
      for (final item in rawOverrides) {
        if (item is Map) {
          final parsed = ScheduleDateOverride.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed.date.isNotEmpty) {
            dateOverrides.add(parsed);
          }
        }
      }
    }

    return CalendarSyncPayload(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      calendarName: json['calendarName'] as String? ?? 'CourseLens 课表',
      termId: json['termId'] as String? ?? '',
      semesterStart: semesterStart,
      totalWeeks: (json['totalWeeks'] as num?)?.toInt() ?? 20,
      defaultAlarmsEnabled: json['defaultAlarmsEnabled'] is bool
          ? json['defaultAlarmsEnabled'] as bool
          : true,
      defaultAlarmMinutes:
          (json['defaultAlarmMinutes'] as num?)?.toInt() ?? 15,
      periodTimes: periods,
      entries: entries,
      exams: exams,
      dateOverrides: dateOverrides,
    );
  }

  static Map<String, Object?> _sanitizedExamToJson(ExamEntry exam) =>
      <String, Object?>{
        'name': exam.name.trim(),
        'examName': exam.examName.trim(),
        'termId': exam.termId.trim(),
        'time': exam.time.trim(),
        'examDate': exam.examDate.trim(),
        'startTime': exam.startTime.trim(),
        'endTime': exam.endTime.trim(),
        'location': _composeExamLocation(exam.campus, exam.location),
        'seat': exam.seat.trim(),
      };
}

String _composeExamLocation(String campus, String location) {
  final c = campus.trim();
  final l = location.trim();
  if (c.isEmpty) return l;
  if (l.isEmpty) return c;
  if (l.contains(c)) return l;
  return '$c $l';
}

int _floorDiv(int a, int b) => a >= 0 ? a ~/ b : -((-a + b - 1) ~/ b);

int _localDaySerial(int epochSec, int utcOffsetSeconds) =>
    _floorDiv(epochSec + utcOffsetSeconds, 86400);

/// 1970-01-01 为星期四（ISO weekday = 4）。
int _isoWeekdayFromSerial(int daySerial) => ((daySerial + 3) % 7 + 7) % 7 + 1;

String _isoDateFromSerial(int daySerial) {
  final (year, month, day) = CivilDate.civilFromDays(daySerial);
  return _formatIsoDate(year, month, day);
}

String _formatIsoDate(int year, int month, int day) =>
    '${year.toString().padLeft(4, '0')}-${_pad2(month)}-${_pad2(day)}';

String _pad2(int value) => value.toString().padLeft(2, '0');

int _ceilMinutes(int seconds) => seconds <= 0 ? 0 : (seconds + 59) ~/ 60;

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
