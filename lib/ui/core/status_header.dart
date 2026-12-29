import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../apple/apple_glass.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'motion.dart';
import 'theme.dart';

/// 格式化展示用学籍身份文案（实连模式下保留学院与班级，保证信息完整且不冗长）。
String formatStudentIdentityLine({
  required bool isDemoMode,
  required String studentName,
  required String studentId,
  String department = '',
  String className = '',
}) {
  final parts = <String>[
    if (studentName.trim().isNotEmpty) studentName.trim(),
    if (studentId.trim().isNotEmpty) studentId.trim(),
  ];
  if (!isDemoMode) {
    final org = <String>[
      if (department.trim().isNotEmpty) department.trim(),
      if (className.trim().isNotEmpty) className.trim(),
    ].join(' / ');
    if (org.isNotEmpty) {
      parts.add(org);
    }
  }
  if (parts.isEmpty) return '未登录';
  return parts.join(' · ');
}

/// 轻量化统一上下文状态条：
/// - 宽屏下身份与演示登录入口由左侧悬浮液态玻璃侧栏承载，此处仅呈现细腻加载线及会话过期/错误告警；
/// - 窄屏下在需要展示身份的首屏以无框单行元信息呈现，带墨黑高对比「登录教务系统」按钮。
class StatusHeaderBanner extends StatelessWidget {
  const StatusHeaderBanner({
    super.key,
    required this.isDemoMode,
    required this.schoolName,
    required this.studentName,
    required this.studentId,
    required this.statusMessage,
    required this.isBusy,
    this.department = '',
    this.className = '',
    this.onLoginTap,
    this.trailing,
    this.showIdentityStrip = false,
    this.showStatusMessage = false,
  });

  final bool isDemoMode;
  final String schoolName;
  final String studentName;
  final String studentId;
  final String department;
  final String className;
  final String statusMessage;
  final bool isBusy;
  final VoidCallback? onLoginTap;
  final Widget? trailing;

  /// 是否在窄屏下展示无框单行学籍身份与演示登录入口（桌面宽屏由侧栏底部统一承载）。
  final bool showIdentityStrip;

  /// 是否展示非错误类常规操作回执（默认静默，仅展示错误与会话过期）。
  final bool showStatusMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    final glass = context.liquidGlass;
    final cl = context.clColors;
    final controller = Provider.of<AppController?>(context, listen: false);
    final isWide =
        MediaQuery.sizeOf(context).width > CourseLensMetrics.desktopBreakpoint;

    final effectiveDept = department.trim().isNotEmpty
        ? department
        : (controller?.identity.department ?? '');
    final effectiveClass = className.trim().isNotEmpty
        ? className
        : (controller?.identity.className ?? '');
    final displayUser = formatStudentIdentityLine(
      isDemoMode: isDemoMode,
      studentName: studentName,
      studentId: studentId,
      department: effectiveDept,
      className: effectiveClass,
    );
    final hasError = (controller?.lastError ?? '').trim().isNotEmpty;
    final connectionState = controller?.serverConnectionState ??
        (isDemoMode
            ? ServerConnectionState.demo
            : ServerConnectionState.online);
    final isOnSettings =
        controller?.selectedTabIndex == CourseLensTabs.settings;
    final showSessionExpired = controller != null &&
        controller.sessionExpired &&
        !isOnSettings;
    final renderIdentityRow = showIdentityStrip && !isWide;
    final showLoginCta =
        isDemoMode && (onLoginTap != null || controller != null);

    final showErrorBanner = statusMessage.trim().isNotEmpty && hasError;
    final showOfflineReadOnlyBanner = controller != null &&
        !isDemoMode &&
        controller.isOfflineReadOnly &&
        (controller.unreachableMessage ?? '').trim().isNotEmpty &&
        !isOnSettings &&
        !showSessionExpired;
    final isNetworkWarningError = showErrorBanner &&
        controller != null &&
        controller.isServerUnreachable &&
        !showSessionExpired;
    final showOfflineBanner =
        showOfflineReadOnlyBanner || isNetworkWarningError;
    final showDangerErrorBanner =
        showErrorBanner && !isNetworkWarningError && !showSessionExpired;
    final offlineBannerMessage = isNetworkWarningError
        ? statusMessage
        : (controller?.unreachableMessage ?? statusMessage);
    final showPlainStatus = statusMessage.trim().isNotEmpty &&
        !hasError &&
        !showOfflineBanner &&
        showStatusMessage;
    final isNarrowOfflineState = !isDemoMode &&
        (connectionState == ServerConnectionState.offlineCached ||
            connectionState == ServerConnectionState.unreachable);

    final statusDotColor = switch (connectionState) {
      ServerConnectionState.demo ||
      ServerConnectionState.offlineCached ||
      ServerConnectionState.unreachable =>
        glass.systemOrange,
      ServerConnectionState.sessionExpired => glass.systemRed,
      ServerConnectionState.online => glass.systemGreen,
    };
    final dangerTint = Color.alphaBlend(
      cl.danger.withValues(alpha: glass.isDark ? 0.20 : 0.09),
      glass.cardTint,
    );
    final dangerBorder = cl.danger.withValues(alpha: glass.isDark ? 0.36 : 0.22);
    final warningTint = Color.alphaBlend(
      glass.systemOrange.withValues(alpha: glass.isDark ? 0.18 : 0.10),
      glass.cardTint,
    );
    final warningBorder =
        glass.systemOrange.withValues(alpha: glass.isDark ? 0.36 : 0.22);
    final fallbackPreset = controller?.availableFallbackPreset;

