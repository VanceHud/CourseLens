import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/runtime/apple_window_bridge.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import 'liquid_glass_theme.dart';

/// 原生 Apple Liquid Glass 可用性响应式构建器：
/// - 优先复用上层 [AppleNativeGlassScope] 已解析状态；
/// - 在模态抽屉 / 弹窗路由或独立挂载的组件树中自动探测并监听 [AppleWindowBridge.capabilityListenable]；
/// - 当系统开启高对比度（`highContrast`）、应用处于柔光省电模式（`reducedEffects`）或关闭动效（`!motion.isEnabled`）时，
///   自动安全降级为 `false`。
class AppleNativeGlassBuilder extends StatefulWidget {
  const AppleNativeGlassBuilder({
    super.key,
    required this.builder,
  });

  final Widget Function(BuildContext context, bool useNativeGlass) builder;

  /// 判断当前上下文所属路由是否被上层模态抽屉 / 弹窗覆盖（含上层模态退场动画期间）。
  static bool isCoveredByModal(BuildContext context) {
    return appleModalRouteObserver.isRouteCovered(ModalRoute.of(context));
  }

  @override
  State<AppleNativeGlassBuilder> createState() =>
      _AppleNativeGlassBuilderState();
}

class _AppleNativeGlassBuilderState extends State<AppleNativeGlassBuilder> {
  @override
  void initState() {
    super.initState();
    _maybeTriggerCapabilityProbe();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeTriggerCapabilityProbe();
  }

  void _maybeTriggerCapabilityProbe() {
    if (kIsWeb) return;
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.iOS && platform != TargetPlatform.macOS) {
      return;
    }
    if (AppleWindowBridge.cachedSupportsNativeLiquidGlass == null) {
      unawaited(AppleWindowBridge.supportsNativeLiquidGlass());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return widget.builder(context, false);
    }

    final scopeOverride = AppleNativeGlassScope.maybeUseNativeGlassOf(context);
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final reducedEffects = glass.reducedEffects || !motion.isEnabled;

    // 建立对当前 ModalRoute 的依赖，使压栈/弹栈时子树同步感知覆盖态变化。
    ModalRoute.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        AppleWindowBridge.capabilityListenable,
        appleModalRouteObserver.coverageListenable,
      ]),
      builder: (context, _) {
        final isApple = defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS;
        final rawSupported = scopeOverride ??
            (AppleWindowBridge.cachedSupportsNativeLiquidGlass ?? false);
        final useNativeGlass =
            isApple && rawSupported && !highContrast && !reducedEffects;
        return widget.builder(context, useNativeGlass);
      },
    );
  }
}

/// 自适应液态玻璃开关：
/// - 在支持原生液态玻璃的 **iOS 26+** 上挂载真原生 UIKit `UISwitch`（[NativeAppleSwitch]），
///   点击与拖拽时呈现苹果原生透明液态玻璃胶囊透镜；
/// - 其他平台、旧版系统、柔光省电或高对比度模式下自动回退为 `Switch.adaptive`。
class AppleGlassSwitch extends StatelessWidget {
  const AppleGlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    return AppleNativeGlassBuilder(
      builder: (context, useNativeGlass) {
        if (useNativeGlass && defaultTargetPlatform == TargetPlatform.iOS) {
          final resolvedActive = activeColor ?? glass.systemGreen;
          final coveredByModal =
              AppleNativeGlassBuilder.isCoveredByModal(context);
          return Semantics(
            toggled: value,
            enabled: onChanged != null,
            label: semanticLabel,
            child: Stack(
              fit: StackFit.passthrough,
              alignment: Alignment.center,
              children: <Widget>[
                NativeAppleSwitch(
                  value: value,
                  onChanged: onChanged,
                  isDark: glass.isDark,
                  activeColorArgb: resolvedActive.toARGB32(),
                ),
                if (coveredByModal)
                  IgnorePointer(
                    child: Switch.adaptive(
                      value: value,
                      activeTrackColor: activeColor,
                      onChanged: onChanged,
                    ),
                  ),
              ],
            ),
          );
        }

        return Switch.adaptive(
          value: value,
          activeTrackColor: activeColor,
          onChanged: onChanged,
        );
      },
    );
  }
}

