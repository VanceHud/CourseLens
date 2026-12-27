import '../../core/courselens_core.dart';
import '../storage/preferences_store.dart';

/// 特定高校可选的校区作息时间表预设。
class SchoolBellPreset {
  const SchoolBellPreset({
    required this.id,
    required this.label,
    required this.campusIds,
    this.campusKeywords = const <String>[],
    required this.buildPeriods,
  });

  final String id;
  final String label;
  final List<String> campusIds;
  final List<String> campusKeywords;
  final List<PeriodTime> Function() buildPeriods;
}

/// 声明式高校/协议预设模型（通用高校模板与可选内置高校统一建模）。
class SchoolPreset {
  const SchoolPreset({
    required this.id,
    required this.label,
    required this.description,
    required this.profile,
    this.isGenericTemplate = false,
    this.hostSuffixes = const <String>[],
    this.fallbackCampuses = const <CampusOption>[],
    this.fallbackRoomTypes = const <RoomTypeOption>[],
    this.bellPresets = const <SchoolBellPreset>[],
  });

  final String id;
  final String label;
  final String description;
  final AccountProfile profile;
  final bool isGenericTemplate;
  final List<String> hostSuffixes;
  final List<CampusOption> fallbackCampuses;
  final List<RoomTypeOption> fallbackRoomTypes;
  final List<SchoolBellPreset> bellPresets;

  bool matches({String? schoolId, String? url}) {
    if (isGenericTemplate) return false;
    final sid = (schoolId ?? '').trim().toLowerCase();
    if (sid.isNotEmpty && sid == profile.schoolId.toLowerCase()) {
      return true;
    }
    final rawUrl = (url ?? '').trim();
    if (rawUrl.isEmpty) return false;
    final host = (Urls.parseUrl(rawUrl)?.host ?? rawUrl).toLowerCase();
    for (final suffix in hostSuffixes) {
      final s = suffix.toLowerCase();
      if (host == s || host.endsWith('.$s')) return true;
    }
    for (final allowed in profile.allowedHosts) {
      if (host == allowed.toLowerCase()) return true;
    }
    return false;
  }

  /// 按校区编号解析该校专属的作息回退表（如无则返回 null）。
  List<PeriodTime>? resolveFallbackBellSchedule(String campusId) {
    if (bellPresets.isEmpty) return null;
    final trimmed = campusId.trim();
    for (final preset in bellPresets) {
      if (preset.campusIds.contains(trimmed)) {
        return preset.buildPeriods();
      }
    }
    return bellPresets.first.buildPeriods();
  }

  /// 根据课表条目中的校区/地点关键字自动匹配该校对应校区的作息预设。
  List<PeriodTime>? resolveBellScheduleForEntries(
    Iterable<ScheduleEntry> entries,
  ) {
    if (bellPresets.isEmpty) return null;
    for (final preset in bellPresets) {
      if (preset.campusKeywords.isEmpty) continue;
      final matched = entries.any(
        (e) => preset.campusKeywords.any(
          (kw) => e.campus.contains(kw) || e.location.contains(kw),
        ),
      );
      if (matched) return preset.buildPeriods();
    }
    return bellPresets.first.buildPeriods();
  }
}

/// 高校预设注册表：将通用协议模板与社区/内置高校预设彻底解耦。
abstract final class SchoolPresetRegistry {
  static const SchoolPreset genericAuto = SchoolPreset(
    id: 'generic_auto',
    label: '自定义高校（自动识别）',
    description: '适用于全国大多数新/旧正方与强智教务，填写网址后自动探测协议类型',
    isGenericTemplate: true,
    profile: AccountProfile(
      schoolId: '',
      schoolName: '',
      accountKey: '',
      academicBaseUrl: '',
      casBaseUrl: '',
      systemId: 'AUTO',
      requireSecure: false,
    ),
  );

  static const SchoolPreset genericZfDirect = SchoolPreset(
    id: 'generic_zf',
    label: '新正方教务直连 (ZF / jwglxt)',
    description: '适用于无需统一身份认证、直接由 jwglxt 登录的新正方教务系统',
    isGenericTemplate: true,
    profile: AccountProfile(
      schoolId: '',
      schoolName: '',
      accountKey: '',
      academicBaseUrl: '',
      casBaseUrl: '',
      systemId: 'ZF',
      requireSecure: true,
    ),
  );

  static const SchoolPreset genericCas = SchoolPreset(
    id: 'generic_cas',
    label: '统一身份认证 (CAS / SSO)',
    description: '适用于需先经学校 CAS 门户跳转再进入正方或强智教务的高校',
    isGenericTemplate: true,
    profile: AccountProfile(
      schoolId: '',
      schoolName: '',
      accountKey: '',
      academicBaseUrl: '',
      casBaseUrl: 'https://cas.example.edu.cn',
      systemId: 'AUTO',
      requireSecure: true,
    ),
  );

  static const SchoolPreset genericQz = SchoolPreset(
    id: 'generic_qz',
    label: '强智教务 (QZ / jsxsd)',
    description: '适用于采用强智教务系统（jsxsd / Logon.do）的高校，支持课表/成绩/考试',
    isGenericTemplate: true,
    profile: AccountProfile(
      schoolId: '',
      schoolName: '',
      accountKey: '',
      academicBaseUrl: '',
      casBaseUrl: '',
      systemId: 'QZ',
      requireSecure: false,
    ),
  );

  static const List<SchoolPreset> genericTemplates = <SchoolPreset>[
    genericAuto,
    genericZfDirect,
    genericCas,
    genericQz,
  ];

