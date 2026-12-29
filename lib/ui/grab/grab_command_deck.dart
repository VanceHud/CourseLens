import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../settings/cloud_tasks_sheet.dart';
import '../state/app_controller.dart';
import 'grab_ui_helpers.dart';

/// 抢课首屏驾驶舱（Command Deck）：
/// 整合引擎通道切换（云端托管 / 本机轮询）、核心状态计数、进度分布与主控操作。
class GrabCommandDeck extends StatelessWidget {
  const GrabCommandDeck({
    super.key,
    required this.controller,
    required this.localSnapshot,
    required this.activeChannel,
    required this.onChannelChanged,
    required this.isNarrow,
  });

  final AppController controller;
  final GrabSnapshotView localSnapshot;
  final GrabEngineChannel activeChannel;
  final ValueChanged<GrabEngineChannel> onChannelChanged;
  final bool isNarrow;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final isWorkerConnected = controller.isWorkerSessionActive;
    final isCloudView =
        isWorkerConnected && activeChannel == GrabEngineChannel.cloud;
    final cloud = controller.cloudGrabSnapshot;
    final cloudBusy =
        controller.isLoadingCloudTasks || controller.isMutatingCloudState;

    final summary = isCloudView
        ? GrabMetricsSummary.fromCloud(cloud)
        : GrabMetricsSummary.fromLocal(
            snap: localSnapshot,
            running: controller.isGrabLoopRunning,
          );

    final (String stateLabel, Color stateColor, IconData stateIcon) =
        summary.running
            ? (
                isCloudView ? '云端轮询中' : '轮询运行中',
                CourseLensTheme.successGreen,
                LucideIcons.activity,
              )
            : (summary.stopped
                ? (
                    '已熔断停机',
                    CourseLensTheme.dangerRed,
                    LucideIcons.shieldAlert,
                  )
                : (
                    isCloudView ? '云端待命' : '待命就绪',
                    Colors.blueGrey,
                    LucideIcons.pause,
                  ));

    final subtitleText = isCloudView
        ? (cloud == null
            ? '云端 Durable Object · 等待同步状态'
            : '已连接 ${controller.activeWorkerUrl} · 累计推进 ${cloud.totalTicks} 拍')
        : (controller.isDemoMode
            ? '本地演示沙盒 · 礼貌节拍验证（不发送真实请求）'
            : '${controller.schoolName.isEmpty ? '本机前台引擎' : controller.schoolName} · 实连写操作受二次确认保护');

    final showCloudSwitchNotice = isWorkerConnected &&
        !isCloudView &&
        (cloud?.running ?? false);
    final showLocalSwitchNotice = isWorkerConnected &&
        isCloudView &&
        controller.isGrabLoopRunning;

