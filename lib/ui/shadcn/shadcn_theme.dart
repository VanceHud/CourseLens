import 'package:material_ui/material_ui.dart';

/// 间距、圆角与响应式断点设计令牌。
abstract final class ShadMetrics {
  static const double space1 = 2;
  static const double space2 = 4;
  static const double space3 = 8;
  static const double space4 = 12;
  static const double space5 = 16;
  static const double space6 = 24;
  static const double space7 = 32;

  /// 精细结构发丝边框宽度。
  static const double borderWidth = 0.5;

  /// 统一超椭圆圆角阶梯。
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 18;
  static const double radiusPill = 999;

  static const double narrowBreakpoint = 520;
  static const double timetableFitBreakpoint = 600;
  static const double desktopBreakpoint = 720;
  static const double splitViewBreakpoint = 960;
  static const double railExtendedBreakpoint = 1060;
  static const double contentMaxWidth = 1280;
  static const double sheetMaxWidth = 640;
}

/// CourseLens 统一语义色彩扩展（与 Quiet Optical Glass 令牌 1:1 映射）。
@immutable
class ShadColors extends ThemeExtension<ShadColors> {
  const ShadColors({
    required this.background,
    required this.foreground,
    required this.card,
    required this.popover,
    required this.sidebar,
    required this.primary,
    required this.primaryForeground,
    required this.secondary,
    required this.secondaryForeground,
    required this.muted,
    required this.mutedForeground,
    required this.textTertiary,
    required this.accent,
    required this.accentForeground,
    required this.border,
    required this.input,
    required this.ring,
    required this.destructive,
    required this.destructiveSubtle,
    required this.destructiveForeground,
    required this.success,
    required this.successSubtle,
    required this.successForeground,
    required this.warning,
    required this.warningSubtle,
    required this.warningForeground,
    required this.info,
    required this.infoSubtle,
    required this.infoForeground,
    required this.cardShadow,
  });

  final Color background;
  final Color foreground;
  final Color card;
  final Color popover;
  final Color sidebar;
  final Color primary;
  final Color primaryForeground;
  final Color secondary;
  final Color secondaryForeground;
  final Color muted;
  final Color mutedForeground;
  final Color textTertiary;
  final Color accent;
  final Color accentForeground;
  final Color border;
  final Color input;
  final Color ring;

  final Color destructive;
  final Color destructiveSubtle;
  final Color destructiveForeground;

  final Color success;
  final Color successSubtle;
  final Color successForeground;

  final Color warning;
  final Color warningSubtle;
  final Color warningForeground;

  final Color info;
  final Color infoSubtle;
  final Color infoForeground;

  final Color cardShadow;

