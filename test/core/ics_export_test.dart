import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:flutter_test/flutter_test.dart';

String _unfoldIcs(String ics) => ics.replaceAll('\r\n ', '');

void _expectValidRfc5545Folding(String ics) {
  expect(ics.endsWith('\r\n'), isTrue);
  for (final rawLine in ics.split('\r\n')) {
    if (rawLine.isEmpty) continue;
    final octets = utf8.encode(rawLine);
    expect(octets.length, lessThanOrEqualTo(75), reason: 'Line too long: $rawLine');
    expect(() => utf8.decode(octets), returnsNormally);
  }
}

void main() {
  group('ExamDates.parseTimeRange', () {
    ExamEntry makeExam({
      String examDate = '',
      String startTime = '',
      String endTime = '',
      String time = '',
    }) =>
        ExamEntry(
          name: '高等数学',
          time: time,
          location: '1教301',
          examDate: examDate,
          startTime: startTime,
          endTime: endTime,
        );

    test('prefers structured startTime and endTime over time text', () {
      final exam = makeExam(
        examDate: '2026-12-20',
        startTime: '09:00',
        endTime: '11:00',
        time: '2026-12-20 14:30-16:30',
      );
      expect(ExamDates.parseTimeRange(exam), equals((9, 0, 11, 0)));
    });

    test('falls back to common range separators inside exam.time', () {
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-08-29(16:10-18:00)')),
        equals((16, 10, 18, 0)),
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026/01/05 9:00~11:00')),
        equals((9, 0, 11, 0)),
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20 14:30–16:30')),
        equals((14, 30, 16, 30)),
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026年06月20日 08：30 至 10：30')),
        equals((8, 30, 10, 30)),
      );
      expect(
        ExamDates.parseTimeRange(
          makeExam(
            startTime: '08:00',
            endTime: '',
            time: '2026-06-20 08:00:00-10:00:00',
          ),
        ),
        equals((8, 0, 10, 0)),
      );
    });

    test('rejects invalid clocks, reversed ranges and date-only strings', () {
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '时间待定')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20 25:00-26:00')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20 09:60-11:00')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20 11:00-09:00')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(makeExam(time: '2026-06-20 09:00-09:00')),
        isNull,
      );
      expect(
        ExamDates.parseTimeRange(
          makeExam(startTime: '14:00', endTime: '14:00', time: '2026-06-20'),
        ),
        isNull,
      );
    });
  });

  group('IcsExport v2 (classes, exams, VALARM & backward compatibility)', () {
    final semesterStart = SemesterStart(2026, 9, 7);
    final sampleClass = IcsEntry(
      name: '编译原理',
      teacher: '陈教授',
      location: '博学楼A201',
      day: 3,
      startPeriod: 3,
      endPeriod: 4,
      weeks: const [1, 2],
      weeksText: '1-2周',
    );
    const timedExam = ExamEntry(
      name: '电工电子学C',
      examName: '期末公共课考试',
      termId: '2026-2027-1',
      time: '2026-12-20(09:00-11:00)',
      examDate: '2026-12-20',
      startTime: '09:00',
      endTime: '11:00',
      campus: '四方校区',
      location: '科技楼B座 301',
      seat: '18',
      examMethod: '笔试',
      teacher: '教师甲',
    );
    const allDayExam = ExamEntry(
      name: '形势与政策',
      examName: '考试',
      termId: '2026-2027-1',
      time: '2026-12-31 时间待定',
      examDate: '2026-12-31',
      campus: '四方校区',
      location: '四方校区 2教205',
      seat: '09',
    );
    const leapYearAllDayExam = ExamEntry(
      name: '数据结构',
      termId: '2027-2028-2',
      time: '2028-02-28',
      location: '信息楼101',
    );
    const undatedExam = ExamEntry(
      name: '未排期课程',
      time: '时间待定',
      location: '待定',
    );

    test('legacy generate() keeps default alarms off and emits deterministic output', () {
      final ics = IcsExport.generate(
        entries: [sampleClass],
        semesterStart: semesterStart,
        nowEpochSeconds: 1795600000,
      );
      final unfolded = _unfoldIcs(ics);

      expect(unfolded, contains('BEGIN:VCALENDAR'));
      expect(unfolded, contains('END:VCALENDAR'));
      expect(unfolded, contains('DTSTART;TZID=Asia/Shanghai:20260909T100000'));
      expect(unfolded, contains('DTEND;TZID=Asia/Shanghai:20260909T114000'));
      expect(unfolded, contains('SUMMARY:编译原理'));
      expect(unfolded, isNot(contains('BEGIN:VALARM')));
      expect(unfolded, isNot(contains('courselens-exam-')));
      _expectValidRfc5545Folding(ics);
    });

    test('emits timed and all-day exam VEVENTs with deterministic FNV-1a UIDs', () {
      final ics1 = IcsExport.generate(
        entries: const <IcsEntry>[],
        exams: const [timedExam, allDayExam, leapYearAllDayExam, undatedExam],
        semesterStart: semesterStart,
        includeClasses: false,
        includeExams: true,
        includeAlarms: false,
        nowEpochSeconds: 1795600000,
      );
      final ics2 = IcsExport.generate(
        entries: const <IcsEntry>[],
        exams: const [timedExam, allDayExam, leapYearAllDayExam, undatedExam],
        semesterStart: semesterStart,
        includeClasses: false,
        includeExams: true,
        includeAlarms: false,
        nowEpochSeconds: 1795600000,
      );
      expect(ics1, equals(ics2));
      _expectValidRfc5545Folding(ics1);

      final unfolded = _unfoldIcs(ics1);
      // 3 valid dated exams; undatedExam skipped.
      expect('BEGIN:VEVENT'.allMatches(unfolded).length, equals(3));

      // Timed exam checks
      final expectedTimedUid = IcsExport.examUid(
        timedExam,
        '20261220',
        startClock: '09:00',
        endClock: '11:00',
      );
      expect(
        RegExp(r'^courselens-exam-[0-9a-f]{16}@courselens$')
            .hasMatch(expectedTimedUid),
        isTrue,
      );
      expect(unfolded, contains('UID:$expectedTimedUid'));
      expect(unfolded, contains('DTSTART;TZID=Asia/Shanghai:20261220T090000'));
      expect(unfolded, contains('DTEND;TZID=Asia/Shanghai:20261220T110000'));
      expect(unfolded, contains('SUMMARY:【考试】电工电子学C · 期末公共课考试'));
      expect(unfolded, contains('LOCATION:四方校区 科技楼B座 301 座位 18'));
      expect(unfolded, contains('座位号: 18'));
      expect(unfolded, contains('考试批次: 期末公共课考试'));
      expect(unfolded, contains('考试时间: 2026-12-20(09:00-11:00)'));

      // All-day exam checks: generic examName "考试" omitted; campus not duplicated; year rolls over cleanly.
      expect(unfolded, contains('DTSTART;VALUE=DATE:20261231'));
      expect(unfolded, contains('DTEND;VALUE=DATE:20270101'));
      expect(unfolded, contains('SUMMARY:【考试】形势与政策\r\n'));
      expect(unfolded, contains('LOCATION:四方校区 2教205 座位 09'));
      expect(unfolded, isNot(contains('四方校区 四方校区')));

      // Leap year nextDay rollover: 2028-02-28 -> 2028-02-29.
      expect(unfolded, contains('DTSTART;VALUE=DATE:20280228'));
      expect(unfolded, contains('DTEND;VALUE=DATE:20280229'));
    });

    test('generateBundle emits class and exam VALARM blocks and honors include flags', () {
      final bundle = IcsExport.generateBundle(
        entries: [sampleClass],
        exams: const [timedExam],
        semesterStart: semesterStart,
        nowEpochSeconds: 1795600000,
        classAlarmLeadMinutes: 15,
        examAlarmLeadMinutes: const [1440, 60, 60, 0, -5],
        refreshIntervalHours: 6,
      );
      _expectValidRfc5545Folding(bundle);
      final unfolded = _unfoldIcs(bundle);

      expect(unfolded, contains('REFRESH-INTERVAL;VALUE=DURATION:PT6H'));
      // 2 class events + 1 exam event = 3 VEVENTs
      expect('BEGIN:VEVENT'.allMatches(unfolded).length, equals(3));
      // 2 class alarms (-PT15M) + 2 unique positive exam alarms (-P1D, -PT1H) = 4 VALARMs
      expect('BEGIN:VALARM'.allMatches(unfolded).length, equals(4));
      expect('TRIGGER:-PT15M'.allMatches(unfolded).length, equals(2));
      expect('TRIGGER:-P1D'.allMatches(unfolded).length, equals(1));
      expect('TRIGGER:-PT1H'.allMatches(unfolded).length, equals(1));
      expect(unfolded, contains('ACTION:DISPLAY'));

      // includeExams: false excludes exam VEVENT
      final classesOnly = IcsExport.generateBundle(
        entries: [sampleClass],
        exams: const [timedExam],
        semesterStart: semesterStart,
        includeExams: false,
      );
      expect('BEGIN:VEVENT'.allMatches(classesOnly).length, equals(2));
      expect(classesOnly, isNot(contains('【考试】')));

      // includeClasses: false excludes class VEVENTs
      final examsOnly = IcsExport.generateBundle(
        entries: [sampleClass],
        exams: const [timedExam],
        semesterStart: semesterStart,
        includeClasses: false,
      );
      expect('BEGIN:VEVENT'.allMatches(examsOnly).length, equals(1));
      expect(examsOnly, contains('【考试】电工电子学C'));
    });

    test('formatAlarmTrigger formats days, hours and minutes per RFC 5545', () {
      expect(IcsExport.formatAlarmTrigger(15), equals('-PT15M'));
      expect(IcsExport.formatAlarmTrigger(60), equals('-PT1H'));
      expect(IcsExport.formatAlarmTrigger(120), equals('-PT2H'));
      expect(IcsExport.formatAlarmTrigger(1440), equals('-P1D'));
      expect(IcsExport.formatAlarmTrigger(2880), equals('-P2D'));
      expect(IcsExport.formatAlarmTrigger(90), equals('-PT90M'));
      expect(IcsExport.formatAlarmTrigger(0), equals('-PT0M'));
    });

    test('PeriodTime and IcsEntry JSON serialization round-trips cleanly', () {
      const p = PeriodTime(3, '10:00', '10:45');
      expect(PeriodTime.fromJson(p.toJson()), equals(p));

      final roundTripped = IcsEntry.fromJson(sampleClass.toJson());
      expect(roundTripped.name, equals(sampleClass.name));
      expect(roundTripped.teacher, equals(sampleClass.teacher));
      expect(roundTripped.location, equals(sampleClass.location));
      expect(roundTripped.day, equals(sampleClass.day));
      expect(roundTripped.startPeriod, equals(sampleClass.startPeriod));
      expect(roundTripped.endPeriod, equals(sampleClass.endPeriod));
      expect(roundTripped.weeks, equals(sampleClass.weeks));
      expect(roundTripped.weeksText, equals(sampleClass.weeksText));
    });
  });
}
