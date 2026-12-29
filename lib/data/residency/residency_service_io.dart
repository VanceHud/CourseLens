// The desktop plugins (window_manager 0.7.x, tray_manager 0.9.x,
// launch_at_startup 0.6.x) moved to a nativeapi-based API. Their legacy.dart
// entry points preserve the 0.5.x API surface used here; the legacy classes
// are deprecated upstream and scheduled for removal. Migrating to the new
// nativeapi API is tracked separately from this dependency upgrade.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart'
    show Brightness, WidgetsBinding, WidgetsBindingObserver, debugPrint;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:launch_at_startup/legacy.dart';
import 'package:tray_manager/legacy.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/legacy.dart';

import 'residency_service.dart';

ResidencyService createPlatformResidencyServiceImpl() => _IoResidencyService();

class _IoResidencyService
    with WindowListener, TrayListener, WidgetsBindingObserver
    implements ResidencyService {
  bool _closeToTray = true;
  bool _useNativeMenuBar = false;
  bool _initialized = false;
  bool _isQuitting = false;
  bool _observingBrightness = false;
  bool _trayListenerAttached = false;
  bool _grabRunning = false;
  String _grabSummary = '空闲';
  GlanceSnapshot? _glanceSnapshot;
  Timer? _windowsRefreshTimer;
  void Function()? _onShowRequested;
  void Function(String tab)? _onOpenTabRequested;
  Future<void> Function()? _onQuitRequested;

  bool get _isDesktop => Platform.isMacOS || Platform.isWindows;

  /// macOS 启用原生 `MenuBarController` 时，完全跳过 `tray_manager`，杜绝顶部菜单栏双图标。
  bool get _usesTrayManager =>
      Platform.isWindows || (Platform.isMacOS && !_useNativeMenuBar);

  @override
  String get capabilityDescription {
    if (_isDesktop) {
      return '桌面端支持菜单栏/系统托盘常驻、关闭窗口隐藏至托盘、开机自启与抢课期间防休眠';
    }
    if (Platform.isAndroid) {
      return 'Android 支持前台常驻通知服务与防休眠唤醒锁，切到后台仍可持续轮询';
    }
    if (Platform.isIOS) {
      return 'iPhone 受 iOS 系统后台策略限制，仅支持应用在前台亮屏时轮询（已自动开启防息屏）';
    }
    return '当前平台仅支持前台运行';
  }

  @override
  bool get supportsDesktopTray => _isDesktop;

  @override
  bool get supportsLaunchAtStartup => _isDesktop;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {
    _closeToTray = closeToTray;
    _useNativeMenuBar = useNativeMenuBar;
    _onShowRequested = onShowRequested;
    _onOpenTabRequested = onOpenTabRequested;
    _onQuitRequested = onQuitRequested;
    if (_initialized) return;
    _initialized = true;

    try {
      if (_isDesktop) {
        await windowManager.ensureInitialized();
        windowManager.addListener(this);
        await windowManager.setPreventClose(_closeToTray);

        launchAtStartup.setup(
          appName: 'CourseLens',
          appPath: Platform.resolvedExecutable,
        );

        if (_usesTrayManager) {
          trayManager.addListener(this);
          _trayListenerAttached = true;
          await _syncTrayIcon();
          if (Platform.isWindows && !_observingBrightness) {
            WidgetsBinding.instance.addObserver(this);
            _observingBrightness = true;
          }
          await _refreshTrayPresentation();
        }
      } else if (Platform.isAndroid) {
        FlutterForegroundTask.init(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'courselens_grab_fg',
            channelName: 'CourseLens 抢课常驻服务',
            channelDescription: '抢课队列运行期间保持前台连接',
            channelImportance: NotificationChannelImportance.LOW,
            priority: NotificationPriority.LOW,
          ),
          iosNotificationOptions: const IOSNotificationOptions(
            showNotification: false,
          ),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.repeat(5000),
            allowWakeLock: true,
            allowWifiLock: true,
          ),
        );
      }
    } catch (_) {
      // 在无宿主窗口的 flutter test 环境中安全跳过原生通道初始化。
    }
  }

  String _resolveTrayIconAsset() {
    if (Platform.isMacOS) {
      return 'assets/brand/tray_icon.png';
    }
    final isDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    return isDark
        ? 'assets/brand/tray_icon_dark.ico'
        : 'assets/brand/tray_icon_light.ico';
  }

  Future<void> _syncTrayIcon() async {
    if (!_usesTrayManager) return;
    await _runNativeStep(
      'trayManager.setIcon',
      () => trayManager.setIcon(
        _resolveTrayIconAsset(),
        isTemplate: Platform.isMacOS,
      ),
    );
  }

  @override
  void didChangePlatformBrightness() {
    if (Platform.isWindows && !_isQuitting) {
      unawaited(_syncTrayIcon());
    }
  }

  Future<void> _refreshTrayPresentation() async {
    if (!_usesTrayManager || _isQuitting) return;
    if (Platform.isWindows) {
      final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final presentation = buildWindowsTrayPresentation(
        snapshot: _glanceSnapshot,
        nowEpochSec: nowEpochSec,
        grabRunning: _grabRunning,
        grabSummary: _grabSummary,
      );
      try {
        await trayManager.setToolTip(presentation.tooltip);
      } catch (_) {}
      try {
        final menu = Menu(
          items: <MenuItem>[
            for (final entry in presentation.items)
              entry.isSeparator
                  ? MenuItem.separator()
                  : MenuItem(
                      key: entry.key,
                      label: entry.label,
                      disabled: entry.disabled,
                    ),
          ],
        );
        await trayManager.setContextMenu(menu);
      } catch (_) {}
      return;
    }

    // Legacy macOS fallback when native MenuBarController is explicitly disabled.
    try {
      final menu = Menu(
        items: <MenuItem>[
          MenuItem(label: 'CourseLens · $_grabSummary', disabled: true),
          MenuItem.separator(),
          MenuItem(key: 'show_window', label: '打开主窗口'),
          MenuItem.separator(),
          MenuItem(key: 'quit_app', label: '彻底退出 CourseLens'),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (_) {}
  }

  void _ensureWindowsRefreshTimer() {
    if (!Platform.isWindows || !_initialized || _isQuitting) return;
    if (_glanceSnapshot == null ||
        _glanceSnapshot!.mode == GlanceSnapshot.modeEmpty) {
      _stopWindowsRefreshTimer();
      return;
    }
    _windowsRefreshTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      if (_isQuitting || !_initialized) {
        _stopWindowsRefreshTimer();
        return;
      }
      unawaited(_refreshTrayPresentation());
    });
  }

  void _stopWindowsRefreshTimer() {
    _windowsRefreshTimer?.cancel();
    _windowsRefreshTimer = null;
  }

  @override
  Future<bool> setCloseToTray(bool enabled) async {
    if (!_isDesktop) {
      _closeToTray = enabled;
      return true;
    }
    final applied = await _runNativeStep(
      'setPreventClose($enabled)',
      () => windowManager.setPreventClose(enabled),
    );
    if (applied) _closeToTray = enabled;
    return applied;
  }

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async {
    if (!_isDesktop) return true;
    return _runNativeStep(
      enabled ? 'launchAtStartup.enable' : 'launchAtStartup.disable',
      () async {
        final ok = enabled
            ? await launchAtStartup.enable()
            : await launchAtStartup.disable();
        if (!ok) throw StateError('系统拒绝了开机自启变更');
      },
    );
  }

  /// 执行单个原生步骤并记录失败原因，返回是否成功；失败不会中断后续步骤。
  Future<bool> _runNativeStep(
    String label,
    Future<void> Function() step,
  ) async {
    try {
      await step();
      return true;
    } catch (error) {
      debugPrint('ResidencyService: $label 失败：$error');
      return false;
    }
  }

  @override
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  }) async {
    _grabRunning = running;
    _grabSummary = statusSummary.trim().isEmpty
        ? (running ? '抢课运行中' : '空闲')
        : statusSummary.trim();

    try {
      await WakelockPlus.toggle(enable: running);
    } catch (_) {}

    if (_usesTrayManager) {
      await _refreshTrayPresentation();
    } else if (Platform.isAndroid) {
      try {
        if (running) {
          if (await FlutterForegroundTask.isRunningService) {
            await FlutterForegroundTask.updateService(
              notificationTitle: 'CourseLens 抢课运行中',
              notificationText: statusSummary,
            );
          } else {
            await FlutterForegroundTask.startService(
              serviceId: 256,
              notificationTitle: 'CourseLens 抢课运行中',
              notificationText: statusSummary,
            );
          }
        } else if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {
    _glanceSnapshot = snapshot;
    if (!Platform.isWindows || !_initialized || _isQuitting) return;
    await _refreshTrayPresentation();
    _ensureWindowsRefreshTimer();
  }

  @override
  Future<void> clearGlanceSnapshot() async {
    _glanceSnapshot = null;
    _stopWindowsRefreshTimer();
    if (!Platform.isWindows || !_initialized || _isQuitting) return;
    await _refreshTrayPresentation();
  }

  @override
  Future<void> showWindow() => _restoreWindow();

  @override
  Future<void> quitApp() => _quitApp();

  @override
  void onWindowClose() {
    if (_isQuitting) return;
    if (_closeToTray && _isDesktop) {
      unawaited(windowManager.hide());
    } else {
      unawaited(_quitApp());
    }
  }

  @override
  void onTrayIconMouseDown() {
    if (!_usesTrayManager) return;
    if (Platform.isWindows) {
      unawaited(_restoreWindow());
    } else {
      unawaited(trayManager.popUpContextMenu());
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    if (!_usesTrayManager) return;
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key ?? '';
    if (key == 'show_window') {
      unawaited(_restoreWindow());
    } else if (key.startsWith('open_schedule')) {
      unawaited(_restoreWindow(tab: 'schedule'));
    } else if (key == 'open_exams') {
      unawaited(_restoreWindow(tab: 'exams'));
    } else if (key == 'open_grab') {
      unawaited(_restoreWindow(tab: 'grab'));
    } else if (key == 'quit_app') {
      unawaited(_quitApp());
    }
  }

  Future<void> _restoreWindow({String? tab}) async {
    if (_isDesktop) {
      try {
        await windowManager.show();
        await windowManager.focus();
      } catch (_) {}
    }
    if (tab != null && tab.isNotEmpty) {
      _onOpenTabRequested?.call(tab);
    }
    _onShowRequested?.call();
  }

  Future<void> _quitApp() async {
    if (_isQuitting) return;
    _isQuitting = true;
    _closeToTray = false;
    _stopWindowsRefreshTimer();
    if (_observingBrightness) {
      WidgetsBinding.instance.removeObserver(this);
      _observingBrightness = false;
    }
    final onQuitRequested = _onQuitRequested;
    if (onQuitRequested != null) {
      await _runNativeStep('onQuitRequested', onQuitRequested);
    }
    if (!_isDesktop) return;
    final allowedClose = await _runNativeStep(
      'setPreventClose(false)',
      () => windowManager.setPreventClose(false),
    );
    if (_usesTrayManager) {
      await _runNativeStep('trayManager.destroy', trayManager.destroy);
    }
    if (allowedClose) {
      final closed = await _runNativeStep(
        'windowManager.close',
        windowManager.close,
      );
      if (closed) return;
    }
    await _runNativeStep('windowManager.destroy', windowManager.destroy);
  }

  @override
  Future<void> dispose() async {
    _stopWindowsRefreshTimer();
    _glanceSnapshot = null;
    if (_observingBrightness) {
      WidgetsBinding.instance.removeObserver(this);
      _observingBrightness = false;
    }
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    if (_trayListenerAttached) {
      trayManager.removeListener(this);
      _trayListenerAttached = false;
    }
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }
}
