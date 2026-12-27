import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AcademicCacheStore & Core Model JSON Serialization', () {
    test('round-trips all academic models losslessly through AcademicCacheStore', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final clock = DateTime.utc(2026, 11, 15, 8, 0, 0);
      final store = AcademicCacheStore(prefs, nowProvider: () => clock);
      const scope = 'qust::2024000001';

      final catalog = StudyCatalog(
        terms: const <AcademicTerm>[
          AcademicTerm('2026-2027-1', '2026-2027学年第一学期'),
          AcademicTerm('2025-2026-2'),
        ],
        currentTerm: const AcademicTerm('2026-2027-1', '2026-2027学年第一学期'),
        currentWeek: 11,
        serverDate: '2026-11-15',
        semesterStart: SemesterStart(2026, 8, 31),
        totalWeeks: 20,
      );
      await store.writeCatalog(scope, catalog);
      final cachedCatalog = store.readCatalog(scope);
      expect(cachedCatalog, isNotNull);
      expect(cachedCatalog!.isFresh, isTrue);
      expect(cachedCatalog.value.terms, equals(catalog.terms));
      expect(cachedCatalog.value.currentTerm, equals(catalog.currentTerm));
      expect(cachedCatalog.value.currentWeek, equals(11));
      expect(cachedCatalog.value.semesterStart, equals(SemesterStart(2026, 8, 31)));
      expect(cachedCatalog.value.totalWeeks, equals(20));

      final schedule = Schedule(
        termId: '2026-2027-1',
        studentInfo: const StudentIdentity(
          name: '测试同学',
          studentId: '2024000001',
          department: '示例工程学院',
          className: '示例241',
        ),
        entries: <ScheduleEntry>[
          ScheduleEntry(
            name: '*基因编辑技术',
            teacher: '张云教授',
            location: '群芳楼B208',
            day: 2,
            period: PeriodSpan(3, 4),
            weeks: WeekPattern(const <int>[1, 3, 5, 7, 9, 11], '1-11周(单)'),
            sourceId: 'JXB-1',
            courseCode: 'D219031900',
            teachingClass: '基因编辑01班',
            credits: '2.0',
            assessment: '考试',
            courseCategory: '专选(必选)',
            campus: '四方校区',
            isRetake: false,
            teachingFormSymbol: '★',
          ),
        ],
        practicalCourses: const <PracticalCourse>[
          PracticalCourse(
            name: '有机化学B',
            teacher: '王老师',
            credits: '3.0',
            weeksText: '第17-18周',
            summary: '有机化学B 重修实践',
            category: '实践',
            assessment: '考查',
            campus: '四方校区',
            isRetake: true,
            courseCode: 'D2010202',
            teachingClass: '重修01',
          ),
        ],
      );
      await store.writeSchedule(scope, '2026-2027-1', schedule);
      final cachedSchedule = store.readSchedule(scope, '2026-2027-1');
      expect(cachedSchedule, isNotNull);
      expect(cachedSchedule!.isFresh, isTrue);
      expect(cachedSchedule.value.termId, equals('2026-2027-1'));
      expect(cachedSchedule.value.studentInfo, equals(schedule.studentInfo));
      expect(cachedSchedule.value.entries, equals(schedule.entries));
      expect(
        cachedSchedule.value.practicalCourses,
        equals(schedule.practicalCourses),
      );

      final grades = GradeReport(
        gradePointAverageRaw: '3.45',
        totalCreditsRaw: '88.5',
        grades: const <GradeEntry>[
          GradeEntry(
            name: '化工原理C',
            score: '89',
            credits: '3.5',
            gradePoint: '3.9',
            term: '2025-2026-2',
            courseCode: 'D201010130',
            jxbId: 'JXB-CHEM',
            numericScore: '89',
            category: '专业必修',
            examNature: '正常考试',
            teacher: '李教授',
            department: '化工学院',
            subItems: <GradeSubItem>[
              GradeSubItem(name: '平时(30%)', score: '92'),
              GradeSubItem(name: '期末(70%)', score: '88'),
            ],
          ),
        ],
      );
      await store.writeGrades(scope, grades);
      final cachedGrades = store.readGrades(scope);
      expect(cachedGrades, isNotNull);
      expect(cachedGrades!.value.gradePointAverageRaw, equals('3.45'));
      expect(cachedGrades.value.totalCreditsRaw, equals('88.5'));
      expect(cachedGrades.value.grades, equals(grades.grades));
      expect(cachedGrades.value.grades.single.subItems, hasLength(2));

      final exams = const <ExamEntry>[
        ExamEntry(
          name: '*基因编辑技术',
          time: '2026-11-20(14:00-16:00)',
          location: '群芳楼B208',
          seat: '18',
          examName: '2026-2027-1课程考核',
          teacher: '张云教授',
          termId: '2026-2027-1',
          campus: '四方校区',
          examMethod: '闭卷',
          credits: '2.0',
          courseCode: 'D219031900',
          examDate: '2026-11-20',
          startTime: '14:00',
          endTime: '16:00',
        ),
      ];
      await store.writeExams(scope, exams);
      final cachedExams = store.readExams(scope);
      expect(cachedExams, isNotNull);
      expect(cachedExams!.value, equals(exams));

      final progress = AcademicProgressReport(
        officialGpa: '3.42',
        totalCourses: 60,
        passedCourses: 42,
        failedCourses: 1,
        unstudiedCourses: 10,
        inProgressCourses: 7,
        outsidePlanPassedCourses: 2,
        studentId: '2024000001',
        cjlrxn: '2026',
        cjlrxq: '3',
        hiddenParams: const <String, String>{'xh_id': '2024000001'},
        categories: const <CreditCategoryNode>[
          CreditCategoryNode(
            id: 'cat-1',
            name: '必修',
            parentId: 'root',
            isLeaf: true,
            earnedCredits: 80.5,
            requiredCredits: 100.0,
            remainingCredits: 19.5,
            passed: false,
          ),
        ],
      );
      await store.writeAcademicProgress(scope, progress);
      final cachedProgress = store.readAcademicProgress(scope);
      expect(cachedProgress, isNotNull);
      expect(cachedProgress!.value.officialGpa, equals('3.42'));
      expect(cachedProgress.value.passedCourses, equals(42));
      expect(cachedProgress.value.hiddenParams['xh_id'], equals('2024000001'));
      expect(cachedProgress.value.categories, equals(progress.categories));

      const planCourses = <PlanCourseEntry>[
        PlanCourseEntry(
          courseCode: 'CHEM101',
          courseName: '基础化学原理B1',
          credits: '4.0',
          category: '专业基础',
          courseType: '必修',
          status: PlanCourseStatus.passed,
          recommendedTerm: '2024-2025-1',
          maxScore: '91',
          score: '91',
          gpa: '4.1',
        ),
      ];
      await store.writePlanCourses(scope, 'cat-1', planCourses);
      final cachedPlans = store.readPlanCourses(scope, 'cat-1');
      expect(cachedPlans, isNotNull);
      expect(cachedPlans!.value, equals(planCourses));

      const enrolled = <EnrolledCourseEntry>[
        EnrolledCourseEntry(
          courseCode: 'D219031900',
          courseName: '*基因编辑技术',
          teachingClass: '基因编辑01班',
          jxbId: 'JXB-1',
          teacher: '张云教授',
          credits: '2.0',
          scheduleText: '星期二第3-4节',
          location: '群芳楼B208',
          campus: '四方校区',
          weeksText: '1-11周',
          category: '专选',
          courseType: '选修',
          selectionStatus: '配课',
          termId: '2026-2027-1',
        ),
      ];
      await store.writeEnrolledCourses(scope, '2026-2027-1', enrolled);
      final cachedEnrolled = store.readEnrolledCourses(scope, '2026-2027-1');
      expect(cachedEnrolled, isNotNull);
      expect(cachedEnrolled!.value, equals(enrolled));

      final filters = EmptyClassroomFilterOptions(
        campuses: const <CampusOption>[
          CampusOption(id: '1', name: '四方校区'),
          CampusOption(id: '2', name: '崂山校区'),
        ],
        roomTypes: const <RoomTypeOption>[
          RoomTypeOption(id: '001', name: '多媒体教室'),
        ],
      );
      await store.writeClassroomFilters(scope, filters);
      final cachedFilters = store.readClassroomFilters(scope);
      expect(cachedFilters, isNotNull);
      expect(cachedFilters!.value.campuses, equals(filters.campuses));
      expect(cachedFilters.value.roomTypes, equals(filters.roomTypes));

      final stats = store.inspectStats(scopeKey: scope);
      expect(stats.entryCount, equals(8));
      expect(stats.estimatedBytes, greaterThan(200));
    });

    test('enforces differentiated TTLs, clock-skew fallback, corrupt JSON safety, demo exclusion, and account isolation', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      var clock = DateTime.utc(2026, 11, 15, 8, 0, 0);
      final store = AcademicCacheStore(prefs, nowProvider: () => clock);

      const scopeA = 'qust::2024000001';
      const scopeB = 'qust::2024000999';

      // Demo mode strictly refuses writes & reads
      expect(
        await store.writeGrades('demo', GradeReport(grades: const <GradeEntry>[])),
        isNull,
      );
      expect(store.readGrades('demo'), isNull);

      await store.writeGrades(
        scopeA,
        GradeReport(
          grades: const <GradeEntry>[
            GradeEntry(
              name: '高等数学',
              score: '92',
              credits: '5.0',
              gradePoint: '4.2',
              term: '2025-2026-1',
            ),
          ],
        ),
      );
      await store.writeExams(scopeA, const <ExamEntry>[]);
      await store.writeSchedule(
        scopeA,
        '2026-2027-1',
        Schedule(entries: const <ScheduleEntry>[], termId: '2026-2027-1'),
      );
      await store.writeClassroomFilters(
        scopeA,
        EmptyClassroomFilterOptions(
          campuses: const <CampusOption>[CampusOption(id: '1', name: '主校区')],
        ),
      );
      await store.writeGrades(
        scopeB,
        GradeReport(grades: const <GradeEntry>[]),
      );

      // +31 min: grades (30m) is stale, exams (2h) / schedule (12h) / filters (7d) still fresh
      clock = clock.add(const Duration(minutes: 31));
      expect(store.readGrades(scopeA)!.isStale, isTrue);
      expect(store.readGrades(scopeA)!.value.grades.single.name, equals('高等数学'));
      expect(store.readExams(scopeA)!.isFresh, isTrue);
      expect(store.readSchedule(scopeA, '2026-2027-1')!.isFresh, isTrue);
      expect(store.readClassroomFilters(scopeA)!.isFresh, isTrue);

      // +2h total: exams (2h) stale, schedule (12h) & filters (7d) still fresh
      clock = clock.add(const Duration(hours: 2));
      expect(store.readExams(scopeA)!.isStale, isTrue);
      expect(store.readSchedule(scopeA, '2026-2027-1')!.isFresh, isTrue);

      // +12h total: schedule (12h) stale, classroomFilters (7d) still fresh
      clock = clock.add(const Duration(hours: 11));
      expect(store.readSchedule(scopeA, '2026-2027-1')!.isStale, isTrue);
      expect(store.readClassroomFilters(scopeA)!.isFresh, isTrue);

      // Clock rollback before cachedAtMs conservatively marks stale while preserving value for SWR
      clock = DateTime.utc(2026, 11, 14, 0, 0, 0);
      final skewed = store.readClassroomFilters(scopeA);
      expect(skewed, isNotNull);
      expect(skewed!.isStale, isTrue);
      expect(skewed.value.campuses.single.name, equals('主校区'));

      // Corrupt JSON / wrong schema version returns null without throwing
      final rawKeys = prefs.keysWithPrefix(AcademicCacheStore.keyPrefix).toList();
      final gradesKeyA = rawKeys.firstWhere(
        (k) => k.contains('2024000001') && k.endsWith('.grades'),
      );
      await prefs.putString(gradesKeyA, '{broken-json');
      expect(store.readGrades(scopeA), isNull);

      await prefs.putString(
        gradesKeyA,
        '{"v":999,"cachedAtMs":1700000000000,"ttlMs":60000,"data":{}}',
      );
      expect(store.readGrades(scopeA), isNull);

      // Targeted invalidation & account isolation
      await store.invalidate(scopeA, AcademicCacheKind.schedule, subKey: '2026-2027-1');
      expect(store.readSchedule(scopeA, '2026-2027-1'), isNull);
      expect(store.readClassroomFilters(scopeA), isNotNull);

      final removedA = await store.clearAccount(scopeA);
      expect(removedA, greaterThan(0));
      expect(store.inspectStats(scopeKey: scopeA).entryCount, equals(0));
      // Account B remains untouched
      expect(store.readGrades(scopeB), isNotNull);

      await store.clearAll();
      expect(store.inspectStats().entryCount, equals(0));
    });
  });
}
