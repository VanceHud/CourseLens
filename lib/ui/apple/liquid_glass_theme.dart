import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 外观材质与液态玻璃渲染偏好（五端统一液态玻璃体系）：
/// - [auto]：全平台默认启用液态玻璃外观，并按运行环境自动渐进降级
///   （Apple 原生玻璃 → Impeller 折射着色器 → 磨砂高斯模糊 → 动效关闭/高对比度降级）；
/// - [reduced]：柔光省电模式——保留统一的液态玻璃布局、静谧光学中性色、超椭圆圆角与菲涅尔高光边，
///   主动关闭实时 `BackdropFilter` 模糊、着色器与原生透明材质（零离屏模糊开销）。
enum AppleGlassPreference {
  auto,
  reduced;

  static AppleGlassPreference fromStorageKey(String? raw) {
    return switch (raw?.trim()) {
      'reduced' => AppleGlassPreference.reduced,
      // 兼容旧版持久化值 `'on'` / `'off'` / `'auto'`：统一收敛至全平台液态玻璃模式。
      _ => AppleGlassPreference.auto,
    };
  }

  String get label => switch (this) {
        AppleGlassPreference.auto => '液态玻璃',
        AppleGlassPreference.reduced => '柔光省电',
      };
}

/// 全平台统一启用液态玻璃视觉体系；具体材质层级（Apple 原生玻璃 / Impeller 着色器 /
/// 高斯模糊 / 柔光省电 / 高对比度）由渲染层自动优雅降级决定。
bool resolveAppleLiquidGlass(
  AppleGlassPreference preference, {
  TargetPlatform? platform,
  bool isWeb = kIsWeb,
}) {
  return true;
}

/// 解析当前外观偏好是否显式要求关闭实时模糊、折射着色器与原生透明材质（柔光省电模式）。
bool resolveAppleLiquidGlassReducedEffects(AppleGlassPreference preference) {
  return preference == AppleGlassPreference.reduced;
}

/// 液态玻璃材质层级变体（严格遵循双层分离原则）：
/// - 浮层导航与工具栏控件使用 [regular] / [clear] / [tinted] 真实液态玻璃折射；
/// - 内容承载区域（列表、分组卡片、课表网格）使用 [card] 纯净瓷白/石墨分组表面（零重描边、零玻璃套娃）。
enum LiquidGlassVariant {
  /// 标准悬浮控件液态玻璃（悬浮底栏降级态、顶栏周次与操作胶囊、弹窗/抽屉）。
  regular,

  /// 高通透清澈玻璃（次级悬浮控件、轻量图标胶囊）。
  clear,

  /// 内容承载分组卡片（纯净瓷白 / 深邃石墨分组表面，零 BackdropFilter）。
  card,

  /// 强调态液态玻璃（微钴蓝柔和着色浮层）。
  tinted,
}

/// CourseLens 全平台静谧光学液态玻璃（Quiet Optical Glass）设计令牌扩展。
///
/// 五端（iOS / Android / macOS / Windows / Web）共享同一套冷雾瓷白 / 深邃曜石石墨色阶，
/// 主操作采用与黑白几何 Brand Mark 呼应的高对比石墨墨黑 / 瓷白，光学钴蓝仅用于关键状态锚点。
@immutable
class LiquidGlassTheme extends ThemeExtension<LiquidGlassTheme> {
  const LiquidGlassTheme({
    required this.enabled,
    required this.brightness,
    required this.blurSigma,
    required this.subtleBlurSigma,
    required this.modalBlurSigma,
    required this.surfaceTint,
    required this.clearTint,
    required this.cardTint,
    required this.elevatedTint,
    required this.pillIndicatorTint,
    required this.sidebarTint,
    required this.rimHighlight,
    required this.rimSecondary,
    required this.hairlineBorder,
    required this.borderWidth,
    required this.shadowColor,
    required this.pillShadowColor,
    required this.primaryInk,
    required this.onPrimaryInk,
    required this.accent,
    required this.accentTint,
    required this.pressGlowColor,
    required this.backdropBase,
    required this.backdropTop,
    required this.backdropMid,
    required this.backdropBottom,
    required this.ambientOrbPrimary,
    required this.ambientOrbSecondary,
    required this.ambientOrbTertiary,
    required this.refractionStrength,
    required this.chromaticStrength,
    required this.specularIntensity,
    required this.highContrastFill,
    required this.highContrastBorder,
    required this.radiusCard,
    required this.radiusSheet,
    required this.radiusControl,
    required this.radiusPill,
    this.reducedEffects = false,
    this.fillTertiary = const Color(0x12121418),
    this.separator = const Color(0x1A121418),
    this.systemGreen = const Color(0xFF1E7A56),
    this.systemOrange = const Color(0xFFB56B14),
    this.systemRed = const Color(0xFFC43A3A),
    this.macBackdropBase = const Color(0xFFF3F4F6),
    this.macCardTint = const Color(0xFFFFFFFF),
  });

