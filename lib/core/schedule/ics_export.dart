import 'dart:convert';

import '../model/schedule.dart';
import '../model/study.dart';
import '../model/term.dart';
import '../parse/civil_date.dart';
import 'clock_text.dart';
import 'exam_dates.dart';
import 'schedule_overrides.dart';

export '../model/term.dart' show SemesterStart;

/// 一节课的起止时间（`HH:mm`）。
class PeriodTime {
  const PeriodTime(this.period, this.start, this.end);

  final int period;
  final String start;
  final String end;

  Map<String, Object?> toJson() => <String, Object?>{
        'period': period,
        'start': start,
        'end': end,
      };

  factory PeriodTime.fromJson(Map<String, dynamic> json) => PeriodTime(
        (json['period'] as num?)?.toInt() ?? 1,
        json['start'] as String? ?? '',
        json['end'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PeriodTime &&
          period == other.period &&
          start == other.start &&
          end == other.end;

  @override
  int get hashCode => Object.hash(period, start, end);

  @override
  String toString() => 'PeriodTime($period, $start-$end)';
}

/// iCalendar 导出、冲突检测、周视图泳道与课前提醒共用的标准排课输入行。
class IcsEntry {
  IcsEntry({
    required this.name,
    required this.teacher,
    required this.location,
    required this.day,
    required this.startPeriod,
    required this.endPeriod,
    required List<int> weeks,
    this.weeksText = '',
  }) : weeks = List.unmodifiable(weeks);

  final String name;
  final String teacher;
  final String location;
  final int day;
  final int startPeriod;
  final int endPeriod;
  final List<int> weeks;
  final String weeksText;

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'teacher': teacher,
        'location': location,
        'day': day,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'weeks': weeks,
        'weeksText': weeksText,
      };

  factory IcsEntry.fromJson(Map<String, dynamic> json) {
    final rawWeeks = json['weeks'];
    final parsedWeeks = <int>[];
    if (rawWeeks is List) {
      for (final item in rawWeeks) {
        final w = (item as num?)?.toInt();
        if (w != null) parsedWeeks.add(w);
      }
    }
    return IcsEntry(
      name: json['name'] as String? ?? '',
      teacher: json['teacher'] as String? ?? '',
      location: json['location'] as String? ?? '',
      day: (json['day'] as num?)?.toInt() ?? 1,
      startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
      endPeriod: (json['endPeriod'] as num?)?.toInt() ?? 1,
      weeks: parsedWeeks,
      weeksText: json['weeksText'] as String? ?? '',
    );
  }
}

extension ScheduleEntryIcsX on ScheduleEntry {
  IcsEntry toIcsEntry() => IcsEntry(
        name: name,
        teacher: teacher,
        location: location,
        day: day,
        startPeriod: period.start,
        endPeriod: period.end,
        weeks: weeks.weeks.toList(growable: false),
        weeksText: weeks.text,
      );
}

/// 课表与考试 -> iCalendar (`.ics`) 纯函数生成器。
class IcsExport {
  const IcsExport._();

  static const int _daysPerWeek = 7;
  static const int _maxLineOctets = 75;
  static const String _timeZoneId = 'Asia/Shanghai';

  static final BigInt _fnvOffsetBasis =
      BigInt.parse('cbf29ce484222325', radix: 16);
  static final BigInt _fnvPrime = BigInt.parse('100000001b3', radix: 16);
  static final BigInt _mask64 = (BigInt.one << 64) - BigInt.one;

  static const List<(String, String)> _defaultShifts = [
    ('08:00', '08:45'),
    ('08:55', '09:40'),
    ('10:00', '10:45'),
    ('10:55', '11:40'),
    ('14:00', '14:45'),
    ('14:55', '15:40'),
    ('16:00', '16:45'),
    ('16:55', '17:40'),
    ('19:00', '19:45'),
    ('19:55', '20:40'),
    ('20:50', '21:35'),
    ('21:45', '22:30'),
  ];

  /// 默认 12 节作息表。
  static final List<PeriodTime> defaultPeriodTimes = List.unmodifiable([
    for (var i = 0; i < _defaultShifts.length; i++)
      PeriodTime(i + 1, _defaultShifts[i].$1, _defaultShifts[i].$2),
  ]);

