import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

/// 抢课执行引擎通道（本机前台轮询 vs 云端 Durable Object 托管）。
enum GrabEngineChannel { local, cloud }

/// 候选教学班状态筛选维度。
enum GrabCandidateFilter { all, succeeded, active, attention }

/// 执行流水日志语义级别。
enum GrabLogLevel { info, success, warning, error }

/// 执行流水日志筛选维度。
enum GrabLogFilter { all, success, warning, error }

/// 定时开抢快捷时间预设项（由定时弹窗与入队弹窗共享）。
@immutable
class GrabSchedulePreset {
  const GrabSchedulePreset({
    required this.label,
    required this.targetTime,
  });

  final String label;
  final DateTime targetTime;
}

/// 生成统一的定时开抢快捷预设列表（+10 分钟 / +30 分钟 / 次日 08:30 / 次日 12:30）。
List<GrabSchedulePreset> buildGrabSchedulePresets(DateTime refNow) {
  final nextDay = refNow.add(const Duration(days: 1));
  return <GrabSchedulePreset>[
    GrabSchedulePreset(
      label: '+10 分钟',
      targetTime: refNow.add(const Duration(minutes: 10)).copyWith(
            second: 0,
            millisecond: 0,
            microsecond: 0,
          ),
    ),
    GrabSchedulePreset(
      label: '+30 分钟',
      targetTime: refNow.add(const Duration(minutes: 30)).copyWith(
            second: 0,
            millisecond: 0,
            microsecond: 0,
          ),
    ),
    GrabSchedulePreset(
      label: '次日 08:30',
      targetTime: DateTime(nextDay.year, nextDay.month, nextDay.day, 8, 30),
    ),
    GrabSchedulePreset(
      label: '次日 12:30',
      targetTime: DateTime(nextDay.year, nextDay.month, nextDay.day, 12, 30),
    ),
  ];
}

/// 判断两个时间是否在分钟精度上匹配（用于高亮命中的预设胶囊）。
bool isSameGrabMinute(DateTime a, DateTime b) {
  return a.year == b.year &&
      a.month == b.month &&
      a.day == b.day &&
      a.hour == b.hour &&
      a.minute == b.minute;
}

/// 抢课模式视觉与语义元数据。
@immutable
class GrabModeVisual {
  const GrabModeVisual({
    required this.label,
    required this.shortLabel,
    required this.description,
    required this.color,
    required this.icon,
  });

  final String label;
  final String shortLabel;
  final String description;
  final Color color;
  final IconData icon;
}

/// 返回 [GrabMode] 对应的统一语义色、图标与策略说明。
GrabModeVisual grabModeVisual(GrabMode mode) {
  return switch (mode) {
    GrabMode.IMMEDIATE => const GrabModeVisual(
        label: '立即执行',
        shortLabel: '立即',
        description:
            '启动队列后立即提交选课；若网络超时落入 RESULT_UNKNOWN，状态机将自动只查已选名单而不盲目重发写包。',
        color: CourseLensTheme.tealAccent,
        icon: LucideIcons.zap,
      ),
    GrabMode.SCHEDULED => const GrabModeVisual(
        label: '定时开抢',
        shortLabel: '定时',
        description: '到达设定时刻前静默倒计时，到点自动发起首轮提交，随时可点击时间芯片微调时刻。',
        color: CourseLensTheme.warningAmber,
        icon: LucideIcons.clock,
      ),
    GrabMode.SCAVENGE => const GrabModeVisual(
        label: '满员捡漏',
        shortLabel: '捡漏',
        description: '针对当前满员教学班低频礼貌轮询（默认间隔 10 秒），一旦有人退课释放余量立即补位。',
        color: CourseLensTheme.successGreen,
        icon: LucideIcons.radar,
      ),
  };
}

String formatGrabEpoch(int epochSeconds) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$m-$d $hh:$mm';
}

String formatGrabFullDateTime(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d $hh:$mm';
}