  final bool enabled;
  final bool reducedEffects;
  final Brightness brightness;

  final double blurSigma;
  final double subtleBlurSigma;
  final double modalBlurSigma;

  /// 标准悬浮液态玻璃着色（清透低不透明度，保证折射背景真实可见）。
  final Color surfaceTint;

  /// 高通透清澈玻璃着色。
  final Color clearTint;

  /// 内容分组卡片底色（全平台统一：`#FFFFFF` / `#15171C`）。
  final Color cardTint;

  /// 模态抽屉与弹出层高可读玻璃底色。
  final Color elevatedTint;

  /// 悬浮导航选中态与分段控制清透透镜胶囊底色。
  final Color pillIndicatorTint;

  /// 桌面悬浮侧栏玻璃底色（在非原生降级路径使用）。
  final Color sidebarTint;

  /// 左上角细腻菲涅尔高光边缘色。
  final Color rimHighlight;

  /// 右下角次级微弱反弹光边缘色。
  final Color rimSecondary;

  /// 极细结构发丝描边（0.5px Retina 级边界分离）。
  final Color hairlineBorder;

  /// 光学发丝描边宽度（默认 0.5pt）。
  final double borderWidth;

  /// 悬浮玻璃柔和环境投影色。
  final Color shadowColor;

  /// 选中透镜微投影色。
  final Color pillShadowColor;

  /// 建筑感主操作色（浅色深石墨墨黑 `#14161B` / 深色高对比瓷白 `#F2F4F8`）。
  final Color primaryInk;

  /// 主操作色上的反白/深墨前景色。
  final Color onPrimaryInk;

  /// 沉稳光学钴蓝微点缀（仅用于底栏选中态、当前时间线、聚焦环与关键状态锚点）。
  final Color accent;

  /// 光学钴蓝柔和浅底着色。
  final Color accentTint;

  /// 交互按压径向微光。
  final Color pressGlowColor;

  /// 全平台统一画布基准色（浅色冷雾瓷白 `#F3F4F6` / 深色深邃曜石 `#0B0C0F`）。
  final Color backdropBase;

  /// 非透明窗口端极微弱自然环境光渐变色阶（零紫蓝霓虹光斑，仅作柔和灰阶景深）。
  final Color backdropTop;
  final Color backdropMid;
  final Color backdropBottom;

  /// 保留字段（保持透明，绝不使用紫蓝霓虹光斑）。
  final Color ambientOrbPrimary;
  final Color ambientOrbSecondary;
  final Color ambientOrbTertiary;

  final double refractionStrength;
  final double chromaticStrength;
  final double specularIntensity;

  final Color highContrastFill;
  final Color highContrastBorder;

  final double radiusCard;
  final double radiusSheet;
  final double radiusControl;
  final double radiusPill;

  /// 中性柔和凹槽填充（用于搜索框、次级按钮、分段轨道、未选中胶囊）。
  final Color fillTertiary;

  /// 分组卡片内缩 0.5pt 发丝分隔线。
  final Color separator;

  /// 矿物玉青（在线 / 运行中 / 优）。
  final Color systemGreen;

