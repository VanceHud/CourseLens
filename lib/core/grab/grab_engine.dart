import '../model/academic_status.dart';
import '../model/grab.dart';

/// 抢课纯状态机（无 timer、无 IO、无平台类型）。
class GrabEngine {
  const GrabEngine([this._config = const GrabConfig()]);

  final GrabConfig _config;

  GrabDecision reduce(GrabState state, GrabEvent event) => switch (event) {
        GrabTimePassed(:final nowEpochSeconds) =>
          _onTimePassed(state, nowEpochSeconds),
        GrabSubmitted() => _onSubmitted(state, event),
        GrabResult() => _onResult(state, event),
        GrabRoundClosed(:final roundId) => _onRoundClosed(state, roundId),
        GrabTaskCancelled(:final taskId) => _onTaskCancelled(state, taskId),
      };

  GrabDecision _onTimePassed(GrabState state, int now) {
    if (state.stopped) return GrabDecision(state: state);

    final commands = <GrabCommand>[];
    var next = state;

    for (final entry in state.outcomes.entries) {
      final key = entry.key;
      final outcome = entry.value;
      if (outcome != GrabOutcome.NEEDS_CONFIRMATION) continue;
      if ((state.nextAttemptAt[key] ?? 0) > now) continue;
      final target = _findTarget(state, key);
      if (target == null) continue;
      final taskId = _taskIdOf(state, key);
      if (taskId == null) continue;
      commands.add(GrabConfirmResult(taskId, target));
      next = next.copyWith(
        nextAttemptAt: {
          ...next.nextAttemptAt,
          key: now + _config.confirmationDelaySeconds,
        },
      );
    }

    final inFlight =
        next.outcomes.values.where((v) => v == GrabOutcome.SUBMITTED).length;
    var slots = _config.maxParallel - inFlight;
    if (slots <= 0) return GrabDecision(state: next, commands: commands);

    for (final task in next.tasks) {
      if (slots <= 0) break;
      if (!task.enabled) continue;

      final startAt = task.startAtEpochSeconds;
      if (startAt != null && now < startAt) continue;

      final current = next.candidateIndex[task.id] ?? 0;
      if (current < 0 || current >= task.targets.length) continue;
      final target = task.targets[current];
      final outcome = next.outcomes[target.key] ?? GrabOutcome.PENDING;

      switch (outcome) {
        case GrabOutcome.SUCCEEDED:
        case GrabOutcome.ALREADY_SELECTED:
        case GrabOutcome.EXHAUSTED:
        case GrabOutcome.FAILED:
        case GrabOutcome.ROUND_CLOSED:
        case GrabOutcome.SUBMITTED:
        case GrabOutcome.NEEDS_CONFIRMATION:
        case GrabOutcome.CONFLICT:
          continue;

        case GrabOutcome.PENDING:
        case GrabOutcome.NO_CAPACITY:
          if ((next.nextAttemptAt[target.key] ?? 0) > now) continue;
          final attempts = next.attempts[target.key] ?? 0;
          final limit = task.mode == GrabMode.SCAVENGE
              ? _config.scavengeMaxAttempts
              : _config.maxAttempts;
          if (attempts >= limit) {
            next = next.copyWith(
              outcomes: {...next.outcomes, target.key: GrabOutcome.EXHAUSTED},
            );
            commands.add(GrabNotify(task.id, false, '${task.name}：达到重试上限'));
            continue;
          }
          commands.add(GrabSubmit(task.id, target));
          slots--;
      }
    }

    return GrabDecision(state: next, commands: commands);
  }

  GrabDecision _onSubmitted(GrabState state, GrabSubmitted event) {
    final target = _findTarget(state, event.targetKey);
    if (target == null) return GrabDecision(state: state);
    final next = state.copyWith(
      outcomes: {...state.outcomes, target.key: GrabOutcome.SUBMITTED},
      attempts: {
        ...state.attempts,
        target.key: (state.attempts[target.key] ?? 0) + 1,
      },
    );
    return GrabDecision(state: next);
  }