  /// 浅色静谧光学中性色板（冷雾瓷白基底 · 深墨主操作 · 光学钴蓝点缀）。
  static const ShadColors light = ShadColors(
    background: Color(0xFFF3F4F6),
    foreground: Color(0xFF121418),
    card: Color(0xFFFFFFFF),
    popover: Color(0xF5FFFFFF),
    sidebar: Color(0xB8F5F6F8),
    primary: Color(0xFF14161B),
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0x12121418),
    secondaryForeground: Color(0xFF121418),
    muted: Color(0xFFECEDF0),
    mutedForeground: Color(0xFF5B616E),
    textTertiary: Color(0xFF8D94A2),
    accent: Color(0x1A2C52B5),
    accentForeground: Color(0xFF2C52B5),
    border: Color(0x1A121418),
    input: Color(0x24121418),
    ring: Color(0xFF2C52B5),
    destructive: Color(0xFFC43A3A),
    destructiveSubtle: Color(0x16C43A3A),
    destructiveForeground: Color(0xFF9A2B2B),
    success: Color(0xFF1E7A56),
    successSubtle: Color(0x161E7A56),
    successForeground: Color(0xFF175F43),
    warning: Color(0xFFB56B14),
    warningSubtle: Color(0x18B56B14),
    warningForeground: Color(0xFF8A500D),
    info: Color(0xFF2C52B5),
    infoSubtle: Color(0x1A2C52B5),
    infoForeground: Color(0xFF234194),
    cardShadow: Color(0x0D0E121A),
  );

  /// 深色静谧光学中性色板（深邃曜石石墨基底 · 瓷白主操作 · 柔钴蓝点缀）。
  static const ShadColors dark = ShadColors(
    background: Color(0xFF0B0C0F),
    foreground: Color(0xFFF3F4F7),
    card: Color(0xFF15171C),
    popover: Color(0xEE1B1D23),
    sidebar: Color(0x9915171C),
    primary: Color(0xFFF2F4F8),
    primaryForeground: Color(0xFF0E1014),
    secondary: Color(0x1FFFFFFF),
    secondaryForeground: Color(0xFFF3F4F7),
    muted: Color(0xFF1C1F26),
    mutedForeground: Color(0xFF9BA1AE),
    textTertiary: Color(0xFF646A78),
    accent: Color(0x296E95F5),
    accentForeground: Color(0xFF6E95F5),
    border: Color(0x24FFFFFF),
    input: Color(0x33FFFFFF),
    ring: Color(0xFF6E95F5),
    destructive: Color(0xFFE86B6B),
    destructiveSubtle: Color(0x26E86B6B),
    destructiveForeground: Color(0xFFF49696),
    success: Color(0xFF4EBF92),
    successSubtle: Color(0x244EBF92),
    successForeground: Color(0xFF7CD6B2),
    warning: Color(0xFFE2A047),
    warningSubtle: Color(0x26E2A047),
    warningForeground: Color(0xFFF0BA6F),
    info: Color(0xFF6E95F5),
    infoSubtle: Color(0x266E95F5),
    infoForeground: Color(0xFF9AB7FF),
    cardShadow: Color(0x00000000),
  );

  @override
  ShadColors copyWith({
    Color? background,
    Color? foreground,
    Color? card,
    Color? popover,
    Color? sidebar,
    Color? primary,
    Color? primaryForeground,
    Color? secondary,
    Color? secondaryForeground,
    Color? muted,
    Color? mutedForeground,
    Color? textTertiary,
    Color? accent,
    Color? accentForeground,
    Color? border,
    Color? input,
    Color? ring,
    Color? destructive,
    Color? destructiveSubtle,
    Color? destructiveForeground,
    Color? success,
    Color? successSubtle,
    Color? successForeground,
    Color? warning,
    Color? warningSubtle,
    Color? warningForeground,
    Color? info,
    Color? infoSubtle,
    Color? infoForeground,
    Color? cardShadow,
  }) {
    return ShadColors(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      card: card ?? this.card,
      popover: popover ?? this.popover,
      sidebar: sidebar ?? this.sidebar,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      secondary: secondary ?? this.secondary,
      secondaryForeground: secondaryForeground ?? this.secondaryForeground,
      muted: muted ?? this.muted,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentForeground: accentForeground ?? this.accentForeground,
      border: border ?? this.border,
      input: input ?? this.input,
      ring: ring ?? this.ring,
      destructive: destructive ?? this.destructive,
      destructiveSubtle: destructiveSubtle ?? this.destructiveSubtle,
      destructiveForeground:
          destructiveForeground ?? this.destructiveForeground,
      success: success ?? this.success,
      successSubtle: successSubtle ?? this.successSubtle,
      successForeground: successForeground ?? this.successForeground,
      warning: warning ?? this.warning,
      warningSubtle: warningSubtle ?? this.warningSubtle,
      warningForeground: warningForeground ?? this.warningForeground,
      info: info ?? this.info,
      infoSubtle: infoSubtle ?? this.infoSubtle,
      infoForeground: infoForeground ?? this.infoForeground,
      cardShadow: cardShadow ?? this.cardShadow,
    );
  }

  @override
  ShadColors lerp(ThemeExtension<ShadColors>? other, double t) {
    if (other is! ShadColors) return this;
    return ShadColors(
      background: Color.lerp(background, other.background, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      card: Color.lerp(card, other.card, t)!,
      popover: Color.lerp(popover, other.popover, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground:
          Color.lerp(primaryForeground, other.primaryForeground, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      secondaryForeground:
          Color.lerp(secondaryForeground, other.secondaryForeground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentForeground:
          Color.lerp(accentForeground, other.accentForeground, t)!,
      border: Color.lerp(border, other.border, t)!,
      input: Color.lerp(input, other.input, t)!,
      ring: Color.lerp(ring, other.ring, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveSubtle:
          Color.lerp(destructiveSubtle, other.destructiveSubtle, t)!,
      destructiveForeground:
          Color.lerp(destructiveForeground, other.destructiveForeground, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSubtle: Color.lerp(successSubtle, other.successSubtle, t)!,
      successForeground:
          Color.lerp(successForeground, other.successForeground, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSubtle: Color.lerp(warningSubtle, other.warningSubtle, t)!,
      warningForeground:
          Color.lerp(warningForeground, other.warningForeground, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoSubtle: Color.lerp(infoSubtle, other.infoSubtle, t)!,
      infoForeground: Color.lerp(infoForeground, other.infoForeground, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
    );
  }
}

extension ShadColorsContext on BuildContext {
  ShadColors get shad {
    final ext = Theme.of(this).extension<ShadColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? ShadColors.dark
        : ShadColors.light;
  }
}
