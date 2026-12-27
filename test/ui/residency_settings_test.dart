import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeResidencyService implements ResidencyService {
  _FakeResidencyService({required this.succeeds});

  bool succeeds;
  final List<bool> closeToTrayCalls = <bool>[];
  final List<bool> launchAtStartupCalls = <bool>[];

  @override
  String get capabilityDescription => '测试环境常驻服务';

  @override
  bool get supportsDesktopTray => true;

  @override
  bool get supportsLaunchAtStartup => true;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {}

  @override
  Future<bool> setCloseToTray(bool enabled) async {
    closeToTrayCalls.add(enabled);
    return succeeds;
  }

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async {
    launchAtStartupCalls.add(enabled);
    return succeeds;
  }

  @override
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  }) async {}

  @override
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {}

  @override
  Future<void> clearGlanceSnapshot() async {}

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> quitApp() async {}

  @override
  Future<void> dispose() async {}
}

Future<AppController> _createController(ResidencyService residency) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await PreferencesStore.open();
  return AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: residency,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('开机自启注册成功时持久化偏好', () async {
    final residency = _FakeResidencyService(succeeds: true);
    final controller = await _createController(residency);
    addTearDown(controller.dispose);

    await controller.updateLaunchAtStartup(true);

    expect(residency.launchAtStartupCalls, <bool>[true]);
    expect(controller.launchAtStartupEnabled, isTrue);
  });

  test('开机自启注册失败时保持原偏好并提示，重试成功后清除错误', () async {
    final residency = _FakeResidencyService(succeeds: false);
    final controller = await _createController(residency);
    addTearDown(controller.dispose);

    await controller.updateLaunchAtStartup(true);

    expect(residency.launchAtStartupCalls, <bool>[true]);
    expect(controller.launchAtStartupEnabled, isFalse);
    expect(controller.statusMessage, contains('开机自启失败'));
    expect(controller.lastError, controller.statusMessage);

    residency.succeeds = true;
    await controller.updateLaunchAtStartup(true);
    expect(controller.launchAtStartupEnabled, isTrue);
    expect(controller.lastError, isNull);
  });

  test('关闭到托盘切换成功时持久化偏好', () async {
    final residency = _FakeResidencyService(succeeds: true);
    final controller = await _createController(residency);
    addTearDown(controller.dispose);

    await controller.updateCloseToTray(false);

    expect(residency.closeToTrayCalls, <bool>[false]);
    expect(controller.closeToTray, isFalse);
  });

  test('关闭到托盘切换失败时保持原偏好并提示，重试成功后清除错误', () async {
    final residency = _FakeResidencyService(succeeds: false);
    final controller = await _createController(residency);
    addTearDown(controller.dispose);

    await controller.updateCloseToTray(false);

    expect(residency.closeToTrayCalls, <bool>[false]);
    expect(controller.closeToTray, isTrue);
    expect(controller.statusMessage, contains('已保持原设置'));
    expect(controller.lastError, controller.statusMessage);

    residency.succeeds = true;
    await controller.updateCloseToTray(false);
    expect(controller.closeToTray, isFalse);
    expect(controller.lastError, isNull);
  });
}