/// 生成定时开抢相对倒计时或就绪态标签，返回 `(label, isReady)`。
(String, bool) formatGrabCountdown(int startAtEpochSeconds, DateTime now) {
  final nowSec = now.millisecondsSinceEpoch ~/ 1000;
  final diff = startAtEpochSeconds - nowSec;
  if (diff <= 0) {
    return ('已到点 · 就绪', true);
  }
  if (diff < 60) {
    return ('约 $diff 秒后开抢', false);
  }
  final totalMinutes = (diff + 59) ~/ 60;
  if (totalMinutes < 60) {
    return ('$totalMinutes 分钟后开抢', false);
  }
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours < 24) {
    return (mins == 0 ? '$hours 小时后开抢' : '$hours 小时 $mins 分后', false);
  }
  final days = hours ~/ 24;
  final remHours = hours % 24;
  return (remHours == 0 ? '$days 天后开抢' : '$days 天 $remHours 小时后', false);
}

String grabModeLabel(GrabMode mode, int? startAt) {
  return switch (mode) {
    GrabMode.IMMEDIATE => '立即执行',
    GrabMode.SCAVENGE => '满员捡漏',
    GrabMode.SCHEDULED =>
      startAt == null ? '定时开抢' : '定时 ${formatGrabEpoch(startAt)}',
  };
}

String cloudGrabModeLabel(String modeName, int? startAt) {
  final mode = GrabMode.tryParse(modeName);
  return mode == null ? modeName : grabModeLabel(mode, startAt);
}

/// 候选教学班结果的视觉语义映射。
@immutable
class GrabOutcomeVisual {
  const GrabOutcomeVisual({
    required this.label,
    required this.shortLabel,
    required this.color,
    required this.icon,
    required this.category,
  });

  final String label;
  final String shortLabel;
  final Color color;
  final IconData icon;
  final GrabCandidateFilter category;
}

GrabOutcomeVisual grabOutcomeVisual(String outcomeName) {
  return switch (outcomeName.toUpperCase()) {
    'SUCCEEDED' => const GrabOutcomeVisual(
        label: '已抢入',
        shortLabel: '已抢入',
        color: CourseLensTheme.successGreen,
        icon: LucideIcons.circleCheck,
        category: GrabCandidateFilter.succeeded,
      ),
    'ALREADY_SELECTED' => const GrabOutcomeVisual(
        label: '已在已选名单',
        shortLabel: '已在已选',
        color: CourseLensTheme.successGreen,
        icon: LucideIcons.badgeCheck,
        category: GrabCandidateFilter.succeeded,
      ),
    'NEEDS_CONFIRMATION' => const GrabOutcomeVisual(
        label: '待核实（仅查已选，禁重发写包）',
        shortLabel: '待核实',
        color: CourseLensTheme.warningAmber,
        icon: LucideIcons.shieldAlert,
        category: GrabCandidateFilter.attention,
      ),
    'SUBMITTED' => const GrabOutcomeVisual(
        label: '提交中',
        shortLabel: '提交中',
        color: CourseLensTheme.tealAccent,
        icon: LucideIcons.send,
        category: GrabCandidateFilter.active,
      ),
    'NO_CAPACITY' => const GrabOutcomeVisual(
        label: '暂无余量，等待下一拍',
        shortLabel: '暂无余量',
        color: CourseLensTheme.tealAccent,
        icon: LucideIcons.radar,
        category: GrabCandidateFilter.active,
      ),
    'CONFLICT' => const GrabOutcomeVisual(
        label: '时间冲突',
        shortLabel: '时间冲突',
        color: CourseLensTheme.dangerRed,
        icon: LucideIcons.calendarX,
        category: GrabCandidateFilter.attention,
      ),
    'ROUND_CLOSED' => const GrabOutcomeVisual(
        label: '轮次未开放/已关闭',
        shortLabel: '轮次关闭',
        color: CourseLensTheme.dangerRed,
        icon: LucideIcons.lock,
        category: GrabCandidateFilter.attention,
      ),
    'EXHAUSTED' => const GrabOutcomeVisual(
        label: '已达重试上限',
        shortLabel: '达上限',
        color: CourseLensTheme.dangerRed,
        icon: LucideIcons.circleX,
        category: GrabCandidateFilter.attention,
      ),
    'FAILED' => const GrabOutcomeVisual(
        label: '停止/失败',
        shortLabel: '已失败',
        color: CourseLensTheme.dangerRed,
        icon: LucideIcons.circleAlert,
        category: GrabCandidateFilter.attention,
      ),
    _ => const GrabOutcomeVisual(
        label: '排队待命',
        shortLabel: '排队待命',
        color: Colors.blueGrey,
        icon: LucideIcons.clock,
        category: GrabCandidateFilter.active,
      ),
  };
}

