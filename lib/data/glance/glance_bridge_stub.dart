import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'glance_bridge.dart';

GlanceBridge createPlatformGlanceBridgeImpl({
  MethodChannel? channel,
  MethodChannel? mobileChannel,
  bool Function()? isMacOsOverride,
  bool Function()? isMobileOverride,
}) =>
    const _StubGlanceBridge();

class _StubGlanceBridge implements GlanceBridge {
  const _StubGlanceBridge();

  @override
  bool get isSupported => false;

  @override
  bool get ownsMacOsMenuBar => false;

  @override
  Future<void> initialize({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
    void Function(String tab)? onOpenWindow,
    Future<void> Function()? onRefreshRequested,
    Future<void> Function(bool enabled)? onToggleShowLiveTitle,
    Future<void> Function()? onQuitRequested,
  }) async {}

  @override
  Future<void> updateSnapshot(
    GlanceSnapshot snapshot, {
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {}

  @override
  Future<void> setPreferences({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {}

  @override
  Future<void> clearSnapshot() async {}

  @override
  Future<GlanceDiagnostics?> getDiagnostics() async => null;

  @override
  Future<void> dispose() async {}
}