/// 自适应液态玻璃连续/刻度滑块：
/// - 在支持原生液态玻璃的 **iOS 26+** 上挂载真原生 UIKit `UISlider`（[NativeAppleSlider]），
///   拖拽时滑块形变为清透液态玻璃透镜并带离散步进触感；
/// - 其他平台、旧版系统、柔光省电或高对比度模式下自动回退为 Flutter [Slider]。
class AppleGlassSlider extends StatelessWidget {
  const AppleGlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
    this.activeColor,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final glass = context.liquidGlass;
    return AppleNativeGlassBuilder(
      builder: (context, useNativeGlass) {
        if (useNativeGlass && defaultTargetPlatform == TargetPlatform.iOS) {
          final resolvedActive = activeColor ?? glass.accent;
          final coveredByModal =
              AppleNativeGlassBuilder.isCoveredByModal(context);
          return Stack(
            fit: StackFit.passthrough,
            alignment: Alignment.center,
            children: <Widget>[
              NativeAppleSlider(
                value: value,
                min: min,
                max: max,
                divisions: divisions,
                onChanged: onChanged,
                isDark: glass.isDark,
                activeColorArgb: resolvedActive.toARGB32(),
              ),
              if (coveredByModal)
                IgnorePointer(
                  child: SizedBox(
                    height: NativeAppleSlider.intrinsicHeight,
                    child: Slider(
                      value: value.clamp(min, max),
                      min: min,
                      max: max,
                      divisions: divisions,
                      label: label,
                      activeColor: activeColor,
                      onChanged: onChanged,
                    ),
                  ),
                ),
            ],
          );
        }

        return Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: label,
          activeColor: activeColor,
          onChanged: onChanged,
        );
      },
    );
  }
}

/// [AppleGlassPopupMenu] 菜单条目基类。
@immutable
sealed class AppleGlassMenuEntry<T> {
  const AppleGlassMenuEntry();
}

/// [AppleGlassPopupMenu] 可选动作项。
@immutable
class AppleGlassMenuItem<T> extends AppleGlassMenuEntry<T> {
  const AppleGlassMenuItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.sfSymbol,
    this.checked = false,
    this.enabled = true,
    this.destructive = false,
    this.itemKey,
  });

  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final String? sfSymbol;
  final bool checked;
  final bool enabled;
  final bool destructive;
  final Key? itemKey;
}

/// [AppleGlassPopupMenu] 分组分隔线。
@immutable
class AppleGlassMenuDivider<T> extends AppleGlassMenuEntry<T> {
  const AppleGlassMenuDivider();
}

/// 自适应 Apple Pull-Down 弹出菜单按钮：
/// - **iOS 26+**：挂载真原生 UIKit `UIButton` + `UIMenu`（[NativeApplePullDownButton]），
///   点击或长按滑动即弹出苹果原生液态玻璃菜单（支持 SF Symbols、勾选态、分组分隔线与按住横滑选定）；
/// - **macOS 26+**：通过 `courselens/apple_window` 弹出真原生 AppKit `NSMenu`（macOS Tahoe 液态玻璃菜单）；
/// - **其他平台 / 降级态**：无缝回退至标准 [PopupMenuButton]。
class AppleGlassPopupMenu<T> extends StatelessWidget {
  const AppleGlassPopupMenu({
    super.key,
    required this.entries,
    required this.onSelected,
    required this.child,
    this.tooltip,
    this.enabled = true,
    this.constraints,
    this.nativeSfSymbol,
    this.nativeLabel,
    this.nativeForegroundColor,
    this.nativeSymbolSize,
    this.nativeSize,
  });

  final List<AppleGlassMenuEntry<T>> entries;
  final ValueChanged<T> onSelected;
  final Widget child;
  final String? tooltip;
  final bool enabled;
  final BoxConstraints? constraints;

  /// iOS 26+ 原生 Pull-Down `UIButton` 直接绘制的 SF Symbol（省略时透明叠放在 [child] 上方）。
  final String? nativeSfSymbol;

  /// iOS 26+ 原生 Pull-Down `UIButton` 可选文本标签。
  final String? nativeLabel;

  /// iOS 26+ 原生 Pull-Down `UIButton` 前景色（默认跟随 `cl.textPrimary`）。
  final Color? nativeForegroundColor;

  /// iOS 26+ 原生 SF Symbol 字号（默认 `16.5`）。
  final double? nativeSymbolSize;

  /// iOS 26+ 直接绘制 SF Symbol 时的推荐点击区尺寸（默认 `Size(36, 36)`）。
  final Size? nativeSize;

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final glass = context.liquidGlass;

    final indexedItems = <AppleGlassMenuItem<T>>[];
    final nativeEntries = <NativeAppleMenuPayloadEntry>[];
    for (final entry in entries) {
      switch (entry) {
        case AppleGlassMenuDivider<T>():
          nativeEntries.add(const NativeAppleMenuPayloadEntry.divider());
        case final AppleGlassMenuItem<T> item:
          final idx = indexedItems.length;
          indexedItems.add(item);
          nativeEntries.add(
            NativeAppleMenuPayloadEntry.item(
              index: idx,
              title: item.label,
              subtitle: item.subtitle,
              sfSymbol: item.sfSymbol,
              checked: item.checked,
              enabled: item.enabled,
              destructive: item.destructive,
            ),
          );
      }
    }

