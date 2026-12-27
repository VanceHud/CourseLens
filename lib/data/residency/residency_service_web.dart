import 'package:wakelock_plus/wakelock_plus.dart';

import 'residency_service.dart';

ResidencyService createPlatformResidencyServiceImpl() =>
    _WebResidencyService();

class _WebResidencyService implements ResidencyService {
  @override
  String get capabilityDescription =>
      'Web 浏览器端仅支持当前标签页保持开启时前台轮询（后台标签页会被浏览器节流冻结）';

  @override
  bool get supportsDesktopTray => false;

  @override
  bool get supportsLaunchAtStartup => false;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {}

  @override
  Future<bool> setCloseToTray(bool enabled) async => true;

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => true;

  @override
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  }) async {
    try {
      await WakelockPlus.toggle(enable: running);
    } catch (_) {
      // Screen Wake Lock API 在非 HTTPS 或被策略禁用时静默降级。
    }
  }

  @override
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {}

  @override
  Future<void> clearGlanceSnapshot() async {}

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> quitApp() async {}

  @override
  Future<void> dispose() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }
}
