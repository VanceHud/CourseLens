import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../apple/liquid_glass_theme.dart';
import '../shadcn/shadcn_theme.dart';

/// CourseLens 全平台间距、圆角、发丝线宽与响应式断点设计令牌。
abstract final class CourseLensMetrics {
  static const double space1 = ShadMetrics.space1;
  static const double space2 = ShadMetrics.space2;
  static const double space3 = ShadMetrics.space3;
  static const double space4 = ShadMetrics.space4;
  static const double space5 = ShadMetrics.space5;
  static const double space6 = ShadMetrics.space6;
  static const double space7 = ShadMetrics.space7;

  static const double hairline = ShadMetrics.borderWidth;

  static const double radiusXs = ShadMetrics.radiusSm;
  static const double radiusSmall = ShadMetrics.radiusSm;
  static const double radiusMedium = ShadMetrics.radiusMd;
  static const double radiusLarge = ShadMetrics.radiusXl;
  static const double radiusPill = ShadMetrics.radiusPill;

  static const double narrowBreakpoint = ShadMetrics.narrowBreakpoint;
  static const double timetableFitBreakpoint =
      ShadMetrics.timetableFitBreakpoint;
  static const double desktopBreakpoint = ShadMetrics.desktopBreakpoint;
  static const double splitViewBreakpoint = ShadMetrics.splitViewBreakpoint;
  static const double railExtendedBreakpoint =
      ShadMetrics.railExtendedBreakpoint;
  static const double aiSplitPanelBreakpoint = 1080.0;
  static const double aiSplitPanelWidth = 392.0;
  static const double contentMaxWidth = ShadMetrics.contentMaxWidth;
  static const double sheetMaxWidth = ShadMetrics.sheetMaxWidth;

  /// 当前窗口宽度是否支持在主内容右侧并行展开 AI 对照分栏。
  static bool supportsDesktopAiSplit(double width) =>
      width >= aiSplitPanelBreakpoint;
}

/// 课程块低饱和矿物亮暗双色语义配色。
@immutable
class CourseTileStyle {
  const CourseTileStyle({
    required this.accent,
    required this.fill,
    required this.border,
    required this.titleColor,
    required this.subtitleColor,
  });

  final Color accent;
  final Color fill;
  final Color border;
  final Color titleColor;
  final Color subtitleColor;
}

