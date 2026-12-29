import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../settings/cloud_tasks_sheet.dart';
import '../state/app_controller.dart';
import 'grab_ui_helpers.dart';

/// 未连接云端网关时的紧凑单行轻量入口卡片（不抢主视觉，保留一键切换或前往配置入口）。
class GrabCloudEntryCard extends StatelessWidget {
  const GrabCloudEntryCard({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final theme = Theme.of(context);
    final savedGw = controller.savedWorkerGateways.firstOrNull;

    return PaperGroup(
      key: const Key('grab-cloud-entry-card'),
      subtle: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTight = constraints.maxWidth < 430;
          final leadingInfo = Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: cl.tealSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.cloud,
                  size: 16,
                  color: cl.tealOnSubtle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            '云端无人值守托管',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cl.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const StatusPill(
                          label: '未连接',
                          color: Colors.blueGrey,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      savedGw != null
                          ? '已保存网关「${savedGw.displayTitle}」，连接后可脱离锁屏与休眠限制'
                          : '连接自建 Cloudflare Worker 后可脱离手机锁屏与电脑休眠限制',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: cl.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          final actions = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (savedGw != null)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                  ),
                  onPressed: controller.isBusy
                      ? null
                      : () => controller.connectSavedWorkerGateway(savedGw),
                  icon: const Icon(LucideIcons.cloud, size: 14),
                  label: const Text('一键连接'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                ),
                onPressed: () => controller.openSettings(),
                icon: const Icon(LucideIcons.settings2, size: 14),
                label: Text(savedGw != null ? '管理网关' : '配置网关'),
              ),
            ],
          );

          if (isTight) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                leadingInfo,
                const SizedBox(height: 10),
                actions,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(child: leadingInfo),
              const SizedBox(width: 12),
              actions,
            ],
          );
        },
      ),
    );
  }
}

/// 已连接云端网关时的云端托管志愿列表面板（与指挥台联动，不重复堆砌大按钮）。
class GrabCloudTasksPanel extends StatelessWidget {
  const GrabCloudTasksPanel({
    super.key,
    required this.controller,
    required this.localSnapshot,
  });

  final AppController controller;
  final GrabSnapshotView localSnapshot;

  @override
  Widget build(BuildContext context) {
    final cloud = controller.cloudGrabSnapshot;
    final cloudTasks = cloud?.tasks ?? const <CloudGrabTaskView>[];
    final busy =
        controller.isLoadingCloudTasks || controller.isMutatingCloudState;

    return Column(
      key: const Key('grab-cloud-tasks-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '云端托管中的志愿（${cloudTasks.length}）',
          subtitle: cloud == null
              ? '等待云端快照同步'
              : '累计推进 ${cloud.totalTicks} 拍 · ${controller.activeWorkerUrl}',
          trailing: TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
            onPressed: () => showCloudTasksSheet(context),
            icon: const Icon(LucideIcons.listChecks, size: 14.5),
            label: const Text('全部云端任务'),
          ),
        ),
        if (cloudTasks.isEmpty)
          PaperGroup(
            subtle: true,
            padding: const EdgeInsets.symmetric(
              horizontal: CourseLensMetrics.space4,
              vertical: CourseLensMetrics.space5,
            ),
            child: CourseLensEmptyState(
              icon: LucideIcons.cloudUpload,
              title: '云端抢课队列为空',
              subtitle: localSnapshot.taskCount > 0
                  ? '本机队列已有 ${localSnapshot.taskCount} 项候选志愿，一键合并同步即可由云端 Durable Object 托管轮询（仅云端任务将被保留）'
                  : '先在「课程」页将教学班加入队列，再合并同步至云端开启无人值守抢课',
              action: localSnapshot.taskCount > 0
                  ? FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => controller.syncLocalGrabQueueToCloud(),
                      icon: const Icon(LucideIcons.cloudUpload, size: 15),
                      label: Text('合并同步本机 ${localSnapshot.taskCount} 项到云端'),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: () =>
                          controller.selectTab(CourseLensTabs.courses),
                      icon: const Icon(LucideIcons.bookOpen, size: 15),
                      label: const Text('前往课程页挑选'),
                    ),
            ),
          )
        else
          PaperGroup(
            children: <Widget>[
              for (var i = 0; i < cloudTasks.length; i++)
                _CloudTaskRow(
                  task: cloudTasks[i],
                  rank: i + 1,
                ),
            ],
          ),
      ],
    );
  }
}

class _CloudTaskRow extends StatelessWidget {
  const _CloudTaskRow({
    required this.task,
    required this.rank,
  });

  final CloudGrabTaskView task;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final parsedMode = GrabMode.tryParse(task.mode);
    final modeVisual =
        parsedMode != null ? grabModeVisual(parsedMode) : null;
    final succeededTargets = task.targets
        .where(
          (t) =>
              grabOutcomeVisual(t.outcome).category ==
              GrabCandidateFilter.succeeded,
        )
        .length;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: CourseLensMetrics.space4,
        vertical: 11,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            margin: const EdgeInsets.only(top: 1),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: task.done
                  ? cl.successSubtle
                  : (task.enabled ? cl.tealSubtle : cl.neutralSubtle),
              borderRadius: BorderRadius.circular(CourseLensMetrics.radiusXs),
            ),
            alignment: Alignment.center,
            child: Text(
              '#$rank',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: task.done
                    ? cl.successOnSubtle
                    : (task.enabled ? cl.tealOnSubtle : cl.neutralOnSubtle),
                fontFeatures: CourseLensTheme.tabularFeatures,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Opacity(
              opacity: task.enabled ? 1.0 : 0.56,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    task.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cl.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      StatusPill(
                        label: cloudGrabModeLabel(
                          task.mode,
                          task.startAtEpochSeconds,
                        ),
                        icon: modeVisual?.icon,
                        color: modeVisual?.color ?? CourseLensTheme.brandBlue,
                        compact: true,
                      ),
                      if (task.targets.isNotEmpty)
                        StatusPill(
                          label: '已成 $succeededTargets/${task.targets.length}',
                          color: succeededTargets > 0
                              ? CourseLensTheme.successGreen
                              : Colors.blueGrey,
                          compact: true,
                        ),
                      if (task.done)
                        const StatusPill(
                          label: '已完结',
                          icon: LucideIcons.circleCheck,
                          color: CourseLensTheme.successGreen,
                          compact: true,
                        ),
                      if (!task.enabled)
                        const StatusPill(
                          label: '已停用',
                          color: Colors.blueGrey,
                          compact: true,
                        ),
                    ],
                  ),
                  if (task.lastSummary.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      task.lastSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cl.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: () => showCloudTaskDetailSheet(context, task.taskId),
            icon: const Icon(LucideIcons.activity, size: 14.5),
            label: const Text('任务详情'),
          ),
        ],
      ),
    );
  }
}