  /// 矿物赭琥珀（提醒 / 演示 / 缓存）。
  final Color systemOrange;

  /// 矿物朱砂红（冲突 / 退课 / 危险操作）。
  final Color systemRed;

  /// macOS 窗口融合基准底色（与全平台 [backdropBase] 完全同色阶，消除端际色差）。
  final Color macBackdropBase;

  /// macOS 内容卡片底色（与全平台 [cardTint] 完全同色阶，消除端际色差）。
  final Color macCardTint;

  bool get isDark => brightness == Brightness.dark;

  /// 浅色静谧光学液态玻璃令牌（冷雾瓷白基底 + 墨黑主操作 + 光学钴蓝锚点）。
  static const LiquidGlassTheme light = LiquidGlassTheme(
    enabled: true,
    brightness: Brightness.light,
    blurSigma: 22.0,
    subtleBlurSigma: 16.0,
    modalBlurSigma: 28.0,
    surfaceTint: Color(0xBAFFFFFF),
    clearTint: Color(0x8CFFFFFF),
    cardTint: Color(0xFFFFFFFF),
    elevatedTint: Color(0xF5FFFFFF),
    pillIndicatorTint: Color(0x12121418),
    sidebarTint: Color(0xB8F5F6F8),
    rimHighlight: Color(0xECFFFFFF),
    rimSecondary: Color(0x52FFFFFF),
    hairlineBorder: Color(0x14121418),
    borderWidth: 0.5,
    shadowColor: Color(0x140E121A),
    pillShadowColor: Color(0x120E121A),
    primaryInk: Color(0xFF14161B),
    onPrimaryInk: Color(0xFFFFFFFF),
    accent: Color(0xFF2C52B5),
    accentTint: Color(0x1A2C52B5),
    pressGlowColor: Color(0x42FFFFFF),
    backdropBase: Color(0xFFF3F4F6),
    backdropTop: Color(0xFFF7F8FA),
    backdropMid: Color(0xFFF2F3F6),
    backdropBottom: Color(0xFFECEEF2),
    ambientOrbPrimary: Color(0x00000000),
    ambientOrbSecondary: Color(0x00000000),
    ambientOrbTertiary: Color(0x00000000),
    refractionStrength: 0.14,
    chromaticStrength: 0.14,
    specularIntensity: 0.68,
    highContrastFill: Color(0xFFFFFFFF),
    highContrastBorder: Color(0xFF121418),
    radiusCard: 18.0,
    radiusSheet: 28.0,
    radiusControl: 12.0,
    radiusPill: 999.0,
    fillTertiary: Color(0x12121418),
    separator: Color(0x1A121418),
    systemGreen: Color(0xFF1E7A56),
    systemOrange: Color(0xFFB56B14),
    systemRed: Color(0xFFC43A3A),
    macBackdropBase: Color(0xFFF3F4F6),
    macCardTint: Color(0xFFFFFFFF),
  );