  /// 生成完整 `.ics` 日历文本（保持与历史调用方 100% 兼容：`includeAlarms` 默认为 `false`）。
  static String generate({
    required List<IcsEntry> entries,
    required SemesterStart semesterStart,
    int totalWeeks = 20,
    List<PeriodTime>? periodTimes,
    String calendarName = 'CourseLens 课表',
    int nowEpochSeconds = 0,
    List<ExamEntry> exams = const <ExamEntry>[],
    bool includeClasses = true,
    bool includeExams = true,
    bool includeAlarms = false,
    int classAlarmLeadMinutes = 15,
    List<int> examAlarmLeadMinutes = const <int>[1440, 60],
    int? refreshIntervalHours,
    List<ScheduleDateOverride> dateOverrides = const <ScheduleDateOverride>[],
  }) {
    final activePeriods = periodTimes ?? defaultPeriodTimes;
    final schedule = <int, PeriodTime>{
      for (final p in activePeriods) p.period: p,
    };
    final firstMondayDays = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final resolver = ScheduleOverrideResolver(
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      overrides: dateOverrides,
    );
    final stamp = CivilDate.compactUtcStamp(nowEpochSeconds);
    final normalizedExamLeads = _normalizeAlarmLeads(examAlarmLeadMinutes);

    final document = StringBuffer();
    _appendCalendarPreamble(
      document,
      calendarName,
      refreshIntervalHours: refreshIntervalHours,
    );
    if (includeClasses) {
      for (final entry in entries) {
        _appendEntry(
          document,
          entry,
          schedule,
          firstMondayDays,
          totalWeeks,
          stamp,
          resolver: resolver,
          includeAlarms: includeAlarms,
          classAlarmLeadMinutes: classAlarmLeadMinutes,
        );
      }
    }
    if (includeExams) {
      for (final exam in exams) {
        _appendExamEvent(
          document,
          exam,
          stamp,
          includeAlarms: includeAlarms,
          examAlarmLeadMinutes: normalizedExamLeads,
        );
      }
    }
    _appendLine(document, 'END:VCALENDAR');
    return document.toString();
  }

  /// 生成包含课程、考试与默认提醒 (`VALARM`) 的综合 `.ics` 日历包。
  static String generateBundle({
    List<IcsEntry> entries = const <IcsEntry>[],
    List<ExamEntry> exams = const <ExamEntry>[],
    required SemesterStart semesterStart,
    int totalWeeks = 20,
    List<PeriodTime>? periodTimes,
    String calendarName = 'CourseLens 课表',
    int nowEpochSeconds = 0,
    bool includeClasses = true,
    bool includeExams = true,
    bool includeAlarms = true,
    int classAlarmLeadMinutes = 15,
    List<int> examAlarmLeadMinutes = const <int>[1440, 60],
    int? refreshIntervalHours,
    List<ScheduleDateOverride> dateOverrides = const <ScheduleDateOverride>[],
  }) =>
      generate(
        entries: entries,
        exams: exams,
        semesterStart: semesterStart,
        totalWeeks: totalWeeks,
        periodTimes: periodTimes,
        calendarName: calendarName,
        nowEpochSeconds: nowEpochSeconds,
        includeClasses: includeClasses,
        includeExams: includeExams,
        includeAlarms: includeAlarms,
        classAlarmLeadMinutes: classAlarmLeadMinutes,
        examAlarmLeadMinutes: examAlarmLeadMinutes,
        refreshIntervalHours: refreshIntervalHours,
        dateOverrides: dateOverrides,
      );

  static void _appendCalendarPreamble(
    StringBuffer target,
    String calendarName, {
    int? refreshIntervalHours,
  }) {
    _appendLine(target, 'BEGIN:VCALENDAR');
    _appendLine(target, 'VERSION:2.0');
    _appendLine(target, 'PRODID:-//CourseLens//CN');
    _appendLine(target, 'CALSCALE:GREGORIAN');
    _appendLine(target, 'METHOD:PUBLISH');
    _appendLine(target, 'X-WR-CALNAME:${escapeIcalText(calendarName)}');
    _appendLine(target, 'X-WR-TIMEZONE:$_timeZoneId');
    if (refreshIntervalHours != null && refreshIntervalHours > 0) {
      _appendLine(
        target,
        'REFRESH-INTERVAL;VALUE=DURATION:PT${refreshIntervalHours}H',
      );
    }
    _appendLine(target, 'BEGIN:VTIMEZONE');
    _appendLine(target, 'TZID:$_timeZoneId');
    _appendLine(target, 'BEGIN:STANDARD');
    _appendLine(target, 'DTSTART:19700101T000000');
    _appendLine(target, 'TZOFFSETFROM:+0800');
    _appendLine(target, 'TZOFFSETTO:+0800');
    _appendLine(target, 'END:STANDARD');
    _appendLine(target, 'END:VTIMEZONE');
  }

