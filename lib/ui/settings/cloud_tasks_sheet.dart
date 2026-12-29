import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

/// 云端写操作（启动抢课轮询、单拍执行抢课任务）统一二次确认弹窗（Security Redline #2）。
Future<bool> confirmCloudGrabWriteAction(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
}) async {
  final confirmed = await showGlassConfirmDialog(
    context: context,
    icon: LucideIcons.shieldCheck,
    iconColor: context.liquidGlass.systemOrange,
    title: title,
    message: description,
    confirmLabel: confirmLabel,
  );
  return confirmed == true;
}

/// 打开「云端任务列表」抽屉面板。
Future<void> showCloudTasksSheet(BuildContext context) {
  final ctrl = context.read<AppController>();
  if (!ctrl.isLoadingCloudTasks) {
    ctrl.refreshWorkerCloudState(silent: true);
  }
  return showShadSheet<void>(
    context: context,
    builder: (_) => const CloudTasksSheet(),
  );
}

/// 打开单个「云端任务详情」抽屉面板。
Future<void> showCloudTaskDetailSheet(BuildContext context, String taskId) {
  final ctrl = context.read<AppController>();
  ctrl.loadCloudTaskDetail(taskId);
  return showShadSheet<void>(
    context: context,
    builder: (_) => CloudTaskDetailSheet(taskId: taskId),
  );
}

String _formatIsoShort(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '--';
  final parsed = DateTime.tryParse(iso.trim())?.toLocal();
  if (parsed == null) return iso.trim();
  final mm = parsed.month.toString().padLeft(2, '0');
  final dd = parsed.day.toString().padLeft(2, '0');
  final hh = parsed.hour.toString().padLeft(2, '0');
  final min = parsed.minute.toString().padLeft(2, '0');
  final ss = parsed.second.toString().padLeft(2, '0');
  return '$mm-$dd $hh:$min:$ss';
}

String _formatIntervalLabel(int intervalSec) {
  if (intervalSec <= 0) return '按需触发';
  if (intervalSec < 60) return '每 $intervalSec 秒';
  if (intervalSec % 3600 == 0) return '每 ${intervalSec ~/ 3600} 小时';
  if (intervalSec % 60 == 0) return '每 ${intervalSec ~/ 60} 分钟';
  return '每 $intervalSec 秒';
}

(String, Color) _taskStatusVisual(CloudTaskSummary task) {
  return switch (task.status.toUpperCase()) {
    'RUNNING' || 'ACTIVE' => ('运行中', CourseLensTheme.successGreen),
    'DONE' || 'SUCCEEDED' => ('已完成', CourseLensTheme.successGreen),
    'QUEUED' || 'SCHEDULED' => ('队列待命', CourseLensTheme.brandBlue),
    'PAUSED' => ('已暂停', CourseLensTheme.warningAmber),
    'STOPPED' || 'ERROR' => ('异常停机', CourseLensTheme.dangerRed),
    _ => (task.enabled ? '已启用' : '默认关闭', Colors.blueGrey),
  };
}

(String, Color) _grabOutcomeVisual(String outcome) {
  return switch (outcome.toUpperCase()) {
    'SUCCEEDED' => ('已抢入', CourseLensTheme.successGreen),
    'ALREADY_SELECTED' => ('已在已选名单', CourseLensTheme.successGreen),
    'NEEDS_CONFIRMATION' => ('待只读核实', CourseLensTheme.warningAmber),
    'NO_CAPACITY' => ('暂无余量', CourseLensTheme.brandBlue),
    'CONFLICT' => ('时间冲突', CourseLensTheme.dangerRed),
    'ROUND_CLOSED' => ('轮次未开放', CourseLensTheme.dangerRed),
    'EXHAUSTED' => ('达重试上限', CourseLensTheme.dangerRed),
    'FAILED' => ('已失败', CourseLensTheme.dangerRed),
    _ => ('排队待命', Colors.blueGrey),
  };
}

Color _logLevelColor(String status) {
  final upper = status.toUpperCase();
  if (upper == 'OK' || upper == 'SUCCEEDED' || upper == 'CHANGED') {
    return CourseLensTheme.successGreen;
  }
  if (upper == 'WARN' ||
      upper == 'NEEDS_CONFIRMATION' ||
      upper == 'RESULT_UNKNOWN') {
    return CourseLensTheme.warningAmber;
  }
  if (upper == 'ERROR' || upper == 'FAILED' || upper == 'STOPPED') {
    return CourseLensTheme.dangerRed;
  }
  return CourseLensTheme.brandBlue;
}

