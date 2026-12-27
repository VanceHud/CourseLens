import '../model/grab.dart';

/// 抽象抢课命令的可读描述与类型辅助。
class GrabCommands {
  const GrabCommands._();

  static String describe(GrabCommand command) => switch (command) {
        GrabSubmit(:final target) => '提交选课：${target.label}',
        GrabConfirmResult(:final target) => '查询确认结果：${target.label}',
        GrabQueryRound(:final roundId) => '查询轮次状态：$roundId',
        GrabNotify(:final succeeded, :final message) =>
          succeeded ? '成功：$message' : '失败：$message',
        GrabStopAll(:final reason) => '停止全部任务：$reason',
      };

  static bool isSubmission(GrabCommand command) => command is GrabSubmit;

  static bool isNotification(GrabCommand command) => command is GrabNotify;

  static bool isSuccessNotification(GrabCommand command) =>
      command is GrabNotify && command.succeeded;

  static String label(GrabTarget target) => target.label;
}

/// 抢课状态的构造与扁平快照投影。
class GrabStates {
  const GrabStates._();

  static const Set<GrabOutcome> _settledOutcomes = {
    GrabOutcome.SUCCEEDED,
    GrabOutcome.ALREADY_SELECTED,
    GrabOutcome.EXHAUSTED,
    GrabOutcome.FAILED,
    GrabOutcome.ROUND_CLOSED,
  };

  static GrabState empty() => GrabState(tasks: const []);

  static GrabState withTask(GrabState state, GrabTask task) =>
      state.copyWith(tasks: [...state.tasks, task]);

  static GrabSnapshotView snapshot(GrabState state) {
    final candidates = <GrabCandidateView>[];
    for (final task in state.tasks) {
      for (final target in task.targets) {
        candidates.add(
          GrabCandidateView(
            key: target.key,
            course: target.courseId,
            label: target.label,
            outcomeName:
                (state.outcomes[target.key] ?? GrabOutcome.PENDING).name,
          ),
        );
      }
    }

    final tasks = <GrabTaskView>[];
    for (var i = 0; i < state.tasks.length; i++) {
      final task = state.tasks[i];
      var succeededCount = 0;
      var settledCount = 0;
      for (final target in task.targets) {
        final o = state.outcomes[target.key];
        if (o == GrabOutcome.SUCCEEDED || o == GrabOutcome.ALREADY_SELECTED) {
          succeededCount++;
        }
        if (o != null && _settledOutcomes.contains(o)) {
          settledCount++;
        }
      }
      tasks.add(
        GrabTaskView(
          id: task.id,
          name: task.name,
          mode: task.mode,
          startAtEpochSeconds: task.startAtEpochSeconds,
          enabled: task.enabled,
          candidateCount: task.targets.length,
          succeededCount: succeededCount,
          settledCount: settledCount,
          canMoveUp: i > 0,
          canMoveDown: i < state.tasks.length - 1,
        ),
      );
    }

    return GrabSnapshotView(
      taskCount: state.tasks.length,
      candidates: candidates,
      stopped: state.stopped,
      stopReason: state.stopReason,
      tasks: tasks,
    );
  }
}

/// 候选目标在界面上的扁平投影。
class GrabCandidateView {
  const GrabCandidateView({
    required this.key,
    required this.course,
    required this.label,
    required this.outcomeName,
  });

  final String key;
  final String course;
  final String label;
  final String outcomeName;
}

/// 抢课任务在界面上的扁平投影。
class GrabTaskView {
  const GrabTaskView({
    required this.id,
    required this.name,
    required this.mode,
    required this.startAtEpochSeconds,
    required this.enabled,
    required this.candidateCount,
    required this.succeededCount,
    required this.settledCount,
    required this.canMoveUp,
    required this.canMoveDown,
  });

  final String id;
  final String name;
  final GrabMode mode;
  final int? startAtEpochSeconds;
  final bool enabled;
  final int candidateCount;
  final int succeededCount;
  final int settledCount;
  final bool canMoveUp;
  final bool canMoveDown;

  String get modeName => mode.name;
}

/// 抢课队列界面快照。
class GrabSnapshotView {
  GrabSnapshotView({
    required this.taskCount,
    required List<GrabCandidateView> candidates,
    required this.stopped,
    required this.stopReason,
    List<GrabTaskView> tasks = const [],
  })  : candidates = List.unmodifiable(candidates),
        tasks = List.unmodifiable(tasks);

  final int taskCount;
  final List<GrabCandidateView> candidates;
  final bool stopped;
  final String stopReason;
  final List<GrabTaskView> tasks;
}
