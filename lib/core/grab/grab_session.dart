import '../model/grab.dart';
import 'grab_commands.dart';
import 'grab_engine.dart';
import 'grab_executor.dart';
import 'grab_runner.dart';

/// 有状态抢课会话封装（维护队列顺序、启停、模式切换与逐拍推进）。
class GrabSession {
  GrabSession({
    required GrabEngine engine,
    required GrabCommandExecutor executor,
  }) : _runner = GrabRunner(engine: engine, executor: executor);

  static const Set<GrabOutcome> _settledOutcomes = {
    GrabOutcome.SUCCEEDED,
    GrabOutcome.ALREADY_SELECTED,
    GrabOutcome.EXHAUSTED,
    GrabOutcome.FAILED,
    GrabOutcome.ROUND_CLOSED,
  };

  final GrabRunner _runner;
  GrabState _state = GrabState(tasks: const []);

  Future<GrabTick> advance(int nowEpochSeconds) async {
    final tick = await _runner.tick(_state, nowEpochSeconds);
    _state = tick.state;
    return tick;
  }

  GrabSnapshotView snapshot() => GrabStates.snapshot(_state);

  int taskCount() => _state.tasks.length;

  bool isStopped() => _state.stopped;

  String stopReason() => _state.stopReason;

  int settledCount() =>
      _state.outcomes.values.where(_settledOutcomes.contains).length;

  bool addTask(GrabTask task) {
    if (_state.stopped) return false;
    final existing = _state.tasks.any((t) => t.id == task.id);
    _state = _state.copyWith(
      tasks: [..._state.tasks.where((t) => t.id != task.id), task],
    );
    return !existing;
  }

  bool removeTarget(GrabTarget target) {
    GrabTask? owner;
    for (final task in _state.tasks) {
      if (task.targets.any((c) => c.key == target.key)) {
        owner = task;
        break;
      }
    }
    if (owner == null) return false;
    final remaining =
        owner.targets.where((c) => c.key != target.key).toList(growable: false);
    if (remaining.isEmpty) {
      _state = _state.copyWith(
        tasks: _state.tasks
            .where((t) => t.id != owner!.id)
            .toList(growable: false),
      );
    } else {
      _state = _state.copyWith(
        tasks: _state.tasks
            .map(
              (t) => t.id == owner!.id ? t.copyWith(targets: remaining) : t,
            )
            .toList(growable: false),
      );
    }
    return true;
  }

  bool removeTask(String taskId) {
    if (_state.tasks.every((t) => t.id != taskId)) return false;
    _state = _state.copyWith(
      tasks: _state.tasks.where((t) => t.id != taskId).toList(growable: false),
    );
    return true;
  }

  bool moveTask(String taskId, int offset) {
    final index = _state.tasks.indexWhere((t) => t.id == taskId);
    if (index < 0) return false;
    final target = index + offset;
    if (target < 0 || target >= _state.tasks.length) return false;
    final reordered = [..._state.tasks];
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    _state = _state.copyWith(tasks: reordered);
    return true;
  }

  bool setTaskEnabled(String taskId, bool enabled) {
    if (_state.tasks.every((t) => t.id != taskId)) return false;
    _state = _state.copyWith(
      tasks: _state.tasks
          .map((t) => t.id == taskId ? t.copyWith(enabled: enabled) : t)
          .toList(growable: false),
    );
    return true;
  }

  bool setTaskMode(String taskId, GrabMode mode) {
    GrabTask? found;
    for (final t in _state.tasks) {
      if (t.id == taskId) {
        found = t;
        break;
      }
    }
    if (found == null) return false;
    final targetKeys = found.targets.map((t) => t.key).toSet();
    _state = _state.copyWith(
      tasks: _state.tasks
          .map((t) => t.id == taskId ? t.copyWith(mode: mode) : t)
          .toList(growable: false),
      attempts: {
        for (final e in _state.attempts.entries)
          if (!targetKeys.contains(e.key)) e.key: e.value,
      },
      nextAttemptAt: {
        for (final e in _state.nextAttemptAt.entries)
          if (!targetKeys.contains(e.key)) e.key: e.value,
      },
    );
    return true;
  }

  bool setTaskStartAt(String taskId, int? epochSeconds) {
    if (_state.tasks.every((t) => t.id != taskId)) return false;
    _state = _state.copyWith(
      tasks: _state.tasks
          .map(
            (t) =>
                t.id == taskId ? t.copyWith(startAtEpochSeconds: epochSeconds) : t,
          )
          .toList(growable: false),
    );
    return true;
  }

  void clear() {
    _state = GrabState(tasks: const []);
  }

  void restore(List<GrabTask> tasks) {
    _state = GrabState(
      tasks: tasks.map((t) => t.copyWith(enabled: true)).toList(growable: false),
    );
  }

  List<GrabTask> tasks() => _state.tasks;
}