/// 统一云端任务列表面板（展示默认关闭的定时巡检/心跳与云端抢课队列）。
class CloudTasksSheet extends StatelessWidget {
  const CloudTasksSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final theme = Theme.of(context);
    final cl = context.clColors;
    final snap = controller.cloudTasksSnapshot;
    final scheduledTasks =
        snap?.scheduledCheckTasks ?? const <CloudTaskSummary>[];
    final grabTasks = snap?.grabTasks ?? const <CloudTaskSummary>[];
    final busy =
        controller.isLoadingCloudTasks || controller.isMutatingCloudState;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '云端任务列表',
        subtitle: '定时任务默认全部关闭；未开启时零后台 Alarm 唤醒，且绝不影响密码模式按需懒保活',
        isBusy: busy,
        maxWidth: 680,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (snap != null)
              StatusPill(
                label: snap.activeTaskCount == 0
                    ? '零后台唤醒'
                    : '${snap.activeTaskCount} 项启用中',
                color: snap.activeTaskCount == 0
                    ? Colors.blueGrey
                    : CourseLensTheme.successGreen,
                compact: true,
              ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '刷新云端任务列表',
              visualDensity: VisualDensity.compact,
              onPressed: busy ? null : controller.refreshWorkerCloudState,
              icon: const Icon(LucideIcons.refreshCw, size: 16),
            ),
          ],
        ),
        child: !controller.isWorkerSessionActive
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(CourseLensMetrics.space6),
                  child: Text(
                    '当前未连接有状态 Cloudflare Worker 网关。\n请先在「设置 -> Worker API Key 托管」中连接网关。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cl.textSecondary,
                    ),
                  ),
                ),
              )
            : (snap == null && controller.isLoadingCloudTasks)
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(CourseLensMetrics.space5),
                    children: <Widget>[
                      if (controller.lastError != null &&
                          controller.lastError!.trim().isNotEmpty) ...<Widget>[
                        InfoBanner(
                          tone: InfoBannerTone.danger,
                          message: controller.lastError!,
                        ),
                        const SizedBox(height: CourseLensMetrics.space4),
                      ],
                      _buildOverviewSection(context, controller, snap),
                      const SizedBox(height: CourseLensMetrics.space5),
                      const EditorialSectionHeader(
                        title: '定时检测与会话心跳（默认关闭）',
                        subtitle:
                            '每项任务拥有独立开关；全部关闭时自动清除定时器，仅在打开 App 查询时按需懒保活',
                      ),
                      if (scheduledTasks.isEmpty)
                        PaperGroup(
                          subtle: true,
                          padding: const EdgeInsets.all(CourseLensMetrics.space4),
                          child: Text(
                            '暂无定时任务元数据，请点击右上角刷新或确认已升级最新 workers/session_gateway。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                            ),
                          ),
                        )
                      else
                        PaperGroup(
                          children: <Widget>[
                            for (final task in scheduledTasks)
                              Padding(
                                padding: const EdgeInsets.all(
                                  CourseLensMetrics.space4,
                                ),
                                child: _ScheduledTaskTile(
                                  task: task,
                                  busy: busy,
                                ),
                              ),
                          ],
                        ),
                      if (controller.isGrabFeatureEnabled) ...<Widget>[
                        const SizedBox(height: CourseLensMetrics.space5),
                        _buildGrabTasksSection(
                          context,
                          theme,
                          controller,
                          snap,
                          grabTasks,
                          busy,
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }

  Widget _buildOverviewSection(
    BuildContext context,
    AppController controller,
    CloudTaskListSnapshot? snap,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '云端调度器与懒保活状态',
          subtitle: controller.activeWorkerUrl,
        ),
        PaperGroup(
          elevated: true,
          padding: const EdgeInsets.symmetric(
            horizontal: CourseLensMetrics.space4,
            vertical: 8,
          ),
          child: Column(
            children: <Widget>[
              LabeledValueRow(
                icon: LucideIcons.badgeCheck,
                label: '按需懒保活机制',
                value: (snap?.lazyKeepaliveActive ?? false)
                    ? '已就绪（随业务请求自动重登续期，不受定时开关影响）'
                    : '纯动态 Cookie 模式（可按需开启主动心跳）',
              ),
              LabeledValueRow(
                icon: LucideIcons.alarmClock,
                label: '后台 Alarm 定时器',
                value: snap?.nextAlarmAt != null
                    ? '下次唤醒 ${_formatIsoShort(snap!.nextAlarmAt)}'
                    : '未排期（0 后台唤醒消耗）',
                tabular: true,
              ),
              LabeledValueRow(
                icon: LucideIcons.bellRing,
                label: '云端推送通道',
                value: (snap?.webhookConfigured ?? false)
                    ? '已配置（${controller.workerWebhookConfig?.resolvedProvider ?? "webhook"}）'
                    : '未配置（变动结果仅保存在任务详情日志）',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGrabTasksSection(
    BuildContext context,
    ThemeData theme,
    AppController controller,
    CloudTaskListSnapshot? snap,
    List<CloudTaskSummary> grabTasks,
    bool busy,
  ) {
    final cl = context.clColors;
    final grabRunning = snap?.grabRunning ?? false;
    final grabStopped = snap?.grabStopped ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '云端无人值守抢课任务（${grabTasks.length}）',
          subtitle: grabStopped && (snap?.grabStopReason.isNotEmpty ?? false)
              ? '已熔断停机：${snap!.grabStopReason}'
              : '支持关闭客户端后持续礼貌轮询，遇超时自动降级只读核实',
          trailing: StatusPill(
            label: grabRunning
                ? '云端轮询中'
                : (grabStopped ? '已熔断停机' : '待启动'),
            color: grabRunning
                ? CourseLensTheme.successGreen
                : (grabStopped ? CourseLensTheme.dangerRed : Colors.blueGrey),
            compact: true,
          ),
        ),
        PaperGroup(
          padding: const EdgeInsets.all(CourseLensMetrics.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => controller.syncLocalGrabQueueToCloud(),
                    icon: const Icon(LucideIcons.cloudUpload, size: 15),
                    label: Text(
                      '合并同步本地队列（${controller.grabSnapshot.tasks.length}）',
                    ),
                  ),
                  if (grabRunning)
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : controller.pauseCloudGrabEngine,
                      icon: const Icon(
                        LucideIcons.pause,
                        size: 15,
                      ),
                      label: const Text('暂停云端抢课'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: (busy ||
                              (grabTasks.isEmpty &&
                                  controller.grabSnapshot.tasks.isEmpty))
                          ? null
                          : () async {
                              final count = grabTasks.isNotEmpty
                                  ? grabTasks.length
                                  : controller.grabSnapshot.tasks.length;
                              final ok = await confirmCloudGrabWriteAction(
                                context,
                                title: '确认启动云端无人值守抢课？',
                                description:
                                    '即将向云端网关（${controller.schoolName} · ${controller.accountKey}）下达无人值守选课指令（共 $count 项任务）。\n\n'
                                    '• 启动后即使关闭客户端，云端仍将按礼貌节拍发起真实选课请求；\n'
                                    '• 若遇网络超时落入 RESULT_UNKNOWN，云端将只读核实已选名单，连续未决自动停机。',
                                confirmLabel: '确认启动云端抢课',
                              );
                              if (ok) {
                                await controller.startCloudGrabConfirmed();
                              }
                            },
                      icon: const Icon(LucideIcons.rocket, size: 15),
                      label: const Text('启动云端抢课'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (grabTasks.isEmpty)
                Text(
                  '当前云端抢课队列为空。先前往「课程」页将目标教学班加入抢课队列，再点击上方「合并同步本地队列」即可合并上传至云端（仅云端任务将被保留）。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cl.textSecondary,
                  ),
                )
              else
                Column(
                  children: <Widget>[
                    for (var i = 0; i < grabTasks.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(
                          height: 20,
                          thickness: CourseLensMetrics.hairline,
                          color: cl.border,
                        ),
                      _GrabTaskTile(task: grabTasks[i], busy: busy),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScheduledTaskTile extends StatelessWidget {
  const _ScheduledTaskTile({
    required this.task,
    required this.busy,
  });

  final CloudTaskSummary task;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<AppController>();
    final theme = Theme.of(context);
    final cl = context.clColors;
    final (statusLabel, statusColor) = _taskStatusVisual(task);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        task.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cl.textPrimary,
                        ),
                      ),
                      StatusPill(
                        label: statusLabel,
                        color: statusColor,
                        compact: true,
                      ),
                      Text(
                        _formatIntervalLabel(task.intervalSec),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cl.textTertiary,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ],
                  ),
                  if (task.subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      task.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cl.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    '最近状态：${task.lastSummary.isNotEmpty ? task.lastSummary : "未执行"} · 上次运行：${_formatIsoShort(task.lastRunAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cl.textTertiary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
            AppleGlassSwitch(
              value: task.enabled,
              semanticLabel: task.title,
              onChanged: busy
                  ? null
                  : (enabled) => controller.updateCloudTaskConfig(
                        task.taskId,
                        <String, Object?>{'enabled': enabled},
                      ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => showCloudTaskDetailSheet(context, task.taskId),
              icon: const Icon(LucideIcons.fileText, size: 14.5),
              label: const Text('任务详情'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: busy
                  ? null
                  : () => controller.triggerCloudTaskNow(task.taskId),
              icon: const Icon(LucideIcons.play, size: 14.5),
              label: const Text('立即检测一次'),
            ),
          ],
        ),
      ],
    );
  }
}

class _GrabTaskTile extends StatelessWidget {
  const _GrabTaskTile({
    required this.task,
    required this.busy,
  });

  final CloudTaskSummary task;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<AppController>();
    final theme = Theme.of(context);
    final cl = context.clColors;
    final (statusLabel, statusColor) = _taskStatusVisual(task);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        task.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cl.textPrimary,
                        ),
                      ),
                      StatusPill(
                        label: statusLabel,
                        color: statusColor,
                        compact: true,
                      ),
                    ],
                  ),
                  if (task.subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      task.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cl.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    '摘要：${task.lastSummary.isNotEmpty ? task.lastSummary : "待推进"} · 候选志愿 ${task.trackedItemCount} 项',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cl.textTertiary,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ],
              ),
            ),
            AppleGlassSwitch(
              value: task.enabled,
              semanticLabel: task.title,
              onChanged: busy
                  ? null
                  : (enabled) => controller.updateCloudTaskConfig(
                        task.taskId,
                        <String, Object?>{'enabled': enabled},
                      ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => showCloudTaskDetailSheet(context, task.taskId),
              icon: const Icon(LucideIcons.activity, size: 14.5),
              label: const Text('任务详情'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: busy
                  ? null
                  : () async {
                      final ok = await confirmCloudGrabWriteAction(
                        context,
                        title: '确认对「${task.title}」执行一拍云端选课？',
                        description:
                            '确认后云端网关将立即对该抢课任务执行一次真实教务选课推进；若发生超时将自动转为只读核实已选名单。',
                        confirmLabel: '确认单拍执行',
                      );
                      if (ok) {
                        await controller.triggerCloudTaskNow(
                          task.taskId,
                          confirmed: true,
                        );
                      }
                    },
              icon: const Icon(LucideIcons.zap, size: 14.5),
              label: const Text('单拍执行'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: cl.dangerOnSubtle,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: busy
                  ? null
                  : () => controller.deleteCloudTaskById(task.taskId),
              icon: const Icon(LucideIcons.trash2, size: 14.5),
              label: const Text('移除'),
            ),
          ],
        ),
      ],
    );
  }
}