/// CourseLens 全平台统一语义色彩扩展（静谧光学中性色 + 墨黑主操作 + 光学钴蓝微点缀）。
@immutable
class CourseLensColors extends ThemeExtension<CourseLensColors> {
  const CourseLensColors({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.brand,
    required this.brandSubtle,
    required this.brandOnSubtle,
    required this.success,
    required this.successSubtle,
    required this.successOnSubtle,
    required this.warning,
    required this.warningSubtle,
    required this.warningOnSubtle,
    required this.danger,
    required this.dangerSubtle,
    required this.dangerOnSubtle,
    required this.neutral,
    required this.neutralSubtle,
    required this.neutralOnSubtle,
    required this.teal,
    required this.tealSubtle,
    required this.tealOnSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.cardShadow,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color border;
  final Color borderStrong;

  final Color brand;
  final Color brandSubtle;
  final Color brandOnSubtle;

  final Color success;
  final Color successSubtle;
  final Color successOnSubtle;

  final Color warning;
  final Color warningSubtle;
  final Color warningOnSubtle;

  final Color danger;
  final Color dangerSubtle;
  final Color dangerOnSubtle;

  final Color neutral;
  final Color neutralSubtle;
  final Color neutralOnSubtle;

  final Color teal;
  final Color tealSubtle;
  final Color tealOnSubtle;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color cardShadow;

  /// 浅色静谧光学中性语义色板（冷雾瓷白基底 · 石墨墨黑主色 · 沉稳钴蓝状态锚点）。
  static const CourseLensColors light = CourseLensColors(
    canvas: Color(0xFFF3F4F6),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFECEDF0),
    border: Color(0x1A121418),
    borderStrong: Color(0x2E121418),
    brand: Color(0xFF14161B),
    brandSubtle: Color(0x12121418),
    brandOnSubtle: Color(0xFF14161B),
    success: Color(0xFF1E7A56),
    successSubtle: Color(0x161E7A56),
    successOnSubtle: Color(0xFF175F43),
    warning: Color(0xFFB56B14),
    warningSubtle: Color(0x18B56B14),
    warningOnSubtle: Color(0xFF8A500D),
    danger: Color(0xFFC43A3A),
    dangerSubtle: Color(0x16C43A3A),
    dangerOnSubtle: Color(0xFF9A2B2B),
    neutral: Color(0xFF68707E),
    neutralSubtle: Color(0x12121418),
    neutralOnSubtle: Color(0xFF3E444F),
    teal: Color(0xFF2C52B5),
    tealSubtle: Color(0x1A2C52B5),
    tealOnSubtle: Color(0xFF234194),
    textPrimary: Color(0xFF121418),
    textSecondary: Color(0xFF5B616E),
    textTertiary: Color(0xFF8D94A2),
    cardShadow: Color(0x0D0E121A),
  );

  /// 深色静谧光学中性语义色板（深邃曜石石墨基底 · 瓷白主色 · 柔钴蓝状态锚点）。
  static const CourseLensColors dark = CourseLensColors(
    canvas: Color(0xFF0B0C0F),
    surface: Color(0xFF15171C),
    surfaceElevated: Color(0xFF1C1F26),
    surfaceSubtle: Color(0xFF1E2129),
    border: Color(0x24FFFFFF),
    borderStrong: Color(0x3DFFFFFF),
    brand: Color(0xFFF2F4F8),
    brandSubtle: Color(0x1EFFFFFF),
    brandOnSubtle: Color(0xFFF2F4F8),
    success: Color(0xFF4EBF92),
    successSubtle: Color(0x244EBF92),
    successOnSubtle: Color(0xFF7CD6B2),
    warning: Color(0xFFE2A047),
    warningSubtle: Color(0x26E2A047),
    warningOnSubtle: Color(0xFFF0BA6F),
    danger: Color(0xFFE86B6B),
    dangerSubtle: Color(0x26E86B6B),
    dangerOnSubtle: Color(0xFFF49696),
    neutral: Color(0xFF8D94A2),
    neutralSubtle: Color(0x22FFFFFF),
    neutralOnSubtle: Color(0xFFCBD0DA),
    teal: Color(0xFF6E95F5),
    tealSubtle: Color(0x266E95F5),
    tealOnSubtle: Color(0xFF9AB7FF),
    textPrimary: Color(0xFFF3F4F7),
    textSecondary: Color(0xFF9BA1AE),
    textTertiary: Color(0xFF646A78),
    cardShadow: Color(0x00000000),
  );

  @override
  CourseLensColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSubtle,
    Color? border,
    Color? borderStrong,
    Color? brand,
    Color? brandSubtle,
    Color? brandOnSubtle,
    Color? success,
    Color? successSubtle,
    Color? successOnSubtle,
    Color? warning,
    Color? warningSubtle,
    Color? warningOnSubtle,
    Color? danger,
    Color? dangerSubtle,
    Color? dangerOnSubtle,
    Color? neutral,
    Color? neutralSubtle,
    Color? neutralOnSubtle,
    Color? teal,
    Color? tealSubtle,
    Color? tealOnSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? cardShadow,
  }) {
    return CourseLensColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      brand: brand ?? this.brand,
      brandSubtle: brandSubtle ?? this.brandSubtle,
      brandOnSubtle: brandOnSubtle ?? this.brandOnSubtle,
      success: success ?? this.success,
      successSubtle: successSubtle ?? this.successSubtle,
      successOnSubtle: successOnSubtle ?? this.successOnSubtle,
      warning: warning ?? this.warning,
      warningSubtle: warningSubtle ?? this.warningSubtle,
      warningOnSubtle: warningOnSubtle ?? this.warningOnSubtle,
      danger: danger ?? this.danger,
      dangerSubtle: dangerSubtle ?? this.dangerSubtle,
      dangerOnSubtle: dangerOnSubtle ?? this.dangerOnSubtle,
      neutral: neutral ?? this.neutral,
      neutralSubtle: neutralSubtle ?? this.neutralSubtle,
      neutralOnSubtle: neutralOnSubtle ?? this.neutralOnSubtle,
      teal: teal ?? this.teal,
      tealSubtle: tealSubtle ?? this.tealSubtle,
      tealOnSubtle: tealOnSubtle ?? this.tealOnSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      cardShadow: cardShadow ?? this.cardShadow,
    );
  }

  @override
  CourseLensColors lerp(ThemeExtension<CourseLensColors>? other, double t) {
    if (other is! CourseLensColors) return this;
    return CourseLensColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      brand: Color.lerp(brand, other.brand, t)!,
      brandSubtle: Color.lerp(brandSubtle, other.brandSubtle, t)!,
      brandOnSubtle: Color.lerp(brandOnSubtle, other.brandOnSubtle, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSubtle: Color.lerp(successSubtle, other.successSubtle, t)!,
      successOnSubtle: Color.lerp(successOnSubtle, other.successOnSubtle, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSubtle: Color.lerp(warningSubtle, other.warningSubtle, t)!,
      warningOnSubtle: Color.lerp(warningOnSubtle, other.warningOnSubtle, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSubtle: Color.lerp(dangerSubtle, other.dangerSubtle, t)!,
      dangerOnSubtle: Color.lerp(dangerOnSubtle, other.dangerOnSubtle, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
      neutralSubtle: Color.lerp(neutralSubtle, other.neutralSubtle, t)!,
      neutralOnSubtle: Color.lerp(neutralOnSubtle, other.neutralOnSubtle, t)!,
      teal: Color.lerp(teal, other.teal, t)!,
      tealSubtle: Color.lerp(tealSubtle, other.tealSubtle, t)!,
      tealOnSubtle: Color.lerp(tealOnSubtle, other.tealOnSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
    );
  }
}

/// 便捷上下文读取 CourseLens 语义色彩令牌。
extension CourseLensColorsContext on BuildContext {
  CourseLensColors get clColors {
    final ext = Theme.of(this).extension<CourseLensColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? CourseLensColors.dark
        : CourseLensColors.light;
  }
}

/// CourseLens 全平台静谧光学液态玻璃品牌配色与亮/暗双色主题。
abstract final class CourseLensTheme {
  static const Color brandBlue = Color(0xFF14161B);
  static const Color lightBackground = Color(0xFFF3F4F6);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color darkBackground = Color(0xFF0B0C0F);
  static const Color darkCard = Color(0xFF15171C);

  static const Color successGreen = Color(0xFF1E7A56);
  static const Color warningAmber = Color(0xFFB56B14);
  static const Color dangerRed = Color(0xFFC43A3A);
  static const Color tealAccent = Color(0xFF2C52B5);

  /// 零包体膨胀五端协调系统字体栈（Apple 优先 SF/PingFang，Win 避开粗糙回退，Web/Android 走无衬线黑体）。
  static const List<String> fontFamilyFallback = <String>[
    '.SF Pro Text',
    'PingFang SC',
    'Segoe UI Variable Text',
    'Segoe UI',
    'Microsoft YaHei UI',
    'Noto Sans SC',
    'Helvetica Neue',
    'Arial',
    'sans-serif',
  ];

  /// 10 色低饱和矿物课表主色（与 iOS/Android 桌面小组件及 macOS 菜单栏 1:1 同源）。
  static const List<Color> coursePalette = <Color>[
    Color(0xFF3B5F9E), // 0. 青石蓝 Slate Cobalt
    Color(0xFF3D7A62), // 1. 苔藓青 Sage Moss
    Color(0xFFA85D43), // 2. 赤陶棕 Warm Terracotta
    Color(0xFF75578B), // 3. 暮霭梅 Dusk Plum
    Color(0xFF9B742E), // 4. 矿砂金 Ochre Sand
    Color(0xFF2F7482), // 5. 峡湾青 Fjord Teal
    Color(0xFF9E4F61), // 6. 干枯玫瑰 Camellia Rose
    Color(0xFF4D5999), // 7. 黛靛蓝 Indigo Ink
    Color(0xFF6B743B), // 8. 橄榄古铜 Olive Bronze
    Color(0xFF58606E), // 9. 玄武岩灰 Graphite Stone
  ];

  static const List<CourseTileStyle> _lightCourseStyles = <CourseTileStyle>[
    // 0. 青石蓝 Slate Cobalt
    CourseTileStyle(
      accent: Color(0xFF3B5F9E),
      fill: Color(0xFFEEF2F8),
      border: Color(0xFFD5DFEF),
      titleColor: Color(0xFF1D3256),
      subtitleColor: Color(0xFF3E5985),
    ),
    // 1. 苔藓青 Sage Moss
    CourseTileStyle(
      accent: Color(0xFF3D7A62),
      fill: Color(0xFFEDF4F1),
      border: Color(0xFFCFE3DA),
      titleColor: Color(0xFF1C4334),
      subtitleColor: Color(0xFF396654),
    ),
    // 2. 赤陶棕 Warm Terracotta
    CourseTileStyle(
      accent: Color(0xFFA85D43),
      fill: Color(0xFFF7EFEA),
      border: Color(0xFFE9D4C8),
      titleColor: Color(0xFF5A2C1D),
      subtitleColor: Color(0xFF884B36),
    ),
    // 3. 暮霭梅 Dusk Plum
    CourseTileStyle(
      accent: Color(0xFF75578B),
      fill: Color(0xFFF2EEF6),
      border: Color(0xFFDFD5E8),
      titleColor: Color(0xFF3D284D),
      subtitleColor: Color(0xFF624876),
    ),
    // 4. 矿砂金 Ochre Sand
    CourseTileStyle(
      accent: Color(0xFF9B742E),
      fill: Color(0xFFF6F2E7),
      border: Color(0xFFE7DBC0),
      titleColor: Color(0xFF543C13),
      subtitleColor: Color(0xFF7F5E24),
    ),
    // 5. 峡湾青 Fjord Teal
    CourseTileStyle(
      accent: Color(0xFF2F7482),
      fill: Color(0xFFECF4F6),
      border: Color(0xFFCCE1E6),
      titleColor: Color(0xFF184049),
      subtitleColor: Color(0xFF306470),
    ),
    // 6. 干枯玫瑰 Camellia Rose
    CourseTileStyle(
      accent: Color(0xFF9E4F61),
      fill: Color(0xFFF7EEF0),
      border: Color(0xFFE8D1D7),
      titleColor: Color(0xFF572330),
      subtitleColor: Color(0xFF854253),
    ),
    // 7. 黛靛蓝 Indigo Ink
    CourseTileStyle(
      accent: Color(0xFF4D5999),
      fill: Color(0xFFEFF0F8),
      border: Color(0xFFD6D9EE),
      titleColor: Color(0xFF262E58),
      subtitleColor: Color(0xFF465086),
    ),
    // 8. 橄榄古铜 Olive Bronze
    CourseTileStyle(
      accent: Color(0xFF6B743B),
      fill: Color(0xFFF2F4EA),
      border: Color(0xFFDEE2CB),
      titleColor: Color(0xFF3A401C),
      subtitleColor: Color(0xFF5C6434),
    ),
    // 9. 玄武岩灰 Graphite Stone
    CourseTileStyle(
      accent: Color(0xFF58606E),
      fill: Color(0xFFEFF1F4),
      border: Color(0xFFD9DEE5),
      titleColor: Color(0xFF242932),
      subtitleColor: Color(0xFF4E5664),
    ),
  ];

  static const List<CourseTileStyle> _darkCourseStyles = <CourseTileStyle>[
    // 0. 青石蓝 Slate Cobalt
    CourseTileStyle(
      accent: Color(0xFF7FA4E0),
      fill: Color(0xFF151D2B),
      border: Color(0xFF25344E),
      titleColor: Color(0xFFD9E4F7),
      subtitleColor: Color(0xFF9BB4DC),
    ),
    // 1. 苔藓青 Sage Moss
    CourseTileStyle(
      accent: Color(0xFF77B59C),
      fill: Color(0xFF13221C),
      border: Color(0xFF213C31),
      titleColor: Color(0xFFD6EAE2),
      subtitleColor: Color(0xFF95C4B1),
    ),
    // 2. 赤陶棕 Warm Terracotta
    CourseTileStyle(
      accent: Color(0xFFD69178),
      fill: Color(0xFF251A16),
      border: Color(0xFF422D25),
      titleColor: Color(0xFFF2DDD5),
      subtitleColor: Color(0xFFD4A493),
    ),
    // 3. 暮霭梅 Dusk Plum
    CourseTileStyle(
      accent: Color(0xFFAF92C7),
      fill: Color(0xFF1E1725),
      border: Color(0xFF352842),
      titleColor: Color(0xFFE6DCF0),
      subtitleColor: Color(0xFFBBA3CF),
    ),
    // 4. 矿砂金 Ochre Sand
    CourseTileStyle(
      accent: Color(0xFFCFA962),
      fill: Color(0xFF231D12),
      border: Color(0xFF3F331E),
      titleColor: Color(0xFFEFE4CB),
      subtitleColor: Color(0xFFD0B684),
    ),
    // 5. 峡湾青 Fjord Teal
    CourseTileStyle(
      accent: Color(0xFF6EB3C2),
      fill: Color(0xFF122125),
      border: Color(0xFF1F3B42),
      titleColor: Color(0xFFD3E9EE),
      subtitleColor: Color(0xFF8EC2CE),
    ),
    // 6. 干枯玫瑰 Camellia Rose
    CourseTileStyle(
      accent: Color(0xFFD48899),
      fill: Color(0xFF25171B),
      border: Color(0xFF42272F),
      titleColor: Color(0xFFF2DADF),
      subtitleColor: Color(0xFFD19DA9),
    ),
    // 7. 黛靛蓝 Indigo Ink
    CourseTileStyle(
      accent: Color(0xFF8C97D6),
      fill: Color(0xFF171A29),
      border: Color(0xFF292F4B),
      titleColor: Color(0xFFDCE0F5),
      subtitleColor: Color(0xFFA2ABDC),
    ),
    // 8. 橄榄古铜 Olive Bronze
    CourseTileStyle(
      accent: Color(0xFFA5AF72),
      fill: Color(0xFF1D2014),
      border: Color(0xFF343A22),
      titleColor: Color(0xFFE4E8D0),
      subtitleColor: Color(0xFFB4BC8D),
    ),
    // 9. 玄武岩灰 Graphite Stone
    CourseTileStyle(
      accent: Color(0xFF98A1B0),
      fill: Color(0xFF1A1D23),
      border: Color(0xFF2F343E),
      titleColor: Color(0xFFDFE3EA),
      subtitleColor: Color(0xFFA4ACB9),
    ),
  ];

  static const CourseTileStyle _lightInactiveCourseStyle = CourseTileStyle(
    accent: Color(0xFFADB3BE),
    fill: Color(0xFFF5F6F8),
    border: Color(0xFFE4E6EB),
    titleColor: Color(0xFF6D7380),
    subtitleColor: Color(0xFF969CA8),
  );

  static const CourseTileStyle _darkInactiveCourseStyle = CourseTileStyle(
    accent: Color(0xFF4B505C),
    fill: Color(0xFF15171C),
    border: Color(0xFF23262E),
    titleColor: Color(0xFF717785),
    subtitleColor: Color(0xFF535865),
  );

  static int _courseHash(String courseName) {
    var hash = 0;
    for (final unit in courseName.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return hash;
  }

  static Color courseColorFor(String courseName) {
    return coursePalette[_courseHash(courseName) % coursePalette.length];
  }

  /// 获取课程在当前明暗模式下的低饱和矿物色块风格。
  static CourseTileStyle courseStyleFor(
    String courseName,
    Brightness brightness, {
    bool isActive = true,
  }) {
    if (!isActive) {
      return brightness == Brightness.dark
          ? _darkInactiveCourseStyle
          : _lightInactiveCourseStyle;
    }
    final styles =
        brightness == Brightness.dark ? _darkCourseStyles : _lightCourseStyles;
    return styles[_courseHash(courseName) % styles.length];
  }

  /// 将语义色映射为当前亮/暗模式下协调的 (前景, 柔和背景, 发丝描边)。
  static (Color fg, Color bg, Color border) resolveSemanticTint(
    BuildContext context,
    Color? rawColor,
  ) {
    final cl = context.clColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (rawColor == null ||
        rawColor == brandBlue ||
        rawColor == const Color(0xFF18181B) ||
        rawColor == const Color(0xFF2C4E7E) ||
        rawColor == const Color(0xFF0062FF) ||
        rawColor == const Color(0xFF0066FF) ||
        rawColor == cl.brand) {
      return (
        cl.brandOnSubtle,
        cl.brandSubtle,
        cl.border,
      );
    }
    if (rawColor == successGreen ||
        rawColor == const Color(0xFF16A34A) ||
        rawColor == cl.success) {
      return (
        cl.successOnSubtle,
        cl.successSubtle,
        cl.success.withValues(alpha: isDark ? 0.28 : 0.20),
      );
    }
    if (rawColor == warningAmber ||
        rawColor == const Color(0xFFD97706) ||
        rawColor == cl.warning) {
      return (
        cl.warningOnSubtle,
        cl.warningSubtle,
        cl.warning.withValues(alpha: isDark ? 0.30 : 0.22),
      );
    }
    if (rawColor == dangerRed ||
        rawColor == const Color(0xFFDC2626) ||
        rawColor == cl.danger) {
      return (
        cl.dangerOnSubtle,
        cl.dangerSubtle,
        cl.danger.withValues(alpha: isDark ? 0.30 : 0.22),
      );
    }
    if (rawColor == tealAccent ||
        rawColor == const Color(0xFF2563EB) ||
        rawColor == const Color(0xFF007AFF) ||
        rawColor == const Color(0xFF0A84FF) ||
        rawColor == cl.teal) {
      return (
        cl.tealOnSubtle,
        cl.tealSubtle,
        cl.teal.withValues(alpha: isDark ? 0.28 : 0.20),
      );
    }
    if (rawColor == Colors.blueGrey || rawColor == cl.neutral) {
      return (
        cl.neutralOnSubtle,
        cl.neutralSubtle,
        cl.border,
      );
    }
    final fg =
        isDark ? Color.lerp(rawColor, const Color(0xFFF3F4F7), 0.42)! : rawColor;
    return (
      fg,
      rawColor.withValues(alpha: isDark ? 0.16 : 0.10),
      rawColor.withValues(alpha: isDark ? 0.28 : 0.20),
    );
  }

  static const List<FontFeature> tabularFeatures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// 在 Web（CanvasKit / Skwasm）上走硬件解析快速路径 [RoundedRectangleBorder]，
  /// 避免大量卡片与色块使用 [RoundedSuperellipseBorder] 退化为高代价贝塞尔路径光栅化；
  /// 原生五端继续保持 Apple 连续超椭圆圆角。
  static OutlinedBorder adaptiveRoundedShape({
    required BorderRadiusGeometry borderRadius,
    BorderSide side = BorderSide.none,
  }) {
    if (kIsWeb) {
      return RoundedRectangleBorder(borderRadius: borderRadius, side: side);
    }
    return RoundedSuperellipseBorder(borderRadius: borderRadius, side: side);
  }

  /// 在 Web 上使用硬件解析快速路径 [ClipRRect]，原生端继续保持连续超椭圆 [ClipRSuperellipse]。
  static Widget adaptiveClipRounded({
    required BorderRadius borderRadius,
    Clip clipBehavior = Clip.antiAlias,
    required Widget child,
  }) {
    if (kIsWeb) {
      return ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    return ClipRSuperellipse(
      borderRadius: borderRadius,
      clipBehavior: clipBehavior,
      child: child,
    );
  }

  /// 浅色系统语义色板别名（与 [CourseLensColors.light] 同源）。
  static const CourseLensColors appleLight = CourseLensColors.light;

  /// 深色系统语义色板别名（与 [CourseLensColors.dark] 同源）。
  static const CourseLensColors appleDark = CourseLensColors.dark;

  static ThemeData light({
    bool liquidGlass = true,
    bool reducedEffects = false,
  }) {
    const cl = CourseLensColors.light;
    const shad = ShadColors.light;
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFF14161B),
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0x14121418),
      onPrimaryContainer: Color(0xFF121418),
      secondary: Color(0x12121418),
      onSecondary: Color(0xFF121418),
      secondaryContainer: Color(0xFFECEDF0),
      onSecondaryContainer: Color(0xFF121418),
      tertiary: Color(0xFF2C52B5),
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: Color(0x1A2C52B5),
      onTertiaryContainer: Color(0xFF234194),
      error: Color(0xFFC43A3A),
      onError: Color(0xFFFFFFFF),
      errorContainer: Color(0x16C43A3A),
      onErrorContainer: Color(0xFF9A2B2B),
      surface: Color(0xFFFFFFFF),
      onSurface: Color(0xFF121418),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF3F4F6),
      surfaceContainer: Color(0xFFECEDF0),
      surfaceContainerHigh: Color(0xFFE5E7EC),
      surfaceContainerHighest: Color(0xFFD8DCE3),
      onSurfaceVariant: Color(0xFF5B616E),
      outline: Color(0xFF8D94A2),
      outlineVariant: Color(0x1A121418),
      shadow: Color(0x140E121A),
      scrim: Color(0x4D0E121A),
      inverseSurface: Color(0xFF181B22),
      onInverseSurface: Color(0xFFF3F4F7),
      inversePrimary: Color(0xFFF2F4F8),
    );
    return _buildTheme(
      scheme: scheme,
      cl: cl,
      shad: shad,
      reducedEffects: reducedEffects,
    );
  }

  static ThemeData dark({
    bool liquidGlass = true,
    bool reducedEffects = false,
  }) {
    const cl = CourseLensColors.dark;
    const shad = ShadColors.dark;
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFF2F4F8),
      onPrimary: Color(0xFF0E1014),
      primaryContainer: Color(0x1EFFFFFF),
      onPrimaryContainer: Color(0xFFF3F4F7),
      secondary: Color(0x1FFFFFFF),
      onSecondary: Color(0xFFF3F4F7),
      secondaryContainer: Color(0xFF1E2129),
      onSecondaryContainer: Color(0xFFF3F4F7),
      tertiary: Color(0xFF6E95F5),
      onTertiary: Color(0xFF0E1014),
      tertiaryContainer: Color(0x266E95F5),
      onTertiaryContainer: Color(0xFF9AB7FF),
      error: Color(0xFFE86B6B),
      onError: Color(0xFF0E1014),
      errorContainer: Color(0x26E86B6B),
      onErrorContainer: Color(0xFFF49696),
      surface: Color(0xFF15171C),
      onSurface: Color(0xFFF3F4F7),
      surfaceContainerLowest: Color(0xFF0B0C0F),
      surfaceContainerLow: Color(0xFF15171C),
      surfaceContainer: Color(0xFF1C1F26),
      surfaceContainerHigh: Color(0xFF232730),
      surfaceContainerHighest: Color(0xFF2D323E),
      onSurfaceVariant: Color(0xFF9BA1AE),
      outline: Color(0xFF646A78),
      outlineVariant: Color(0x24FFFFFF),
      shadow: Color(0x52000000),
      scrim: Color(0x7A000000),
      inverseSurface: Color(0xFFF2F4F8),
      onInverseSurface: Color(0xFF0E1014),
      inversePrimary: Color(0xFF14161B),
    );
    return _buildTheme(
      scheme: scheme,
      cl: cl,
      shad: shad,
      reducedEffects: reducedEffects,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required CourseLensColors cl,
    required ShadColors shad,
    bool reducedEffects = false,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final glass = isDark
        ? (reducedEffects
            ? LiquidGlassTheme.darkReduced
            : LiquidGlassTheme.dark)
        : (reducedEffects
            ? LiquidGlassTheme.lightReduced
            : LiquidGlassTheme.light);

    final baseText =
        (isDark ? Typography.material2021().white : Typography.material2021().black)
            .apply(
      bodyColor: shad.foreground,
      displayColor: shad.foreground,
      fontFamilyFallback: fontFamilyFallback,
    );

    final textTheme = baseText.copyWith(
      displaySmall: baseText.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -1.1,
        height: 1.06,
        fontFeatures: tabularFeatures,
      ),
      headlineMedium: baseText.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.65,
        height: 1.15,
      ),
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.45,
        height: 1.2,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 19.5,
        letterSpacing: -0.4,
        height: 1.24,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 15,
        letterSpacing: -0.25,
        height: 1.32,
      ),
      titleSmall: baseText.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 13.5,
        letterSpacing: -0.15,
        height: 1.35,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(
        fontSize: 14.5,
        height: 1.52,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(
        fontSize: 13.8,
        height: 1.5,
      ),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12.2,
        height: 1.46,
        color: shad.mutedForeground,
      ),
      labelLarge: baseText.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 13.5,
        letterSpacing: -0.1,
      ),
      labelMedium: baseText.labelMedium?.copyWith(
        fontWeight: FontWeight.w500,
        fontSize: 12,
      ),
      labelSmall: baseText.labelSmall?.copyWith(
        fontWeight: FontWeight.w500,
        fontSize: 11,
        letterSpacing: 0.1,
      ),
    );

    final OutlinedBorder controlShape = adaptiveRoundedShape(
      borderRadius: BorderRadius.circular(glass.radiusControl),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: glass.backdropBase,
      canvasColor: shad.card,
      dividerColor: glass.separator,
      splashFactory: NoSplash.splashFactory,
      hoverColor:
          (isDark ? Colors.white : Colors.black).withValues(alpha: 0.045),
      highlightColor:
          (isDark ? Colors.white : Colors.black).withValues(alpha: 0.075),
      extensions: <ThemeExtension<dynamic>>[cl, shad, glass],
      cardTheme: CardThemeData(
        color: glass.cardTint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: adaptiveRoundedShape(
          borderRadius: BorderRadius.circular(glass.radiusCard),
          side: BorderSide(
            color: isDark
                ? glass.hairlineBorder.withValues(alpha: 0.12)
                : glass.hairlineBorder.withValues(alpha: 0.06),
            width: glass.borderWidth,
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: shad.foreground,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        toolbarHeight: 50,
        titleSpacing: ShadMetrics.space5,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: shad.foreground,
          fontSize: 18.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.disabled)) {
              return glass.primaryInk.withValues(alpha: 0.36);
            }
            return glass.primaryInk;
          }),
          foregroundColor: WidgetStatePropertyAll<Color>(glass.onPrimaryInk),
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
          elevation: const WidgetStatePropertyAll<double>(0),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 38)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          ),
          textStyle: const WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
              fontFamilyFallback: fontFamilyFallback,
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: controlShape,
          foregroundColor: shad.foreground,
          backgroundColor: glass.fillTertiary,
          side: BorderSide(
            color: glass.hairlineBorder.withValues(alpha: isDark ? 0.16 : 0.08),
            width: glass.borderWidth,
          ),
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.15,
            fontFamilyFallback: fontFamilyFallback,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: controlShape,
          foregroundColor: shad.foreground,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.15,
            fontFamilyFallback: fontFamilyFallback,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
          side: const WidgetStatePropertyAll<BorderSide>(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.selected)) {
              return isDark ? const Color(0xFF282C36) : Colors.white;
            }
            return glass.fillTertiary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.selected)) {
              return shad.foreground;
            }
            return shad.mutedForeground;
          }),
          textStyle: const WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              fontFamilyFallback: fontFamilyFallback,
            ),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass.fillTertiary,
        isDense: true,
        hintStyle: TextStyle(
          fontSize: 13.5,
          color: shad.textTertiary,
          fontFamilyFallback: fontFamilyFallback,
        ),
        labelStyle: TextStyle(
          fontSize: 13,
          color: shad.mutedForeground,
          fontFamilyFallback: fontFamilyFallback,
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
          final hasError = states.contains(WidgetState.error);
          final focused = states.contains(WidgetState.focused);
          return TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: hasError
                ? shad.destructive
                : (focused ? glass.accent : shad.mutedForeground),
            fontFamilyFallback: fontFamilyFallback,
          );
        }),
        helperStyle: TextStyle(
          fontSize: 11.5,
          color: shad.mutedForeground,
          fontFamilyFallback: fontFamilyFallback,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glass.radiusControl),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glass.radiusControl),
          borderSide: BorderSide(
            color: glass.hairlineBorder.withValues(alpha: isDark ? 0.14 : 0.06),
            width: glass.borderWidth,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glass.radiusControl),
          borderSide: BorderSide(
            color: glass.accent,
            width: 1.4,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glass.radiusControl),
          borderSide: BorderSide(color: shad.destructive),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glass.radiusControl),
          borderSide: BorderSide(color: shad.destructive, width: 1.4),
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        elevation: 0,
        pressElevation: 0,
        backgroundColor: glass.fillTertiary,
        selectedColor: glass.accent.withValues(alpha: isDark ? 0.22 : 0.12),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: shad.mutedForeground,
          fontFamilyFallback: fontFamilyFallback,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: glass.accent,
          fontFamilyFallback: fontFamilyFallback,
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: 7),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: glass.elevatedTint,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 0 : 10,
        shadowColor: glass.shadowColor,
        shape: adaptiveRoundedShape(
          borderRadius: BorderRadius.circular(glass.radiusCard + 4),
          side: BorderSide(
            color: glass.hairlineBorder,
            width: glass.borderWidth,
          ),
        ),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: shad.foreground,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: shad.mutedForeground,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: glass.elevatedTint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        dragHandleColor: shad.textTertiary.withValues(alpha: 0.45),
        dragHandleSize: const Size(36, 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(glass.radiusSheet),
          ),
          side: BorderSide(
            color: glass.hairlineBorder,
            width: glass.borderWidth,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        backgroundColor:
            isDark ? const Color(0xFF20232B) : const Color(0xFF181B22),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF3F4F7),
          fontSize: 13,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: fontFamilyFallback,
        ),
        shape: adaptiveRoundedShape(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: Colors.white.withValues(alpha: isDark ? 0.12 : 0.08),
            width: 0.5,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: glass.elevatedTint,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 8 : 6,
        shadowColor: glass.shadowColor,
        shape: adaptiveRoundedShape(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: glass.hairlineBorder,
            width: glass.borderWidth,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll<Color?>(Colors.white),
        trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) {
            return glass.accent;
          }
          return glass.fillTertiary;
        }),
        trackOutlineColor:
            const WidgetStatePropertyAll<Color?>(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: glass.accent,
        inactiveTrackColor: glass.fillTertiary,
        thumbColor: Colors.white,
        overlayColor: glass.accent.withValues(alpha: 0.14),
        trackHeight: 4,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: glass.accent,
        linearTrackColor: glass.accentTint,
      ),
      dividerTheme: DividerThemeData(
        color: glass.separator,
        thickness: 0.5,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF232730) : const Color(0xFF181B22),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          color: Color(0xFFF3F4F7),
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: fontFamilyFallback,
        ),
      ),
    );
  }
}
