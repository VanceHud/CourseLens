import 'academic_status.dart';

/// 抢课任务的模式。
enum GrabMode {
  /// 立即执行：现在就有位置，拼手速。
  IMMEDIATE,

  /// 定时任务：到点自动开始提交。
  SCHEDULED,

  /// 捡漏：盯着满员的课，有人退就顶上。
  SCAVENGE;

  /// 按线上/持久化使用的名称（如 `'SCHEDULED'`）解析，未知值返回 `null`。
  static GrabMode? tryParse(String name) {
    for (final mode in values) {
      if (mode.name == name) return mode;
    }
    return null;
  }
}

/// 一个抢课候选目标。
class GrabTarget {
  const GrabTarget({
    required this.roundId,
    required this.courseId,
    required this.teachingClassId,
    this.teacher = '',
    this.timeSlot = '',
    this.priority = 0,
  });

  final String roundId;
  final String courseId;
  final String teachingClassId;
  final String teacher;
  final String timeSlot;
  final int priority;

  String get key => '$roundId|$teachingClassId|$priority';

  String get label => [courseId, teacher, timeSlot]
      .where((e) => e.trim().isNotEmpty)
      .join(' / ');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabTarget &&
          roundId == other.roundId &&
          courseId == other.courseId &&
          teachingClassId == other.teachingClassId &&
          teacher == other.teacher &&
          timeSlot == other.timeSlot &&
          priority == other.priority;

  @override
  int get hashCode => Object.hash(
        roundId,
        courseId,
        teachingClassId,
        teacher,
        timeSlot,
        priority,
      );
}

/// 一个抢课任务。
class GrabTask {
  GrabTask({
    required this.id,
    required this.name,
    required this.mode,
    required List<GrabTarget> targets,
    this.startAtEpochSeconds,
    this.requireExactMatch = false,
    this.enabled = true,
  }) : targets = List.unmodifiable(targets);

  final String id;
  final String name;
  final GrabMode mode;
  final List<GrabTarget> targets;
  final int? startAtEpochSeconds;
  final bool requireExactMatch;
  final bool enabled;

  GrabTask copyWith({
    String? id,
    String? name,
    GrabMode? mode,
    List<GrabTarget>? targets,
    Object? startAtEpochSeconds = _unset,
    bool? requireExactMatch,
    bool? enabled,
  }) =>
      GrabTask(
        id: id ?? this.id,
        name: name ?? this.name,
        mode: mode ?? this.mode,
        targets: targets ?? this.targets,
        startAtEpochSeconds: identical(startAtEpochSeconds, _unset)
            ? this.startAtEpochSeconds
            : startAtEpochSeconds as int?,
        requireExactMatch: requireExactMatch ?? this.requireExactMatch,
        enabled: enabled ?? this.enabled,
      );

  static const Object _unset = Object();
}

/// 单个目标的最终结局。
enum GrabOutcome {
  PENDING,
  SUBMITTED,
  SUCCEEDED,
  NO_CAPACITY,
  CONFLICT,
  ALREADY_SELECTED,
  NEEDS_CONFIRMATION,
  ROUND_CLOSED,
  EXHAUSTED,
  FAILED,
}

/// 抢课引擎的全部不可变状态。
class GrabState {
  GrabState({
    required List<GrabTask> tasks,
    Map<String, GrabOutcome> outcomes = const {},
    Map<String, int> attempts = const {},
    Map<String, int> nextAttemptAt = const {},
    Map<String, int> candidateIndex = const {},
    Map<String, int> confirmations = const {},
    this.stopped = false,
    this.stopReason = '',
  })  : tasks = List.unmodifiable(tasks),
        outcomes = Map.unmodifiable(outcomes),
        attempts = Map.unmodifiable(attempts),
        nextAttemptAt = Map.unmodifiable(nextAttemptAt),
        candidateIndex = Map.unmodifiable(candidateIndex),
        confirmations = Map.unmodifiable(confirmations);

  final List<GrabTask> tasks;
  final Map<String, GrabOutcome> outcomes;
  final Map<String, int> attempts;
  final Map<String, int> nextAttemptAt;
  final Map<String, int> candidateIndex;
  final Map<String, int> confirmations;
  final bool stopped;
  final String stopReason;