/// 单个云端任务的完整详情与执行日志面板（`GET /v1/tasks/:taskId`）。
class CloudTaskDetailSheet extends StatelessWidget {
  const CloudTaskDetailSheet({
    super.key,
    required this.taskId,
  });

  final String taskId;

  static const List<(int, String)> _monitorIntervals = <(int, String)>[
    (900, '15 分钟'),
    (1800, '30 分钟'),
    (3600, '1 小时'),
    (7200, '2 小时'),
  ];

  static const List<(int, String)> _keepaliveIntervals = <(int, String)>[
    (300, '5 分钟'),
    (600, '10 分钟'),
    (900, '15 分钟'),
    (1800, '30 分钟'),
  ];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final theme = Theme.of(context);
    final cl = context.clColors;
    final detail = controller.cloudTaskDetails[taskId];
    final fallbackSummary = controller.cloudTasksSnapshot?.findTask(taskId);
    final busy =
        controller.isLoadingCloudTasks || controller.isMutatingCloudState;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: detail?.title ?? fallbackSummary?.title ?? '云端任务详情',
        subtitle: '任务 ID：$taskId',
        isBusy: busy,
        maxWidth: 680,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (detail != null)
              Builder(
                builder: (_) {
                  final (label, color) = _taskStatusVisual(detail.summary);
                  return StatusPill(label: label, color: color, compact: true);
                },
              ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '刷新任务详情',
              visualDensity: VisualDensity.compact,
              onPressed: busy
                  ? null
                  : () => controller.loadCloudTaskDetail(taskId),
              icon: const Icon(LucideIcons.refreshCw, size: 16),
            ),
          ],
        ),
        child: detail == null
            ? Center(
                child: busy
                    ? const CircularProgressIndicator()
                    : Text(
                        controller.lastError ?? '未找到任务详情数据，请点击右上角刷新重试',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cl.textSecondary,
                        ),
                      ),
              )
            : ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(CourseLensMetrics.space5),
                children: <Widget>[
                  if (controller.lastError != null &&
                      controller.lastError!.trim().isNotEmpty) ...<Widget>[
                    InfoBanner(
                      tone: InfoBannerTone.danger,
                      message: controller.lastError!,
                    ),
                    const SizedBox(height: CourseLensMetrics.space4),
                  ],
                  _buildControlSection(context, theme, controller, detail, busy),
                  const SizedBox(height: CourseLensMetrics.space5),
                  _buildMetricsSection(detail),
                  if (detail.sessionInfo != null) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    _buildSessionInfoSection(detail.sessionInfo!),
                  ],
                  if (detail.summary.isGrabTask) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    _buildGrabTargetsSection(context, theme, detail),
                  ],
                  if (detail.type == 'MONITOR_GRADES' ||
                      detail.type == 'MONITOR_EXAMS' ||
                      detail.type == 'MONITOR_SCHEDULE') ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    _buildMonitorChangesSection(context, theme, detail),
                  ],
                  const SizedBox(height: CourseLensMetrics.space5),
                  _buildLogsSection(context, theme, detail),
                ],
              ),
      ),
    );
  }

  Widget _buildControlSection(
    BuildContext context,
    ThemeData theme,
    AppController controller,
    CloudTaskDetail detail,
    bool busy,
  ) {
    final cl = context.clColors;
    final isMonitor = detail.type == 'MONITOR_GRADES' ||
        detail.type == 'MONITOR_EXAMS' ||
        detail.type == 'MONITOR_SCHEDULE';
    final isKeepalive = detail.type == 'SESSION_KEEPALIVE';
    final intervalChoices = isMonitor
        ? _monitorIntervals
        : (isKeepalive ? _keepaliveIntervals : const <(int, String)>[]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '开关与执行控制',
          subtitle: detail.summary.subtitle.isNotEmpty
              ? detail.summary.subtitle
              : '关闭后立即解除此任务在云端的后台唤醒计划',
        ),
        PaperGroup(
          padding: const EdgeInsets.all(CourseLensMetrics.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          detail.summary.isGrabTask
                              ? '启用此抢课志愿任务'
                              : '开启云端定时自动执行',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail.enabled
                              ? '当前已开启（周期：${_formatIntervalLabel(detail.intervalSec)}）'
                              : '当前已关闭（默认关闭，不产生任何后台定时请求）',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppleGlassSwitch(
                    value: detail.enabled,
                    semanticLabel: detail.summary.isGrabTask
                        ? '启用此抢课志愿任务'
                        : '开启云端定时自动执行',
                    onChanged: busy
                        ? null
                        : (val) => controller.updateCloudTaskConfig(
                              detail.taskId,
                              <String, Object?>{'enabled': val},
                            ),
                  ),
                ],
              ),
              if (intervalChoices.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '定时巡检周期',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cl.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final (sec, label) in intervalChoices)
                      LiquidGlassChoicePill(
                        compact: true,
                        label: label,
                        selected: detail.intervalSec == sec,
                        onTap: busy
                            ? () {}
                            : () => controller.updateCloudTaskConfig(
                                  detail.taskId,
                                  <String, Object?>{'intervalSec': sec},
                                ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            if (detail.summary.requiresWriteConfirmToRun) {
                              final ok = await confirmCloudGrabWriteAction(
                                context,
                                title: '确认立即执行「${detail.title}」？',
                                description:
                                    '该任务将向教务系统发送真实选课请求；若网络超时落入 RESULT_UNKNOWN，将自动切换为只读核实。',
                                confirmLabel: '确认执行',
                              );
                              if (!ok) return;
                              await controller.triggerCloudTaskNow(
                                detail.taskId,
                                confirmed: true,
                              );
                            } else {
                              await controller
                                  .triggerCloudTaskNow(detail.taskId);
                            }
                          },
                    icon: const Icon(LucideIcons.play, size: 15),
                    label: Text(
                      detail.summary.isGrabTask ? '单拍立即执行' : '立即检测一次',
                    ),
                  ),
                  if (isMonitor)
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => controller.updateCloudTaskConfig(
                                detail.taskId,
                                const <String, Object?>{'resetBaseline': true},
                              ),
                      icon: const Icon(LucideIcons.rotateCcw, size: 15),
                      label: const Text('重置比对基线'),
                    ),
                  if (detail.summary.isGrabTask)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cl.dangerOnSubtle,
                        side: BorderSide(
                          color: cl.danger.withValues(alpha: 0.35),
                          width: CourseLensMetrics.hairline,
                        ),
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              final deleted = await controller
                                  .deleteCloudTaskById(detail.taskId);
                              if (deleted && context.mounted) {
                                Navigator.of(context).pop();
                              }
                            },
                      icon: const Icon(LucideIcons.trash2, size: 15),
                      label: const Text('删除此任务'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsSection(CloudTaskDetail detail) {
    final m = detail.metrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EditorialSectionHeader(title: '运行指标与调度排期'),
        PaperGroup(
          padding: const EdgeInsets.symmetric(
            horizontal: CourseLensMetrics.space4,
            vertical: 8,
          ),
          child: Column(
            children: <Widget>[
              LabeledValueRow(
                label: '当前状态',
                value: detail.status,
                tabular: true,
              ),
              LabeledValueRow(
                label: '调度模式 / 间隔',
                value:
                    '${detail.summary.mode} · ${_formatIntervalLabel(detail.intervalSec)}',
                tabular: true,
              ),
              LabeledValueRow(
                label: '上次执行时间',
                value: _formatIsoShort(detail.summary.lastRunAt),
                tabular: true,
              ),
              LabeledValueRow(
                label: '下次计划唤醒',
                value: detail.summary.nextWakeAt != null
                    ? _formatIsoShort(detail.summary.nextWakeAt)
                    : '无（未开启或已就绪）',
                tabular: true,
              ),
              LabeledValueRow(
                label: '累计执行次数',
                value: '${m.totalRuns} 次',
                tabular: true,
              ),
              LabeledValueRow(
                label: detail.summary.isGrabTask ? '候选教学班数量' : '基线追踪条目数',
                value: '${m.trackedItemCount}',
                tabular: true,
              ),
              LabeledValueRow(
                label: detail.summary.isGrabTask ? '已完结志愿数' : '累计检出变动数',
                value: '${m.changeCount}',
                tabular: true,
              ),
              LabeledValueRow(
                label: '最近一次耗时',
                value: m.lastDurationMs != null ? '${m.lastDurationMs} ms' : '--',
                tabular: true,
              ),
              LabeledValueRow(
                label: '最近执行摘要',
                value: detail.summary.lastSummary.isNotEmpty
                    ? detail.summary.lastSummary
                    : '尚未执行',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSessionInfoSection(CloudTaskSessionInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EditorialSectionHeader(
          title: '云端托管会话诊断',
          subtitle: '即使关闭主动心跳，配置密码的 Worker 仍会在每次请求时按需懒保活',
        ),
        PaperGroup(
          padding: const EdgeInsets.symmetric(
            horizontal: CourseLensMetrics.space4,
            vertical: 8,
          ),
          child: Column(
            children: <Widget>[
              LabeledValueRow(
                label: '当前教务 Cookie 有效',
                value: info.authenticated ? '有效' : '待刷新',
              ),
              LabeledValueRow(
                label: '按需密码懒保活',
                value: info.lazyKeepaliveActive
                    ? '已启用（零后台开销）'
                    : '未配置云端密码（纯 Cookie）',
              ),
              LabeledValueRow(
                label: '托管 Cookie 条目数',
                value: '${info.cookieCount}',
                tabular: true,
              ),
              if (info.username.isNotEmpty)
                LabeledValueRow(
                  label: '绑定学号',
                  value: info.username,
                  tabular: true,
                ),
              LabeledValueRow(
                label: '最近探活核验时间',
                value: _formatIsoShort(info.lastVerifiedAt),
                tabular: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGrabTargetsSection(
    BuildContext context,
    ThemeData theme,
    CloudTaskDetail detail,
  ) {
    final cl = context.clColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '候选教学班明细（${detail.targets.length}）',
          subtitle: detail.requireExactMatch
              ? '严格匹配指定教学班（优先保障坐席准确）'
              : '允许同课程代号教学班回退',
        ),
        if (detail.targets.isEmpty)
          PaperGroup(
            subtle: true,
            padding: const EdgeInsets.all(CourseLensMetrics.space4),
            child: Text(
              '该任务下暂无候选教学班。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cl.textSecondary,
              ),
            ),
          )
        else
          PaperGroup(
            children: <Widget>[
              for (final t in detail.targets)
                Builder(
                  builder: (_) {
                    final (outLabel, outColor) = _grabOutcomeVisual(t.outcome);
                    return Padding(
                      padding: const EdgeInsets.all(CourseLensMetrics.space4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '#${t.priority}  ${t.displayLabel}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              StatusPill(
                                label: outLabel,
                                color: outColor,
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '尝试 ${t.attempts} 次 · 核实 ${t.confirmations} 次'
                            '${t.lastMessage.isNotEmpty ? " · ${t.lastMessage}" : ""}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildMonitorChangesSection(
    BuildContext context,
    ThemeData theme,
    CloudTaskDetail detail,
  ) {
    final cl = context.clColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '最近检出的变动记录（${detail.recentChanges.length}）',
          subtitle: '首次运行仅建立静默基线，后续仅在新增出分、成绩修订、考场调整或调停课时记录推送',
        ),
        if (detail.recentChanges.isEmpty)
          PaperGroup(
            subtle: true,
            padding: const EdgeInsets.all(CourseLensMetrics.space4),
            child: Text(
              detail.metrics.baselineInitialized
                  ? '基线已建立（共追踪 ${detail.metrics.trackedItemCount} 项），暂未检测到新变动。'
                  : '尚未建立比对基线，点击上方「立即检测一次」或开启定时开关即可初始化基线。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cl.textSecondary,
              ),
            ),
          )
        else
          PaperGroup(
            children: <Widget>[
              for (final item in detail.recentChanges)
                Builder(
                  builder: (_) {
                    final upperType = item.changeType.toUpperCase();
                    final isNew = upperType == 'ADDED';
                    final isRemoved = upperType == 'REMOVED';
                    final pillLabel = isNew
                        ? '新增'
                        : isRemoved
                            ? '移除'
                            : '变更';
                    final pillColor = isNew
                        ? CourseLensTheme.successGreen
                        : isRemoved
                            ? CourseLensTheme.dangerRed
                            : CourseLensTheme.warningAmber;
                    return Padding(
                      padding: const EdgeInsets.all(CourseLensMetrics.space4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          StatusPill(
                            label: pillLabel,
                            color: pillColor,
                            compact: true,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  item.summaryLine,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                  ),
                                ),
                                if (item.detectedAt != null) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    _formatIsoShort(item.detectedAt),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cl.textSecondary,
                                      fontFeatures:
                                          CourseLensTheme.tabularFeatures,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildLogsSection(
    BuildContext context,
    ThemeData theme,
    CloudTaskDetail detail,
  ) {
    final cl = context.clColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '云端执行日志（${detail.logs.length}）',
          subtitle: '保留最近执行轨迹（按时间倒序）',
        ),
        PaperGroup(
          subtle: true,
          padding: const EdgeInsets.all(12),
          child: detail.logs.isEmpty
              ? Text(
                  '暂无执行日志记录。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cl.textSecondary,
                  ),
                )
              : Column(
                  children: <Widget>[
                    for (var i = 0; i < detail.logs.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(
                          height: 14,
                          thickness: CourseLensMetrics.hairline,
                          color: cl.border,
                        ),
                      Builder(
                        builder: (_) {
                          final entry = detail.logs[i];
                          final tint = _logLevelColor(entry.status);
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              StatusPill(
                                label: entry.status,
                                color: tint,
                                compact: true,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      entry.message,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: cl.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_formatIsoShort(entry.at)}'
                                      '${entry.durationMs != null ? " · ${entry.durationMs} ms" : ""}',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cl.textSecondary,
                                        fontFeatures:
                                            CourseLensTheme.tabularFeatures,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
