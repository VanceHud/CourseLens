import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGrabExecutor implements GrabCommandExecutor {
  _FakeGrabExecutor(this._respond);
  final List<GrabEvent> Function(GrabCommand) _respond;
  final List<GrabCommand> commands = <GrabCommand>[];

  @override
  Future<List<GrabEvent>> perform(GrabCommand command) async {
    commands.add(command);
    return _respond(command);
  }

  List<GrabTarget> get submissions =>
      commands.whereType<GrabSubmit>().map((c) => c.target).toList();

  List<GrabTarget> get confirmations =>
      commands.whereType<GrabConfirmResult>().map((c) => c.target).toList();
}

void main() {
  GrabTarget mkTarget(String course, [String? section, int priority = 0]) =>
      GrabTarget(
        roundId: 'round-1',
        courseId: course,
        teachingClassId: section ?? '$course#1',
        teacher: '王老师',
        timeSlot: '周一1-2节',
        priority: priority,
      );

  GrabTask mkTask(
    String id,
    List<GrabTarget> targets, {
    GrabMode mode = GrabMode.IMMEDIATE,
    int? startAt,
  }) =>
      GrabTask(
        id: id,
        name: id,
        mode: mode,
        targets: targets,
        startAtEpochSeconds: startAt,
        requireExactMatch: targets.length == 1,
      );

  group('GrabEngine, GrabRunner, GrabSession & GrabQueueJson (Hard Rule 3)', () {
    test('GrabMode.tryParse maps wire names exactly and rejects unknown values', () {
      for (final mode in GrabMode.values) {
        expect(GrabMode.tryParse(mode.name), mode);
      }
      expect(GrabMode.tryParse('scheduled'), isNull);
      expect(GrabMode.tryParse(''), isNull);
      expect(GrabMode.tryParse('PERIODIC'), isNull);
    });

    test('RESULT_UNKNOWN never resends GrabSubmit and halts after maxConfirmations', () async {
      final exec = _FakeGrabExecutor((cmd) => switch (cmd) {
            GrabSubmit(:final target) => [
                GrabSubmitted(target.key, 0),
                GrabResult(target.key, AcademicStatus.RESULT_UNKNOWN, 0),
              ],
            GrabConfirmResult(:final target) => [
                GrabResult(target.key, AcademicStatus.RESULT_UNKNOWN, 0),
              ],
            _ => const [],
          });
      final runner = GrabRunner(
        engine: const GrabEngine(
          GrabConfig(confirmationDelaySeconds: 2, maxConfirmations: 4),
        ),
        executor: exec,
      );

      var state = GrabState(tasks: [mkTask('t1', [mkTarget('c1')])]);
      state = (await runner.tick(state, 0)).state;
      expect(exec.submissions.length, equals(1));
      expect(state.outcomes.values.single, equals(GrabOutcome.NEEDS_CONFIRMATION));

      // Before confirmation delay (t=1): nothing sent
      state = (await runner.tick(state, 1)).state;
      expect(exec.confirmations, isEmpty);

      // Confirmations 2, 3, 4 (at t=2, 4, 6): reaches maxConfirmations=4 and halts!
      state = (await runner.tick(state, 2)).state;
      expect(state.stopped, isFalse);
      state = (await runner.tick(state, 4)).state;
      expect(state.stopped, isFalse);
      state = (await runner.tick(state, 6)).state;
      expect(state.stopped, isTrue);
      expect(state.stopReason, equals('RESULT_UNKNOWN'));
      expect(state.outcomes.values.single, equals(GrabOutcome.FAILED));
      expect(exec.submissions.length, equals(1));
      expect(exec.confirmations.length, equals(3));
    });

    test('CONFLICT switches smart-match candidate on next tick & GrabQueueJson round-trips', () async {
      final exec = _FakeGrabExecutor((cmd) {
        if (cmd is! GrabSubmit) return const [];
        final status = cmd.target.teachingClassId == 'c1#1'
            ? AcademicStatus.CONFLICT
            : AcademicStatus.SUCCESS;
        return [
          GrabSubmitted(cmd.target.key, 0),
          GrabResult(cmd.target.key, status, 0),
        ];
      });
      final session = GrabSession(
        engine: const GrabEngine(GrabConfig(retryDelaySeconds: 0)),
        executor: exec,
      );
      final task = mkTask(
        't1',
        [mkTarget('c1', 'c1#1', 0), mkTarget('c1', 'c1#2', 1)],
      );
      expect(session.addTask(task), isTrue);

      await session.advance(0);
      expect(exec.submissions.single.teachingClassId, equals('c1#1'));
      final second = await session.advance(0);
      expect(exec.submissions[1].teachingClassId, equals('c1#2'));
      expect(second.notifications.any((n) => n.succeeded), isTrue);

      final encoded = GrabQueueJson.encode(session.tasks());
      final decoded = GrabQueueJson.decode(encoded);
      expect(decoded.single.targets.length, equals(2));
      expect(GrabQueueJson.decode('not-json'), isEmpty);
    });
  });

  group('ScheduleConflicts, WeekGridPlanner, PeriodScheduleBuilder, Reminders & IcsExport', () {
    test('ScheduleConflicts detects overlapping weeks/periods and ignores odd/even or duplicates', () {
      final odd = IcsEntry(
        name: '高数',
        teacher: '王',
        location: '101',
        day: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: const [1, 3, 5],
      );
      final even = IcsEntry(
        name: '英语',
        teacher: '李',
        location: '202',
        day: 1,
        startPeriod: 2,
        endPeriod: 3,
        weeks: const [2, 4, 6],
      );
      final clash = IcsEntry(
        name: '物理',
        teacher: '张',
        location: '303',
        day: 1,
        startPeriod: 2,
        endPeriod: 4,
        weeks: const [3, 4],
      );
      final dup = IcsEntry(
        name: '高数',
        teacher: '王',
        location: '101',
        day: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: const [1, 3, 5],
      );

      final conflicts = ScheduleConflicts.find([odd, even, clash, dup]);
      // (odd, dup) is skipped as same session; (odd, even) is skipped due to disjoint weeks.
      // Remaining conflicting pairs: (odd, clash)@[3], (even, clash)@[4], (clash, dup)@[3].
      expect(
        conflicts.any((c) => c.firstIndex == 0 && c.secondIndex == 3),
        isFalse,
      );
      expect(
        conflicts.any((c) => c.firstIndex == 0 && c.secondIndex == 1),
        isFalse,
      );
      expect(conflicts.length, equals(3));
      expect(conflicts[0].weeks, equals(const [3]));
      expect(conflicts[1].weeks, equals(const [4]));
      expect(conflicts[2].weeks, equals(const [3]));
    });

    test('WeekGridPlanner assigns minimal lanes per overlap cluster', () {
      final placed = WeekGridPlanner.place([
        IcsEntry(
          name: 'A',
          teacher: '',
          location: '',
          day: 2,
          startPeriod: 1,
          endPeriod: 2,
          weeks: const [1],
        ),
        IcsEntry(
          name: 'B',
          teacher: '',
          location: '',
          day: 2,
          startPeriod: 2,
          endPeriod: 3,
          weeks: const [1],
        ),
        IcsEntry(
          name: 'EveningSingle',
          teacher: '',
          location: '',
          day: 2,
          startPeriod: 9,
          endPeriod: 10,
          weeks: const [1],
        ),
      ]);
      expect(placed[0].laneCount, equals(2));
      expect(placed[1].laneCount, equals(2));
      expect(placed[0].lane, isNot(equals(placed[1].lane)));
      // Disjoint evening cluster must occupy full width (laneCount = 1)!
      expect(placed[2].laneCount, equals(1));
      expect(placed[2].lane, equals(0));
    });

    test('PeriodScheduleBuilder applies bigBreaks override and stops at 24:00', () {
      final periods = PeriodScheduleBuilder.build(
        const PeriodScheduleSpec(
          firstStart: '08:00',
          lessonMinutes: 45,
          breakMinutes: 10,
          morningPeriods: 4,
          periodCount: 4,
          breakOverrides: [
            PeriodBreakOverride(afterPeriod: 2, breakMinutes: 30),
          ],
        ),
      );
      expect(periods.length, equals(4));
      expect(periods[0], equals(const PeriodTime(1, '08:00', '08:45')));
      expect(periods[1], equals(const PeriodTime(2, '08:55', '09:40')));
      // 30-minute big break after period 2 -> period 3 starts at 10:10!
      expect(periods[2], equals(const PeriodTime(3, '10:10', '10:55')));

      final late = PeriodScheduleBuilder.build(
        const PeriodScheduleSpec(
          firstStart: '23:30',
          lessonMinutes: 45,
          periodCount: 3,
        ),
      );
      expect(late, isEmpty);
    });

    test('CourseReminderPlanner caps at limit=60 and IcsExport folds >75 UTF-8 octets cleanly', () {
      final manyWeeks = List<int>.generate(20, (i) => i + 1);
      final entries = [
        for (var d = 1; d <= 5; d++)
          IcsEntry(
            name: '课程$d（含超长建筑与校区说明以验证RFC5545七十五字节多字节折行不截断汉字）',
            teacher: '张\\老师',
            location: '第一教学楼,南翼;30$d室',
            day: d,
            startPeriod: 1,
            endPeriod: 2,
            weeks: manyWeeks,
            weeksText: '1-20周',
          ),
      ];
      final start = SemesterStart(2025, 9, 1);
      final fromEpoch = CivilDate.epochSecondsAt(2025, 9, 1, 0, 0);
      final untilEpoch = fromEpoch + 20 * 7 * 86400;

      final reminders = CourseReminderPlanner.plan(
        entries: entries,
        semesterStart: start,
        periodTimes: IcsExport.defaultPeriodTimes,
        fromEpochSeconds: fromEpoch,
        untilEpochSeconds: untilEpoch,
        limit: 60,
      );
      expect(reminders.length, equals(60));
      expect(reminders.first.id.length, equals(16));

      final ics1 = IcsExport.generate(
        entries: entries.take(1).toList(),
        semesterStart: start,
        nowEpochSeconds: 1760000000,
      );
      final ics2 = IcsExport.generate(
        entries: entries.take(1).toList(),
        semesterStart: start,
        nowEpochSeconds: 1760000000,
      );
      // Deterministic 64-bit FNV-1a UIDs
      expect(ics1, equals(ics2));
      expect(ics1, contains('TZID:Asia/Shanghai'));
      expect(ics1, contains(r'LOCATION:第一教学楼\,南翼\;301室'));

      // Every physical CRLF line must be <= 75 UTF-8 octets AND valid UTF-8!
      for (final rawLine in ics1.split('\r\n')) {
        if (rawLine.isEmpty) continue;
        final octets = utf8.encode(rawLine);
        expect(octets.length, lessThanOrEqualTo(75));
        expect(() => utf8.decode(octets), returnsNormally);
      }
    });
  });
}
