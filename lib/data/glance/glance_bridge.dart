import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'glance_bridge_stub.dart'
    if (dart.library.io) 'glance_bridge_io.dart'
    if (dart.library.js_interop) 'glance_bridge_web.dart';

/// 移动端桌面/锁屏小组件跨进程存储诊断信息（仅包含非敏感技术状态，绝不携带凭据或个人身份字段）。
class GlanceDiagnostics {
  const GlanceDiagnostics({
    required this.storageChannel,
    this.appGroupId = '',
    this.accessibleAppGroups = const <String>[],
    this.keychainAccessGroup = '',
    this.hasSnapshot = false,
    this.widgetExtensionFound = false,
    this.hasEmbeddedProvisioningProfile = false,
  });

  factory GlanceDiagnostics.fromMap(Map<Object?, Object?> raw) {
    final rawGroups = raw['accessibleAppGroups'];
    final groups = <String>[];
    if (rawGroups is List) {
      for (final item in rawGroups) {
        final clean = item?.toString().trim() ?? '';
        if (clean.isNotEmpty) {
          groups.add(clean);
        }
      }
    }
    return GlanceDiagnostics(
      storageChannel: raw['storageChannel']?.toString().trim() ?? 'none',
      appGroupId: raw['appGroupId']?.toString().trim() ?? '',
      accessibleAppGroups: List<String>.unmodifiable(groups),
      keychainAccessGroup: raw['keychainAccessGroup']?.toString().trim() ?? '',
      hasSnapshot: raw['hasSnapshot'] == true,
      widgetExtensionFound: raw['widgetExtensionFound'] == true,
      hasEmbeddedProvisioningProfile:
          raw['hasEmbeddedProvisioningProfile'] == true,
    );
  }

  /// 当前生效的共享通道标识：
  /// - `'app_group'`：已验证的共享 App Group 容器（原子 JSON 文件 + UserDefaults）
  /// - `'keychain'`：已通过共享 Keychain Access Group 写入/读取（兼容通配 P12 / 无 App Group 重签）
  /// - `'keychain_ready'`：检测到共享 Keychain Access Group，等待首次课表写入
  /// - `'shared_preferences'`：Android 应用内共享存储
  /// - `'local_only'`：仅写入宿主私有存储（当前签名无共享 App Group 且无共享 Keychain，桌面小组件不可见）
  /// - `'none'`：未检测到可用共享通道
  final String storageChannel;
  final String appGroupId;
  final List<String> accessibleAppGroups;
  final String keychainAccessGroup;
  final bool hasSnapshot;
  final bool widgetExtensionFound;
  final bool hasEmbeddedProvisioningProfile;

  /// 是否具备可跨进程共享给桌面/锁屏小组件的存储通道。
  bool get hasCrossProcessChannel =>
      storageChannel == 'app_group' ||
      storageChannel == 'keychain' ||
      storageChannel == 'keychain_ready' ||
      storageChannel == 'shared_preferences';

  /// 是否已成功写入非空课表快照且小组件可读。
  bool get isSyncedForWidgets =>
      hasSnapshot &&
      (storageChannel == 'app_group' ||
          storageChannel == 'keychain' ||
          storageChannel == 'shared_preferences');
}

/// 跨平台原生课表速览桥接层（macOS 菜单栏状态项与弹出面板、iOS/Android 桌面与锁屏小组件及深链路由）。
///
/// - macOS：通过 `MethodChannel('courselens/macos_menubar')` 同步脱敏 14 天 [GlanceSnapshot] 与外观偏好，
///   并接收 Swift -> Dart 的打开窗口、手动刷新、切换常驻文字及退出回调；
/// - iOS / Android：通过 `MethodChannel('courselens/glance')` 同步脱敏 14 天 [GlanceSnapshot] 与明暗状态，
///   并在初始化时读取冷启动深链（`getInitialDeepLink`）及监听热启动 `onDeepLink`（`courselens://open?tab=...`）；
/// - 非支持平台 / Web / 测试无原生通道环境：安全空操作，绝不抛出未捕获的 `MissingPluginException` 或 `PlatformException`。
abstract interface class GlanceBridge {
  /// macOS 原生菜单栏与 SwiftUI 弹出面板的 MethodChannel 名称。
  static const String macOsMenuBarChannelName = 'courselens/macos_menubar';

  /// 默认 macOS 菜单栏通道（供测试环境注册 mock handler）。
  static const MethodChannel macOsMenuBarChannel =
      MethodChannel(macOsMenuBarChannelName);

  /// iOS / Android 桌面与锁屏小组件及深链路由的 MethodChannel 名称。
  static const String mobileGlanceChannelName = 'courselens/glance';

  /// 默认移动端小组件与深链通道（供测试环境注册 mock handler）。
  static const MethodChannel mobileGlanceChannel =
      MethodChannel(mobileGlanceChannelName);

  /// `courselens://open?tab=<tab>` 支持的合法目标页签集合。
  static const Set<String> validDeepLinkTabs = <String>{
    'schedule',
    'exams',
    'grab',
    'settings',
    'courses',
    'ai',
  };

  /// 解析并校验 `courselens://open?tab=<tab>` 深链，返回规范化页签标识。
  ///
  /// - 仅接受 `courselens://open`（允许尾部斜杠及额外查询参数）；
  /// - 任意非 `courselens://` scheme、未知 host、非法路径或空字符串均返回 `null`；
  /// - `tab` 缺失、为空或不在 [validDeepLinkTabs] 内时回退至 `'schedule'`。
  static String? parseDeepLinkTab(String? rawUrl) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != 'courselens') return null;
    if (uri.host.toLowerCase() != 'open') return null;
    if (uri.path.isNotEmpty && uri.path != '/') return null;

    final rawTab = uri.queryParameters['tab']?.trim().toLowerCase() ?? '';
    return validDeepLinkTabs.contains(rawTab) ? rawTab : 'schedule';
  }

  /// 当前运行平台是否启用原生速览桥接（macOS / iOS / Android 为 `true`）。
  bool get isSupported;

  /// 当前平台是否由原生 `MenuBarController` 接管 macOS 顶部菜单栏状态图标（仅 macOS 为 `true`，用于避免与 `tray_manager` 双图标冲突）。
  bool get ownsMacOsMenuBar;

  Future<void> initialize({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
    void Function(String tab)? onOpenWindow,
    Future<void> Function()? onRefreshRequested,
    Future<void> Function(bool enabled)? onToggleShowLiveTitle,
    Future<void> Function()? onQuitRequested,
  });

  Future<void> updateSnapshot(
    GlanceSnapshot snapshot, {
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  });

  Future<void> setPreferences({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  });

  Future<void> clearSnapshot();

  /// 获取移动端小组件共享存储诊断信息；非移动端或原生通道不可用时安全返回 `null`。
  Future<GlanceDiagnostics?> getDiagnostics();

  Future<void> dispose();
}

GlanceBridge createPlatformGlanceBridge({
  MethodChannel? channel,
  MethodChannel? mobileChannel,
  bool Function()? isMacOsOverride,
  bool Function()? isMobileOverride,
}) =>
    createPlatformGlanceBridgeImpl(
      channel: channel,
      mobileChannel: mobileChannel,
      isMacOsOverride: isMacOsOverride,
      isMobileOverride: isMobileOverride,
    );