  static void _appendEntry(
    StringBuffer target,
    IcsEntry entry,
    Map<int, PeriodTime> schedule,
    int firstMondayDays,
    int totalWeeks,
    String stamp, {
    required ScheduleOverrideResolver resolver,
    required bool includeAlarms,
    required int classAlarmLeadMinutes,
  }) {
    if (entry.day < 1 || entry.day > 7) return;
    final opening = schedule[entry.startPeriod];
    final closing = schedule[entry.endPeriod];
    if (opening == null || closing == null) return;
    if (!isClockText(opening.start) || !isClockText(closing.end)) return;

    final weeks = entry.weeks
        .where((w) => w >= 1 && w <= totalWeeks)
        .toSet()
        .toList()
      ..sort();
    if (weeks.isEmpty) return;

    for (final weekNumber in weeks) {
      final nominalSerial =
          firstMondayDays + (weekNumber - 1) * _daysPerWeek + (entry.day - 1);
      if (resolver.isNominalDateOverridden(nominalSerial)) {
        continue;
      }
      _appendEvent(
        target,
        entry,
        weekNumber,
        opening.start,
        closing.end,
        firstMondayDays,
        stamp,
        includeAlarms: includeAlarms,
        classAlarmLeadMinutes: classAlarmLeadMinutes,
      );
    }

    for (final makeup in resolver.activeMakeupDays()) {
      final srcWeek = makeup.effectiveTeachingWeek;
      final srcDay = makeup.effectiveWeekday;
      if (srcWeek == null || srcDay != entry.day) continue;
      if (!weeks.contains(srcWeek)) continue;
      final (y, m, d) = CivilDate.civilFromDays(makeup.daySerial);
      _appendEvent(
        target,
        entry,
        srcWeek,
        opening.start,
        closing.end,
        firstMondayDays,
        stamp,
        overrideCompactDate: CivilDate.compactDate(y, m, d),
        makeupNote: makeup.overrideLabel,
        includeAlarms: includeAlarms,
        classAlarmLeadMinutes: classAlarmLeadMinutes,
      );
    }
  }

  static void _appendEvent(
    StringBuffer target,
    IcsEntry entry,
    int weekNumber,
    String startClock,
    String endClock,
    int firstMondayDays,
    String stamp, {
    String? overrideCompactDate,
    String makeupNote = '',
    required bool includeAlarms,
    required int classAlarmLeadMinutes,
  }) {
    final date = overrideCompactDate ??
        _eventDate(weekNumber, entry.day, firstMondayDays);
    final summaryText =
        makeupNote.isNotEmpty ? '${entry.name}（调休）' : entry.name;
    _appendLine(target, 'BEGIN:VEVENT');
    _appendLine(target, 'UID:${eventUid(entry, date)}');
    _appendLine(target, 'DTSTAMP:$stamp');
    _appendLine(
      target,
      'DTSTART;TZID=$_timeZoneId:${date}T${_toIcalClock(startClock)}',
    );
    _appendLine(
      target,
      'DTEND;TZID=$_timeZoneId:${date}T${_toIcalClock(endClock)}',
    );
    _appendLine(target, 'SUMMARY:${escapeIcalText(summaryText)}');
    if (entry.location.trim().isNotEmpty) {
      _appendLine(target, 'LOCATION:${escapeIcalText(entry.location)}');
    }
    final descBase = _describeEvent(entry, weekNumber);
    final fullDesc =
        makeupNote.isNotEmpty ? '调休安排: $makeupNote\n$descBase' : descBase;
    _appendLine(
      target,
      'DESCRIPTION:${escapeIcalText(fullDesc)}',
    );
    if (includeAlarms && classAlarmLeadMinutes > 0) {
      final loc = entry.location.trim();
      final alarmDesc = loc.isEmpty
          ? '$summaryText 即将上课'
          : '$summaryText 即将上课 · $loc';
      _appendValarm(target, classAlarmLeadMinutes, alarmDesc);
    }
    _appendLine(target, 'END:VEVENT');
  }