  /// 深色静谧光学液态玻璃令牌（深邃曜石石墨基底 + 瓷白主操作 + 柔钴蓝锚点）。
  static const LiquidGlassTheme dark = LiquidGlassTheme(
    enabled: true,
    brightness: Brightness.dark,
    blurSigma: 24.0,
    subtleBlurSigma: 18.0,
    modalBlurSigma: 30.0,
    surfaceTint: Color(0x6622252D),
    clearTint: Color(0x4622252D),
    cardTint: Color(0xFF15171C),
    elevatedTint: Color(0xEE1B1D23),
    pillIndicatorTint: Color(0x22FFFFFF),
    sidebarTint: Color(0x9915171C),
    rimHighlight: Color(0x42FFFFFF),
    rimSecondary: Color(0x1AFFFFFF),
    hairlineBorder: Color(0x1CFFFFFF),
    borderWidth: 0.5,
    shadowColor: Color(0x38000000),
    pillShadowColor: Color(0x2E000000),
    primaryInk: Color(0xFFF2F4F8),
    onPrimaryInk: Color(0xFF0E1014),
    accent: Color(0xFF6E95F5),
    accentTint: Color(0x296E95F5),
    pressGlowColor: Color(0x2AFFFFFF),
    backdropBase: Color(0xFF0B0C0F),
    backdropTop: Color(0xFF111319),
    backdropMid: Color(0xFF0B0C0F),
    backdropBottom: Color(0xFF08090C),
    ambientOrbPrimary: Color(0x00000000),
    ambientOrbSecondary: Color(0x00000000),
    ambientOrbTertiary: Color(0x00000000),
    refractionStrength: 0.16,
    chromaticStrength: 0.16,
    specularIntensity: 0.60,
    highContrastFill: Color(0xFF0E1014),
    highContrastBorder: Color(0xFFE8EBF0),
    radiusCard: 18.0,
    radiusSheet: 28.0,
    radiusControl: 12.0,
    radiusPill: 999.0,
    fillTertiary: Color(0x1FFFFFFF),
    separator: Color(0x24FFFFFF),
    systemGreen: Color(0xFF4EBF92),
    systemOrange: Color(0xFFE2A047),
    systemRed: Color(0xFFE86B6B),
    macBackdropBase: Color(0xFF0B0C0F),
    macCardTint: Color(0xFF15171C),
  );

  /// 浅色柔光省电令牌（保留统一静谧光学布局与色阶，关闭实时模糊、折射着色器与原生透明材质）。
  static const LiquidGlassTheme lightReduced = LiquidGlassTheme(
    enabled: true,
    reducedEffects: true,
    brightness: Brightness.light,
    blurSigma: 22.0,
    subtleBlurSigma: 16.0,
    modalBlurSigma: 28.0,
    surfaceTint: Color(0xBAFFFFFF),
    clearTint: Color(0x8CFFFFFF),
    cardTint: Color(0xFFFFFFFF),
    elevatedTint: Color(0xF8FFFFFF),
    pillIndicatorTint: Color(0x12121418),
    sidebarTint: Color(0xF2F5F6F8),
    rimHighlight: Color(0xECFFFFFF),
    rimSecondary: Color(0x52FFFFFF),
    hairlineBorder: Color(0x14121418),
    borderWidth: 0.5,
    shadowColor: Color(0x140E121A),
    pillShadowColor: Color(0x120E121A),
    primaryInk: Color(0xFF14161B),
    onPrimaryInk: Color(0xFFFFFFFF),
    accent: Color(0xFF2C52B5),
    accentTint: Color(0x1A2C52B5),
    pressGlowColor: Color(0x42FFFFFF),
    backdropBase: Color(0xFFF3F4F6),
    backdropTop: Color(0xFFF7F8FA),
    backdropMid: Color(0xFFF2F3F6),
    backdropBottom: Color(0xFFECEEF2),
    ambientOrbPrimary: Color(0x00000000),
    ambientOrbSecondary: Color(0x00000000),
    ambientOrbTertiary: Color(0x00000000),
    refractionStrength: 0.14,
    chromaticStrength: 0.14,
    specularIntensity: 0.68,
    highContrastFill: Color(0xFFFFFFFF),
    highContrastBorder: Color(0xFF121418),
    radiusCard: 18.0,
    radiusSheet: 28.0,
    radiusControl: 12.0,
    radiusPill: 999.0,
    fillTertiary: Color(0x12121418),
    separator: Color(0x1A121418),
    systemGreen: Color(0xFF1E7A56),
    systemOrange: Color(0xFFB56B14),
    systemRed: Color(0xFFC43A3A),
    macBackdropBase: Color(0xFFF3F4F6),
    macCardTint: Color(0xFFFFFFFF),
  );

