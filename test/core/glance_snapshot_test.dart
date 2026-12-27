import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final semesterStart = SemesterStart(2026, 9, 7); // Monday, Week 1
  // 2026-11-25 is Wednesday of Week 12 (79 days after 2026-09-07).
  final nowWedMorning = CivilDate.epochSecondsAt(2026, 11, 25, 9, 30);

  final regularEntries = <IcsEntry>[
    IcsEntry(
      name: '操作系统',
      teacher: '李教授',
      location: '信息楼B302',
      day: 3, // Wednesday
      startPeriod: 3,
      endPeriod: 4,
      weeks: List<int>.generate(16, (i) => i + 1),
      weeksText: '1-16周',
    ),
    IcsEntry(
      name: '计算机网络',
      teacher: '王老师',
      location: '实验楼405',
      day: 3, // Wednesday afternoon
      startPeriod: 5,
      endPeriod: 6,
      weeks: const [12, 14], // even weeks
      weeksText: '12,14周',
    ),
    IcsEntry(
      name: '人工智能导论',
      teacher: '赵教授',
      location: '主楼108',
      day: 4, // Thursday
      startPeriod: 1,
      endPeriod: 2,
      weeks: const [12, 13],
      weeksText: '12-13周',
    ),
  ];

  final customEntries = <IcsEntry>[
    IcsEntry(
      name: '算法竞赛讨论班',
      teacher: '自习',
      location: '图书馆研讨室3',
      day: 3, // Wednesday evening
      startPeriod: 9,
      endPeriod: 10,
      weeks: const [12],
      weeksText: '12周',
    ),
  ];

  const sampleExams = <ExamEntry>[
    ExamEntry(
      name: '过去考试应过滤',
      examName: '期中',
      termId: '2026-2027-1',
      time: '2026-11-20 09:00-11:00',
      examDate: '2026-11-20',
      startTime: '09:00',
      endTime: '11:00',
      location: 'A101',
      seat: '01',
    ),
    ExamEntry(
      name: '当日已结束考试应过滤',
      examName: '测验',
      termId: '2026-2027-1',
      time: '2026-11-25 08:00-09:00',
      examDate: '2026-11-25',
      startTime: '08:00',
      endTime: '09:00',
      location: 'A102',
      seat: '02',
    ),
    ExamEntry(
      name: '编译原理',
      examName: '期末考试',
      termId: '2026-2027-1',
      time: '2026-12-20 14:30-16:30',
      examDate: '2026-12-20',
      startTime: '14:30',
      endTime: '16:30',
      campus: '四方校区',
      location: '1教301',
      seat: '18',
    ),
    ExamEntry(
      name: '操作系统',
      examName: '期末考试',
      termId: '2026-2027-1',
      time: '2026-12-20 09:00-11:00',
      examDate: '2026-12-20',
      startTime: '09:00',
      endTime: '11:00',
      location: '2教105',
      seat: '07',
    ),
    ExamEntry(
      name: '形势与政策',
      examName: '考查',
      termId: '2026-2027-1',
      time: '2026-12-20 时间待定',
      examDate: '2026-12-20',
      location: '线上提交',
    ),
  ];

  group('GlanceSnapshotBuilder & Schema v1', () {
    test('materializes exact schema v1 across 14 Asia/Shanghai days with zero PII', () {
      final periods = PeriodScheduleBuilder.standard11Preset();
      final snapshot = GlanceSnapshotBuilder.build(
        nowEpochSec: nowWedMorning,
        semesterStart: semesterStart,
        totalWeeks: 20,
        periodTimes: periods,
        entries: regularEntries,
        customEntries: customEntries,
        exams: sampleExams,
        mode: GlanceSnapshot.modeLive,
        schoolLabel: '青岛科技大学',
        termId: '2026-2027-1',
        grabStatus: const GlanceGrabStatus(
          running: false,
          activeCount: 0,
          summary: '',
        ),
      );

      final rawJson = snapshot.toJsonString();
      final map = jsonDecode(rawJson) as Map<String, dynamic>;

      // Exact top-level schema v1 keys
      expect(
        map.keys.toSet(),
        equals(<String>{
          'schemaVersion',
          'generatedAtEpochSec',
          'timezone',
          'mode',
          'schoolLabel',
          'termId',
          'semesterStart',
          'totalWeeks',
          'grabStatus',
          'days',
          'weekGrid',
          'upcomingExams',
        }),
      );
      expect(map['schemaVersion'], equals(1));
      expect(map['generatedAtEpochSec'], equals(nowWedMorning));
      expect(map['timezone'], equals('Asia/Shanghai'));
      expect(map['mode'], equals('live'));
      expect(map['schoolLabel'], equals('青岛科技大学'));
      expect(map['termId'], equals('2026-2027-1'));
      expect(map['semesterStart'], equals('2026-09-07'));
      expect(map['totalWeeks'], equals(20));

      final grabMap = map['grabStatus'] as Map<String, dynamic>;
      expect(grabMap, equals({'running': false, 'activeCount': 0, 'summary': ''}));

      // 14 consecutive civil days starting 2026-11-25 (Week 12, Wed)
      expect(snapshot.days.length, equals(14));
      expect(snapshot.days.first.date, equals('2026-11-25'));
      expect(snapshot.days.first.weekday, equals(3));
      expect(snapshot.days.first.teachingWeek, equals(12));
      expect(snapshot.days.first.inTerm, isTrue);
      expect(snapshot.days.last.date, equals('2026-12-08'));
      expect(snapshot.days.last.weekday, equals(2));
      expect(snapshot.days.last.teachingWeek, equals(14));
      expect(snapshot.days.last.inTerm, isTrue);

      // Day 0 (Wed, Week 12) has 3 classes sorted chronologically, including custom evening class
      final wedClasses = snapshot.days.first.classes;
      expect(wedClasses.length, equals(3));
      expect(wedClasses.map((c) => c.name).toList(), equals([
        '操作系统',
        '计算机网络',
        '算法竞赛讨论班',
      ]));
      expect(wedClasses[0].isCustom, isFalse);
      expect(wedClasses[2].isCustom, isTrue);
      expect(wedClasses[0].startClock, equals('10:00'));
      expect(wedClasses[0].endClock, equals('11:40'));
      expect(
        wedClasses[0].startEpochSec,
        equals(CivilDate.epochSecondsAt(2026, 11, 25, 10, 0)),
      );
      expect(
        wedClasses[0].endEpochSec,
        equals(CivilDate.epochSecondsAt(2026, 11, 25, 11, 40)),
      );
      for (final c in wedClasses) {
        expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(c.id), isTrue);
        expect(c.colorIndex, inInclusiveRange(0, 7));
        expect(c.colorIndex, equals(GlanceSnapshotBuilder.courseColorIndex(c.name)));
      }

      // Day +7 (Wed, Week 13): even-week 计算机网络 and Week-12-only custom class absent
      final nextWed = snapshot.days[7];
      expect(nextWed.date, equals('2026-12-02'));
      expect(nextWed.teachingWeek, equals(13));
      expect(nextWed.classes.map((c) => c.name).toList(), equals(['操作系统']));

      // WeekGrid for Week 12
      expect(snapshot.weekGrid.teachingWeek, equals(12));
      expect(snapshot.weekGrid.weekStartDate, equals('2026-11-23'));
      expect(snapshot.weekGrid.maxPeriod, equals(11));
      expect(snapshot.weekGrid.slots.length, equals(4));
      expect(
        snapshot.weekGrid.slots.map((s) => (s.day, s.startPeriod, s.isCustom)).toList(),
        equals([(3, 3, false), (3, 5, false), (3, 9, true), (4, 1, false)]),
      );

      // Upcoming exams sorted ascending by date then time (untimed after timed on same date)
      expect(snapshot.upcomingExams.length, equals(3));
      expect(
        snapshot.upcomingExams.map((e) => e.name).toList(),
        equals(['操作系统', '编译原理', '形势与政策']),
      );
      expect(snapshot.upcomingExams[0].startEpochSec, isNotNull);
      expect(snapshot.upcomingExams[1].location, equals('四方校区 1教301'));
      expect(snapshot.upcomingExams[1].seat, equals('18'));
      expect(snapshot.upcomingExams[2].startEpochSec, isNull);
      expect(snapshot.upcomingExams[2].endEpochSec, isNull);

      // Round-trip JSON equality
      final parsed = GlanceSnapshot.fromJsonString(rawJson);
      expect(parsed, equals(snapshot));

      // Zero PII / credential fields anywhere in serialized JSON
      for (final forbidden in const [
        'studentId',
        'username',
        'password',
        'cookie',
        'apiKey',
        'grade',
      ]) {
        expect(rawJson.contains('"$forbidden"'), isFalse, reason: forbidden);
      }
    });

    test('respects Asia/Shanghai UTC+8 midnight boundary when UTC is previous day', () {
      // 2026-11-24T17:30:00Z == 2026-11-25 01:30:00 +08:00
      final utcPrevDay = CivilDate.epochSecondsAt(
        2026,
        11,
        24,
        17,
        30,
        utcOffsetSeconds: 0,
      );
      final snapshot = GlanceSnapshotBuilder.build(
        nowEpochSec: utcPrevDay,
        semesterStart: semesterStart,
        entries: regularEntries,
      );
      expect(snapshot.days.first.date, equals('2026-11-25'));
      expect(snapshot.days.first.weekday, equals(3));
      expect(snapshot.days.first.teachingWeek, equals(12));
    });

    test('marks out-of-term days cleanly with inTerm=false and teachingWeek=null', () {
      // 3 days before 2026-09-07 (2026-09-04) -> first 3 days out of term, then Week 1 starts
      final beforeTerm = CivilDate.epochSecondsAt(2026, 9, 4, 12, 0);
      final snapshot = GlanceSnapshotBuilder.build(
        nowEpochSec: beforeTerm,
        semesterStart: semesterStart,
        totalWeeks: 20,
        entries: regularEntries,
      );
      expect(snapshot.days[0].date, equals('2026-09-04'));
      expect(snapshot.days[0].inTerm, isFalse);
      expect(snapshot.days[0].teachingWeek, isNull);
      expect(snapshot.days[0].classes, isEmpty);
      expect(snapshot.days[3].date, equals('2026-09-07'));
      expect(snapshot.days[3].inTerm, isTrue);
      expect(snapshot.days[3].teachingWeek, equals(1));
      expect(snapshot.weekGrid.teachingWeek, equals(0));
      expect(snapshot.weekGrid.slots, isEmpty);
    });
  });

  group('GlanceSnapshot.pulseAt & GlanceSnapshot.empty', () {
    test('transitions cleanly through upcoming -> ongoing -> upcoming -> finished -> empty', () {
      final snapshot = GlanceSnapshotBuilder.build(
        nowEpochSec: nowWedMorning,
        semesterStart: semesterStart,
        totalWeeks: 20,
        periodTimes: IcsExport.defaultPeriodTimes,
        entries: regularEntries,
        exams: sampleExams,
        mode: GlanceSnapshot.modeLive,
      );

      // Default periods: 3-4 = 10:00-11:40, 5-6 = 14:00-15:40.
      // 09:30 -> upcoming 操作系统 in 30 mins, nextExam 25 days left
      final pBefore = snapshot.pulseAt(
        CivilDate.epochSecondsAt(2026, 11, 25, 9, 30),
      );
      expect(pBefore.state, equals(GlancePulseState.upcoming));
      expect(pBefore.nextClass?.name, equals('操作系统'));
      expect(pBefore.startsInMinutes, equals(30));
      expect(pBefore.remainingMinutes, isNull);
      expect(pBefore.completedCount, equals(0));
      expect(pBefore.totalTodayCount, equals(2));
      expect(pBefore.nextExam?.name, equals('操作系统'));
      expect(pBefore.nextExamDaysLeft, equals(25));

      // 10:50 -> ongoing 操作系统 (50m elapsed / 100m total = 0.5, 50m remaining), next is 计算机网络
      final pDuring = snapshot.pulseAt(
        CivilDate.epochSecondsAt(2026, 11, 25, 10, 50),
      );
      expect(pDuring.state, equals(GlancePulseState.ongoing));
      expect(pDuring.currentClass?.name, equals('操作系统'));
      expect(pDuring.remainingMinutes, equals(50));
      expect(pDuring.progress, closeTo(0.5, 1e-9));
      expect(pDuring.nextClass?.name, equals('计算机网络'));
      expect(pDuring.startsInMinutes, equals(190));

      // 12:00 -> between classes -> upcoming 计算机网络 in 120 mins, completedCount = 1
      final pBetween = snapshot.pulseAt(
        CivilDate.epochSecondsAt(2026, 11, 25, 12, 0),
      );
      expect(pBetween.state, equals(GlancePulseState.upcoming));
      expect(pBetween.nextClass?.name, equals('计算机网络'));
      expect(pBetween.startsInMinutes, equals(120));
      expect(pBetween.completedCount, equals(1));

      // 16:00 -> all today's classes finished, tomorrow preview populated!
      final pFinished = snapshot.pulseAt(
        CivilDate.epochSecondsAt(2026, 11, 25, 16, 0),
      );
      expect(pFinished.state, equals(GlancePulseState.finished));
      expect(pFinished.completedCount, equals(2));
      expect(pFinished.totalTodayCount, equals(2));
      expect(pFinished.tomorrowClasses.map((c) => c.name).toList(), equals(['人工智能导论']));

      // Friday 2026-11-27 has no classes -> empty
      final pNoClasses = snapshot.pulseAt(
        CivilDate.epochSecondsAt(2026, 11, 27, 10, 0),
      );
      expect(pNoClasses.state, equals(GlancePulseState.empty));
      expect(pNoClasses.day?.date, equals('2026-11-27'));
    });

    test('GlanceSnapshot.empty constructs valid schema v1 empty state and round-trips', () {
      final zeroEmpty = GlanceSnapshot.empty();
      expect(zeroEmpty.schemaVersion, equals(1));
      expect(zeroEmpty.mode, equals(GlanceSnapshot.modeEmpty));
      expect(zeroEmpty.days, isEmpty);
      expect(zeroEmpty.pulseAt(nowWedMorning).state, equals(GlancePulseState.empty));
      expect(
        GlanceSnapshot.fromJsonString(zeroEmpty.toJsonString()),
        equals(zeroEmpty),
      );

      final datedEmpty = GlanceSnapshot.empty(
        generatedAtEpochSec: nowWedMorning,
        schoolLabel: '测试学校',
      );
      expect(datedEmpty.days.length, equals(14));
      expect(datedEmpty.days.first.date, equals('2026-11-25'));
      expect(datedEmpty.days.first.inTerm, isFalse);
      expect(datedEmpty.days.first.teachingWeek, isNull);
      expect(datedEmpty.pulseAt(nowWedMorning).state, equals(GlancePulseState.empty));
      expect(
        GlanceSnapshot.fromJsonString(datedEmpty.toJsonString()),
        equals(datedEmpty),
      );
    });
  });

  group('CalendarSyncPayload (Worker PUT /v1/calendar/snapshot contract)', () {
    test('serializes exact Worker schema v1 with sanitized non-PII exam fields', () {
      final payload = CalendarSyncPayload(
        calendarName: 'CourseLens 2026秋',
        termId: '2026-2027-1',
        semesterStart: semesterStart,
        totalWeeks: 20,
        defaultAlarmMinutes: 15,
        periodTimes: IcsExport.defaultPeriodTimes.take(4).toList(),
        entries: regularEntries.take(1).toList(),
        exams: const [
          ExamEntry(
            name: '编译原理',
            examName: '期末考试',
            termId: '2026-2027-1',
            time: '2026-12-20 14:30-16:30',
            examDate: '2026-12-20',
            startTime: '14:30',
            endTime: '16:30',
            campus: '四方校区',
            location: '1教301',
            seat: '18',
            teacher: '敏感外延字段不应出现在同步精简体中',
          ),
        ],
      );

      final json = payload.toJson();
      expect(
        json.keys.toSet(),
        equals(<String>{
          'schemaVersion',
          'calendarName',
          'termId',
          'semesterStart',
          'totalWeeks',
          'defaultAlarmsEnabled',
          'defaultAlarmMinutes',
          'periodTimes',
          'entries',
          'exams',
        }),
      );
      expect(json['schemaVersion'], equals(1));
      expect(json['semesterStart'], equals('2026-09-07'));
      expect(json['defaultAlarmsEnabled'], isTrue);
      expect(json['defaultAlarmMinutes'], equals(15));

      final examList = json['exams'] as List<Object?>;
      final examMap = examList.single as Map<String, Object?>;
      expect(
        examMap,
        equals(<String, Object?>{
          'name': '编译原理',
          'examName': '期末考试',
          'termId': '2026-2027-1',
          'time': '2026-12-20 14:30-16:30',
          'examDate': '2026-12-20',
          'startTime': '14:30',
          'endTime': '16:30',
          'location': '四方校区 1教301',
          'seat': '18',
        }),
      );

      final decoded = CalendarSyncPayload.fromJson(
        jsonDecode(payload.toJsonString()) as Map<String, dynamic>,
      );
      expect(decoded.schemaVersion, equals(1));
      expect(decoded.calendarName, equals('CourseLens 2026秋'));
      expect(decoded.semesterStart, equals(semesterStart));
      expect(decoded.defaultAlarmsEnabled, isTrue);
      expect(decoded.defaultAlarmMinutes, equals(15));
      expect(decoded.periodTimes.length, equals(4));
      expect(decoded.entries.single.name, equals('操作系统'));
      expect(decoded.exams.single.location, equals('四方校区 1教301'));
      expect(decoded.exams.single.seat, equals('18'));
    });

    test('defaultAlarmsEnabled round-trips false and defaults to true when omitted', () {
      final disabledPayload = CalendarSyncPayload(
        semesterStart: semesterStart,
        defaultAlarmsEnabled: false,
        defaultAlarmMinutes: 15,
        periodTimes: IcsExport.defaultPeriodTimes.take(2).toList(),
        entries: regularEntries.take(1).toList(),
      );

      final rawJson = disabledPayload.toJson();
      expect(rawJson['defaultAlarmsEnabled'], isFalse);
      expect(rawJson['defaultAlarmMinutes'], equals(15));

      final decodedDisabled = CalendarSyncPayload.fromJson(
        jsonDecode(disabledPayload.toJsonString()) as Map<String, dynamic>,
      );
      expect(decodedDisabled.defaultAlarmsEnabled, isFalse);
      expect(decodedDisabled.defaultAlarmMinutes, equals(15));

      // Backward compatibility: legacy JSON omitting defaultAlarmsEnabled defaults to true
      final legacyJson = Map<String, dynamic>.from(
        jsonDecode(disabledPayload.toJsonString()) as Map<String, dynamic>,
      )..remove('defaultAlarmsEnabled');
      final decodedLegacy = CalendarSyncPayload.fromJson(legacyJson);
      expect(decodedLegacy.defaultAlarmsEnabled, isTrue);
    });
  });
}