    return LiquidGlassSurface(
      key: const Key('grab-command-deck'),
      variant: LiquidGlassVariant.card,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      elevationShadow: true,
      enableBlur: false,
      enableShader: false,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 1. 顶栏：引擎身份 / 通道切换器 + 运行态微标
          Padding(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 14 : 16,
              14,
              isNarrow ? 14 : 16,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: summary.running
                            ? cl.successSubtle
                            : (isCloudView ? cl.tealSubtle : cl.brandSubtle),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        isCloudView ? LucideIcons.cloud : LucideIcons.cpu,
                        size: 17,
                        color: summary.running
                            ? cl.successOnSubtle
                            : (isCloudView
                                ? cl.tealOnSubtle
                                : cl.brandOnSubtle),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            isCloudView ? '云端无人值守驾驶舱' : '本机抢课驾驶舱',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.25,
                              color: cl.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitleText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: cl.textSecondary,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        AnimatedSwitcher(
                          duration: CourseLensMotion.of(context).fast,
                          child: StatusPill(
                            key: ValueKey<String>(
                              '${isCloudView}_${summary.running}_${summary.stopped}',
                            ),
                            label: stateLabel,
                            icon: stateIcon,
                            color: stateColor,
                            compact: true,
                          ),
                        ),
                        if (isCloudView) ...<Widget>[
                          const SizedBox(width: 2),
                          MotionRefreshButton(
                            tooltip: '刷新云端抢课状态',
                            iconSize: 15,
                            color: cl.textSecondary,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: cloudBusy
                                ? null
                                : controller.refreshWorkerCloudState,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                if (isWorkerConnected) ...<Widget>[
                  const SizedBox(height: 12),
                  EditorialSegmentedControl<GrabEngineChannel>(
                    key: const Key('grab-engine-switcher'),
                    compact: true,
                    selected: activeChannel,
                    onChanged: onChannelChanged,
                    options: <EditorialSegmentOption<GrabEngineChannel>>[
                      EditorialSegmentOption<GrabEngineChannel>(
                        value: GrabEngineChannel.cloud,
                        icon: LucideIcons.cloud,
                        label:
                            '云端托管 (${cloud?.tasks.length ?? 0})',
                      ),
                      EditorialSegmentOption<GrabEngineChannel>(
                        value: GrabEngineChannel.local,
                        icon: LucideIcons.laptop,
                        label: '本机轮询 (${localSnapshot.taskCount})',
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (isCloudView && cloudBusy)
            const LinearProgressIndicator(minHeight: 2)
          else
            Divider(
              height: 1,
              thickness: 0.5,
              indent: isNarrow ? 14 : 16,
              endIndent: isNarrow ? 14 : 16,
              color: glass.separator,
            ),

          // 2. KPI 核心计数摘要（4 列开放式排版 + 0.5pt 竖向发丝线）
          Padding(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 8 : 10,
              12,
              isNarrow ? 8 : 10,
              12,
            ),
            child: IntrinsicHeight(
              child: Row(
                children: <Widget>[
                  _DeckMetricCell(
                    label: '队列任务',
                    value: '${summary.totalTasks}',
                    unit: '项',
                    accent: cl.textPrimary,
                    isNarrow: isNarrow,
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    indent: 3,
                    endIndent: 3,
                    color: glass.separator,
                  ),
                  _DeckMetricCell(
                    label: '已抢入',
                    value: '${summary.succeededCount}',
                    unit: '门',
                    accent: summary.succeededCount > 0
                        ? cl.success
                        : cl.textSecondary,
                    isNarrow: isNarrow,
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    indent: 3,
                    endIndent: 3,
                    color: glass.separator,
                  ),
                  _DeckMetricCell(
                    label: summary.running ? '轮询中' : '待命',
                    value: '${summary.activeCount}',
                    unit: '项',
                    accent: summary.activeCount > 0
                        ? glass.accent
                        : cl.textSecondary,
                    isNarrow: isNarrow,
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    indent: 3,
                    endIndent: 3,
                    color: glass.separator,
                  ),
                  _DeckMetricCell(
                    label: '需关注',
                    value: '${summary.attentionCount}',
                    unit: '项',
                    accent: summary.attentionCount > 0
                        ? cl.danger
                        : cl.textSecondary,
                    isNarrow: isNarrow,
                  ),
                ],
              ),
            ),
          ),

          if (summary.totalCandidates > 0)
            Padding(
              padding: EdgeInsets.fromLTRB(
                isNarrow ? 14 : 16,
                0,
                isNarrow ? 14 : 16,
                12,
              ),
              child: AnimatedSegmentedBar(
                height: 4.5,
                gap: 2.5,
                segments: <SegmentedBarItem>[
                  SegmentedBarItem(
                    weight: summary.succeededCount.toDouble(),
                    color: cl.success,
                  ),
                  SegmentedBarItem(
                    weight: summary.activeCount.toDouble(),
                    color: glass.accent,
                  ),
                  SegmentedBarItem(
                    weight: summary.attentionCount.toDouble(),
                    color: cl.danger,
                  ),
                ],
              ),
            ),

          Divider(
            height: 1,
            thickness: 0.5,
            indent: isNarrow ? 14 : 16,
            endIndent: isNarrow ? 14 : 16,
            color: glass.separator,
          ),

          // 3. 异常/离线提示条 + 主控操作区
          Padding(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 14 : 16,
              12,
              isNarrow ? 14 : 16,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (showCloudSwitchNotice) ...<Widget>[
                  InfoBanner(
                    tone: InfoBannerTone.success,
                    icon: LucideIcons.cloud,
                    message: '云端 Durable Object 轮询正在运行中，可随时切回云端通道查看或暂停。',
                    action: TextButton(
                      onPressed: () =>
                          onChannelChanged(GrabEngineChannel.cloud),
                      child: const Text('切回云端'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (showLocalSwitchNotice) ...<Widget>[
                  InfoBanner(
                    tone: InfoBannerTone.info,
                    icon: LucideIcons.laptop,
                    message: '本机前台轮询仍在运行，避免双通道重复提交建议切回本机暂停。',
                    action: TextButton(
                      onPressed: () =>
                          onChannelChanged(GrabEngineChannel.local),
                      child: const Text('查看本机'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (isCloudView)
                  _buildCloudControls(context, cloud, cloudBusy)
                else
                  _buildLocalControls(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalControls(BuildContext context) {
    final running = controller.isGrabLoopRunning;
    final offlineReadOnly =
        !controller.isDemoMode && controller.isOfflineReadOnly;
    final canClear =
        localSnapshot.taskCount > 0 || controller.grabLogs.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (offlineReadOnly) ...<Widget>[
          InfoBanner(
            key: const Key('grab-offline-readonly-banner'),
            tone: InfoBannerTone.warning,
            icon: LucideIcons.wifiOff,
            message:
                '当前处于离线只读缓存模式：你仍可离线编排抢课队列优先级与定时开抢时刻（自动保存至本机），连接教务后即可启动实连轮询。',
            action: TextButton(
              onPressed: () => controller.openSettings(
                section: SettingsSectionTarget.login,
              ),
              child: const Text('去连接'),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            AnimatedSwitcher(
              duration: CourseLensMotion.of(context).fast,
              child: running
                  ? FilledButton.icon(
                      key: const ValueKey<String>('grab-pause-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: CourseLensTheme.warningAmber,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: controller.stopGrabLoop,
                      icon: const Icon(LucideIcons.pause, size: 15),
                      label: const Text('暂停轮询'),
                    )
                  : FilledButton.icon(
                      key: const ValueKey<String>('grab-start-btn'),
                      onPressed: localSnapshot.taskCount == 0 || offlineReadOnly
                          ? null
                          : () async {
                              final ok = await confirmLocalGrabWriteAction(
                                context,
                                controller,
                                isContinuousLoop: true,
                                taskCount: localSnapshot.taskCount,
                              );
                              if (ok) {
                                await controller.startGrabLoop();
                              }
                            },
                      icon: const Icon(LucideIcons.play, size: 15),
                      label: const Text('启动轮询'),
                    ),
            ),
            FilledButton.tonalIcon(
              onPressed: localSnapshot.taskCount == 0 || offlineReadOnly
                  ? null
                  : () async {
                      final ok = await confirmLocalGrabWriteAction(
                        context,
                        controller,
                        isContinuousLoop: false,
                        taskCount: localSnapshot.taskCount,
                      );
                      if (ok) {
                        await controller.stepGrabOnce();
                      }
                    },
              icon: const Icon(LucideIcons.stepForward, size: 15),
              label: const Text('单拍推进'),
            ),
            OutlinedButton.icon(
              key: const Key('grab-clear-local-btn'),
              onPressed: !canClear
                  ? null
                  : () async {
                      final ok = await confirmClearGrabQueueDialog(
                        context,
                        isCloud: false,
                        taskCount: localSnapshot.taskCount,
                        logCount: controller.grabLogs.length,
                      );
                      if (ok) {
                        await controller.clearGrabQueue();
                      }
                    },
              icon: const Icon(LucideIcons.trash2, size: 15),
              label: const Text('清空队列'),
            ),
          ],
        ),
        if (localSnapshot.stopped &&
            localSnapshot.stopReason.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          InfoBanner(
            tone: InfoBannerTone.danger,
            message: '队列已自动熔断停止：${localSnapshot.stopReason}',
          ),
        ],
      ],
    );
  }

  Widget _buildCloudControls(
    BuildContext context,
    CloudGrabSnapshot? cloud,
    bool busy,
  ) {
    final cl = context.clColors;
    final cloudTasks = cloud?.tasks ?? const <CloudGrabTaskView>[];
    final running = cloud?.running ?? false;
    final stopped = cloud?.stopped ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (cloud == null &&
            !busy &&
            controller.isServerUnreachable) ...<Widget>[
          InfoBanner(
            key: const Key('grab-cloud-offline-banner'),
            tone: InfoBannerTone.warning,
            icon: LucideIcons.wifiOff,
            message:
                '当前设备离线或暂无法连接云端 Worker 网关，无法读取最新任务快照；此前已在云端启动的 Durable Object 抢课与巡检任务仍在服务端独立运行，不会因本机断网中断。',
            action: TextButton(
              onPressed: busy
                  ? null
                  : () => controller.refreshWorkerCloudState(silent: false),
              child: const Text('重试同步'),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (running)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: CourseLensTheme.warningAmber,
                  foregroundColor: Colors.white,
                ),
                onPressed: busy ? null : controller.pauseCloudGrabEngine,
                icon: const Icon(LucideIcons.pause, size: 15),
                label: const Text('暂停云端轮询'),
              )
            else
              FilledButton.icon(
                onPressed: (busy ||
                        (cloudTasks.isEmpty && localSnapshot.taskCount == 0))
                    ? null
                    : () async {
                        final count = cloudTasks.isNotEmpty
                            ? cloudTasks.length
                            : localSnapshot.taskCount;
                        final ok = await confirmCloudGrabWriteAction(
                          context,
                          title: '确认启动云端无人值守抢课？',
                          description:
                              '当前已连接 Worker 网关（${controller.schoolName} · ${controller.accountKey}），将托管 $count 项抢课志愿。\n\n'
                              '• 启动后即使关闭本客户端，云端 Durable Object 仍会持续轮询；\n'
                              '• 若请求超时落入 RESULT_UNKNOWN，云端自动切换为只读核实已选名单，连续 4 次未决即停机。',
                          confirmLabel: '确认启动云端抢课',
                        );
                        if (ok) {
                          await controller.startCloudGrabConfirmed();
                        }
                      },
                icon: const Icon(LucideIcons.rocket, size: 15),
                label: const Text('启动云端无人值守抢课'),
              ),
            FilledButton.tonalIcon(
              onPressed: (busy || cloudTasks.isEmpty)
                  ? null
                  : () async {
                      final ok = await confirmCloudGrabWriteAction(
                        context,
                        title: '确认执行一拍云端选课请求？',
                        description:
                            '确认后云端网关将立即推进一拍真实选课请求，并将执行轨迹写入云端任务日志。',
                        confirmLabel: '确认云端单拍',
                      );
                      if (ok) {
                        await controller.stepCloudGrabConfirmed();
                      }
                    },
              icon: const Icon(LucideIcons.zap, size: 15),
              label: const Text('云端单拍推进'),
            ),
            OutlinedButton.icon(
              key: const Key('grab-merge-sync-cloud-btn'),
              onPressed: (busy || localSnapshot.taskCount == 0)
                  ? null
                  : () => controller.syncLocalGrabQueueToCloud(),
              icon: const Icon(LucideIcons.cloudUpload, size: 15),
              label: Text('合并同步到云端（${localSnapshot.taskCount}）'),
            ),
            OutlinedButton.icon(
              onPressed: () => showCloudTasksSheet(context),
              icon: const Icon(LucideIcons.listChecks, size: 15),
              label: const Text('查看云端任务列表'),
            ),
            if (cloudTasks.isNotEmpty)
              TextButton.icon(
                key: const Key('grab-clear-cloud-btn'),
                style: TextButton.styleFrom(
                  foregroundColor: cl.dangerOnSubtle,
                ),
                onPressed: busy
                    ? null
                    : () async {
                        final ok = await confirmClearGrabQueueDialog(
                          context,
                          isCloud: true,
                          taskCount: cloudTasks.length,
                        );
                        if (ok) {
                          await controller.clearCloudGrabQueue();
                        }
                      },
                icon: const Icon(LucideIcons.trash2, size: 15),
                label: const Text('清空云端队列'),
              ),
          ],
        ),
        if (stopped && (cloud?.stopReason.isNotEmpty ?? false)) ...<Widget>[
          const SizedBox(height: 10),
          InfoBanner(
            tone: InfoBannerTone.danger,
            message: '云端熔断停机：${cloud!.stopReason}',
          ),
        ],
      ],
    );
  }
}

class _DeckMetricCell extends StatelessWidget {
  const _DeckMetricCell({
    required this.label,
    required this.value,
    required this.unit,
    required this.accent,
    required this.isNarrow,
  });

  final String label;
  final String value;
  final String unit;
  final Color accent;
  final bool isNarrow;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: isNarrow ? 5 : 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: cl.textSecondary,
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  MotionNumberText(
                    text: value,
                    style: TextStyle(
                      fontSize: isNarrow ? 19 : 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 2.5),
                  Text(
                    unit,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: cl.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
