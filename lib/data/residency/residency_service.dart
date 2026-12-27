import '../../core/courselens_core.dart';
import 'residency_service_stub.dart'
    if (dart.library.io) 'residency_service_io.dart'
    if (dart.library.js_interop) 'residency_service_web.dart';

export '../../core/schedule/glance_snapshot.dart' show GlanceSnapshot;

/// Windows 托盘菜单项的纯 Dart 描述模型（便于在全平台单元测试中验证动态菜单构造）。
class WindowsTrayMenuEntry {
  const WindowsTrayMenuEntry({
    this.key,
    this.label = '',
    this.disabled = false,
    this.isSeparator = false,
  });

  const WindowsTrayMenuEntry.separator()
      : key = null,
        label = '',
        disabled = false,
        isSeparator = true;

  final String? key;
  final String label;
  final bool disabled;
  final bool isSeparator;
}

/// Windows 系统托盘实时提示与动态右键菜单的派生视图。
class WindowsTrayPresentation {
  const WindowsTrayPresentation({
    required this.tooltip,
    required this.items,
  });

  final String tooltip;
  final List<WindowsTrayMenuEntry> items;
}

/// 基于 14 天 [GlanceSnapshot] 与当前时间戳构建 Windows 托盘 Tooltip 与动态菜单项。
WindowsTrayPresentation buildWindowsTrayPresentation({
  GlanceSnapshot? snapshot,
  required int nowEpochSec,
  bool grabRunning = false,
  String grabSummary = '空闲',
}) {
  final effectiveGrabRunning =
      grabRunning || (snapshot?.grabStatus.running ?? false);
  final effectiveGrabActiveCount = snapshot?.grabStatus.activeCount ?? 0;
  final effectiveGrabSummary =
      (snapshot?.grabStatus.summary.trim().isNotEmpty ?? false)
          ? snapshot!.grabStatus.summary.trim()
          : (grabSummary.trim().isNotEmpty ? grabSummary.trim() : '空闲');

  if (snapshot == null || snapshot.mode == GlanceSnapshot.modeEmpty) {
    final statusLabel = effectiveGrabRunning
        ? '⚡ 抢课运行中 · $effectiveGrabSummary'
        : effectiveGrabSummary;
    final tooltip = _truncateTrayText(
      effectiveGrabRunning
          ? 'CourseLens · ⚡ 抢课运行中（$effectiveGrabSummary）'
          : 'CourseLens · $effectiveGrabSummary',
      120,
    );
    return WindowsTrayPresentation(
      tooltip: tooltip,
      items: <WindowsTrayMenuEntry>[
        WindowsTrayMenuEntry(label: 'CourseLens · $statusLabel', disabled: true),
        const WindowsTrayMenuEntry.separator(),
        WindowsTrayMenuEntry(
          key: 'open_grab',
          label: effectiveGrabRunning
              ? '⚡ 抢课运行中：$effectiveGrabSummary'
              : '抢课状态：$effectiveGrabSummary',
        ),
        const WindowsTrayMenuEntry.separator(),
        const WindowsTrayMenuEntry(key: 'show_window', label: '打开主窗口'),
        const WindowsTrayMenuEntry.separator(),
        const WindowsTrayMenuEntry(key: 'quit_app', label: '彻底退出 CourseLens'),
      ],
    );
  }

  final pulse = snapshot.pulseAt(nowEpochSec);
  final weekLabel = pulse.day?.teachingWeek != null
      ? '第 ${pulse.day!.teachingWeek} 周'
      : (pulse.day?.inTerm == false ? '假期' : '');

  String formatRoom(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? '' : ' @ $trimmed';
  }

  String formatDaysLeft(int? days) {
    if (days == null || days <= 0) return '今天';
    if (days == 1) return '明天';
    return '$days天后';
  }

  final String pulseHeader;
  final String tooltipMain;
  switch (pulse.state) {
    case GlancePulseState.ongoing:
      final cls = pulse.currentClass!;
      final remain = pulse.remainingMinutes ?? 0;
      pulseHeader = '上课中：${cls.name}（剩$remain分）';
      tooltipMain = '上课中：${cls.name}${formatRoom(cls.location)}（剩$remain分）';
    case GlancePulseState.upcoming:
      final cls = pulse.nextClass!;
      pulseHeader = '下节 ${cls.startClock} ${cls.name}';
      tooltipMain = '下节：${cls.startClock} ${cls.name}${formatRoom(cls.location)}';
    case GlancePulseState.finished:
      pulseHeader = '今日 ${pulse.totalTodayCount} 节课已结束';
      tooltipMain = '今日 ${pulse.totalTodayCount} 节课已结束';
    case GlancePulseState.empty:
      pulseHeader = pulse.day?.inTerm == false ? '当前非教学周' : '今日无课';
      tooltipMain = 'CourseLens · $pulseHeader';
  }

  final examPart = pulse.nextExam == null
      ? ''
      : ' | 考试：${pulse.nextExam!.name}（${formatDaysLeft(pulse.nextExamDaysLeft)}）';
  final grabPrefix = effectiveGrabRunning
      ? (effectiveGrabActiveCount > 0
          ? '⚡ 抢课($effectiveGrabActiveCount) · '
          : '⚡ 抢课中 · ')
      : '';
  final tooltip = _truncateTrayText('$grabPrefix$tooltipMain$examPart', 120);

  final headerParts = <String>[
    'CourseLens',
    if (snapshot.mode == GlanceSnapshot.modeDemo) '演示',
    if (weekLabel.isNotEmpty) weekLabel,
    pulseHeader,
  ];

  final items = <WindowsTrayMenuEntry>[
    WindowsTrayMenuEntry(
      label: _truncateTrayText(headerParts.join(' · '), 80),
      disabled: true,
    ),
    const WindowsTrayMenuEntry.separator(),
  ];

  final todayClasses = pulse.day?.classes ?? const <GlanceClassItem>[];
  if (todayClasses.isNotEmpty) {
    final visibleClasses = todayClasses.take(8).toList(growable: false);
    for (var i = 0; i < visibleClasses.length; i++) {
      final cls = visibleClasses[i];
      final isOngoing =
          cls.startEpochSec <= nowEpochSec && nowEpochSec < cls.endEpochSec;
      final isDone = cls.endEpochSec <= nowEpochSec;
      final prefix = isOngoing ? '▶' : (isDone ? '✓' : '•');
      final room = cls.location.trim().isEmpty ? '' : ' · ${cls.location.trim()}';
      final suffix = isOngoing ? '（上课中）' : '';
      items.add(
        WindowsTrayMenuEntry(
          key: 'open_schedule_$i',
          label: _truncateTrayText(
            '$prefix ${cls.startClock} ${cls.name}$room$suffix',
            72,
          ),
        ),
      );
    }
    if (todayClasses.length > visibleClasses.length) {
      items.add(
        WindowsTrayMenuEntry(
          key: 'open_schedule_more',
          label: '查看今日全部 ${todayClasses.length} 节课…',
        ),
      );
    }
  } else if (pulse.tomorrowClasses.isNotEmpty) {
    items.add(
      WindowsTrayMenuEntry(
        key: 'open_schedule_tomorrow',
        label: '明日预告：共 ${pulse.tomorrowClasses.length} 节课（点击查看）',
      ),
    );
  } else {
    items.add(
      const WindowsTrayMenuEntry(
        key: 'open_schedule_empty',
        label: '查看完整课表',
      ),
    );
  }

  if (pulse.nextExam != null) {
    final exam = pulse.nextExam!;
    final daysText = formatDaysLeft(pulse.nextExamDaysLeft);
    final loc = exam.location.trim().isEmpty ? '' : ' · ${exam.location.trim()}';
    items
      ..add(const WindowsTrayMenuEntry.separator())
      ..add(
        WindowsTrayMenuEntry(
          key: 'open_exams',
          label: _truncateTrayText(
            '近期考试：${exam.name}（$daysText$loc）',
            72,
          ),
        ),
      );
  }

  items
    ..add(const WindowsTrayMenuEntry.separator())
    ..add(
      WindowsTrayMenuEntry(
        key: 'open_grab',
        label: _truncateTrayText(
          effectiveGrabRunning
              ? '⚡ 抢课运行中：$effectiveGrabSummary'
              : '抢课状态：$effectiveGrabSummary',
          72,
        ),
      ),
    )
    ..add(const WindowsTrayMenuEntry.separator())
    ..add(const WindowsTrayMenuEntry(key: 'show_window', label: '打开主窗口'))
    ..add(const WindowsTrayMenuEntry(key: 'quit_app', label: '彻底退出 CourseLens'));

  return WindowsTrayPresentation(
    tooltip: tooltip,
    items: List<WindowsTrayMenuEntry>.unmodifiable(items),
  );
}

