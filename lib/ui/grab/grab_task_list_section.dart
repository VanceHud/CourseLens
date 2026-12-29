import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../state/app_controller.dart';
import 'grab_schedule_dialog.dart';
import 'grab_ui_helpers.dart';

/// 抢课任务队列卡片区：
/// 升级优先级视觉层级、停用态降饱和弱化、语义分色模式芯片、定时倒计时/就绪态与宽松防误触操作栏。
class GrabTaskListSection extends StatelessWidget {
  const GrabTaskListSection({
    super.key,
    required this.controller,
    required this.snapshot,
    this.titleOverride,
    this.subtitleOverride,
  });

  final AppController controller;
  final GrabSnapshotView snapshot;
  final String? titleOverride;
  final String? subtitleOverride;

  Future<void> _openScheduleDialog(
    BuildContext context,
    GrabTaskView task,
  ) async {
    final initial = task.startAtEpochSeconds != null
        ? DateTime.fromMillisecondsSinceEpoch(task.startAtEpochSeconds! * 1000)
        : null;
    final chosen = await showGrabScheduleDialog(
      context,
      refNow: controller.now,
      taskName: task.name,
      initialTime: initial,
    );
    if (chosen != null) {
      await controller.setGrabTaskMode(
        task.id,
        GrabMode.SCHEDULED,
        startAtEpochSeconds: chosen.millisecondsSinceEpoch ~/ 1000,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = titleOverride ?? '抢课任务队列（${snapshot.tasks.length}）';
    final subtitle =
        subtitleOverride ?? '自上而下按优先级调度；停用态将自动跳过，支持随时微调顺序与策略';

    if (snapshot.tasks.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          EditorialSectionHeader(title: title),
          PaperGroup(
            padding: const EdgeInsets.symmetric(
              horizontal: CourseLensMetrics.space4,
              vertical: CourseLensMetrics.space5,
            ),
            child: CourseLensEmptyState(
              icon: LucideIcons.zap,
              title: '抢课队列为空',
              subtitle: '在「课程」页展开教学班，点击「加入抢课 / 满员捡漏」即可加入队列',
              action: FilledButton.tonalIcon(
                onPressed: () => controller.selectTab(CourseLensTabs.courses),
                icon: const Icon(LucideIcons.bookOpen, size: 15),
                label: const Text('前往课程页挑选'),
              ),
            ),
          ),
        ],
      );
    }

    final candidatesByTask = groupCandidatesByTask(snapshot);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: title,
          subtitle: subtitle,
        ),
        PaperGroup(
          children: <Widget>[
            for (var i = 0; i < snapshot.tasks.length; i++)
              _GrabTaskCardRow(
                key: Key('grab-task-card-${snapshot.tasks[i].id}'),
                controller: controller,
                task: snapshot.tasks[i],
                rank: i + 1,
                candidates: candidatesByTask[snapshot.tasks[i].id] ??
                    const <GrabCandidateView>[],
                onEditSchedule: () =>
                    _openScheduleDialog(context, snapshot.tasks[i]),
              ),
          ],
        ),
      ],
    );
  }
}

class _GrabTaskCardRow extends StatelessWidget {
  const _GrabTaskCardRow({
    super.key,
    required this.controller,
    required this.task,
    required this.rank,
    required this.candidates,
    required this.onEditSchedule,
  });

  final AppController controller;
  final GrabTaskView task;
  final int rank;
  final List<GrabCandidateView> candidates;
  final VoidCallback onEditSchedule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final modeVis = grabModeVisual(task.mode);

    final isAllSucceeded =
        task.candidateCount > 0 && task.succeededCount >= task.candidateCount;

    final Color rankBg = !task.enabled
        ? cl.neutralSubtle
        : (isAllSucceeded ? cl.successSubtle : cl.brandSubtle);
    final Color rankFg = !task.enabled
        ? cl.neutralOnSubtle
        : (isAllSucceeded ? cl.successOnSubtle : cl.brandOnSubtle);