  GrabDecision _onResult(GrabState state, GrabResult event) {
    final target = _findTarget(state, event.targetKey);
    if (target == null) return GrabDecision(state: state);
    final task = _taskOf(state, target.key);
    if (task == null) return GrabDecision(state: state);
    final now = event.atEpochSeconds;

    switch (event.status) {
      case AcademicStatus.SUCCESS:
      case AcademicStatus.ALREADY_SELECTED:
        final outcome = event.status == AcademicStatus.SUCCESS
            ? GrabOutcome.SUCCEEDED
            : GrabOutcome.ALREADY_SELECTED;
        final next = state.copyWith(
          outcomes: {...state.outcomes, target.key: outcome},
        );
        return GrabDecision(
          state: next,
          commands: [
            GrabNotify(task.id, true, '${task.name}：已选上 ${target.label}'),
          ],
        );

      case AcademicStatus.RESULT_UNKNOWN:
        final attempts = (state.confirmations[target.key] ?? 0) + 1;
        if (attempts >= _config.maxConfirmations) {
          final next = state.copyWith(
            outcomes: {...state.outcomes, target.key: GrabOutcome.FAILED},
            confirmations: {...state.confirmations, target.key: attempts},
            stopped: true,
            stopReason: AcademicStatus.RESULT_UNKNOWN.name,
          );
          return GrabDecision(
            state: next,
            commands: [
              GrabNotify(
                task.id,
                false,
                '${task.name}：提交结果无法确认，请在「已选课程」里核对后重新加入队列',
              ),
              GrabStopAll(AcademicStatus.RESULT_UNKNOWN.name),
            ],
          );
        }
        final next = state.copyWith(
          outcomes: {
            ...state.outcomes,
            target.key: GrabOutcome.NEEDS_CONFIRMATION,
          },
          confirmations: {...state.confirmations, target.key: attempts},
          nextAttemptAt: {
            ...state.nextAttemptAt,
            target.key: now + _config.confirmationDelaySeconds,
          },
        );
        return GrabDecision(state: next);

      case AcademicStatus.NO_CAPACITY:
        return _onNoCapacity(state, task, target, now);

      case AcademicStatus.CONFLICT:
        return _onConflict(state, task, target, now);

      case AcademicStatus.SESSION_EXPIRED:
      case AcademicStatus.CAPTCHA_REQUIRED:
      case AcademicStatus.HUMAN_VERIFICATION_REQUIRED:
      case AcademicStatus.INVALID_CREDENTIALS:
        final next = state.copyWith(
          stopped: true,
          stopReason: event.status.name,
        );
        return GrabDecision(
          state: next,
          commands: [
            GrabNotify(
              task.id,
              false,
              '${task.name}：${_humanMessage(event.status)}',
            ),
            GrabStopAll(event.status.name),
          ],
        );

      case AcademicStatus.ROUND_CLOSED:
        final next = state.copyWith(
          outcomes: {...state.outcomes, target.key: GrabOutcome.ROUND_CLOSED},
        );
        return GrabDecision(
          state: next,
          commands: [GrabNotify(task.id, false, '${task.name}：选课轮次已关闭')],
        );

      case AcademicStatus.UNTRUSTED_URL:
      case AcademicStatus.INSECURE_TRANSPORT:
      case AcademicStatus.PAGE_CHANGED:
        final next = state.copyWith(
          outcomes: {...state.outcomes, target.key: GrabOutcome.FAILED},
          stopped: true,
          stopReason: event.status.name,
        );
        final detail =
            event.message.trim().isNotEmpty ? event.message : event.status.name;
        return GrabDecision(
          state: next,
          commands: [
            GrabNotify(task.id, false, '${task.name}：$detail'),
            GrabStopAll(event.status.name),
          ],
        );

      default:
        final next = state.copyWith(
          outcomes: {...state.outcomes, target.key: GrabOutcome.PENDING},
          nextAttemptAt: {
            ...state.nextAttemptAt,
            target.key: now + _config.retryDelaySeconds,
          },
        );
        return GrabDecision(state: next);
    }
  }

