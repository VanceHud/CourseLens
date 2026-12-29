import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import 'settings_components.dart';

/// 教务登录协议模式。
enum LoginProtocolMode {
  jwglxt,
  cas,
  worker,
}

/// 教务系统下拉顺序：AUTO 置顶，其余按 [AcademicSystem] 声明顺序。
final List<AcademicSystem> academicSystemDropdownOrder = <AcademicSystem>[
  AcademicSystem.AUTO,
  ...AcademicSystem.values.where((s) => s != AcademicSystem.AUTO),
];

/// 返回教务系统类型的中文展示标签。
String academicSystemLabel(AcademicSystem system) => switch (system) {
      AcademicSystem.AUTO => '自动识别教务类型 (AUTO)',
      AcademicSystem.ZF => '新正方教务 (ZF / jwglxt)',
      AcademicSystem.ZF_OLD => '旧正方教务 (ZF_OLD / default2.aspx)',
      AcademicSystem.QZ => '新强智教务 (QZ / jsxsd)',
      AcademicSystem.QZ_OLD => '旧强智教务 (QZ_OLD / EncodeInp)',
    };

/// 根据表单输入推导提交登录用的 [AccountProfile] 草稿（高校中立，自动匹配内置预设元信息）。
AccountProfile buildDraftAcademicProfile({
  required String academicBaseUrl,
  required LoginProtocolMode protocolMode,
  required String casBaseUrl,
  required String username,
  required AcademicSystem system,
  required bool requireSecure,
  String schoolName = '',
  String schoolId = '',
}) {
  final academicUrl = academicBaseUrl.trim();
  final cleanSchoolId = schoolId.trim();
  final cleanSchoolName = schoolName.trim();
  final matchedPreset = SchoolPresetRegistry.match(
    schoolId: cleanSchoolId,
    url: academicUrl,
  );
  final effectiveCasUrl =
      protocolMode == LoginProtocolMode.cas ? casBaseUrl.trim() : '';
  final resolvedSchoolId = cleanSchoolId.isNotEmpty
      ? cleanSchoolId
      : (matchedPreset?.profile.schoolId ??
          SchoolPresetRegistry.deriveSchoolIdFromUrl(academicUrl));
  final resolvedSchoolName = cleanSchoolName.isNotEmpty
      ? cleanSchoolName
      : (matchedPreset?.profile.schoolName ??
          SchoolPresetRegistry.deriveSchoolNameFromUrl(academicUrl));
  return AccountProfile(
    schoolId: resolvedSchoolId,
    schoolName: resolvedSchoolName,
    accountKey: username.trim(),
    academicBaseUrl: academicUrl,
    casBaseUrl: effectiveCasUrl,
    allowedHosts: matchedPreset?.profile.allowedHosts ?? const <String>[],
    systemId: system.name,
    requireSecure: requireSecure,
  );
}

/// 弹出通用的高校/协议预设模板选择对话框（供设置页与初始引导页复用）。
Future<SchoolPreset?> showSchoolPresetPickerDialog(BuildContext context) {
  return showShadGlassDialog<SchoolPreset>(
    context: context,
    maxWidth: 480,
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
    builder: (dialogCtx) {
      final shad = dialogCtx.shad;
      final isGlass = dialogCtx.isLiquidGlassEnabled;

      Widget buildTile(SchoolPreset preset) {
        final radius = BorderRadius.circular(
          isGlass ? dialogCtx.liquidGlass.radiusControl : ShadMetrics.radiusMd,
        );
        return Material(
          color: Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: () => Navigator.of(dialogCtx).pop(preset),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: isGlass
                    ? dialogCtx.liquidGlass.fillTertiary.withValues(alpha: 0.55)
                    : Colors.transparent,
                borderRadius: radius,
                border: isGlass
                    ? null
                    : Border.all(
                        color: shad.border,
                        width: ShadMetrics.borderWidth,
                      ),
              ),
              child: Row(
                children: <Widget>[
                  SettingsIconBadge(
                    icon: preset.isGenericTemplate
                        ? LucideIcons.globe
                        : LucideIcons.school,
                    tint: preset.isGenericTemplate
                        ? dialogCtx.liquidGlass.accent
                        : dialogCtx.liquidGlass.systemGreen,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          preset.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          preset.description,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ShadBadge(
                    label: preset.profile.systemId,
                    variant: ShadBadgeVariant.outline,
                    compact: true,
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '选择教务预设模板',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: shad.foreground,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.of(dialogCtx).pop(),
                icon: Icon(
                  LucideIcons.x,
                  size: 16,
                  color: shad.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '可直接填写任意高校教务网址登录，或快速套用下方模板。',
            style: TextStyle(
              fontSize: 12.5,
              color: shad.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SectionGroupLabel(label: '通用协议模板（适配任意高校）'),
                  for (final tpl
                      in SchoolPresetRegistry.genericTemplates) ...<Widget>[
                    buildTile(tpl),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 4),
                  const SectionGroupLabel(label: '内置高校预设（社区示例）'),
                  for (final school
                      in SchoolPresetRegistry.builtInSchools) ...<Widget>[
                    buildTile(school),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('关闭'),
            ),
          ),
        ],
      );
    },
  );
}