    final narrowPrefix = isDemoMode
        ? '演示模式'
        : <String>[
            schoolName.trim().isEmpty ? '已连接教务' : schoolName,
            if (isNarrowOfflineState)
              connectionState == ServerConnectionState.offlineCached
                  ? '离线缓存'
                  : '连接受限',
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MotionExpandable(
          expanded: isBusy,
          useFastDuration: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 2.0,
                color: glass.accent,
                backgroundColor: glass.accentTint,
              ),
            ),
          ),
        ),
        if (renderIdentityRow) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Row(
              children: <Widget>[
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: statusDotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '$narrowPrefix · $displayUser',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: shad.mutedForeground,
                      fontFeatures: CourseLensTheme.tabularFeatures,
                    ),
                  ),
                ),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: 8),
                  trailing!,
                ],
                if (showLoginCta) ...<Widget>[
                  const SizedBox(width: 8),
                  LiquidGlassButton(
                    style: LiquidGlassButtonStyle.prominent,
                    compact: true,
                    height: 28,
                    enableBlur: false,
                    enableShader: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    label: '登录教务系统',
                    onPressed: onLoginTap ?? () => controller?.openSettings(),
                  ),
                ],
              ],
            ),
          ),
        ],
        MotionExpandable(
          expanded: showSessionExpired,
          child: showSessionExpired
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: LiquidGlassSurface(
                    variant: LiquidGlassVariant.card,
                    borderRadius: BorderRadius.circular(glass.radiusControl),
                    tintColor: dangerTint,
                    borderColor: dangerBorder,
                    elevationShadow: false,
                    enableBlur: false,
                    enableShader: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.shieldAlert,
                          size: 16,
                          color: cl.danger,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            controller.lastError ?? '教务会话已过期，请重新登录。',
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: cl.dangerOnSubtle,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        LiquidGlassButton(
                          style: LiquidGlassButtonStyle.destructive,
                          compact: true,
                          height: 28,
                          enableBlur: false,
                          enableShader: false,
                          label: '去重新登录',
                          onPressed: () => controller.openSettings(),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        MotionExpandable(
          expanded: showOfflineBanner,
          child: showOfflineBanner
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: LiquidGlassSurface(
                    key: const Key('status-banner-offline-warning'),
                    variant: LiquidGlassVariant.card,
                    borderRadius: BorderRadius.circular(glass.radiusControl),
                    tintColor: warningTint,
                    borderColor: warningBorder,
                    elevationShadow: false,
                    enableBlur: false,
                    enableShader: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9.5,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.wifiOff,
                          size: 15.5,
                          color: glass.systemOrange,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            offlineBannerMessage,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: cl.warningOnSubtle,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (controller.isOfflineReadOnly)
                          LiquidGlassButton(
                            key: const Key('status-banner-login-button'),
                            style: LiquidGlassButtonStyle.regular,
                            compact: true,
                            height: 28,
                            enableBlur: false,
                            enableShader: false,
                            label: '去连接登录',
                            onPressed: () => controller.openSettings(
                              section: SettingsSectionTarget.login,
                            ),
                          )
                        else ...<Widget>[
                          LiquidGlassButton(
                            key: const Key('status-banner-retry-button'),
                            style: LiquidGlassButtonStyle.regular,
                            compact: true,
                            height: 28,
                            enableBlur: false,
                            enableShader: false,
                            label: '重试',
                            onPressed: controller.isBusy
                                ? null
                                : controller.retryCurrentView,
                          ),
                          if (fallbackPreset != null &&
                              !isOnSettings) ...<Widget>[
                            const SizedBox(width: 6),
                            LiquidGlassButton(
                              key: const Key(
                                'status-banner-fallback-node-button',
                              ),
                              style: LiquidGlassButtonStyle.regular,
                              compact: true,
                              height: 28,
                              enableBlur: false,
                              enableShader: false,
                              label: '切换备用节点',
                              onPressed: controller.isBusy
                                  ? null
                                  : controller.switchToFallbackAcademicNode,
                            ),
                          ],
                        ],
                        const SizedBox(width: 4),
                        LiquidGlassButton(
                          key: const Key('status-banner-dismiss-button'),
                          circular: true,
                          compact: true,
                          height: 26,
                          style: LiquidGlassButtonStyle.clear,
                          enableBlur: false,
                          enableShader: false,
                          tooltip: '收起提示',
                          onPressed: controller.clearLastError,
                          child: Icon(
                            LucideIcons.x,
                            size: 13.5,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        MotionExpandable(
          expanded: showDangerErrorBanner,
          child: showDangerErrorBanner
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: LiquidGlassSurface(
                    variant: LiquidGlassVariant.card,
                    borderRadius: BorderRadius.circular(glass.radiusControl),
                    tintColor: dangerTint,
                    borderColor: dangerBorder,
                    elevationShadow: false,
                    enableBlur: false,
                    enableShader: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.circleAlert,
                          size: 15.5,
                          color: cl.danger,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            statusMessage,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: cl.dangerOnSubtle,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (controller != null) ...<Widget>[
                          const SizedBox(width: 6),
                          LiquidGlassButton(
                            key: const Key('status-banner-dismiss-button'),
                            circular: true,
                            compact: true,
                            height: 26,
                            style: LiquidGlassButtonStyle.clear,
                            enableBlur: false,
                            enableShader: false,
                            tooltip: '收起提示',
                            onPressed: controller.clearLastError,
                            child: Icon(
                              LucideIcons.x,
                              size: 13.5,
                              color: shad.mutedForeground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        MotionExpandable(
          expanded: showPlainStatus,
          useFastDuration: true,
          child: showPlainStatus
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: LiquidGlassPill(
                      variant: LiquidGlassVariant.card,
                      elevationShadow: false,
                      enableBlur: false,
                      enableShader: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        statusMessage,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: shad.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
