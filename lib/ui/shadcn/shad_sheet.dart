import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/motion.dart';
import 'shad_card.dart';
import 'shadcn_theme.dart';

/// 统一液态玻璃抽屉外壳（清晰标题/副文 + 圆形轻玻璃关闭钮 + 0.5pt 柔和发丝分隔线）。
class ShadSheetScaffold extends StatelessWidget {
  const ShadSheetScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.isBusy = false,
    this.maxWidth = ShadMetrics.sheetMaxWidth,
    this.showCloseButton = false,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool isBusy;
  final double maxWidth;
  final bool showCloseButton;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shad = context.shad;
    final glass = context.liquidGlass;

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ShadMetrics.space5,
                2,
                ShadMetrics.space5,
                ShadMetrics.space3,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (subtitle != null &&
                            subtitle!.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            subtitle!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: shad.mutedForeground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 10),
                    trailing!,
                  ],
                  if (showCloseButton) ...<Widget>[
                    const SizedBox(width: 6),
                    LiquidGlassButton(
                      circular: true,
                      compact: true,
                      height: 30,
                      tooltip: '关闭',
                      style: LiquidGlassButtonStyle.clear,
                      enableBlur: false,
                      enableShader: false,
                      icon: LucideIcons.x,
                      foregroundColor: shad.mutedForeground,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ],
              ),
            ),
            if (isBusy)
              LinearProgressIndicator(
                minHeight: 2.0,
                color: glass.accent,
                backgroundColor: glass.accentTint,
              )
            else
              const ShadSeparator(),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// 全平台统一悬浮圆角液态玻璃模态抽屉入口（支持原生/着色器/柔光省电优雅降级）。
Future<T?> showShadSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool showDragHandle = true,
  bool isDismissible = true,
  bool enableDrag = true,
  double maxWidth = ShadMetrics.sheetMaxWidth,
}) {
  final motion = CourseLensMotion.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: false,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: Colors.transparent,
    elevation: 0,
    sheetAnimationStyle: motion.sheetAnimationStyle,
    builder: (sheetContext) {
      final glass = sheetContext.liquidGlass;
      final shad = sheetContext.shad;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: LiquidGlassSurface(
                variant: LiquidGlassVariant.regular,
                blurSigma: glass.modalBlurSigma,
                tintColor: glass.elevatedTint,
                borderRadius: BorderRadius.circular(glass.radiusSheet),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (showDragHandle)
                        Center(
                          child: Container(
                            width: 38,
                            height: 4.5,
                            margin: const EdgeInsets.only(top: 10, bottom: 8),
                            decoration: BoxDecoration(
                              color: shad.mutedForeground
                                  .withValues(alpha: glass.isDark ? 0.42 : 0.30),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      Flexible(child: builder(sheetContext)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// 统一悬浮液态玻璃模态对话框容器（连续超椭圆圆角 + 菲涅尔高光边）。
class ShadGlassDialog extends StatelessWidget {
  const ShadGlassDialog({
    super.key,
    required this.child,
    this.maxWidth = 440,
    this.padding = const EdgeInsets.all(ShadMetrics.space5),
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: LiquidGlassSurface(
          variant: LiquidGlassVariant.regular,
          blurSigma: glass.modalBlurSigma,
          tintColor: glass.elevatedTint,
          borderRadius: BorderRadius.circular(glass.radiusCard + 4),
          padding: padding,
          child: Material(
            type: MaterialType.transparency,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 弹出统一液态玻璃模态对话框（复用 [showShadDialog] 动效曲线与无障碍降级）。
Future<T?> showShadGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
  double maxWidth = 440,
  EdgeInsetsGeometry padding = const EdgeInsets.all(ShadMetrics.space5),
}) {
  return showShadDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    builder: (dialogContext) => ShadGlassDialog(
      maxWidth: maxWidth,
      padding: padding,
      child: builder(dialogContext),
    ),
  );
}

/// 全平台统一液态玻璃确认对话框（替代原生 Material `AlertDialog`）。
Future<bool?> showGlassConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  IconData? icon,
  Color? iconColor,
  String cancelLabel = '取消',
  required String confirmLabel,
  bool destructive = false,
  double maxWidth = 420,
}) {
  return showShadGlassDialog<bool>(
    context: context,
    maxWidth: maxWidth,
    padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
    builder: (dialogCtx) {
      final shad = dialogCtx.shad;
      final glass = dialogCtx.liquidGlass;
      final resolvedIconColor =
          iconColor ?? (destructive ? glass.systemRed : shad.foreground);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: ShapeDecoration(
                    color: resolvedIconColor.withValues(
                      alpha: glass.isDark ? 0.18 : 0.10,
                    ),
                    shape: kIsWeb
                        ? RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          )
                        : RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 17, color: resolvedIconColor),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: icon != null ? 4 : 0),
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: shad.foreground,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (message != null && message.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: shad.mutedForeground,
              ),
            ),
          ],
          if (content != null) ...<Widget>[
            const SizedBox(height: 12),
            content,
          ],
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              LiquidGlassButton(
                compact: true,
                height: 36,
                style: LiquidGlassButtonStyle.clear,
                enableBlur: false,
                enableShader: false,
                label: cancelLabel,
                onPressed: () => Navigator.of(dialogCtx).pop(false),
              ),
              const SizedBox(width: 8),
              LiquidGlassButton(
                compact: true,
                height: 36,
                style: destructive
                    ? LiquidGlassButtonStyle.destructive
                    : LiquidGlassButtonStyle.prominent,
                enableBlur: false,
                enableShader: false,
                label: confirmLabel,
                onPressed: () => Navigator.of(dialogCtx).pop(true),
              ),
            ],
          ),
        ],
      );
    },
  );
}
