import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../apple/apple_glass.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'theme.dart';

/// 窄屏（移动端）折叠式「设置」顶栏入口按钮：
/// - 在桌面宽屏（侧栏底部已常驻账号与设置入口）下默认不重复显示；
/// - 处于演示模式或会话过期时在齿轮右上角叠加柔和状态徽点，方便一键登录与配置。
class FoldedSettingsToolbarButton extends StatelessWidget {
  const FoldedSettingsToolbarButton({
    super.key,
    this.appleToolbarStyle = true,
  });

  final bool appleToolbarStyle;

  @override
  Widget build(BuildContext context) {
    final (bool isDemoMode, bool sessionExpired) =
        context.select<AppController, (bool, bool)>(
      (c) => (c.isDemoMode, c.sessionExpired),
    );
    final shad = context.shad;
    final glass = context.liquidGlass;
    final hasAttentionDot = isDemoMode || sessionExpired;
    final dotColor = sessionExpired ? glass.systemRed : glass.systemOrange;

    Widget iconWithDot(Color iconColor, double size) {
      return Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Icon(LucideIcons.settings, size: size, color: iconColor),
          if (hasAttentionDot)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      );
    }

    if (appleToolbarStyle) {
      return AppleToolbarActionItem(
        key: const Key('folded-settings-button'),
        tooltip: '设置与账号',
        onPressed: () => context.read<AppController>().openSettings(),
        child: iconWithDot(context.clColors.textPrimary, 16),
      );
    }

    return Tooltip(
      message: '设置与账号',
      child: IconButton(
        key: const Key('folded-settings-button'),
        onPressed: () => context.read<AppController>().openSettings(),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: const EdgeInsets.all(5),
        icon: iconWithDot(shad.mutedForeground, 18),
      ),
    );
  }
}

/// 各业务页（课表 / 课程 / 学业）顶栏快捷 AI 触发按钮：
/// - 宽屏桌面：展开/切换右侧 AI 对照分栏，边看课表/选课边提问；
/// - 窄屏手机：直接切入底栏正中间的「AI」页并带入当前页上下文。
class QuickAiToolbarButton extends StatelessWidget {
  const QuickAiToolbarButton({
    super.key,
    required this.tooltip,
    required this.currentPageLabel,
    this.initialPrompt,
    this.appleToolbarStyle = true,
    this.label,
  });

  final String tooltip;
  final String currentPageLabel;
  final String? initialPrompt;
  final bool appleToolbarStyle;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final isDesktopAiPanelOpen = context.select<AppController, bool>(
      (c) => c.isDesktopAiPanelOpen,
    );
    final canSplitAi = CourseLensMetrics.supportsDesktopAiSplit(
      MediaQuery.sizeOf(context).width,
    );
    final isPanelActive = canSplitAi && isDesktopAiPanelOpen;
    final shad = context.shad;
    final glass = context.liquidGlass;

    void handleTap() {
      final controller = context.read<AppController>();
      if (canSplitAi &&
          initialPrompt == null &&
          controller.isDesktopAiPanelOpen) {
        controller.toggleDesktopAiPanel(open: false);
        return;
      }
      controller.openAiAssistant(
        initialPrompt: initialPrompt,
        currentPageLabel: currentPageLabel,
        isWideDesktop: canSplitAi,
      );
    }

    if (appleToolbarStyle) {
      return AppleToolbarActionItem(
        tooltip: tooltip,
        onPressed: handleTap,
        icon: LucideIcons.aperture,
        label: label,
        accent: isPanelActive,
      );
    }

    if (label != null && label!.trim().isNotEmpty) {
      return LiquidGlassButton(
        compact: true,
        height: 32,
        enableBlur: false,
        enableShader: false,
        style: isPanelActive
            ? LiquidGlassButtonStyle.regular
            : LiquidGlassButtonStyle.clear,
        onPressed: handleTap,
        icon: LucideIcons.aperture,
        foregroundColor: isPanelActive ? glass.accent : shad.foreground,
        label: label,
      );
    }

    return Tooltip(
      message: tooltip,
      child: IconButton(
        onPressed: handleTap,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: const EdgeInsets.all(5),
        icon: Icon(
          LucideIcons.aperture,
          size: 17.5,
          color: isPanelActive ? glass.accent : shad.mutedForeground,
        ),
      ),
    );
  }
}