String _truncateTrayText(String raw, int maxChars) {
  final text = raw.trim();
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars - 1)}…';
}

/// 五端诚实分层的后台常驻 / 托盘 / 前台保活服务接口（ADR-005）。
///
/// - macOS：原生 `MenuBarController` 接管菜单栏图标（避免与 `tray_manager` 双图标冲突），
///   保留 `window_manager` 关闭到菜单栏、`launch_at_startup` 与 `wakelock_plus`；
/// - Windows：系统托盘（`tray_manager` 动态菜单 + 实时课程/考试 Tooltip）、
///   关闭到托盘（`window_manager`）、抢课防休眠（`wakelock_plus`）、开机自启（`launch_at_startup`）；
/// - Android：前台常驻通知服务（`flutter_foreground_task`）+ 屏幕/CPU 防休眠；
/// - iOS / Web：诚实展示仅支持前台亮屏轮询，配合防息屏锁（`wakelock_plus`）。
abstract interface class ResidencyService {
  /// 当前平台的常驻能力说明文案（供抢课页与设置页诚实展示）。
  String get capabilityDescription;

  /// 是否支持桌面托盘与关闭到托盘（macOS / Windows）。
  bool get supportsDesktopTray;

  /// 是否支持开机自启（macOS / Windows）。
  bool get supportsLaunchAtStartup;

  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  });

  /// 应用“关闭到托盘”设置；原生调用失败时返回 `false`，由调用方回滚偏好并提示。
  Future<bool> setCloseToTray(bool enabled);

  /// 注册/注销开机自启；系统拒绝或原生调用失败时返回 `false`。
  Future<bool> setLaunchAtStartup(bool enabled);

  /// 同步抢课循环运行状态（开启防休眠 / Android 前台通知 / 更新桌面托盘副标题）。
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  });

  /// 同步 14 天物化 [GlanceSnapshot]（Windows 端驱动实时托盘 Tooltip 与动态课表/考试菜单）。
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot);

  /// 退出登录或清空数据时清除托盘缓存快照并停用 Windows 定时刷新。
  Future<void> clearGlanceSnapshot();

  /// 唤起并聚焦主窗口（供原生 macOS 菜单栏等外部入口调用）。
  Future<void> showWindow();

  /// 执行彻底退出流程（停止保活/取消防关闭并关闭主窗口）。
  Future<void> quitApp();

  Future<void> dispose();
}

ResidencyService createPlatformResidencyService() =>
    createPlatformResidencyServiceImpl();