  static final List<SchoolBellPreset> _qustBellPresets = <SchoolBellPreset>[
    SchoolBellPreset(
      id: 'qust_sifang_laoshan',
      label: '青科大四方/崂山校区 (11节)',
      campusIds: const <String>['1', '2'],
      buildPeriods: PeriodScheduleBuilder.qustSifangLaoshanPreset,
    ),
    SchoolBellPreset(
      id: 'qust_gaomi',
      label: '青科大高密校区 (11节)',
      campusIds: const <String>['3'],
      campusKeywords: const <String>['高密'],
      buildPeriods: PeriodScheduleBuilder.qustGaomiPreset,
    ),
  ];

  /// 内置示例高校：青岛科技大学主节点（可选预设，不再作为全局默认强绑）。
  static final SchoolPreset qustPrimary = SchoolPreset(
    id: 'qust_primary',
    label: '青岛科技大学 · 主节点',
    description: 'jwglxt.qust.edu.cn（新正方直连 · 含多校区作息与空教室预设）',
    profile: AccountProfile.qustTemplate,
    hostSuffixes: const <String>['qust.edu.cn'],
    fallbackCampuses: EmptyClassroomQuery.qustCampuses,
    fallbackRoomTypes: EmptyClassroomQuery.qustRoomTypes,
    bellPresets: _qustBellPresets,
  );

  /// 内置示例高校：青岛科技大学备用节点。
  static final SchoolPreset qustSecondary = SchoolPreset(
    id: 'qust_secondary',
    label: '青岛科技大学 · 备用节点',
    description: 'jwglxt2.qust.edu.cn（新正方备用直连节点）',
    profile: AccountProfile.qustSecondaryTemplate,
    hostSuffixes: const <String>['qust.edu.cn'],
    fallbackCampuses: EmptyClassroomQuery.qustCampuses,
    fallbackRoomTypes: EmptyClassroomQuery.qustRoomTypes,
    bellPresets: _qustBellPresets,
  );

  /// 全部可选内置高校预设（后续社区贡献高校按相同模式直接追加即可）。
  static final List<SchoolPreset> builtInSchools = <SchoolPreset>[
    qustPrimary,
    qustSecondary,
  ];

  /// 根据 `schoolId` 或教务 URL 匹配可选内置高校预设；未命中返回 `null`。
  /// 若传入 `url`，优先精确命中 `academicBaseUrl` 主机相同的节点预设（区分主节点与备用节点）。
  static SchoolPreset? match({String? schoolId, String? url}) {
    final rawUrl = (url ?? '').trim();
    if (rawUrl.isNotEmpty) {
      final targetHost = (Urls.parseUrl(rawUrl)?.host ?? '').toLowerCase();
      if (targetHost.isNotEmpty) {
        for (final preset in builtInSchools) {
          final presetHost =
              (Urls.parseUrl(preset.profile.academicBaseUrl)?.host ?? '')
                  .toLowerCase();
          if (presetHost.isNotEmpty && presetHost == targetHost) {
            return preset;
          }
        }
      }
    }
    for (final preset in builtInSchools) {
      if (preset.matches(schoolId: schoolId, url: url)) {
        return preset;
      }
    }
    return null;
  }

  /// 查找同一高校下的其他可用备用教务节点预设（如青科大主节点 `jwglxt` <-> 备用节点 `jwglxt2`）。
  static SchoolPreset? findFallbackPreset({
    String? schoolId,
    required String currentUrl,
  }) {
    final cleanUrl = currentUrl.trim();
    if (cleanUrl.isEmpty) return null;
    final currentHost = (Urls.parseUrl(cleanUrl)?.host ?? '').toLowerCase();
    if (currentHost.isEmpty) return null;

    final sid = (schoolId ?? '').trim().toLowerCase();
    for (final preset in builtInSchools) {
      if (preset.isGenericTemplate) continue;
      final presetHost =
          (Urls.parseUrl(preset.profile.academicBaseUrl)?.host ?? '')
              .toLowerCase();
      if (presetHost.isEmpty || presetHost == currentHost) continue;
      final sameSchool =
          (sid.isNotEmpty && preset.profile.schoolId.toLowerCase() == sid) ||
              preset.matches(url: cleanUrl);
      if (sameSchool) {
        return preset;
      }
    }
    return null;
  }

  /// 从任意教务根地址安全推导简短学校代号（如 `jwglxt.sdu.edu.cn` -> `sdu`）。
  static String deriveSchoolIdFromUrl(String rawUrl) {
    final parsed = Urls.parseUrl(rawUrl.trim());
    final host = (parsed?.host ?? '').toLowerCase();
    if (host.isEmpty) return 'custom';
    final labels = host.split('.').where((s) => s.isNotEmpty).toList();
    if (labels.length >= 3 &&
        labels.last == 'cn' &&
        labels[labels.length - 2] == 'edu') {
      return labels[labels.length - 3];
    }
    if (labels.length >= 2) {
      return labels[labels.length - 2];
    }
    return labels.first;
  }

  /// 从任意教务根地址推导展示用学校名称（用户填写名称时优先采用用户输入）。
  static String deriveSchoolNameFromUrl(String rawUrl) {
    final matched = match(url: rawUrl);
    if (matched != null) return matched.profile.schoolName;
    final parsed = Urls.parseUrl(rawUrl.trim());
    final host = (parsed?.host ?? '').trim();
    if (host.isEmpty) return '自定义高校';
    return host;
  }
}