  /// 深色柔光省电令牌（保留统一静谧光学布局与色阶，关闭实时模糊、折射着色器与原生透明材质）。
  static const LiquidGlassTheme darkReduced = LiquidGlassTheme(
    enabled: true,
    reducedEffects: true,
    brightness: Brightness.dark,
    blurSigma: 24.0,
    subtleBlurSigma: 18.0,
    modalBlurSigma: 30.0,
    surfaceTint: Color(0x6622252D),
    clearTint: Color(0x4622252D),
    cardTint: Color(0xFF15171C),
    elevatedTint: Color(0xF5191B21),
    pillIndicatorTint: Color(0x22FFFFFF),
    sidebarTint: Color(0xF215171C),
    rimHighlight: Color(0x42FFFFFF),
    rimSecondary: Color(0x1AFFFFFF),
    hairlineBorder: Color(0x1CFFFFFF),
    borderWidth: 0.5,
    shadowColor: Color(0x38000000),
    pillShadowColor: Color(0x2E000000),
    primaryInk: Color(0xFFF2F4F8),
    onPrimaryInk: Color(0xFF0E1014),
    accent: Color(0xFF6E95F5),
    accentTint: Color(0x296E95F5),
    pressGlowColor: Color(0x2AFFFFFF),
    backdropBase: Color(0xFF0B0C0F),
    backdropTop: Color(0xFF111319),
    backdropMid: Color(0xFF0B0C0F),
    backdropBottom: Color(0xFF08090C),
    ambientOrbPrimary: Color(0x00000000),
    ambientOrbSecondary: Color(0x00000000),
    ambientOrbTertiary: Color(0x00000000),
    refractionStrength: 0.16,
    chromaticStrength: 0.16,
    specularIntensity: 0.60,
    highContrastFill: Color(0xFF0E1014),
    highContrastBorder: Color(0xFFE8EBF0),
    radiusCard: 18.0,
    radiusSheet: 28.0,
    radiusControl: 12.0,
    radiusPill: 999.0,
    fillTertiary: Color(0x1FFFFFFF),
    separator: Color(0x24FFFFFF),
    systemGreen: Color(0xFF4EBF92),
    systemOrange: Color(0xFFE2A047),
    systemRed: Color(0xFFE86B6B),
    macBackdropBase: Color(0xFF0B0C0F),
    macCardTint: Color(0xFF15171C),
  );

  /// 根据 [LiquidGlassVariant] 获取推荐的默认表面着色。
  Color tintForVariant(LiquidGlassVariant variant) {
    return switch (variant) {
      LiquidGlassVariant.regular => surfaceTint,
      LiquidGlassVariant.clear => clearTint,
      LiquidGlassVariant.card => cardTint,
      LiquidGlassVariant.tinted => Color.alphaBlend(accentTint, surfaceTint),
    };
  }

  /// 根据 [LiquidGlassVariant] 获取推荐的默认模糊半径（`card` 恒为 0）。
  double blurForVariant(LiquidGlassVariant variant) {
    return switch (variant) {
      LiquidGlassVariant.regular => blurSigma,
      LiquidGlassVariant.clear => subtleBlurSigma,
      LiquidGlassVariant.card => 0.0,
      LiquidGlassVariant.tinted => subtleBlurSigma,
    };
  }