    return AppleNativeGlassBuilder(
      builder: (context, useNativeGlass) {
        if (useNativeGlass && defaultTargetPlatform == TargetPlatform.iOS) {
          final hasDirectNativeContent =
              (nativeSfSymbol != null && nativeSfSymbol!.isNotEmpty) ||
                  (nativeLabel != null && nativeLabel!.isNotEmpty);
          final nativeButton = NativeApplePullDownButton(
            entries: nativeEntries,
            sfSymbol: hasDirectNativeContent ? nativeSfSymbol : null,
            label: hasDirectNativeContent ? nativeLabel : null,
            foregroundColorArgb: hasDirectNativeContent
                ? (nativeForegroundColor ?? cl.textPrimary).toARGB32()
                : null,
            symbolPointSize: nativeSymbolSize,
            tooltip: tooltip,
            isDark: glass.isDark,
            accentColorArgb: glass.accent.toARGB32(),
            enabled: enabled,
            onSelectedIndex: (idx) {
              if (idx >= 0 && idx < indexedItems.length) {
                onSelected(indexedItems[idx].value);
              }
            },
          );

          if (hasDirectNativeContent) {
            final size = nativeSize ?? const Size(36, 36);
            final coveredByModal =
                AppleNativeGlassBuilder.isCoveredByModal(context);
            return Semantics(
              button: true,
              enabled: enabled && indexedItems.isNotEmpty,
              label: tooltip,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: Stack(
                  fit: StackFit.expand,
                  alignment: Alignment.center,
                  children: <Widget>[
                    nativeButton,
                    if (coveredByModal)
                      IgnorePointer(child: Center(child: child)),
                  ],
                ),
              ),
            );
          }

          return Semantics(
            button: true,
            enabled: enabled && indexedItems.isNotEmpty,
            label: tooltip,
            child: Stack(
              fit: StackFit.passthrough,
              alignment: Alignment.center,
              children: <Widget>[
                IgnorePointer(child: child),
                Positioned.fill(child: nativeButton),
              ],
            ),
          );
        }

        if (useNativeGlass && defaultTargetPlatform == TargetPlatform.macOS) {
          Widget macTrigger = Builder(
            builder: (btnCtx) => Semantics(
              button: true,
              enabled: enabled && indexedItems.isNotEmpty,
              label: tooltip,
              child: MouseRegion(
                cursor: (enabled && indexedItems.isNotEmpty)
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: (!enabled || indexedItems.isEmpty)
                      ? null
                      : () async {
                          final ro = btnCtx.findRenderObject();
                          if (ro is! RenderBox || !ro.hasSize) return;
                          final rect = ro.localToGlobal(Offset.zero) & ro.size;
                          final selectedIdx =
                              await AppleWindowBridge.showNativePopupMenu(
                            anchorRect: rect,
                            items: <Map<String, Object>>[
                              for (final entry in nativeEntries) entry.toMap(),
                            ],
                            isDark: glass.isDark,
                          );
                          if (selectedIdx != null &&
                              selectedIdx >= 0 &&
                              selectedIdx < indexedItems.length) {
                            onSelected(indexedItems[selectedIdx].value);
                          }
                        },
                  child: child,
                ),
              ),
            ),
          );
          if (tooltip != null && tooltip!.isNotEmpty) {
            macTrigger = Tooltip(message: tooltip!, child: macTrigger);
          }
          return macTrigger;
        }

        return PopupMenuButton<T>(
          tooltip: tooltip,
          enabled: enabled,
          padding: EdgeInsets.zero,
          constraints: constraints,
          position: PopupMenuPosition.under,
          onSelected: onSelected,
          itemBuilder: (_) => <PopupMenuEntry<T>>[
            for (final entry in entries)
              switch (entry) {
                AppleGlassMenuDivider<T>() => const PopupMenuDivider(),
                final AppleGlassMenuItem<T> item => PopupMenuItem<T>(
                    key: item.itemKey,
                    value: item.value,
                    enabled: item.enabled,
                    child: Row(
                      children: <Widget>[
                        if (item.icon != null) ...<Widget>[
                          Icon(
                            item.icon,
                            size: 15,
                            color: item.destructive
                                ? glass.systemRed
                                : (item.checked
                                    ? glass.accent
                                    : cl.textSecondary),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Text(
                            item.label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: item.destructive ? glass.systemRed : null,
                              fontWeight: item.checked
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ),
                        if (item.checked) ...<Widget>[
                          const SizedBox(width: 8),
                          Icon(
                            LucideIcons.check,
                            size: 15,
                            color: glass.accent,
                          ),
                        ],
                      ],
                    ),
                  ),
              },
          ],
          child: child,
        );
      },
    );
  }
}