/// 将扁平候选列表按任务顺序映射回各个任务（与 [GrabStates.snapshot] 一一对应）。
Map<String, List<GrabCandidateView>> groupCandidatesByTask(
  GrabSnapshotView snap,
) {
  final map = <String, List<GrabCandidateView>>{};
  var offset = 0;
  for (final task in snap.tasks) {
    final end = (offset + task.candidateCount).clamp(0, snap.candidates.length);
    if (offset <= end) {
      map[task.id] = snap.candidates.sublist(offset, end);
    } else {
      map[task.id] = const <GrabCandidateView>[];
    }
    offset = end;
  }
  return map;
}

/// 驾驶舱核心计数摘要（兼容本机快照与云端快照）。
@immutable
class GrabMetricsSummary {
  const GrabMetricsSummary({
    required this.totalTasks,
    required this.enabledTasks,
    required this.succeededCount,
    required this.activeCount,
    required this.attentionCount,
    required this.totalCandidates,
    required this.running,
    required this.stopped,
    required this.stopReason,
  });

  final int totalTasks;
  final int enabledTasks;
  final int succeededCount;
  final int activeCount;
  final int attentionCount;
  final int totalCandidates;
  final bool running;
  final bool stopped;
  final String stopReason;

  factory GrabMetricsSummary.fromLocal({
    required GrabSnapshotView snap,
    required bool running,
  }) {
    var succeeded = 0;
    var active = 0;
    var attention = 0;
    for (final c in snap.candidates) {
      switch (grabOutcomeVisual(c.outcomeName).category) {
        case GrabCandidateFilter.succeeded:
          succeeded++;
        case GrabCandidateFilter.active:
          active++;
        case GrabCandidateFilter.attention:
          attention++;
        case GrabCandidateFilter.all:
          break;
      }
    }
    return GrabMetricsSummary(
      totalTasks: snap.taskCount,
      enabledTasks: snap.tasks.where((t) => t.enabled).length,
      succeededCount: succeeded,
      activeCount: active,
      attentionCount: attention,
      totalCandidates: snap.candidates.length,
      running: running,
      stopped: snap.stopped,
      stopReason: snap.stopReason,
    );
  }

  factory GrabMetricsSummary.fromCloud(CloudGrabSnapshot? cloud) {
    final tasks = cloud?.tasks ?? const <CloudGrabTaskView>[];
    var succeeded = 0;
    var active = 0;
    var attention = 0;
    var totalTargets = 0;

    for (final task in tasks) {
      if (task.targets.isEmpty) {
        totalTargets++;
        if (task.done) {
          succeeded++;
        } else if (task.enabled) {
          active++;
        }
        continue;
      }
      for (final target in task.targets) {
        totalTargets++;
        switch (grabOutcomeVisual(target.outcome).category) {
          case GrabCandidateFilter.succeeded:
            succeeded++;
          case GrabCandidateFilter.active:
            active++;
          case GrabCandidateFilter.attention:
            attention++;
          case GrabCandidateFilter.all:
            break;
        }
      }
    }

    return GrabMetricsSummary(
      totalTasks: tasks.length,
      enabledTasks: tasks.where((t) => t.enabled).length,
      succeededCount: succeeded,
      activeCount: active,
      attentionCount: attention,
      totalCandidates: totalTargets,
      running: cloud?.running ?? false,
      stopped: cloud?.stopped ?? false,
      stopReason: cloud?.stopReason ?? '',
    );
  }
}

