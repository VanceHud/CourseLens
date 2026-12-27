import '../academic_client.dart';
import '../model/academic_status.dart';
import '../model/grab.dart';
import '../model/selection.dart';

/// 执行抽象抢课命令的端口（便于单测逐拍驱动）。
abstract interface class GrabCommandExecutor {
  Future<List<GrabEvent>> perform(GrabCommand command);
}

/// 将 [GrabCommand] 转换为真实选课/确认请求并把学校返回翻回 [GrabEvent]。
class GrabExecutor implements GrabCommandExecutor {
  GrabExecutor({
    required AcademicClient client,
    required String schoolId,
    required String accountKey,
    required String systemId,
    String scopeId = '',
    required int Function() now,
  })  : _client = client,
        _schoolId = schoolId,
        _accountKey = accountKey,
        _systemId = systemId,
        _scopeId = scopeId,
        _now = now;

  final AcademicClient _client;
  final String _schoolId;
  final String _accountKey;
  final String _systemId;
  final String _scopeId;
  final int Function() _now;

  @override
  Future<List<GrabEvent>> perform(GrabCommand command) => switch (command) {
        GrabSubmit(:final target) => submit(target),
        GrabConfirmResult(:final target) => confirm(target),
        GrabQueryRound(:final roundId) => queryRound(roundId),
        GrabNotify() || GrabStopAll() => Future.value(const <GrabEvent>[]),
      };

  Future<List<GrabEvent>> submit(GrabTarget target) async {
    final sentAt = _now();
    final events = <GrabEvent>[GrabSubmitted(target.key, sentAt)];
    SelectionOutcome outcome;
    try {
      outcome = await _resolveAndSelect(target);
    } on AcademicException catch (error) {
      outcome = SelectionOutcome(error.status, error.message);
    }
    events.add(
      GrabResult(target.key, outcome.status, _now(), outcome.message),
    );
    return events;
  }

  Future<List<GrabEvent>> confirm(GrabTarget target) async {
    final List<SelectedCourse> selected;
    try {
      selected = await _client.loadSelectedCourses(
        schoolId: _schoolId,
        accountKey: _accountKey,
        systemId: _systemId,
      );
    } on AcademicException catch (error) {
      final msg = error.message.trim().isNotEmpty
          ? error.message
          : '无法读取已选课程，结果仍未确认';
      return <GrabEvent>[
        GrabResult(target.key, AcademicStatus.RESULT_UNKNOWN, _now(), msg),
      ];
    }
    final matched = selected.any((course) {
      if (target.teachingClassId.trim().isNotEmpty) {
        return course.sectionId == target.teachingClassId ||
            course.id == target.teachingClassId;
      }
      return course.courseId == target.courseId ||
          course.name == target.courseId;
    });
    return <GrabEvent>[
      GrabResult(
        target.key,
        matched ? AcademicStatus.SUCCESS : AcademicStatus.RESULT_UNKNOWN,
        _now(),
        matched ? '已通过「已选课程」确认选课成功' : '已选列表尚未确认此次结果，请人工核对',
      ),
    ];
  }

  Future<List<GrabEvent>> queryRound(String roundId) async {
    bool open;
    try {
      open = (await _client.loadCourseScopes(
        schoolId: _schoolId,
        accountKey: _accountKey,
        systemId: _systemId,
      ))
          .isNotEmpty;
    } on AcademicException catch (error) {
      if (error.status == AcademicStatus.ROUND_CLOSED) {
        open = false;
      } else {
        return const <GrabEvent>[];
      }
    }
    return open ? const <GrabEvent>[] : <GrabEvent>[GrabRoundClosed(roundId)];
  }

  Future<SelectionOutcome> _resolveAndSelect(GrabTarget target) async {
    if (target.teachingClassId.trim().isNotEmpty) {
      return _client.selectCourse(
        schoolId: _schoolId,
        accountKey: _accountKey,
        systemId: _systemId,
        courseId: target.courseId,
        sectionId: target.teachingClassId,
        scopeId: _scopeId,
        confirmed: true,
      );
    }

    final sections = await _client.listCourseSections(
      schoolId: _schoolId,
      accountKey: _accountKey,
      systemId: _systemId,
      courseId: target.courseId,
      scopeId: _scopeId,
    );
    final teacherLower = target.teacher.trim().toLowerCase();
    final timeLower = target.timeSlot.trim().toLowerCase();
    final candidates = sections.where((s) {
      final okTeacher = teacherLower.isEmpty ||
          s.teacher.toLowerCase().contains(teacherLower);
      final okTime =
          timeLower.isEmpty || s.time.toLowerCase().contains(timeLower);
      return okTeacher && okTime;
    }).toList()
      ..sort(
        (a, b) => (b.remaining ?? -0x3FFFFFFF)
            .compareTo(a.remaining ?? -0x3FFFFFFF),
      );

    if (candidates.isEmpty) {
      return SelectionOutcome(
        AcademicStatus.PAGE_CHANGED,
        '未找到符合「${target.label}」的教学班，请重新在课程列表里指定',
      );
    }
    return _client.selectCourse(
      schoolId: _schoolId,
      accountKey: _accountKey,
      systemId: _systemId,
      courseId: target.courseId,
      sectionId: candidates.first.id,
      scopeId: _scopeId,
      confirmed: true,
    );
  }
}