  @override
  LiquidGlassTheme copyWith({
    bool? enabled,
    bool? reducedEffects,
    Brightness? brightness,
    double? blurSigma,
    double? subtleBlurSigma,
    double? modalBlurSigma,
    Color? surfaceTint,
    Color? clearTint,
    Color? cardTint,
    Color? elevatedTint,
    Color? pillIndicatorTint,
    Color? sidebarTint,
    Color? rimHighlight,
    Color? rimSecondary,
    Color? hairlineBorder,
    double? borderWidth,
    Color? shadowColor,
    Color? pillShadowColor,
    Color? primaryInk,
    Color? onPrimaryInk,
    Color? accent,
    Color? accentTint,
    Color? pressGlowColor,
    Color? backdropBase,
    Color? backdropTop,
    Color? backdropMid,
    Color? backdropBottom,
    Color? ambientOrbPrimary,
    Color? ambientOrbSecondary,
    Color? ambientOrbTertiary,
    double? refractionStrength,
    double? chromaticStrength,
    double? specularIntensity,
    Color? highContrastFill,
    Color? highContrastBorder,
    double? radiusCard,
    double? radiusSheet,
    double? radiusControl,
    double? radiusPill,
    Color? fillTertiary,
    Color? separator,
    Color? systemGreen,
    Color? systemOrange,
    Color? systemRed,
    Color? macBackdropBase,
    Color? macCardTint,
  }) {
    return LiquidGlassTheme(
      enabled: enabled ?? this.enabled,
      reducedEffects: reducedEffects ?? this.reducedEffects,
      brightness: brightness ?? this.brightness,
      blurSigma: blurSigma ?? this.blurSigma,
      subtleBlurSigma: subtleBlurSigma ?? this.subtleBlurSigma,
      modalBlurSigma: modalBlurSigma ?? this.modalBlurSigma,
      surfaceTint: surfaceTint ?? this.surfaceTint,
      clearTint: clearTint ?? this.clearTint,
      cardTint: cardTint ?? this.cardTint,
      elevatedTint: elevatedTint ?? this.elevatedTint,
      pillIndicatorTint: pillIndicatorTint ?? this.pillIndicatorTint,
      sidebarTint: sidebarTint ?? this.sidebarTint,
      rimHighlight: rimHighlight ?? this.rimHighlight,
      rimSecondary: rimSecondary ?? this.rimSecondary,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      borderWidth: borderWidth ?? this.borderWidth,
      shadowColor: shadowColor ?? this.shadowColor,
      pillShadowColor: pillShadowColor ?? this.pillShadowColor,
      primaryInk: primaryInk ?? this.primaryInk,
      onPrimaryInk: onPrimaryInk ?? this.onPrimaryInk,
      accent: accent ?? this.accent,
      accentTint: accentTint ?? this.accentTint,
      pressGlowColor: pressGlowColor ?? this.pressGlowColor,
      backdropBase: backdropBase ?? this.backdropBase,
      backdropTop: backdropTop ?? this.backdropTop,
      backdropMid: backdropMid ?? this.backdropMid,
      backdropBottom: backdropBottom ?? this.backdropBottom,
      ambientOrbPrimary: ambientOrbPrimary ?? this.ambientOrbPrimary,
      ambientOrbSecondary: ambientOrbSecondary ?? this.ambientOrbSecondary,
      ambientOrbTertiary: ambientOrbTertiary ?? this.ambientOrbTertiary,
      refractionStrength: refractionStrength ?? this.refractionStrength,
      chromaticStrength: chromaticStrength ?? this.chromaticStrength,
      specularIntensity: specularIntensity ?? this.specularIntensity,
      highContrastFill: highContrastFill ?? this.highContrastFill,
      highContrastBorder: highContrastBorder ?? this.highContrastBorder,
      radiusCard: radiusCard ?? this.radiusCard,
      radiusSheet: radiusSheet ?? this.radiusSheet,
      radiusControl: radiusControl ?? this.radiusControl,
      radiusPill: radiusPill ?? this.radiusPill,
      fillTertiary: fillTertiary ?? this.fillTertiary,
      separator: separator ?? this.separator,
      systemGreen: systemGreen ?? this.systemGreen,
      systemOrange: systemOrange ?? this.systemOrange,
      systemRed: systemRed ?? this.systemRed,
      macBackdropBase: macBackdropBase ?? this.macBackdropBase,
      macCardTint: macCardTint ?? this.macCardTint,
    );
  }