  GrabState copyWith({
    List<GrabTask>? tasks,
    Map<String, GrabOutcome>? outcomes,
    Map<String, int>? attempts,
    Map<String, int>? nextAttemptAt,
    Map<String, int>? candidateIndex,
    Map<String, int>? confirmations,
    bool? stopped,
    String? stopReason,
  }) =>
      GrabState(
        tasks: tasks ?? this.tasks,
        outcomes: outcomes ?? this.outcomes,
        attempts: attempts ?? this.attempts,
        nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
        candidateIndex: candidateIndex ?? this.candidateIndex,
        confirmations: confirmations ?? this.confirmations,
        stopped: stopped ?? this.stopped,
        stopReason: stopReason ?? this.stopReason,
      );
}

/// 抢课引擎的可调参数。
class GrabConfig {
  const GrabConfig({
    this.maxParallel = 2,
    this.retryDelaySeconds = 3,
    this.maxAttempts = 6,
    this.scavengeMaxAttempts = 120,
    this.scavengeDelaySeconds = 10,
    this.confirmationDelaySeconds = 2,
    this.maxConfirmations = 4,
  });

  final int maxParallel;
  final int retryDelaySeconds;
  final int maxAttempts;
  final int scavengeMaxAttempts;
  final int scavengeDelaySeconds;
  final int confirmationDelaySeconds;
  final int maxConfirmations;
}

/// 引擎输出的抽象动作。驱动层负责把它们变成真实请求。
sealed class GrabCommand {
  const GrabCommand();
}

final class GrabQueryRound extends GrabCommand {
  const GrabQueryRound(this.roundId);
  final String roundId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabQueryRound && roundId == other.roundId;

  @override
  int get hashCode => roundId.hashCode;
}

final class GrabSubmit extends GrabCommand {
  const GrabSubmit(this.taskId, this.target);
  final String taskId;
  final GrabTarget target;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabSubmit && taskId == other.taskId && target == other.target;

  @override
  int get hashCode => Object.hash(taskId, target);
}

final class GrabConfirmResult extends GrabCommand {
  const GrabConfirmResult(this.taskId, this.target);
  final String taskId;
  final GrabTarget target;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabConfirmResult &&
          taskId == other.taskId &&
          target == other.target;

  @override
  int get hashCode => Object.hash(taskId, target);
}

final class GrabNotify extends GrabCommand {
  const GrabNotify(this.taskId, this.succeeded, this.message);
  final String taskId;
  final bool succeeded;
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabNotify &&
          taskId == other.taskId &&
          succeeded == other.succeeded &&
          message == other.message;

  @override
  int get hashCode => Object.hash(taskId, succeeded, message);
}

final class GrabStopAll extends GrabCommand {
  const GrabStopAll(this.reason);
  final String reason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabStopAll && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

/// 驱动层喂给引擎的事件。
sealed class GrabEvent {
  const GrabEvent();
}

final class GrabTimePassed extends GrabEvent {
  const GrabTimePassed(this.nowEpochSeconds);
  final int nowEpochSeconds;
}

final class GrabSubmitted extends GrabEvent {
  const GrabSubmitted(this.targetKey, this.atEpochSeconds);
  final String targetKey;
  final int atEpochSeconds;
}

final class GrabResult extends GrabEvent {
  const GrabResult(
    this.targetKey,
    this.status,
    this.atEpochSeconds, [
    this.message = '',
  ]);
  final String targetKey;
  final AcademicStatus status;
  final int atEpochSeconds;
  final String message;
}

final class GrabRoundClosed extends GrabEvent {
  const GrabRoundClosed(this.roundId);
  final String roundId;
}

final class GrabTaskCancelled extends GrabEvent {
  const GrabTaskCancelled(this.taskId);
  final String taskId;
}

/// `GrabEngine.reduce` 的返回值。
class GrabDecision {
  GrabDecision({
    required this.state,
    List<GrabCommand> commands = const [],
  }) : commands = List.unmodifiable(commands);

  final GrabState state;
  final List<GrabCommand> commands;
}
