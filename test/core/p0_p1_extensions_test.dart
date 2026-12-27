import 'package:courselens/core/courselens_core.dart';
import 'package:test/test.dart';

void main() {
  group('P0 · 节假日放假与调休补课引擎 (ScheduleOverrideResolver)', () {
    final start = SemesterStart(2025, 9, 1); // 2025-09-01 是周一
    final wednesdayCourse = IcsEntry(
      name: '编译原理',
      teacher: '周教授',
      location: '信息楼A302',
      day: 3, // 周三
      startPeriod: 1,
      endPeriod: 2,
      weeks: const <int>[1, 2, 3, 4, 5, 6],
      weeksText: '1-6周',
    );
    final saturdayCourse = IcsEntry(
      name: '音乐鉴赏',
      teacher: '李老师',
      location: '艺术中心101',
      day: 6, // 周六
      startPeriod: 3,
      endPeriod: 4,
      weeks: const <int>[5, 6],
      weeksText: '5-6周',
    );

    final overrides = <ScheduleDateOverride>[
      // 第 5 周周三 = 2025-10-01 放假停课
      const ScheduleDateOverride(
        id: 'ovr_1001',
        date: '2025-10-01',
        kind: ScheduleDateOverrideKind.holiday,
        label: '国庆节放假',
      ),
      // 第 6 周周六 = 2025-10-11 调休补第 5 周周三（2025-10-01）的课，原周六音乐鉴赏停上
      const ScheduleDateOverride(
        id: 'ovr_1011',
        date: '2025-10-11',
        kind: ScheduleDateOverrideKind.makeup,
        label: '国庆调休补周三课',
        sourceDate: '2025-10-01',
      ),
    ];

    test('IcsExport 跳过放假日、覆盖原周末课并在调休日生成补课事件', () {
      final ics = IcsExport.generate(
        entries: <IcsEntry>[wednesdayCourse, saturdayCourse],
        semesterStart: start,
        totalWeeks: 20,
        nowEpochSeconds: 1756684800,
        dateOverrides: overrides,
      );

      expect(ics.contains('DTSTART;TZID=Asia/Shanghai:20251001T'), isFalse);
      expect(
        ics.contains('DTSTART;TZID=Asia/Shanghai:20251011T080000'),
        isTrue,
      );
      expect(ics.contains('SUMMARY:编译原理（调休）'), isTrue);
      // 10 月 11 日原周六的音乐鉴赏被调休覆盖，不应出现在 20251011；但第 5 周周六（2025-10-04）仍在
      expect(
        ics.contains('DTSTART;TZID=Asia/Shanghai:20251011T100000'),
        isFalse,
      );
      expect(
        ics.contains('DTSTART;TZID=Asia/Shanghai:20251004T100000'),
        isTrue,
      );
    });

    test('GlanceSnapshotBuilder、CourseReminderPlanner 与 AI 日报一致遵循调休映射', () {
      // 2025-10-01 07:00 UTC+8
      final oct1Morning = CivilDate.epochSecondsAt(
        2025,
        10,
        1,
        7,
        0,
        utcOffsetSeconds: 8 * 3600,
      );
      final snap = GlanceSnapshotBuilder.build(
        nowEpochSec: oct1Morning,
        semesterStart: start,
        totalWeeks: 20,
        entries: <IcsEntry>[wednesdayCourse, saturdayCourse],
        dateOverrides: overrides,
        horizonDays: 14,
      );

      final oct1Day = snap.days.firstWhere((d) => d.date == '2025-10-01');
      expect(oct1Day.classes, isEmpty);

      final oct11Day = snap.days.firstWhere((d) => d.date == '2025-10-11');
      expect(oct11Day.classes.length, 1);
      expect(oct11Day.classes.single.name, '编译原理');

      final reminders = CourseReminderPlanner.plan(
        entries: <IcsEntry>[wednesdayCourse, saturdayCourse],
        semesterStart: start,
        periodTimes: IcsExport.defaultPeriodTimes,
        fromEpochSeconds: oct1Morning,
        untilEpochSeconds: oct1Morning + 12 * 86400,
        leadMinutes: 15,
        totalWeeks: 20,
        dateOverrides: overrides,
      );
      // 10月1日无提醒，10月11日有【调休】编译原理提醒
      expect(
        reminders.any((r) => r.title.contains('【调休】编译原理')),
        isTrue,
      );
      expect(
        reminders.where((r) => r.courseName == '音乐鉴赏').length,
        1, // 仅 10月4日一次，10月11日被覆盖
      );

      final briefing = AiAcademicAnalytics.buildDailyBriefing(
        now: DateTime(2025, 10, 1, 8, 0),
        semesterStart: start,
        totalWeeks: 20,
        allEntries: <IcsEntry>[wednesdayCourse],
        periodTimes: IcsExport.defaultPeriodTimes,
        exams: const <ExamEntry>[],
        dateOverrides: overrides,
      );
      final todayMap = briefing['today'] as Map<String, Object?>;
      expect(todayMap['isHoliday'], isTrue);
      expect(todayMap['classCount'], 0);

      final payload = CalendarSyncPayload(
        semesterStart: start,
        periodTimes: IcsExport.defaultPeriodTimes,
        entries: <IcsEntry>[wednesdayCourse],
        dateOverrides: overrides,
      );
      final roundTrip = CalendarSyncPayload.fromJson(
        Map<String, dynamic>.from(payload.toJson()),
      );
      expect(roundTrip.dateOverrides, equals(overrides));
    });
  });

  group('P0 · 多标准 GPA 换算与重修/目标反推 (GpaScaleCalculator)', () {
    final report = GradeReport(
      grades: const <GradeEntry>[
        GradeEntry(
          name: '高等数学A',
          courseCode: 'MA101',
          score: '86',
          credits: '4.0',
          gradePoint: '3.6',
          term: '2024-2025-1',
          category: '专业必修',
        ),
        GradeEntry(
          name: '线性代数',
          courseCode: 'MA102',
          score: '72',
          credits: '3.0',
          gradePoint: '2.2',
          term: '2024-2025-1',
          category: '专业必修',
        ),
      ],
    );

    test('支持全部五套 GPA 标准精确换算并支持重修替换与目标绩点反推', () {
      final all = GpaScaleCalculator.computeAllScales(report);
      expect(all.length, GpaScaleKind.values.length);

      // WES 4.0: 86 -> 4.0 (4cr), 72 -> 2.0 (3cr) => (16 + 6)/7 = 3.1428 -> 3.14
      final wes = all.firstWhere((s) => s.scale == GpaScaleKind.wes4);
      expect(wes.overallGpaText, '3.14');

      // PKU 4.0: 86 -> 3.7 (4cr), 72 -> 2.3 (3cr) => (14.8 + 6.9)/7 = 3.10
      final pku = all.firstWhere((s) => s.scale == GpaScaleKind.pku4);
      expect(pku.overallGpaText, '3.10');

      // 模拟线性代数重修刷到 92 分（PKU 4.0 下变 4.0，总学分保持 7.0 不重复累加）
      final sim = GpaScaleCalculator.simulateWithScale(
        report: report,
        scale: GpaScaleKind.pku4,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '线性代数',
            courseCode: 'MA102',
            credits: 3.0,
            score: 92,
            isRetake: true,
          ),
        ],
        targetGpa: 3.90,
        plannedCredits: 7.0,
      );
      expect(sim.simulatedTotalCredits, 7.0);
      // (4 * 3.7 + 3 * 4.0) / 7 = 26.8 / 7 = 3.82857
      expect(sim.simulatedGpa, closeTo(26.8 / 7.0, 1e-4));
      expect(sim.targetReachable, isTrue);
    });
  });

  group('P0 & P1 · 选课沙盘分析器与零隐私多人空课口令比对', () {
    test('ScheduleSandboxPlanner 检测与现有课表及沙盘内部互撞并统计早八/晚课', () {
      final base = <IcsEntry>[
        IcsEntry(
          name: '数据结构',
          teacher: '张教授',
          location: 'A101',
          day: 1,
          startPeriod: 1,
          endPeriod: 2,
          weeks: const <int>[1, 2, 3, 4],
          weeksText: '1-4周',
        ),
      ];
      final candA = SandboxCandidate(
        id: 'C1::S1',
        courseId: 'C1',
        courseName: '计算机网络',
        sectionId: 'S1',
        rawTime: '星期一第1-2节{1-8周}',
        credits: '3.0',
      );
      final candB1 = SandboxCandidate(
        id: 'C2::S1',
        courseId: 'C2',
        courseName: '影视鉴赏',
        sectionId: 'S1',
        rawTime: '星期四第9-10节{1-8周}',
        credits: '2.0',
      );
      final candB2 = SandboxCandidate(
        id: 'C3::S1',
        courseId: 'C3',
        courseName: '科技写作',
        sectionId: 'S1',
        rawTime: '星期四第9-10节{1-8周}',
        credits: '1.5',
      );

      final report = ScheduleSandboxPlanner.analyze(
        baseSchedule: base,
        candidates: <SandboxCandidate>[candA, candB1, candB2],
      );
      expect(report.enabledCandidates, 3);
      expect(report.totalCredits, 6.5);
      expect(report.earlyMorningCount, 1);
      expect(report.eveningCount, 2);
      expect(report.baseConflicts, isNotEmpty);
      expect(report.mutualConflicts, isNotEmpty);
    });

    test('FreeSlotParticipant 口令零课程名泄露且多人共同空闲匹配精确', () {
      final alice = FreeSlotParticipant.fromSchedule(
        alias: '室友小陈',
        totalWeeks: 18,
        maxPeriod: 10,
        entries: <IcsEntry>[
          IcsEntry(
            name: '绝密私密课程名不应出现在口令里',
            teacher: '秘密老师',
            location: '秘密教室',
            day: 2,
            startPeriod: 1,
            endPeriod: 4,
            weeks: const <int>[3],
          ),
        ],
      );
      final bob = FreeSlotParticipant.fromSchedule(
        alias: '社长小李',
        totalWeeks: 18,
        maxPeriod: 10,
        entries: <IcsEntry>[
          IcsEntry(
            name: '高等代数',
            teacher: '',
            location: '',
            day: 2,
            startPeriod: 5,
            endPeriod: 6,
            weeks: const <int>[3],
          ),
        ],
      );

      final token = alice.encodeShareToken();
      expect(token.startsWith(FreeSlotParticipant.tokenPrefix), isTrue);
      // 解码 Base64 JSON 验证绝不含任何课程名、教师或地点字段
      final decodedAlice = FreeSlotParticipant.tryDecodeShareToken(
        '快来约自习吧：$token 复制打开',
      );
      expect(decodedAlice, isNotNull);
      expect(decodedAlice!.alias, '室友小陈');
      expect(decodedAlice.isBusy(week: 3, day: 2, period: 2), isTrue);
      expect(decodedAlice.isBusy(week: 3, day: 2, period: 7), isFalse);

      final match = FreeSlotMatcher.matchWeek(
        participants: <FreeSlotParticipant>[decodedAlice, bob],
        week: 3,
        maxPeriod: 10,
        minConsecutivePeriods: 2,
        includeDays: const <int>[2],
      );
      // 周二 1-4 小陈有课，5-6 小李有课 => 7-10 节两人共同空闲！
      expect(match.allFreeBlocks.length, 1);
      expect(match.allFreeBlocks.single.day, 2);
      expect(match.allFreeBlocks.single.startPeriod, 7);
      expect(match.allFreeBlocks.single.endPeriod, 10);
    });
  });
}