  static void _appendExamEvent(
    StringBuffer target,
    ExamEntry exam,
    String stamp, {
    required bool includeAlarms,
    required List<int> examAlarmLeadMinutes,
  }) {
    final parsedDate = ExamDates.of(exam);
    if (parsedDate == null) return;
    final (year, month, day) = parsedDate;
    final compactDate = CivilDate.compactDate(year, month, day);
    final timeRange = ExamDates.parseTimeRange(exam);

    final startClock = timeRange == null
        ? ''
        : '${_pad2(timeRange.$1)}:${_pad2(timeRange.$2)}';
    final endClock = timeRange == null
        ? ''
        : '${_pad2(timeRange.$3)}:${_pad2(timeRange.$4)}';

    _appendLine(target, 'BEGIN:VEVENT');
    _appendLine(
      target,
      'UID:${examUid(exam, compactDate, startClock: startClock, endClock: endClock)}',
    );
    _appendLine(target, 'DTSTAMP:$stamp');
    if (timeRange != null) {
      _appendLine(
        target,
        'DTSTART;TZID=$_timeZoneId:${compactDate}T${_toIcalClock(startClock)}',
      );
      _appendLine(
        target,
        'DTEND;TZID=$_timeZoneId:${compactDate}T${_toIcalClock(endClock)}',
      );
    } else {
      final (nextYear, nextMonth, nextDay) = CivilDate.civilFromDays(
        CivilDate.daysFromCivil(year, month, day) + 1,
      );
      final nextCompactDate = CivilDate.compactDate(
        nextYear,
        nextMonth,
        nextDay,
      );
      _appendLine(target, 'DTSTART;VALUE=DATE:$compactDate');
      _appendLine(target, 'DTEND;VALUE=DATE:$nextCompactDate');
    }

    final summary = _examSummary(exam);
    _appendLine(target, 'SUMMARY:${escapeIcalText(summary)}');

    final location = _examLocation(exam);
    if (location.isNotEmpty) {
      _appendLine(target, 'LOCATION:${escapeIcalText(location)}');
    }

    final description = _describeExam(exam);
    if (description.isNotEmpty) {
      _appendLine(target, 'DESCRIPTION:${escapeIcalText(description)}');
    }

    if (includeAlarms && examAlarmLeadMinutes.isNotEmpty) {
      final alarmDesc = location.isEmpty
          ? '$summary 即将开始'
          : '$summary · $location';
      for (final leadMinutes in examAlarmLeadMinutes) {
        _appendValarm(target, leadMinutes, alarmDesc);
      }
    }
    _appendLine(target, 'END:VEVENT');
  }

  static void _appendValarm(
    StringBuffer target,
    int leadMinutes,
    String description,
  ) {
    if (leadMinutes <= 0) return;
    _appendLine(target, 'BEGIN:VALARM');
    _appendLine(target, 'ACTION:DISPLAY');
    _appendLine(target, 'TRIGGER:${formatAlarmTrigger(leadMinutes)}');
    _appendLine(target, 'DESCRIPTION:${escapeIcalText(description)}');
    _appendLine(target, 'END:VALARM');
  }

  /// 将提前提醒分钟数格式化为 RFC 5545 负向 `TRIGGER` 时长（如 `-PT15M`、`-PT1H`、`-P1D`）。
  static String formatAlarmTrigger(int leadMinutes) {
    if (leadMinutes <= 0) return '-PT0M';
    if (leadMinutes % 1440 == 0) return '-P${leadMinutes ~/ 1440}D';
    if (leadMinutes % 60 == 0) return '-PT${leadMinutes ~/ 60}H';
    return '-PT${leadMinutes}M';
  }

  static List<int> _normalizeAlarmLeads(List<int> leads) {
    final seen = <int>{};
    final out = <int>[];
    for (final m in leads) {
      if (m > 0 && seen.add(m)) {
        out.add(m);
      }
    }
    return out;
  }

  static String _examSummary(ExamEntry exam) {
    final name = exam.name.trim();
    final examName = exam.examName.trim();
    final base = '【考试】$name';
    if (examName.isEmpty || examName == '考试' || examName == name) {
      return base;
    }
    return '$base · $examName';
  }

  static String _examLocation(ExamEntry exam) {
    final campus = exam.campus.trim();
    final loc = exam.location.trim();
    final seat = exam.seat.trim();
    final parts = <String>[];
    if (campus.isNotEmpty && !loc.contains(campus)) {
      parts.add(campus);
    }
    if (loc.isNotEmpty) {
      parts.add(loc);
    }
    if (seat.isNotEmpty && !loc.contains('座位') && !loc.contains('座号')) {
      parts.add(seat.contains('座') ? seat : '座位 $seat');
    }
    return parts.join(' ');
  }

