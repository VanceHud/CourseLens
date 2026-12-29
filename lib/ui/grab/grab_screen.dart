import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/active_tab_controller.dart';
import '../core/folded_settings_button.dart';
import '../core/motion.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../settings/cloud_tasks_sheet.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

/// 「抢课」标签页（shadcn/ui Zinc 双栏工作台）：
/// 诚实后台能力声明、实连二次确认保护、桌面双栏优先级编排与等宽流水日志控制台。
class GrabScreen extends StatefulWidget {
  const GrabScreen({super.key});

  @override
  State<GrabScreen> createState() => _GrabScreenState();
}

class _GrabScreenState extends State<GrabScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);
  bool _residencyExpanded = false;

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

  String _modeLabel(GrabMode mode, int? startAt) {
    return switch (mode) {
      GrabMode.IMMEDIATE => '立即执行',
      GrabMode.SCAVENGE => '满员捡漏',
      GrabMode.SCHEDULED =>
        startAt == null ? '定时开抢' : '定时 ${_formatEpoch(startAt)}',
    };
  }

  String _cloudModeLabel(String modeName, int? startAt) {
    final mode = GrabMode.tryParse(modeName);
    return mode == null ? modeName : _modeLabel(mode, startAt);
  }

  String _formatEpoch(int epochSeconds) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$m-$d $hh:$mm';
  }

  String _formatFullDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d $hh:$mm';
  }

  (String, Color) _outcomeVisual(String outcomeName) {
    return switch (outcomeName) {
      'SUCCEEDED' => ('已抢入', CourseLensTheme.successGreen),
      'ALREADY_SELECTED' => ('已在已选名单', CourseLensTheme.successGreen),
      'NEEDS_CONFIRMATION' => (
          '待核实（仅查已选，禁重发写包）',
          CourseLensTheme.warningAmber,
        ),
      'SUBMITTED' => ('提交中', CourseLensTheme.tealAccent),
      'NO_CAPACITY' => ('暂无余量，等待下一拍', CourseLensTheme.tealAccent),
      'CONFLICT' => ('时间冲突', CourseLensTheme.dangerRed),
      'ROUND_CLOSED' => ('轮次未开放/已关闭', CourseLensTheme.dangerRed),
      'EXHAUSTED' => ('已达重试上限', CourseLensTheme.dangerRed),
      'FAILED' => ('停止/失败', CourseLensTheme.dangerRed),
      _ => ('排队待命', Colors.blueGrey),
    };
  }

  Color _logDotColor(String line, CourseLensColors cl) {
    if (line.contains('成功') ||
        line.contains('已抢入') ||
        line.contains('已选') ||
        line.contains('完成')) {
      return cl.success;
    }
    if (line.contains('失败') ||
        line.contains('冲突') ||
        line.contains('熔断') ||
        line.contains('异常') ||
        line.contains('错误')) {
      return cl.danger;
    }
    if (line.contains('超时') ||
        line.contains('待核实') ||
        line.contains('暂停') ||
        line.contains('停机')) {
      return cl.warning;
    }
    return cl.teal;
  }

  Future<bool> _confirmLiveActionIfNeeded(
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

  Future<void> _configureScheduledTask(
    BuildContext context,
    AppController controller,
    GrabTaskView task,
  ) async {
    final refNow = controller.now;
    var draft = task.startAtEpochSeconds != null
        ? DateTime.fromMillisecondsSinceEpoch(task.startAtEpochSeconds! * 1000)
        : refNow.add(const Duration(minutes: 30)).copyWith(
              second: 0,
              millisecond: 0,
              microsecond: 0,
            );

    final chosen = await showShadGlassDialog<DateTime>(
      context: context,
      maxWidth: 420,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final cl = ctx.clColors;
          final glass = ctx.liquidGlass;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '设置定时开抢时刻',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                  color: cl.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                task.name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: cl.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                  color: glass.fillTertiary,
                  shape: CourseLensTheme.adaptiveRoundedShape(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.clock,
                      size: 16,
                      color: glass.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '目标时间：${_formatFullDateTime(draft)}',
                        style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  LiquidGlassChoicePill(
                    compact: true,
                    label: '+10 分钟',
                    selected: false,
                    onTap: () => setDialogState(() {
                      draft = refNow.add(const Duration(minutes: 10)).copyWith(
                            second: 0,
                            millisecond: 0,
                            microsecond: 0,
                          );
                    }),
                  ),
                  LiquidGlassChoicePill(
                    compact: true,
                    label: '+30 分钟',
                    selected: false,
                    onTap: () => setDialogState(() {
                      draft = refNow.add(const Duration(minutes: 30)).copyWith(
                            second: 0,
                            millisecond: 0,
                            microsecond: 0,
                          );
                    }),
                  ),
                  LiquidGlassChoicePill(
                    compact: true,
                    label: '次日 08:30',
                    selected: false,
                    onTap: () => setDialogState(() {
                      final nextDay = refNow.add(const Duration(days: 1));
                      draft = DateTime(
                        nextDay.year,
                        nextDay.month,
                        nextDay.day,
                        8,
                        30,
                      );
                    }),
                  ),
                  LiquidGlassChoicePill(
                    compact: true,
                    label: '次日 12:30',
                    selected: false,
                    onTap: () => setDialogState(() {
                      final nextDay = refNow.add(const Duration(days: 1));
                      draft = DateTime(
                        nextDay.year,
                        nextDay.month,
                        nextDay.day,
                        12,
                        30,
                      );
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final firstDate = refNow.isBefore(draft) ? refNow : draft;
                  final date = await showDatePicker(
                    context: ctx,
                    initialDate: draft,
                    firstDate: firstDate,
                    lastDate: refNow.add(const Duration(days: 180)),
                  );
                  if (date == null || !ctx.mounted) return;
                  final time = await showTimePicker(
                    context: ctx,
                    initialTime: TimeOfDay.fromDateTime(draft),
                  );
                  if (time == null || !ctx.mounted) return;
                  setDialogState(() {
                    draft = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      time.hour,
                      time.minute,
                    );
                  });
                },
                icon: const Icon(LucideIcons.calendarClock, size: 15),
                label: const Text('精确选择日期与时刻'),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  LiquidGlassButton(
                    compact: true,
                    height: 36,
                    style: LiquidGlassButtonStyle.clear,
                    enableBlur: false,
                    enableShader: false,
                    label: '取消',
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                  ),
                  const SizedBox(width: 8),
                  LiquidGlassButton(
                    compact: true,
                    height: 36,
                    style: LiquidGlassButtonStyle.prominent,
                    enableBlur: false,
                    enableShader: false,
                    label: '保存定时开抢',
                    onPressed: () => Navigator.of(dialogCtx).pop(draft),
                  ),
                ],
              ),
            ],
          );
        },
      ),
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
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        final cl = context.clColors;
        final isGlass = context.isLiquidGlassEnabled;
        final snap = controller.grabSnapshot;

        return Scaffold(
          backgroundColor: isGlass ? Colors.transparent : null,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isSplitDesktop =
                  width >= CourseLensMetrics.splitViewBreakpoint;
              final isDesktop = width > CourseLensMetrics.desktopBreakpoint;
              final isNarrow = width < CourseLensMetrics.narrowBreakpoint;
              final horizontalPad = isGlass
                  ? (isNarrow ? 16.0 : 24.0)
                  : (isNarrow ? 14.0 : CourseLensMetrics.space5);

              final cloudSection = _buildCloudWorkerGrabSection(
                context,
                controller,
                snap,
              );
              final controlSection = _buildControlSection(
                context,
                controller,
                snap,
              );
              final tasksSection = _buildTasksSection(context, controller, snap);
              final candidatesSection = snap.candidates.isNotEmpty
                  ? _buildCandidatesSection(context, snap)
                  : null;
              final logsSection = _buildLogsSection(
                context,
                controller,
                expandedHeight: isSplitDesktop,
              );
              final residencyStrip = _buildResidencyStrip(context, controller);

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
                            if (controller.isWorkerSessionActive) ...<Widget>[
                              cloudSection,
                              const SizedBox(height: CourseLensMetrics.space5),
                            ],
                            controlSection,
                            const SizedBox(height: CourseLensMetrics.space5),
                            tasksSection,
                            if (!controller.isWorkerSessionActive) ...<Widget>[
                              const SizedBox(height: CourseLensMetrics.space5),
                              cloudSection,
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
                  residencyStrip,
                  if (controller.isWorkerSessionActive) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space4),
                    cloudSection,
                  ],
                  const SizedBox(height: CourseLensMetrics.space4),
                  controlSection,
                  const SizedBox(height: CourseLensMetrics.space5),
                  tasksSection,
                  if (!controller.isWorkerSessionActive) ...<Widget>[
                    const SizedBox(height: CourseLensMetrics.space5),
                    cloudSection,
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
              final headerSubtitle = controller.isDemoMode
                  ? '演示沙盒 · 队列 ${snap.taskCount} 项'
                  : (controller.schoolName.trim().isEmpty
                      ? '队列 ${snap.taskCount} 项'
                      : '${controller.schoolName} · 队列 ${snap.taskCount} 项');

              final glass = context.liquidGlass;
              final pillHeight =
                  AppleToolbarMetrics.pillHeight(isNarrow: !isDesktop);
              final compactStatusPill = width < 420;
              final statusLabel = controller.isGrabLoopRunning
                  ? (compactStatusPill ? '运行中' : '轮询运行中')
                  : '已暂停';
              final trailingRow = Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AppleToolbarStatusPill(
                    height: pillHeight,
                    compact: compactStatusPill,
                    label: statusLabel,
                    dotColor: controller.isGrabLoopRunning
                        ? glass.systemGreen
                        : cl.neutral,
                    icon: controller.isGrabLoopRunning
                        ? LucideIcons.play
                        : LucideIcons.pause,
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

  Widget _buildResidencyStrip(BuildContext context, AppController controller) {
    final cl = context.clColors;
    final theme = Theme.of(context);
    final motion = CourseLensMotion.of(context);
    final showLiveActivityRow = controller.supportsLiveActivities;
    final liveStatus = controller.liveActivityStatus;
    final (String liveLabel, Color liveColor) = !liveStatus.activitiesEnabled
        ? ('系统未授权', CourseLensTheme.warningAmber)
        : (liveStatus.grabActivityActive
            ? ('上岛运行中', CourseLensTheme.successGreen)
            : (controller.grabLiveActivityEnabled
                ? ('已启用', CourseLensTheme.brandBlue)
                : ('已关闭', Colors.blueGrey)));

    return PaperGroup(
      subtle: true,
      borderRadius:
          context.isLiquidGlassEnabled ? null : CourseLensMetrics.radiusSmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () =>
                setState(() => _residencyExpanded = !_residencyExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.shield,
                        size: 14.5,
                        color: cl.brandOnSubtle,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '当前平台常驻与安全边界 · 超时仅查已选禁重发',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _residencyExpanded ? '收起' : '详情',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cl.brandOnSubtle,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: _residencyExpanded ? 0.5 : 0.0,
                        duration: motion.normal,
                        curve: motion.enterCurve,
                        child: Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: cl.brandOnSubtle,
                        ),
                      ),
                    ],
                  ),
                  MotionExpandable(
                    expanded: _residencyExpanded,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '硬红线保护：网络超时落入 RESULT_UNKNOWN 时只查询已选列表核实，连续 4 次未决即停机。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            controller.residencyDescription,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cl.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showLiveActivityRow) ...<Widget>[
            Divider(
              height: 1,
              thickness: CourseLensMetrics.hairline,
              color: cl.border,
            ),
            Padding(
              key: const Key('grab-live-activity-strip'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.activity,
                    size: 14.5,
                    color: liveStatus.grabActivityActive
                        ? CourseLensTheme.successGreen
                        : cl.brandOnSubtle,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '抢课灵动岛实时进度',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cl.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        StatusPill(
                          key: const Key('grab-live-activity-status-pill'),
                          label: liveLabel,
                          color: liveColor,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppleGlassSwitch(
                    key: const Key('grab-live-activity-switch'),
                    value: controller.grabLiveActivityEnabled,
                    onChanged: controller.setGrabLiveActivityEnabled,
                    semanticLabel: '抢课灵动岛实时进度',
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCloudWorkerGrabSection(
    BuildContext context,
    AppController controller,
    GrabSnapshotView snap,
  ) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    if (!controller.isWorkerSessionActive) {
      final savedGw = controller.savedWorkerGateways.firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const EditorialSectionHeader(
            title: '云端无人值守抢课',
            subtitle: '连接自建 Cloudflare Worker 网关后可脱离手机锁屏与电脑休眠限制',
            trailing: StatusPill(
              label: '未连接云端网关',
              color: Colors.blueGrey,
              compact: true,
            ),
          ),
          PaperGroup(
            subtle: true,
            padding: const EdgeInsets.all(CourseLensMetrics.space4),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: <Widget>[
                if (savedGw != null)
                  FilledButton.tonalIcon(
                    onPressed: controller.isBusy
                        ? null
                        : () => controller.connectSavedWorkerGateway(savedGw),
                    icon: const Icon(LucideIcons.cloud, size: 15),
                    label: Text('一键切换至云端网关（${savedGw.displayTitle}）'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => controller.openSettings(),
                  icon: const Icon(LucideIcons.settings2, size: 15),
                  label: Text(
                    savedGw != null ? '管理已存网关与 API Key' : '前往设置配置 Worker 网关',
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final cloud = controller.cloudGrabSnapshot;
    final cloudTasks = cloud?.tasks ?? const <CloudGrabTaskView>[];
    final running = cloud?.running ?? false;
    final stopped = cloud?.stopped ?? false;
    final busy =
        controller.isLoadingCloudTasks || controller.isMutatingCloudState;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '云端无人值守抢课（Cloudflare Durable Object）',
          subtitle: stopped && (cloud?.stopReason.isNotEmpty ?? false)
              ? '云端熔断停机：${cloud!.stopReason}'
              : '已连接 ${controller.activeWorkerUrl} · 即使关闭 App 仍按礼貌节拍推进',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedSwitcher(
                duration: CourseLensMotion.of(context).fast,
                child: StatusPill(
                  key: ValueKey<String>('${running}_$stopped'),
                  label: running
                      ? '云端轮询中'
                      : (stopped ? '已熔断停机' : '云端待命'),
                  color: running
                      ? CourseLensTheme.successGreen
                      : (stopped ? CourseLensTheme.dangerRed : Colors.blueGrey),
                  compact: true,
                ),
              ),
              const SizedBox(width: 4),
              MotionRefreshButton(
                tooltip: '刷新云端抢课状态',
                iconSize: 15.5,
                color: cl.textSecondary,
                onPressed: busy ? null : controller.refreshWorkerCloudState,
              ),
            ],
          ),
        ),
        PaperGroup(
          elevated: running,
          padding: const EdgeInsets.all(CourseLensMetrics.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (busy) ...<Widget>[
                const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 10),
              ],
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
                        : () =>
                            controller.refreshWorkerCloudState(silent: false),
                    child: const Text('重试同步'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: (busy || snap.taskCount == 0)
                        ? null
                        : () => controller.syncLocalGrabQueueToCloud(),
                    icon: const Icon(LucideIcons.cloudUpload, size: 15),
                    label: Text('同步本地队列到云端（${snap.taskCount}）'),
                  ),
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
                              (cloudTasks.isEmpty && snap.taskCount == 0))
                          ? null
                          : () async {
                              final count = cloudTasks.isNotEmpty
                                  ? cloudTasks.length
                                  : snap.taskCount;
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
                    onPressed: () => showCloudTasksSheet(context),
                    icon: const Icon(LucideIcons.listChecks, size: 15),
                    label: const Text('查看云端任务列表'),
                  ),
                  if (cloudTasks.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: cl.dangerOnSubtle,
                      ),
                      onPressed: busy ? null : controller.clearCloudGrabQueue,
                      icon: const Icon(LucideIcons.trash2, size: 15),
                      label: const Text('清空云端队列'),
                    ),
                ],
              ),
              if (cloudTasks.isNotEmpty) ...<Widget>[
                Divider(
                  height: 22,
                  thickness: CourseLensMetrics.hairline,
                  color: cl.border,
                ),
                Text(
                  '云端托管中的志愿（${cloudTasks.length}）· 累计推进 ${cloud?.totalTicks ?? 0} 拍',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: cl.textSecondary,
                    fontFeatures: CourseLensTheme.tabularFeatures,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < cloudTasks.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 14,
                      thickness: CourseLensMetrics.hairline,
                      color: cl.border,
                    ),
                  Builder(
                    builder: (_) {
                      final ct = cloudTasks[i];
                      return Row(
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
                                      ct.name,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: cl.textPrimary,
                                      ),
                                    ),
                                    StatusPill(
                                      label: _cloudModeLabel(
                                        ct.mode,
                                        ct.startAtEpochSeconds,
                                      ),
                                      color: CourseLensTheme.brandBlue,
                                      compact: true,
                                    ),
                                    if (ct.done)
                                      const StatusPill(
                                        label: '已完结',
                                        color: CourseLensTheme.successGreen,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                if (ct.lastSummary.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    ct.lastSummary,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cl.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                showCloudTaskDetailSheet(context, ct.taskId),
                            icon: const Icon(LucideIcons.activity, size: 14.5),
                            label: const Text('任务详情'),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControlSection(
    BuildContext context,
    AppController controller,
    GrabSnapshotView snap,
  ) {
    final running = controller.isGrabLoopRunning;
    final offlineReadOnly =
        !controller.isDemoMode && controller.isOfflineReadOnly;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EditorialSectionHeader(
          title: '本机前台调度控制器',
          subtitle: '支持连续礼貌节拍轮询或单拍推进验证；实连写操作受二次确认保护',
        ),
        PaperGroup(
          elevated: running,
          padding: const EdgeInsets.all(CourseLensMetrics.space4),
          child: Column(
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
                            onPressed: snap.taskCount == 0 || offlineReadOnly
                                ? null
                                : () async {
                                    final ok = await _confirmLiveActionIfNeeded(
                                      context,
                                      controller,
                                      isContinuousLoop: true,
                                      taskCount: snap.taskCount,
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
                    onPressed: snap.taskCount == 0 || offlineReadOnly
                        ? null
                        : () async {
                            final ok = await _confirmLiveActionIfNeeded(
                              context,
                              controller,
                              isContinuousLoop: false,
                              taskCount: snap.taskCount,
                            );
                            if (ok) {
                              await controller.stepGrabOnce();
                            }
                          },
                    icon: const Icon(LucideIcons.stepForward, size: 15),
                    label: const Text('单拍推进'),
                  ),
                  OutlinedButton.icon(
                    onPressed: snap.taskCount == 0 && controller.grabLogs.isEmpty
                        ? null
                        : controller.clearGrabQueue,
                    icon: const Icon(LucideIcons.trash2, size: 15),
                    label: const Text('清空队列'),
                  ),
                ],
              ),
              if (snap.stopped && snap.stopReason.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                InfoBanner(
                  tone: InfoBannerTone.danger,
                  message: '队列已自动熔断停止：${snap.stopReason}',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTasksSection(
    BuildContext context,
    AppController controller,
    GrabSnapshotView snap,
  ) {
    final theme = Theme.of(context);
    if (snap.tasks.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const EditorialSectionHeader(title: '抢课任务队列（0）'),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '抢课任务队列（${snap.tasks.length}）',
          subtitle: '自上而下按优先级调度；可调整顺序、切换模式或临时挂起',
        ),
        PaperGroup(
          children: <Widget>[
            for (var i = 0; i < snap.tasks.length; i++)
              _buildTaskRow(context, theme, controller, snap.tasks[i], i + 1),
          ],
        ),
      ],
    );
  }

  Widget _buildTaskRow(
    BuildContext context,
    ThemeData theme,
    AppController controller,
    GrabTaskView task,
    int rank,
  ) {
    final cl = context.clColors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: CourseLensMetrics.space4,
        vertical: 11,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minWidth: 28),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: task.enabled ? cl.brandSubtle : cl.neutralSubtle,
                  borderRadius:
                      BorderRadius.circular(CourseLensMetrics.radiusXs),
                ),
                alignment: Alignment.center,
                child: Text(
                  '#$rank',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: task.enabled ? cl.brandOnSubtle : cl.neutralOnSubtle,
                    fontFeatures: CourseLensTheme.tabularFeatures,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  task.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: task.enabled ? cl.textPrimary : cl.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AppleGlassSwitch(
                value: task.enabled,
                onChanged: (v) => controller.setGrabTaskEnabled(task.id, v),
                semanticLabel: task.name,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  StatusPill(
                    label: _modeLabel(task.mode, task.startAtEpochSeconds),
                    color: CourseLensTheme.brandBlue,
                    compact: true,
                  ),
                  StatusPill(
                    label: '已成 ${task.succeededCount}/${task.candidateCount}',
                    color: task.succeededCount > 0
                        ? CourseLensTheme.successGreen
                        : Colors.blueGrey,
                    compact: true,
                  ),
                  if (task.mode == GrabMode.SCHEDULED)
                    InkWell(
                      borderRadius:
                          BorderRadius.circular(CourseLensMetrics.radiusXs),
                      onTap: () =>
                          _configureScheduledTask(context, controller, task),
                      child: const StatusPill(
                        label: '修改时间',
                        color: CourseLensTheme.warningAmber,
                        icon: LucideIcons.calendarClock,
                        compact: true,
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    tooltip: '上移优先级',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: task.canMoveUp
                        ? () => controller.moveGrabTask(task.id, -1)
                        : null,
                    icon: const Icon(LucideIcons.arrowUp, size: 15),
                  ),
                  IconButton(
                    tooltip: '下移优先级',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: task.canMoveDown
                        ? () => controller.moveGrabTask(task.id, 1)
                        : null,
                    icon: const Icon(LucideIcons.arrowDown, size: 15),
                  ),
                  AppleGlassPopupMenu<GrabMode>(
                    tooltip: '切换模式',
                    constraints: const BoxConstraints(minWidth: 160),
                    onSelected: (mode) {
                      if (mode == GrabMode.SCHEDULED) {
                        _configureScheduledTask(context, controller, task);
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
                    child: const SizedBox(
                      width: 32,
                      height: 32,
                      child: Center(
                        child: Icon(LucideIcons.arrowLeftRight, size: 15),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '移除任务',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => controller.removeGrabTask(task.id),
                    icon: Icon(
                      LucideIcons.trash2,
                      size: 15,
                      color: cl.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCandidatesSection(BuildContext context, GrabSnapshotView snap) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EditorialSectionHeader(title: '候选教学班实时状态'),
        PaperGroup(
          children: <Widget>[
            for (final c in snap.candidates)
              Builder(
                builder: (_) {
                  final (text, tint) = _outcomeVisual(c.outcomeName);
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: CourseLensMetrics.space4,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            c.label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cl.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(label: text, color: tint, compact: true),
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
    AppController controller, {
    required bool expandedHeight,
  }) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final logs = controller.grabLogs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(title: '执行流水日志（${logs.length}）'),
        PaperGroup(
          subtle: true,
          padding: const EdgeInsets.all(12),
          child: logs.isEmpty
              ? Text(
                  '暂无执行记录。点击「启动轮询」或「单拍推进」后在此查看每拍协议动作。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cl.textSecondary,
                  ),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: expandedHeight ? 380 : 240,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: logs.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 11,
                      thickness: CourseLensMetrics.hairline,
                      color: cl.border,
                    ),
                    itemBuilder: (_, idx) {
                      final line = logs[idx];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(top: 5.5, right: 8),
                            decoration: BoxDecoration(
                              color: _logDotColor(line, cl),
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              line,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cl.textPrimary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
