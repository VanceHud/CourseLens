import 'dart:collection';

import '../model/grab.dart';
import 'grab_commands.dart';
import 'grab_engine.dart';
import 'grab_executor.dart';

/// 一次「推进一拍」的结果通知。
class GrabNotification {
  const GrabNotification(this.succeeded, this.message);

  final bool succeeded;
  final String message;
}

/// 一次「推进一拍」的结果。
class GrabTick {
  GrabTick({
    required this.state,
    required List<String> log,
    required List<GrabNotification> notifications,
  })  : log = List.unmodifiable(log),
        notifications = List.unmodifiable(notifications);

  final GrabState state;
  final List<String> log;
  final List<GrabNotification> notifications;
}

/// 抢课驱动层：单拍推进「引擎决策 -> 执行命令 -> 回灌结果 -> 新状态」。
class GrabRunner {
  GrabRunner({
    required GrabEngine engine,
    required GrabCommandExecutor executor,
    int maxCommandsPerTick = 16,
  })  : _engine = engine,
        _executor = executor,
        _maxCommandsPerTick = maxCommandsPerTick;

  final GrabEngine _engine;
  final GrabCommandExecutor _executor;
  final int _maxCommandsPerTick;

  Future<GrabTick> tick(GrabState state, int nowEpochSeconds) async {
    var current = state;
    final log = <String>[];
    final notifications = <GrabNotification>[];

    final decision = _engine.reduce(current, GrabTimePassed(nowEpochSeconds));
    current = decision.state;
    final queue = Queue<GrabCommand>.of(decision.commands);
    var processed = 0;

    while (queue.isNotEmpty && processed < _maxCommandsPerTick) {
      processed++;
      final command = queue.removeFirst();
      switch (command) {
        case GrabNotify(:final succeeded, :final message):
          log.add(GrabCommands.describe(command));
          notifications.add(GrabNotification(succeeded, message));

        case GrabStopAll():
          log.add(GrabCommands.describe(command));

        default:
          if (current.stopped) {
            log.add('已停止，跳过：${GrabCommands.describe(command)}');
            continue;
          }
          log.add(GrabCommands.describe(command));
          final events = await _executor.perform(command);
          for (final event in events) {
            final next = _engine.reduce(current, event);
            current = next.state;
            queue.addAll(next.commands);
          }
      }
    }
    if (queue.isNotEmpty) {
      log.add('已达单拍命令上限（$_maxCommandsPerTick），剩余 ${queue.length} 条留到下一拍');
    }
    return GrabTick(
      state: current,
      log: log,
      notifications: notifications,
    );
  }
}