  GrabDecision _onNoCapacity(
    GrabState state,
    GrabTask task,
    GrabTarget target,
    int now,
  ) {
    final attempts = state.attempts[target.key] ?? 0;
    final limit = task.mode == GrabMode.SCAVENGE
        ? _config.scavengeMaxAttempts
        : _config.maxAttempts;
    final delay = task.mode == GrabMode.SCAVENGE
        ? _config.scavengeDelaySeconds
        : _config.retryDelaySeconds;

    if (attempts >= limit) {
      final next = state.copyWith(
        outcomes: {...state.outcomes, target.key: GrabOutcome.EXHAUSTED},
      );
      return GrabDecision(
        state: next,
        commands: [GrabNotify(task.id, false, '${task.name}：名额已满，已放弃')],
      );
    }
    final next = state.copyWith(
      outcomes: {...state.outcomes, target.key: GrabOutcome.NO_CAPACITY},
      nextAttemptAt: {...state.nextAttemptAt, target.key: now + delay},
    );
    return GrabDecision(state: next);
  }

  GrabDecision _onConflict(
    GrabState state,
    GrabTask task,
    GrabTarget target,
    int now,
  ) {
    final current = state.candidateIndex[task.id] ?? 0;
    final nextIndex = current + 1;
    final canSwitch = !task.requireExactMatch && nextIndex < task.targets.length;

    if (!canSwitch) {
      final next = state.copyWith(
        outcomes: {...state.outcomes, target.key: GrabOutcome.CONFLICT},
      );
      final reason =
          task.requireExactMatch ? '手动指定的时间有冲突' : '全部候选都时间冲突';
      return GrabDecision(
        state: next,
        commands: [GrabNotify(task.id, false, '${task.name}：$reason')],
      );
    }

    final next = state.copyWith(
      outcomes: {...state.outcomes, target.key: GrabOutcome.CONFLICT},
      candidateIndex: {...state.candidateIndex, task.id: nextIndex},
      nextAttemptAt: {
        ...state.nextAttemptAt,
        task.targets[nextIndex].key: now + _config.retryDelaySeconds,
      },
    );
    return GrabDecision(state: next);
  }

  GrabDecision _onRoundClosed(GrabState state, String roundId) {
    var next = state;
    final commands = <GrabCommand>[];
    for (final task in state.tasks) {
      for (final target in task.targets) {
        if (target.roundId != roundId) continue;
        final outcome = next.outcomes[target.key];
        if (outcome == GrabOutcome.SUCCEEDED ||
            outcome == GrabOutcome.ALREADY_SELECTED) {
          continue;
        }
        next = next.copyWith(
          outcomes: {...next.outcomes, target.key: GrabOutcome.ROUND_CLOSED},
        );
      }
      if (task.targets.any((t) => t.roundId == roundId)) {
        commands.add(GrabNotify(task.id, false, '${task.name}：选课轮次已关闭'));
      }
    }
    return GrabDecision(state: next, commands: commands);
  }

  GrabDecision _onTaskCancelled(GrabState state, String taskId) => GrabDecision(
        state: state.copyWith(
          tasks:
              state.tasks.where((t) => t.id != taskId).toList(growable: false),
        ),
      );

  static GrabTarget? _findTarget(GrabState state, String targetKey) {
    for (final task in state.tasks) {
      for (final target in task.targets) {
        if (target.key == targetKey) return target;
      }
    }
    return null;
  }

  static GrabTask? _taskOf(GrabState state, String targetKey) {
    for (final task in state.tasks) {
      if (task.targets.any((t) => t.key == targetKey)) return task;
    }
    return null;
  }

  static String? _taskIdOf(GrabState state, String targetKey) =>
      _taskOf(state, targetKey)?.id;

  static String _humanMessage(AcademicStatus status) => switch (status) {
        AcademicStatus.SESSION_EXPIRED => '登录已失效，需要重新登录',
        AcademicStatus.CAPTCHA_REQUIRED => '需要输入图片验证码',
        AcademicStatus.HUMAN_VERIFICATION_REQUIRED => '需要完成学校的二次验证',
        AcademicStatus.INVALID_CREDENTIALS => '账号或密码不正确',
        _ => status.name,
      };
}