  static String _describeExam(ExamEntry exam) {
    final lines = <String>[];
    final examName = exam.examName.trim();
    final timeText = exam.time.trim();
    final examDate = exam.examDate.trim();
    final campus = exam.campus.trim();
    final loc = exam.location.trim();
    final seat = exam.seat.trim();
    final method = exam.examMethod.trim();
    final teacher = exam.teacher.trim();

    if (examName.isNotEmpty) lines.add('考试批次: $examName');
    if (timeText.isNotEmpty) {
      lines.add('考试时间: $timeText');
    } else if (examDate.isNotEmpty) {
      lines.add('考试日期: $examDate');
    }
    if (campus.isNotEmpty && !loc.contains(campus)) {
      lines.add('校区: $campus');
    }
    if (loc.isNotEmpty) lines.add('考场: $loc');
    if (seat.isNotEmpty) lines.add('座位号: $seat');
    if (method.isNotEmpty) lines.add('考核方式: $method');
    if (teacher.isNotEmpty) lines.add('任课教师: $teacher');
    return lines.join('\n');
  }

  static String _eventDate(int weekNumber, int dayOfWeek, int firstMondayDays) {
    final offsetDays = (weekNumber - 1) * _daysPerWeek + (dayOfWeek - 1);
    final (year, month, day) =
        CivilDate.civilFromDays(firstMondayDays + offsetDays);
    return CivilDate.compactDate(year, month, day);
  }

  static String eventUid(IcsEntry entry, String date) =>
      'courselens-${fingerprint(entry)}-$date@courselens';

  /// 考试 VEVENT 的确定性 64 位 FNV-1a UID（`courselens-exam-<16hex>@courselens`）。
  static String examUid(
    ExamEntry exam,
    String compactDate, {
    String startClock = '',
    String endClock = '',
  }) {
    final material = [
      exam.termId.trim(),
      exam.name.trim(),
      exam.examName.trim(),
      compactDate,
      startClock,
      endClock,
    ].join('|');
    return 'courselens-exam-${fnv1a64Hex(material)}@courselens';
  }

  static String _describeEvent(IcsEntry entry, int weekNumber) {
    final out = StringBuffer();
    if (entry.teacher.trim().isNotEmpty) {
      out.write('任课教师: ${entry.teacher}\n');
    }
    out.write('第$weekNumber周');
    if (entry.weeksText.trim().isNotEmpty) {
      out.write('（${entry.weeksText}）');
    }
    return out.toString();
  }

  static String _toIcalClock(String clock) => '${clock.replaceAll(':', '')}00';

  static String _pad2(int value) => value.toString().padLeft(2, '0');

  /// 严格校验 `HH:mm`。
  static bool isClockText(String clock) =>
      ClockText.parseMinutes(clock) != null;

  /// RFC 5545 §3.3.11 文本转义。
  static String escapeIcalText(String raw) => raw
      .replaceAll(r'\', r'\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\n', r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');

  /// RFC 5545 §3.1 75 UTF-8 字节折行（不截断多字节字符）。
  static String foldLine(String line) {
    final totalBytes = utf8.encode(line);
    if (totalBytes.length <= _maxLineOctets) return '$line\r\n';

    final out = StringBuffer();
    var currentLine = StringBuffer();
    var currentOctets = 0;
    var firstLine = true;

    for (final rune in line.runes) {
      final ch = String.fromCharCode(rune);
      final chOctets = utf8.encode(ch).length;
      final limit = firstLine ? _maxLineOctets : (_maxLineOctets - 1);
      if (currentOctets + chOctets > limit && currentOctets > 0) {
        if (!firstLine) out.write(' ');
        out.write(currentLine.toString());
        out.write('\r\n');
        currentLine = StringBuffer();
        currentOctets = 0;
        firstLine = false;
      }
      currentLine.write(ch);
      currentOctets += chOctets;
    }
    if (currentOctets > 0) {
      if (!firstLine) out.write(' ');
      out.write(currentLine.toString());
      out.write('\r\n');
    }
    return out.toString();
  }

  static void _appendLine(StringBuffer target, String line) {
    target.write(foldLine(line));
  }

  /// 跨 VM / Wasm / JS 完全确定性的 64 位无符号 FNV-1a（16 位小写十六进制）。
  static String fnv1a64Hex(String material) {
    var hash = _fnvOffsetBasis;
    for (final byte in utf8.encode(material)) {
      hash = (hash ^ BigInt.from(byte & 0xFF)) & _mask64;
      hash = (hash * _fnvPrime) & _mask64;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  static String fingerprint(IcsEntry entry) {
    final material = [
      entry.name,
      entry.teacher,
      entry.location,
      entry.day.toString(),
      entry.startPeriod.toString(),
      entry.endPeriod.toString(),
      entry.weeksText,
    ].join('|');
    return fnv1a64Hex(material);
  }
}
