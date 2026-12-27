import 'dart:convert';

import '../model/grab.dart';

/// 抢课队列的 JSON 持久化编解码（损坏队列返回空列表，不阻塞启动）。
class GrabQueueJson {
  const GrabQueueJson._();

  static String encode(List<GrabTask> tasks) {
    final list = tasks
        .map(
          (task) => <String, dynamic>{
            'id': task.id,
            'name': task.name,
            'mode': task.mode.name,
            'targets': task.targets
                .map(
                  (t) => <String, dynamic>{
                    'roundId': t.roundId,
                    'courseId': t.courseId,
                    'teachingClassId': t.teachingClassId,
                    'teacher': t.teacher,
                    'timeSlot': t.timeSlot,
                    'priority': t.priority,
                  },
                )
                .toList(growable: false),
            'startAtEpochSeconds': task.startAtEpochSeconds,
            'requireExactMatch': task.requireExactMatch,
            'enabled': task.enabled,
          },
        )
        .toList(growable: false);
    return jsonEncode(list);
  }

  static List<GrabTask> decode(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! List) return const <GrabTask>[];
      final tasks = <GrabTask>[];
      for (final rawTask in decoded) {
        if (rawTask is! Map) continue;
        final map = Map<String, dynamic>.from(rawTask);
        final id = map['id'] is String ? map['id'] as String : '';
        final name = map['name'] is String ? map['name'] as String : '';
        final rawTargets = map['targets'];
        if (id.trim().isEmpty || rawTargets is! List) continue;

        final targets = <GrabTarget>[];
        for (final rawTarget in rawTargets) {
          if (rawTarget is! Map) continue;
          final tm = Map<String, dynamic>.from(rawTarget);
          final roundId = tm['roundId'];
          final courseId = tm['courseId'];
          final teachingClassId = tm['teachingClassId'];
          if (roundId is! String ||
              courseId is! String ||
              teachingClassId is! String) {
            continue;
          }
          targets.add(
            GrabTarget(
              roundId: roundId,
              courseId: courseId,
              teachingClassId: teachingClassId,
              teacher: tm['teacher'] is String ? tm['teacher'] as String : '',
              timeSlot:
                  tm['timeSlot'] is String ? tm['timeSlot'] as String : '',
              priority: tm['priority'] is num ? (tm['priority'] as num).toInt() : 0,
            ),
          );
        }
        if (targets.isEmpty) continue;

        final modeStr = map['mode'] is String ? map['mode'] as String : '';
        final mode = GrabMode.tryParse(modeStr) ?? GrabMode.IMMEDIATE;

        final rawStartAt = map['startAtEpochSeconds'];
        final startAt = rawStartAt is num ? rawStartAt.toInt() : null;
        final requireExact = map['requireExactMatch'] is bool
            ? map['requireExactMatch'] as bool
            : false;
        final enabled =
            map['enabled'] is bool ? map['enabled'] as bool : true;

        tasks.add(
          GrabTask(
            id: id,
            name: name,
            mode: mode,
            targets: targets,
            startAtEpochSeconds: startAt,
            requireExactMatch: requireExact,
            enabled: enabled,
          ),
        );
      }
      return tasks;
    } catch (_) {
      return const <GrabTask>[];
    }
  }
}