    // 关联任务下候选教学班的状态摘要与教师/时间提示
    final GrabCandidateView? singleCandidate =
        candidates.length == 1 ? candidates.first : null;
    final singleVisual = singleCandidate != null
        ? grabOutcomeVisual(singleCandidate.outcomeName)
        : null;
    var attentionCount = 0;
    for (final c in candidates) {
      if (grabOutcomeVisual(c.outcomeName).category ==
          GrabCandidateFilter.attention) {
        attentionCount++;
      }
    }

    String candidateMeta = '';
    if (singleCandidate != null) {
      final parts = singleCandidate.label
          .split(' / ')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (parts.length > 1) {
        candidateMeta = parts.sublist(1).join(' · ');
      }
    } else if (candidates.length > 1) {
      candidateMeta = '包含 ${candidates.length} 个备选教学班';
    }

    final (String countdownLabel, bool isScheduleReady)? scheduleInfo =
        task.mode == GrabMode.SCHEDULED && task.startAtEpochSeconds != null
            ? formatGrabCountdown(task.startAtEpochSeconds!, controller.now)
            : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 430;
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: CourseLensMetrics.space4,
            vertical: 13,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 顶部行：优先级编号 + 课程标题/副信息 + 启用开关
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AnimatedOpacity(
                    duration: motion.isEnabled ? motion.fast : Duration.zero,
                    opacity: task.enabled ? 1.0 : 0.52,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 30),
                      margin: const EdgeInsets.only(top: 1),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: rankBg,
                        borderRadius: BorderRadius.circular(
                          CourseLensMetrics.radiusXs,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '#$rank',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: rankFg,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AnimatedOpacity(
                      duration: motion.isEnabled ? motion.fast : Duration.zero,
                      opacity: task.enabled ? 1.0 : 0.52,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            task.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: cl.textPrimary,
                            ),
                          ),
                          if (candidateMeta.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              candidateMeta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: cl.textSecondary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AppleGlassSwitch(
                    value: task.enabled,
                    onChanged: (v) => controller.setGrabTaskEnabled(task.id, v),
                    semanticLabel: task.name,
                  ),
                ],
              ),

              const SizedBox(height: 9),

              // 中部芯片行：模式语义芯片 + 定时倒计时/修改时间 + 关联候选状态
              AnimatedOpacity(
                duration: motion.isEnabled ? motion.fast : Duration.zero,
                opacity: task.enabled ? 1.0 : 0.56,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (!task.enabled)
                      const StatusPill(
                        label: '已停用',
                        icon: LucideIcons.circlePause,
                        color: Colors.blueGrey,
                        compact: true,
                      ),
                    if (task.mode == GrabMode.SCHEDULED)
                      InkWell(
                        key: Key('grab-task-schedule-chip-${task.id}'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: onEditSchedule,
                        child: StatusPill(
                          label: scheduleInfo != null
                              ? '${grabModeLabel(task.mode, task.startAtEpochSeconds)} · ${scheduleInfo.$1}'
                              : grabModeLabel(
                                  task.mode,
                                  task.startAtEpochSeconds,
                                ),
                          icon: (scheduleInfo?.$2 ?? false)
                              ? LucideIcons.alarmClockCheck
                              : modeVis.icon,
                          color: (scheduleInfo?.$2 ?? false)
                              ? CourseLensTheme.successGreen
                              : modeVis.color,
                          compact: true,
                        ),
                      )
                    else
                      StatusPill(
                        label: modeVis.label,
                        icon: modeVis.icon,
                        color: modeVis.color,
                        compact: true,
                      ),
                    if (task.mode == GrabMode.SCHEDULED)
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: onEditSchedule,
                        child: const StatusPill(
                          label: '修改时间',
                          color: CourseLensTheme.warningAmber,
                          icon: LucideIcons.calendarClock,
                          compact: true,
                        ),
                      ),
                    if (singleVisual != null)
                      StatusPill(
                        label: singleVisual.shortLabel,
                        icon: singleVisual.icon,
                        color: singleVisual.color,
                        compact: true,
                      )
                    else ...<Widget>[
                      StatusPill(
                        label: '已成 ${task.succeededCount}/${task.candidateCount}',
                        icon: isAllSucceeded
                            ? LucideIcons.circleCheck
                            : LucideIcons.layers,
                        color: isAllSucceeded
                            ? CourseLensTheme.successGreen
                            : (task.succeededCount > 0
                                ? CourseLensTheme.tealAccent
                                : Colors.blueGrey),
                        compact: true,
                      ),
                      if (attentionCount > 0)
                        StatusPill(
                          label: '$attentionCount 项异常',
                          icon: LucideIcons.triangleAlert,
                          color: CourseLensTheme.dangerRed,
                          compact: true,
                        ),
                    ],
                  ],
                ),
              ),

              if (task.candidateCount > 1) ...<Widget>[
                const SizedBox(height: 8),
                MotionProgressBar(
                  value: task.succeededCount / task.candidateCount,
                  color: isAllSucceeded ? cl.success : glass.accent,
                  backgroundColor: glass.fillTertiary,
                  minHeight: 3.5,
                ),
              ],

              const SizedBox(height: 10),

              // 底部操作栏：排序组合 + 模式切换（左）与 移除任务（右）明确隔离，增大触控面积
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        // 优先级微调组（独立容器 + 38x36 宽敞触控区）
                        Container(
                          decoration: BoxDecoration(
                            color: glass.fillTertiary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: '上移优先级',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 38,
                                  minHeight: 36,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: task.canMoveUp
                                    ? () => controller.moveGrabTask(task.id, -1)
                                    : null,
                                icon: const Icon(LucideIcons.arrowUp, size: 15),
                              ),
                              SizedBox(
                                height: 16,
                                child: VerticalDivider(
                                  width: 1,
                                  thickness: 0.5,
                                  color: glass.separator,
                                ),
                              ),
                              IconButton(
                                tooltip: '下移优先级',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 38,
                                  minHeight: 36,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: task.canMoveDown
                                    ? () => controller.moveGrabTask(task.id, 1)
                                    : null,
                                icon:
                                    const Icon(LucideIcons.arrowDown, size: 15),
                              ),
                            ],
                          ),
                        ),
                        // 策略切换胶囊按钮（保留精确 tooltip「切换模式」及菜单项文案）
                        AppleGlassPopupMenu<GrabMode>(
                          tooltip: '切换模式',
                          constraints: const BoxConstraints(minWidth: 168),
                          onSelected: (mode) {
                            if (mode == GrabMode.SCHEDULED) {
                              onEditSchedule();
                            } else {
                              controller.setGrabTaskMode(task.id, mode);
                            }
                          },
                          entries: <AppleGlassMenuEntry<GrabMode>>[
                            AppleGlassMenuItem<GrabMode>(
                              value: GrabMode.IMMEDIATE,
                              label: '切换为：立即执行',
                              sfSymbol: 'bolt.horizontal',
                              checked: task.mode == GrabMode.IMMEDIATE,
                            ),
                            AppleGlassMenuItem<GrabMode>(
                              value: GrabMode.SCHEDULED,
                              label: '切换为：定时开抢…',
                              sfSymbol: 'clock',
                              checked: task.mode == GrabMode.SCHEDULED,
                            ),
                            AppleGlassMenuItem<GrabMode>(
                              value: GrabMode.SCAVENGE,
                              label: '切换为：满员捡漏',
                              sfSymbol: 'arrow.triangle.2.circlepath',
                              checked: task.mode == GrabMode.SCAVENGE,
                            ),
                          ],
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                            decoration: BoxDecoration(
                              color: glass.fillTertiary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  LucideIcons.arrowLeftRight,
                                  size: 14,
                                  color: cl.textPrimary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isCompact ? '模式' : '切换模式',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: cl.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  // 独立的危险移除按钮（远离排序与切换按钮，避免误触）
                  if (isCompact)
                    Container(
                      decoration: BoxDecoration(
                        color: cl.dangerSubtle,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: IconButton(
                        tooltip: '移除任务',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 36,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => controller.removeGrabTask(task.id),
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 15,
                          color: cl.dangerOnSubtle,
                        ),
                      ),
                    )
                  else
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: cl.dangerOnSubtle,
                        backgroundColor: cl.dangerSubtle,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => controller.removeGrabTask(task.id),
                      icon: const Icon(LucideIcons.trash2, size: 14.5),
                      label: const Text(
                        '移除',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