/// 归类单条执行日志的语义级别（先判错误与警告，避免「仅查已选」被误判为成功）。
GrabLogLevel classifyGrabLog(String line) {
  if (line.contains('失败') ||
      line.contains('冲突') ||
      line.contains('熔断') ||
      line.contains('异常') ||
      line.contains('错误')) {
    return GrabLogLevel.error;
  }
  if (line.contains('超时') ||
      line.contains('待核实') ||
      line.contains('暂停') ||
      line.contains('停机') ||
      line.contains('停止全部任务') ||
      line.contains('未决') ||
      line.contains('RESULT_UNKNOWN')) {
    return GrabLogLevel.warning;
  }
  if (line.contains('成功') ||
      line.contains('已抢入') ||
      line.contains('已选') ||
      line.contains('完成')) {
    return GrabLogLevel.success;
  }
  return GrabLogLevel.info;
}

Color grabLogLevelColor(GrabLogLevel level, CourseLensColors cl) {
  return switch (level) {
    GrabLogLevel.success => cl.success,
    GrabLogLevel.warning => cl.warning,
    GrabLogLevel.error => cl.danger,
    GrabLogLevel.info => cl.teal,
  };
}

String grabLogLevelLabel(GrabLogLevel level) {
  return switch (level) {
    GrabLogLevel.success => '成功',
    GrabLogLevel.warning => '警告',
    GrabLogLevel.error => '错误',
    GrabLogLevel.info => '执行',
  };
}

/// 拆解 `[HH:mm:ss] 正文` 日志前缀，便于等宽时间戳与正文分层排版。
(String?, String) splitGrabLogTimestamp(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('[')) {
    final end = trimmed.indexOf(']');
    if (end > 1 && end <= 12) {
      final ts = trimmed.substring(1, end).trim();
      final body = trimmed.substring(end + 1).trim();
      return (ts, body.isEmpty ? trimmed : body);
    }
  }
  return (null, trimmed);
}

/// 实连模式下发起本机抢课写操作前的二次确认保护（红线不可绕过）。
Future<bool> confirmLocalGrabWriteAction(
  BuildContext context,
  AppController controller, {
  required bool isContinuousLoop,
  required int taskCount,
}) async {
  if (controller.isDemoMode) return true;
  final confirmed = await showGlassConfirmDialog(
    context: context,
    icon: LucideIcons.shieldAlert,
    iconColor: context.liquidGlass.systemOrange,
    title: isContinuousLoop ? '确认启动真实教务抢课轮询？' : '确认单拍发起真实选课请求？',
    message:
        '当前处于实连模式（${controller.schoolName} · ${controller.accountKey}），'
        '队列中共 $taskCount 项候选任务。\n\n'
        '• ${isContinuousLoop ? '启动后将按礼貌节拍向教务系统发送真实选课请求' : '确认后将立即执行一拍真实协议推进'}\n'
        '• 若遇网络超时落入未知结果，系统仅只读核实已选名单，绝不盲目重发写包。',
    confirmLabel: isContinuousLoop ? '确认启动轮询' : '确认执行一拍',
  );
  return confirmed == true;
}

/// 清空本机/云端抢课队列防误触二次确认弹窗（复用 [showGlassConfirmDialog]）。
Future<bool> confirmClearGrabQueueDialog(
  BuildContext context, {
  required bool isCloud,
  required int taskCount,
  int logCount = 0,
}) async {
  final confirmed = await showGlassConfirmDialog(
    context: context,
    icon: LucideIcons.trash2,
    iconColor: context.liquidGlass.systemRed,
    destructive: true,
    title: isCloud ? '确认清空云端抢课队列？' : '确认清空本机抢课队列？',
    message: isCloud
        ? '将从 Cloudflare Durable Object 清除当前全部 $taskCount 项云端托管志愿并停止云端轮询，操作不可撤销。'
        : '将移除本机队列中的 $taskCount 项任务${logCount > 0 ? '及 $logCount 条执行流水日志' : ''}，若正在轮询将同步暂停，操作不可撤销。',
    cancelLabel: '取消',
    confirmLabel: isCloud ? '确认清空云端' : '确认清空队列',
  );
  return confirmed == true;
}
