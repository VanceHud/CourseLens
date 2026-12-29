import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/active_tab_controller.dart';
import '../core/folded_settings_button.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import 'grab_candidates_section.dart';
import 'grab_cloud_panel.dart';
import 'grab_command_deck.dart';
import 'grab_logs_console.dart';
import 'grab_residency_strip.dart';
import 'grab_task_list_section.dart';
import 'grab_ui_helpers.dart';

/// 「抢课」标签页（Liquid Glass + shadcn/ui Zinc 双风格统一驾驶舱）：
/// 首屏总览指挥台、本机/云端双引擎清晰分层、任务队列状态联动、候选筛选与可筛选等宽日志控制台。
class GrabScreen extends StatefulWidget {
  const GrabScreen({super.key});

  @override
  State<GrabScreen> createState() => _GrabScreenState();
}

class _GrabScreenState extends State<GrabScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);

  GrabEngineChannel? _preferredChannel;
  bool _lastWorkerSessionActive = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_handleScroll);
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients) return;
    final offset = _scrollCtrl.offset;
    final current = _isScrolledNotifier.value;
    final next = current ? offset > 4.0 : offset > 22.0;
    if (next != current) {
      _isScrolledNotifier.value = next;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_handleScroll);
    _scrollCtrl.dispose();
    _isScrolledNotifier.dispose();
    super.dispose();
  }

  GrabEngineChannel _resolveActiveChannel(bool workerActive) {
    if (workerActive != _lastWorkerSessionActive) {
      _lastWorkerSessionActive = workerActive;
      _preferredChannel =
          workerActive ? GrabEngineChannel.cloud : GrabEngineChannel.local;
    }
    if (!workerActive) {
      return GrabEngineChannel.local;
    }
    return _preferredChannel ?? GrabEngineChannel.cloud;
  }

  @override
  Widget build(BuildContext context) {
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        final cl = context.clColors;
        final isGlass = context.isLiquidGlassEnabled;
        final snap = controller.grabSnapshot;
        final workerActive = controller.isWorkerSessionActive;
        final activeChannel = _resolveActiveChannel(workerActive);
        final isCloudChannel =
            workerActive && activeChannel == GrabEngineChannel.cloud;

        return Scaffold(
          backgroundColor: isGlass ? Colors.transparent : null,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final isSplitDesktop =
                  width >= CourseLensMetrics.splitViewBreakpoint;
              final isDesktop = width > CourseLensMetrics.desktopBreakpoint;
              final isNarrow = width < CourseLensMetrics.narrowBreakpoint;
              final horizontalPad = isGlass
                  ? (isNarrow ? 16.0 : 24.0)
                  : (isNarrow ? 14.0 : CourseLensMetrics.space5);

              final commandDeck = GrabCommandDeck(
                controller: controller,
                localSnapshot: snap,
                activeChannel: activeChannel,
                onChannelChanged: (next) =>
                    setState(() => _preferredChannel = next),
                isNarrow: isNarrow,
              );

              final cloudTasksPanel = isCloudChannel
                  ? GrabCloudTasksPanel(
                      controller: controller,
                      localSnapshot: snap,
                    )
                  : null;

              final cloudEntryCard = !workerActive
                  ? GrabCloudEntryCard(controller: controller)
                  : null;

              final tasksSection = GrabTaskListSection(
                controller: controller,
                snapshot: snap,
                titleOverride: isCloudChannel
                    ? '本机编排队列（${snap.tasks.length}）'
                    : null,
                subtitleOverride: isCloudChannel
                    ? '调整优先级、开关或定时开抢后，点击上方「合并同步到云端」将更新本机任务并保留仅云端任务'
                    : null,
              );

              final candidatesSection = snap.candidates.isNotEmpty
                  ? GrabCandidatesSection(snapshot: snap)
                  : null;

              final logsSection = GrabLogsConsole(
                controller: controller,
                expandedHeight: isSplitDesktop,
                viewportHeight: height,
              );

              final residencyStrip = GrabResidencyStrip(controller: controller);

              final bodyItems = <Widget>[
                if (isSplitDesktop)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        flex: 7,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            commandDeck,
                            if (cloudTasksPanel != null) ...<Widget>[
                              const SizedBox(height: CourseLensMetrics.space5),
                              cloudTasksPanel,
                            ],
                            const SizedBox(height: CourseLensMetrics.space5),
                            tasksSection,
                            if (cloudEntryCard != null) ...<Widget>[
                              const SizedBox(height: CourseLensMetrics.space4),
                              cloudEntryCard,
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: CourseLensMetrics.space5),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (candidatesSection != null) ...<Widget>[
                              candidatesSection,
                              const SizedBox(height: CourseLensMetrics.space5),
                            ],
                            logsSection,
                            const SizedBox(height: CourseLensMetrics.space4),
                            residencyStrip,
                          ],
                        ),
                      ),
                    ],
                  )
                else ...<Widget>[
                  commandDeck,
                  const SizedBox(height: CourseLensMetrics.space3),
                  residencyStrip,
                  if (cloudTasksPanel != null) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    cloudTasksPanel,
                  ],
                  const SizedBox(height: CourseLensMetrics.space5),
                  tasksSection,
                  if (cloudEntryCard != null) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space4),
                    cloudEntryCard,
                  ],
                  if (candidatesSection != null) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    candidatesSection,
                  ],
                  const SizedBox(height: CourseLensMetrics.space5),
                  logsSection,
                ],
              ];

              final bottomPad = isDesktop
                  ? 36.0
                  : AppleGlassBottomBar.listBottomClearance +
                      MediaQuery.paddingOf(context).bottom;
              final showTransientStatus = controller.isBusy ||
                  controller.statusMessage.trim().isNotEmpty;

              final cloudRunning =
                  workerActive && (controller.cloudGrabSnapshot?.running ?? false);
              final anyRunning = cloudRunning || controller.isGrabLoopRunning;
              final headerSubtitle = workerActive
                  ? '云端网关已连接 · 云端 ${controller.cloudGrabSnapshot?.tasks.length ?? 0} / 本机 ${snap.taskCount} 项'
                  : (controller.isDemoMode
                      ? '演示沙盒 · 队列 ${snap.taskCount} 项'
                      : (controller.schoolName.trim().isEmpty
                          ? '队列 ${snap.taskCount} 项'
                          : '${controller.schoolName} · 队列 ${snap.taskCount} 项'));

              final glass = context.liquidGlass;
              final pillHeight =
                  AppleToolbarMetrics.pillHeight(isNarrow: !isDesktop);
              final compactStatusPill = width < 420;
              final statusLabel = cloudRunning
                  ? (compactStatusPill ? '云端中' : '云端运行中')
                  : (controller.isGrabLoopRunning
                      ? (compactStatusPill ? '运行中' : '轮询运行中')
                      : '已暂停');
              final trailingRow = Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AppleToolbarStatusPill(
                    height: pillHeight,
                    compact: compactStatusPill,
                    label: statusLabel,
                    dotColor: anyRunning ? glass.systemGreen : cl.neutral,
                    icon: cloudRunning
                        ? LucideIcons.cloud
                        : (controller.isGrabLoopRunning
                            ? LucideIcons.play
                            : LucideIcons.pause),
                  ),
                  if (!isDesktop) ...<Widget>[
                    const SizedBox(width: 6),
                    AppleToolbarGlassCluster(
                      height: pillHeight,
                      children: const <Widget>[
                        FoldedSettingsToolbarButton(
                          appleToolbarStyle: true,
                        ),
                      ],
                    ),
                  ],
                ],
              );

              final Widget header = isDesktop
                  ? ApplePageHeader(
                      title: '抢课与捡漏队列',
                      subtitle: headerSubtitle,
                      isScrolled: false,
                      isWide: true,
                      showScrolledHairline: false,
                      horizontalPadding: horizontalPad,
                      trailing: trailingRow,
                    )
                  : ValueListenableBuilder<bool>(
                      valueListenable: _isScrolledNotifier,
                      builder: (_, isScrolled, _) => ApplePageHeader(
                        title: '抢课与捡漏队列',
                        subtitle: headerSubtitle,
                        isScrolled: isScrolled,
                        isWide: false,
                        showScrolledHairline: true,
                        horizontalPadding: horizontalPad,
                        trailing: trailingRow,
                      ),
                    );

              final Widget scrollView = RepaintBoundary(
                child: ListView(
                  controller: _scrollCtrl,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    4,
                    horizontalPad,
                    bottomPad,
                  ),
                  children: <Widget>[
                    if (showTransientStatus)
                      StatusHeaderBanner(
                        isDemoMode: false,
                        schoolName: controller.schoolName,
                        studentName: controller.identity.name,
                        studentId: controller.identity.studentId,
                        department: controller.identity.department,
                        className: controller.identity.className,
                        statusMessage: controller.statusMessage,
                        isBusy: controller.isBusy,
                      ),
                    ...bodyItems,
                  ],
                ),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  header,
                  Expanded(
                    child: !isDesktop
                        ? ValueListenableBuilder<bool>(
                            valueListenable: _isScrolledNotifier,
                            child: scrollView,
                            builder: (_, isScrolled, child) =>
                                AppleScrollEdgeContainer(
                              isScrolled: isScrolled,
                              child: child!,
                            ),
                          )
                        : scrollView,
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
