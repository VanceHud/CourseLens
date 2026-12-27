import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '测试环境常驻服务';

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

Future<AppController> _createController(RelayProbeFn prober) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await PreferencesStore.open();
  return AppController(
    preferences: prefs,
    secureStore: InMemorySecureStore(),
    residency: _NoopResidencyService(),
    relayProber: prober,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppController 长操作状态包络', () {
    test('探测中继时置位 isProbingRelay 并在完成后复位、各通知一次', () async {
      late AppController controller;
      final flagDuringProbe = <bool>[];
      controller = await _createController((url) async {
        flagDuringProbe.add(controller.isProbingRelay);
        return RelayHealthStatus(
          ok: true,
          endpoint: url,
          latencyMs: 1,
          message: '中继可用',
        );
      });
      addTearDown(controller.dispose);
      final notified = <bool>[];
      controller.addListener(() => notified.add(controller.isProbingRelay));

      final status = await controller.probeRelayHealth('https://relay.example');

      expect(status.ok, isTrue);
      expect(flagDuringProbe, <bool>[true]);
      expect(notified, <bool>[true, false]);
      expect(controller.isProbingRelay, isFalse);
      expect(controller.statusMessage, '中继可用');
    });

    test('探测抛出异常时仍复位 isProbingRelay 并通知', () async {
      final controller = await _createController(
        (_) async => throw StateError('network down'),
      );
      addTearDown(controller.dispose);
      final notified = <bool>[];
      controller.addListener(() => notified.add(controller.isProbingRelay));

      await expectLater(
        controller.probeRelayHealth('https://relay.example'),
        throwsStateError,
      );

      expect(notified, <bool>[true, false]);
      expect(controller.isProbingRelay, isFalse);
    });
  });
}