  @override
  LiquidGlassTheme lerp(ThemeExtension<LiquidGlassTheme>? other, double t) {
    if (other is! LiquidGlassTheme) return this;
    return LiquidGlassTheme(
      enabled: t < 0.5 ? enabled : other.enabled,
      reducedEffects: t < 0.5 ? reducedEffects : other.reducedEffects,
      brightness: t < 0.5 ? brightness : other.brightness,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
      subtleBlurSigma: lerpDouble(subtleBlurSigma, other.subtleBlurSigma, t)!,
      modalBlurSigma: lerpDouble(modalBlurSigma, other.modalBlurSigma, t)!,
      surfaceTint: Color.lerp(surfaceTint, other.surfaceTint, t)!,
      clearTint: Color.lerp(clearTint, other.clearTint, t)!,
      cardTint: Color.lerp(cardTint, other.cardTint, t)!,
      elevatedTint: Color.lerp(elevatedTint, other.elevatedTint, t)!,
      pillIndicatorTint:
          Color.lerp(pillIndicatorTint, other.pillIndicatorTint, t)!,
      sidebarTint: Color.lerp(sidebarTint, other.sidebarTint, t)!,
      rimHighlight: Color.lerp(rimHighlight, other.rimHighlight, t)!,
      rimSecondary: Color.lerp(rimSecondary, other.rimSecondary, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      pillShadowColor: Color.lerp(pillShadowColor, other.pillShadowColor, t)!,
      primaryInk: Color.lerp(primaryInk, other.primaryInk, t)!,
      onPrimaryInk: Color.lerp(onPrimaryInk, other.onPrimaryInk, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentTint: Color.lerp(accentTint, other.accentTint, t)!,
      pressGlowColor: Color.lerp(pressGlowColor, other.pressGlowColor, t)!,
      backdropBase: Color.lerp(backdropBase, other.backdropBase, t)!,
      backdropTop: Color.lerp(backdropTop, other.backdropTop, t)!,
      backdropMid: Color.lerp(backdropMid, other.backdropMid, t)!,
      backdropBottom: Color.lerp(backdropBottom, other.backdropBottom, t)!,
      ambientOrbPrimary:
          Color.lerp(ambientOrbPrimary, other.ambientOrbPrimary, t)!,
      ambientOrbSecondary:
          Color.lerp(ambientOrbSecondary, other.ambientOrbSecondary, t)!,
      ambientOrbTertiary:
          Color.lerp(ambientOrbTertiary, other.ambientOrbTertiary, t)!,
      refractionStrength:
          lerpDouble(refractionStrength, other.refractionStrength, t)!,
      chromaticStrength:
          lerpDouble(chromaticStrength, other.chromaticStrength, t)!,
      specularIntensity:
          lerpDouble(specularIntensity, other.specularIntensity, t)!,
      highContrastFill:
          Color.lerp(highContrastFill, other.highContrastFill, t)!,
      highContrastBorder:
          Color.lerp(highContrastBorder, other.highContrastBorder, t)!,
      radiusCard: lerpDouble(radiusCard, other.radiusCard, t)!,
      radiusSheet: lerpDouble(radiusSheet, other.radiusSheet, t)!,
      radiusControl: lerpDouble(radiusControl, other.radiusControl, t)!,
      radiusPill: lerpDouble(radiusPill, other.radiusPill, t)!,
      fillTertiary: Color.lerp(fillTertiary, other.fillTertiary, t)!,
      separator: Color.lerp(separator, other.separator, t)!,
      systemGreen: Color.lerp(systemGreen, other.systemGreen, t)!,
      systemOrange: Color.lerp(systemOrange, other.systemOrange, t)!,
      systemRed: Color.lerp(systemRed, other.systemRed, t)!,
      macBackdropBase: Color.lerp(macBackdropBase, other.macBackdropBase, t)!,
      macCardTint: Color.lerp(macCardTint, other.macCardTint, t)!,
    );
  }
}

/// 便捷上下文扩展：读取全平台液态玻璃令牌与渲染降级态。
extension LiquidGlassContext on BuildContext {
  /// 全平台统一启用液态玻璃体系。
  bool get isLiquidGlassEnabled =>
      Theme.of(this).extension<LiquidGlassTheme>()?.enabled ?? true;

  /// 当前 `ThemeData` 是否处于柔光省电降级态（关闭实时模糊、折射着色器与原生透明材质）。
  bool get isLiquidGlassReducedEffects =>
      Theme.of(this).extension<LiquidGlassTheme>()?.reducedEffects ?? false;

  /// 读取当前亮/暗模式对应的 [LiquidGlassTheme] 令牌（永不返回 null）。
  LiquidGlassTheme get liquidGlass {
    final ext = Theme.of(this).extension<LiquidGlassTheme>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? LiquidGlassTheme.dark
        : LiquidGlassTheme.light;
  }
}
