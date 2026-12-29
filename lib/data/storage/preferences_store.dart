import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/courselens_core.dart';
import '../http/worker_session_http_engine.dart';

/// 非敏感账号元数据（绝不含密码或 Cookie）。
class AccountProfile {
  const AccountProfile({
    required this.schoolId,
    required this.schoolName,
    required this.accountKey,
    required this.academicBaseUrl,
    this.casBaseUrl = '',
    this.workerUrl = '',
    this.allowedHosts = const <String>[],
    this.systemId = 'AUTO',
    this.requireSecure = false,
    this.schedulePath = '',
    this.gradesPath = '',
    this.studentName = '',
    this.studentNumber = '',
    this.department = '',
    this.className = '',
  });

  final String schoolId;
  final String schoolName;
  final String accountKey;
  final String academicBaseUrl;
  final String casBaseUrl;
  final String workerUrl;
  final List<String> allowedHosts;
  final String systemId;
  final bool requireSecure;
  final String schedulePath;
  final String gradesPath;
  final String studentName;
  final String studentNumber;
  final String department;
  final String className;

  String get compositeId => '$schoolId::$accountKey';

  /// 青岛科技大学（QUST）官方主节点预设（原生新正方 V-9.0，无需 CAS）。
  static const AccountProfile qustTemplate = AccountProfile(
    schoolId: 'qust',
    schoolName: '青岛科技大学',
    accountKey: '',
    academicBaseUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
    casBaseUrl: '',
    allowedHosts: <String>[
      'jwglxt.qust.edu.cn',
      'jwglxt2.qust.edu.cn',
    ],
    systemId: 'ZF',
    requireSecure: true,
  );

  /// 青岛科技大学（QUST）备用节点预设（jwglxt2）。
  static const AccountProfile qustSecondaryTemplate = AccountProfile(
    schoolId: 'qust',
    schoolName: '青岛科技大学（备用节点）',
    accountKey: '',
    academicBaseUrl: 'https://jwglxt2.qust.edu.cn/jwglxt',
    casBaseUrl: '',
    allowedHosts: <String>[
      'jwglxt2.qust.edu.cn',
      'jwglxt.qust.edu.cn',
    ],
    systemId: 'ZF',
    requireSecure: true,
  );

  AccountProfile copyWith({
    String? schoolId,
    String? schoolName,
    String? accountKey,
    String? academicBaseUrl,
    String? casBaseUrl,
    String? workerUrl,
    List<String>? allowedHosts,
    String? systemId,
    bool? requireSecure,
    String? schedulePath,
    String? gradesPath,
    String? studentName,
    String? studentNumber,
    String? department,
    String? className,
  }) =>
      AccountProfile(
        schoolId: schoolId ?? this.schoolId,
        schoolName: schoolName ?? this.schoolName,
        accountKey: accountKey ?? this.accountKey,
        academicBaseUrl: academicBaseUrl ?? this.academicBaseUrl,
        casBaseUrl: casBaseUrl ?? this.casBaseUrl,
        workerUrl: workerUrl ?? this.workerUrl,
        allowedHosts: allowedHosts ?? this.allowedHosts,
        systemId: systemId ?? this.systemId,
        requireSecure: requireSecure ?? this.requireSecure,
        schedulePath: schedulePath ?? this.schedulePath,
        gradesPath: gradesPath ?? this.gradesPath,
        studentName: studentName ?? this.studentName,
        studentNumber: studentNumber ?? this.studentNumber,
        department: department ?? this.department,
        className: className ?? this.className,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'schoolId': schoolId,
        'schoolName': schoolName,
        'accountKey': accountKey,
        'academicBaseUrl': academicBaseUrl,
        'casBaseUrl': casBaseUrl,
        if (workerUrl.isNotEmpty) 'workerUrl': workerUrl,
        'allowedHosts': allowedHosts,
        'systemId': systemId,
        'requireSecure': requireSecure,
        'schedulePath': schedulePath,
        'gradesPath': gradesPath,
        'studentName': studentName,
        'studentNumber': studentNumber,
        'department': department,
        'className': className,
      };

  factory AccountProfile.fromJson(Map<String, dynamic> json) => AccountProfile(
        schoolId: json['schoolId'] as String? ?? 'custom',
        schoolName: json['schoolName'] as String? ?? '自定义学校',
        accountKey: json['accountKey'] as String? ?? '',
        academicBaseUrl: json['academicBaseUrl'] as String? ?? '',
        casBaseUrl: json['casBaseUrl'] as String? ?? '',
        workerUrl: json['workerUrl'] as String? ?? '',
        allowedHosts: (json['allowedHosts'] is List)
            ? (json['allowedHosts'] as List).map((e) => e.toString()).toList()
            : const <String>[],
        systemId: json['systemId'] as String? ?? 'AUTO',
        requireSecure: json['requireSecure'] == true,
        schedulePath: json['schedulePath'] as String? ?? '',
        gradesPath: json['gradesPath'] as String? ?? '',
        studentName: json['studentName'] as String? ?? '',
        studentNumber: json['studentNumber'] as String? ?? '',
        department: json['department'] as String? ?? '',
        className: json['className'] as String? ?? '',
      );
}

/// 用户手工添加的自定义课表条目。
class CustomCourseItem {
  const CustomCourseItem({
    required this.id,
    required this.name,
    this.teacher = '',
    this.location = '',
    required this.day,
    required this.startPeriod,
    required this.endPeriod,
    this.weeksText = '1-16周',
  });

  final String id;
  final String name;
  final String teacher;
  final String location;
  final int day;
  final int startPeriod;
  final int endPeriod;
  final String weeksText;

  IcsEntry toIcsEntry() {
    final parsed = ScheduleText.parseWeeks(weeksText);
    final weeks = parsed == null
        ? List<int>.generate(16, (i) => i + 1)
        : (parsed.weeks.toList()..sort());
    return IcsEntry(
      name: name,
      teacher: teacher,
      location: location,
      day: day.clamp(1, 7),
      startPeriod: startPeriod,
      endPeriod: endPeriod < startPeriod ? startPeriod : endPeriod,
      weeks: weeks,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'teacher': teacher,
        'location': location,
        'day': day,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'weeksText': weeksText,
      };

  factory CustomCourseItem.fromJson(Map<String, dynamic> json) =>
      CustomCourseItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        teacher: json['teacher'] as String? ?? '',
        location: json['location'] as String? ?? '',
        day: (json['day'] as num?)?.toInt() ?? 1,
        startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
        endPeriod: (json['endPeriod'] as num?)?.toInt() ?? 2,
        weeksText: json['weeksText'] as String? ?? '1-16周',
      );
}

/// 基于 `SharedPreferences` 的非敏感偏好与课表配置持久化。
class PreferencesStore implements KeyValueStore {
  PreferencesStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<PreferencesStore> open() async =>
      PreferencesStore(await SharedPreferences.getInstance());

  static const String _kAccounts = 'cl.accounts';
  static const String _kActiveAccount = 'cl.active_account';
  static const String _kDemoMode = 'cl.demo_mode';
  static const String _kOnboardingCompleted = 'cl.onboarding_completed';
  static const String _kSelectedTerm = 'cl.selected_term';
  static const String _kSemesterStart = 'cl.semester_start';
  static const String _kSemesterStartByTermPrefix = 'cl.semester_start.';
  static const String _kTotalWeeks = 'cl.total_weeks';
  static const String _kPeriodTimes = 'cl.period_times';
  static const String _kCustomCourses = 'cl.custom_courses';
  static const String _kScheduleOverrides = 'cl.schedule_overrides';
  static const String _kSandboxCourses = 'cl.sandbox_courses';
  static const String _kFreeSlotPeers = 'cl.free_slot_peers';
  static const String _kGpaScale = 'cl.gpa_scale';
  static const String _kGrabQueuePrefix = 'cl.grab_queue.';
  static const String _kRemindersEnabled = 'cl.reminders_enabled';
  static const String _kReminderLeadMinutes = 'cl.reminder_lead_minutes';
  static const String _kThemeMode = 'cl.theme_mode';
  static const String _kMotionPreference = 'cl.motion_preference';
  static const String _kAppleGlassPreference = 'cl.apple_glass_preference';
  static const String _kRelayBaseUrl = 'cl.relay_base_url';
  static const String _kWorkerBaseUrl = 'cl.worker_base_url';
  static const String _kWorkerGateways = 'cl.worker_gateways';
  static const String _kWebRememberWorkerKey = 'cl.web_remember_worker_key';
  static const String _kWebOptInWorkerKeyPrefix = 'cl.web_optin_worker_key.';
  static const String _kCloseToTray = 'cl.close_to_tray';
  static const String _kLaunchAtStartup = 'cl.launch_at_startup';
  static const String _kShowMenuBarLiveTitle = 'cl.show_menubar_live_title';
  static const String _kAutoStartCourseLiveActivity =
      'cl.ios_auto_course_live_activity';
  static const String _kGrabLiveActivityEnabled = 'cl.ios_grab_live_activity';
  static const String _kAiProfiles = 'cl.ai_profiles';
  static const String _kAiActiveProfileId = 'cl.ai_active_profile_id';
  static const String _kAiSendIdentity = 'cl.ai_send_identity';
  static const String _kAiThinkingLevel = 'cl.ai_thinking_level';
  static const String _kAiShowTokenUsage = 'cl.ai_show_token_usage';
  static const String _kAiConversationsPrefix = 'cl.ai_conversations.';
  static const String _kWebRememberAiKey = 'cl.web_remember_ai_key';
  static const String _kWebOptInAiKeyPrefix = 'cl.web_optin_ai_key.';

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> putString(String key, String value) async {
    await _prefs.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    await _prefs.remove(key);
  }

  @override
  Future<void> clear() async {
    await _prefs.clear();
  }

  /// 返回所有以 [prefix] 开头的本地存储键名。
  Iterable<String> keysWithPrefix(String prefix) =>
      _prefs.getKeys().where((k) => k.startsWith(prefix));

  /// 批量删除所有以 [prefix] 开头的本地存储键，返回实际删除的条数。
  Future<int> removeKeysWithPrefix(String prefix) async {
    final targets = keysWithPrefix(prefix).toList(growable: false);
    for (final key in targets) {
      await _prefs.remove(key);
    }
    return targets.length;
  }

  List<AccountProfile> loadAccounts() => _loadAccounts().value;

  StoredLoad<List<AccountProfile>> _loadAccounts() =>
      _loadJsonList(_kAccounts, AccountProfile.fromJson);

  Future<void> saveAccounts(List<AccountProfile> accounts) async {
    await backupCorruptKeyValueEntry(this, _kAccounts, _loadAccounts());
    await _prefs.setString(
      _kAccounts,
      jsonEncode(accounts.map((a) => a.toJson()).toList()),
    );
  }

  /// 逐条解码 JSON 数组；单条失败只跳过该条，但整体标记为损坏，
  /// 以便写路径在覆盖前备份原始数据。
  StoredLoad<List<T>> _loadJsonList<T>(
    String key,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      return StoredLoad<List<T>>.absent(List<T>.unmodifiable(const <Never>[]));
    }
    final top = decodeStoredJson<List<dynamic>>(
      raw,
      empty: () => const <dynamic>[],
      parse: (decoded) {
        if (decoded is! List) {
          throw const FormatException('顶层不是 JSON 数组');
        }
        return decoded;
      },
    );
    if (top.isCorrupt) {
      return StoredLoad<List<T>>.corrupt(
        List<T>.unmodifiable(const <Never>[]),
        top.error,
      );
    }
    final out = <T>[];
    Object? firstError;
    for (final item in top.value) {
      try {
        if (item is! Map) {
          throw const FormatException('数组元素不是 JSON 对象');
        }
        out.add(fromJson(Map<String, dynamic>.from(item)));
      } catch (error) {
        firstError ??= error;
      }
    }
    final list = List<T>.unmodifiable(out);
    return firstError == null
        ? StoredLoad<List<T>>.ok(list)
        : StoredLoad<List<T>>.corrupt(list, firstError);
  }

  String? get activeCompositeId => _prefs.getString(_kActiveAccount);

  Future<void> setActiveCompositeId(String? compositeId) async {
    if (compositeId == null || compositeId.isEmpty) {
      await _prefs.remove(_kActiveAccount);
    } else {
      await _prefs.setString(_kActiveAccount, compositeId);
    }
  }

  bool get isDemoMode => _prefs.getBool(_kDemoMode) ?? true;

  Future<void> setDemoMode(bool value) async {
    await _prefs.setBool(_kDemoMode, value);
  }

  /// 是否已完成（或跳过）首次启动引导。
  bool get onboardingCompleted => _prefs.getBool(_kOnboardingCompleted) ?? false;

  Future<void> setOnboardingCompleted(bool value) async {
    await _prefs.setBool(_kOnboardingCompleted, value);
  }

  /// 是否存在历史真实教务配置或归档账号记录（用于老用户升级静默跳过初始引导）。
  bool get hasExistingAccountHistory {
    if (loadAccounts().isNotEmpty) return true;
    if ((activeCompositeId ?? '').trim().isNotEmpty) return true;
    if (_prefs.getBool(_kDemoMode) == false) return true;
    if (loadWorkerGateways().isNotEmpty) return true;
    if (workerBaseUrl.isNotEmpty) return true;
    return false;
  }

  String? get selectedTerm => _prefs.getString(_kSelectedTerm);

  Future<void> setSelectedTerm(String? termId) async {
    if (termId == null || termId.isEmpty) {
      await _prefs.remove(_kSelectedTerm);
    } else {
      await _prefs.setString(_kSelectedTerm, termId);
    }
  }

  SemesterStart loadSemesterStart({DateTime? now}) {
    final parsed = _parseSemesterStart(_prefs.getString(_kSemesterStart));
    if (parsed != null) return parsed;
    return loadSemesterStartForTerm(selectedTerm ?? '', now: now);
  }

  Future<void> saveSemesterStart(SemesterStart start) async {
    await _prefs.setString(_kSemesterStart, _formatSemesterStart(start));
  }

  SemesterStart loadSemesterStartForTerm(String termId, {DateTime? now}) {
    final normalized = termId.trim();
    if (normalized.isNotEmpty) {
      final byTerm = _parseSemesterStart(
        _prefs.getString('$_kSemesterStartByTermPrefix$normalized'),
      );
      if (byTerm != null) return byTerm;
    }

    final smartDefault = defaultSemesterStartForTerm(normalized, now: now);
    final legacyGlobal = _parseSemesterStart(_prefs.getString(_kSemesterStart));
    if (legacyGlobal != null) {
      final legacyDays = CivilDate.daysFromCivil(
        legacyGlobal.year,
        legacyGlobal.month,
        legacyGlobal.day,
      );
      final defaultDays = CivilDate.daysFromCivil(
        smartDefault.year,
        smartDefault.month,
        smartDefault.day,
      );
      if ((legacyDays - defaultDays).abs() <= 45) {
        return legacyGlobal;
      }
    }
    return smartDefault;
  }

  Future<void> saveSemesterStartForTerm(
    String termId,
    SemesterStart start,
  ) async {
    final encoded = _formatSemesterStart(start);
    final normalized = termId.trim();
    if (normalized.isNotEmpty) {
      await _prefs.setString(
        '$_kSemesterStartByTermPrefix$normalized',
        encoded,
      );
    }
    await _prefs.setString(_kSemesterStart, encoded);
  }

  /// 按学年学期标识（如 `2026-2027-1`、`2025-2026-2`）推算合理的第 1 周周一日期：
  /// - 秋季学期（`-1`）：起始年 `9月1日` 所在周（或最近）的周一（例如 `2026-2027-1` -> `2026-08-31`）；
  /// - 春季学期（`-2`）：结束年 `2月` 第四个周一（例如 `2025-2026-2` -> `2026-02-23`）；
  /// - 夏季/小学期（`-3`）：结束年 `7月1日` 附近的周一。
  static SemesterStart defaultSemesterStartForTerm(
    String termId, {
    DateTime? now,
  }) {
    final resolved = _resolveTermParts(termId, now: now);
    final (startYear, endYear, semester) = resolved;
    if (semester == 2) {
      final feb1 = DateTime.utc(endYear, 2, 1);
      final deltaToFirstMonday = (DateTime.monday - feb1.weekday + 7) % 7;
      final day = 1 + deltaToFirstMonday + 21;
      return SemesterStart(endYear, 2, day);
    }
    if (semester == 3) {
      final monday = _closestMondayUtc(endYear, 7, 1);
      return SemesterStart(monday.year, monday.month, monday.day);
    }
    final monday = _closestMondayUtc(startYear, 9, 1);
    return SemesterStart(monday.year, monday.month, monday.day);
  }

  static (int startYear, int endYear, int semester) _resolveTermParts(
    String termId, {
    DateTime? now,
  }) {
    final match = RegExp(r'^(\d{4})-(\d{4})-(\d+)$').firstMatch(termId.trim());
    if (match != null) {
      final sYear = int.tryParse(match.group(1)!);
      final eYear = int.tryParse(match.group(2)!);
      final sem = int.tryParse(match.group(3)!);
      if (sYear != null && eYear != null && sem != null && sem >= 1) {
        return (sYear, eYear, sem);
      }
    }

    final ref = now ?? DateTime.now();
    if (ref.month >= 8) {
      return (ref.year, ref.year + 1, 1);
    }
    if (ref.month == 1) {
      return (ref.year - 1, ref.year, 1);
    }
    return (ref.year - 1, ref.year, 2);
  }

  static DateTime _closestMondayUtc(int year, int month, int day) {
    final anchor = DateTime.utc(year, month, day);
    // anchor.weekday: 1=Mon .. 7=Sun
    // Distance to nearest Monday in [-3, +3]:
    // Mon(1)->0, Tue(2)->-1, Wed(3)->-2, Thu(4)->-3, Fri(5)->+3, Sat(6)->+2, Sun(7)->+1
    final delta = switch (anchor.weekday) {
      DateTime.monday => 0,
      DateTime.tuesday => -1,
      DateTime.wednesday => -2,
      DateTime.thursday => -3,
      DateTime.friday => 3,
      DateTime.saturday => 2,
      _ => 1,
    };
    return anchor.add(Duration(days: delta));
  }

  static SemesterStart? _parseSemesterStart(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    return SemesterStart(y, m, d);
  }

  static String _formatSemesterStart(SemesterStart start) =>
      '${start.year}-${start.month}-${start.day}';

  int get totalWeeks => (_prefs.getInt(_kTotalWeeks) ?? 18).clamp(1, 30);

  Future<void> setTotalWeeks(int weeks) async {
    await _prefs.setInt(_kTotalWeeks, weeks.clamp(1, 30));
  }

  StoredLoad<List<PeriodTime>> _loadPeriodTimes() => _loadJsonList(
    _kPeriodTimes,
    (m) => PeriodTime(
      (m['period'] as num?)?.toInt() ?? 1,
      m['start'] as String? ?? '08:00',
      m['end'] as String? ?? '08:45',
    ),
  );

  List<PeriodTime> loadPeriodTimes() {
    final parsed = _loadPeriodTimes().value;
    return parsed.isEmpty ? IcsExport.defaultPeriodTimes : parsed;
  }

  Future<void> savePeriodTimes(List<PeriodTime> times) async {
    await backupCorruptKeyValueEntry(this, _kPeriodTimes, _loadPeriodTimes());
    await _prefs.setString(
      _kPeriodTimes,
      jsonEncode(
        times
            .map(
              (t) => <String, Object>{
                'period': t.period,
                'start': t.start,
                'end': t.end,
              },
            )
            .toList(),
      ),
    );
  }

  List<CustomCourseItem> loadCustomCourses(String scopeKey) => _loadJsonList(
    '$_kCustomCourses.$scopeKey',
    CustomCourseItem.fromJson,
  ).value;

  Future<void> saveCustomCourses(
    String scopeKey,
    List<CustomCourseItem> items,
  ) async {
    final key = '$_kCustomCourses.$scopeKey';
    await backupCorruptKeyValueEntry(
      this,
      key,
      _loadJsonList(key, CustomCourseItem.fromJson),
    );
    await _prefs.setString(
      key,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  List<ScheduleDateOverride> loadScheduleOverrides(String scopeKey) {
    final list = _loadJsonList(
      '$_kScheduleOverrides.$scopeKey',
      ScheduleDateOverride.fromJson,
    ).value;
    final filtered = list.where((e) => e.date.isNotEmpty).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return List<ScheduleDateOverride>.unmodifiable(filtered);
  }

  Future<void> saveScheduleOverrides(
    String scopeKey,
    List<ScheduleDateOverride> items,
  ) async {
    final key = '$_kScheduleOverrides.$scopeKey';
    await backupCorruptKeyValueEntry(
      this,
      key,
      _loadJsonList(key, ScheduleDateOverride.fromJson),
    );
    await _prefs.setString(
      key,
      ScheduleDateOverride.encodeList(items),
    );
  }

  List<SandboxCandidate> loadSandboxCourses(String scopeKey) => _loadJsonList(
        '$_kSandboxCourses.$scopeKey',
        SandboxCandidate.fromJson,
      ).value;

  Future<void> saveSandboxCourses(
    String scopeKey,
    List<SandboxCandidate> items,
  ) async {
    final key = '$_kSandboxCourses.$scopeKey';
    await backupCorruptKeyValueEntry(
      this,
      key,
      _loadJsonList(key, SandboxCandidate.fromJson),
    );
    await _prefs.setString(
      key,
      SandboxCandidate.encodeList(items),
    );
  }

  List<String> loadFreeSlotPeerTokens(String scopeKey) {
    final raw = _prefs.getStringList('$_kFreeSlotPeers.$scopeKey');
    if (raw == null) return const <String>[];
    return List<String>.unmodifiable(
      raw.map((s) => s.trim()).where((s) => s.isNotEmpty),
    );
  }

  Future<void> saveFreeSlotPeerTokens(
    String scopeKey,
    List<String> tokens,
  ) async {
    final key = '$_kFreeSlotPeers.$scopeKey';
    if (tokens.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setStringList(key, tokens);
  }

  GpaScaleKind get gpaScale {
    final raw = (_prefs.getString(_kGpaScale) ?? '').trim();
    for (final k in GpaScaleKind.values) {
      if (k.name == raw) return k;
    }
    return GpaScaleKind.portalNative;
  }

  Future<void> setGpaScale(GpaScaleKind scale) async {
    await _prefs.setString(_kGpaScale, scale.name);
  }

  List<GrabTask> loadGrabQueue(String scopeKey) {
    final raw = _prefs.getString('$_kGrabQueuePrefix$scopeKey');
    if (raw == null || raw.isEmpty) return const <GrabTask>[];
    return GrabQueueJson.decode(raw);
  }

  Future<void> saveGrabQueue(String scopeKey, List<GrabTask> tasks) async {
    await _prefs.setString(
      '$_kGrabQueuePrefix$scopeKey',
      GrabQueueJson.encode(tasks),
    );
  }

  bool get remindersEnabled => _prefs.getBool(_kRemindersEnabled) ?? false;

  Future<void> setRemindersEnabled(bool enabled) async {
    await _prefs.setBool(_kRemindersEnabled, enabled);
  }

  int get reminderLeadMinutes =>
      (_prefs.getInt(_kReminderLeadMinutes) ?? 15).clamp(5, 60);

  Future<void> setReminderLeadMinutes(int minutes) async {
    await _prefs.setInt(_kReminderLeadMinutes, minutes.clamp(5, 60));
  }

  ThemeMode get themeMode => switch (_prefs.getString(_kThemeMode)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> setThemeMode(ThemeMode mode) async {
    await _prefs.setString(_kThemeMode, mode.name);
  }

  String get motionPreferenceKey =>
      _prefs.getString(_kMotionPreference) ?? 'standard';

  Future<void> setMotionPreferenceKey(String value) async {
    await _prefs.setString(_kMotionPreference, value);
  }

  String get appleGlassPreferenceKey =>
      _prefs.getString(_kAppleGlassPreference) ?? 'auto';

  Future<void> setAppleGlassPreferenceKey(String value) async {
    await _prefs.setString(_kAppleGlassPreference, value);
  }

  static const String defaultRelayUrl = 'http://127.0.0.1:8787';

  /// 根据运行环境推导默认中继基址：
  /// - 部署在非环回 HTTP(S) Web 源（如 `https://course.example.com`）时，自动使用同源 `origin`；
  /// - 本地环回（`localhost` / `127.0.0.1` / `::1`）或原生 IO 环境（`file://` 等）保持 `http://127.0.0.1:8787`。
  static String resolveDefaultRelayUrl({Uri? baseUri}) {
    final uri = baseUri ?? Uri.base;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      return defaultRelayUrl;
    }
    final host = uri.host.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == '127.0.0.1' ||
        host == '::1') {
      return defaultRelayUrl;
    }
    return uri.origin;
  }

  String get relayBaseUrl {
    final stored = _prefs.getString(_kRelayBaseUrl)?.trim();
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    return resolveDefaultRelayUrl();
  }

  Future<void> setRelayBaseUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      await _prefs.remove(_kRelayBaseUrl);
    } else {
      await _prefs.setString(_kRelayBaseUrl, trimmed);
    }
  }

  /// 最近一次使用的有状态 Cloudflare Worker 基址（仅存公开 URL，绝不存 API Key）。
  String get workerBaseUrl => _prefs.getString(_kWorkerBaseUrl)?.trim() ?? '';

  Future<void> setWorkerBaseUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      await _prefs.remove(_kWorkerBaseUrl);
    } else {
      await _prefs.setString(_kWorkerBaseUrl, trimmed);
    }
  }

  StoredLoad<List<SavedWorkerGateway>> _loadWorkerGateways() => _loadJsonList(
    _kWorkerGateways,
    SavedWorkerGateway.fromJson,
  );

  /// 加载已保存的多节点有状态 Worker 网关列表（仅含公开元数据与脱敏尾号，绝不含明文 API Key）。
  /// 若新版列表为空但旧版 [_kWorkerBaseUrl] 存在合法地址，则自动迁移为一条记录。
  List<SavedWorkerGateway> loadWorkerGateways() {
    final parsed = _loadWorkerGateways()
        .value
        .where((g) => g.workerUrl.isNotEmpty)
        .toList(growable: false);
    if (parsed.isNotEmpty) {
      return parsed;
    }

    final legacy = workerBaseUrl;
    if (legacy.isNotEmpty) {
      try {
        final normalized = WorkerSessionHttpEngine.normalizeWorkerBaseUrl(legacy);
        if (normalized.isNotEmpty) {
          return <SavedWorkerGateway>[
            SavedWorkerGateway(
              id: SavedWorkerGateway.deriveId(normalized),
              workerUrl: normalized,
            ),
          ];
        }
      } catch (_) {
        // Ignore invalid legacy URL.
      }
    }
    return const <SavedWorkerGateway>[];
  }

  Future<void> saveWorkerGateways(List<SavedWorkerGateway> gateways) async {
    await backupCorruptKeyValueEntry(
      this,
      _kWorkerGateways,
      _loadWorkerGateways(),
    );
    await _prefs.setString(
      _kWorkerGateways,
      jsonEncode(gateways.map((g) => g.toJson()).toList()),
    );
    if (gateways.isNotEmpty) {
      await setWorkerBaseUrl(gateways.first.workerUrl);
    }
  }

  /// Web 端显式可选的「在此浏览器记住可吊销的 Worker API Key」开关（默认 `false`）。
  /// 注意：教务原始密码与会话 Cookie 在 Web 端始终仅驻内存，绝不随此开关落盘。
  bool get webRememberWorkerApiKey =>
      _prefs.getBool(_kWebRememberWorkerKey) ?? false;

  Future<void> setWebRememberWorkerApiKey(bool enabled) async {
    await _prefs.setBool(_kWebRememberWorkerKey, enabled);
    if (!enabled) {
      await purgeAllWebOptInWorkerApiKeys();
    }
  }

  String? getWebOptInWorkerApiKey(String gatewayId) {
    if (!webRememberWorkerApiKey || gatewayId.trim().isEmpty) return null;
    final val = _prefs.getString('$_kWebOptInWorkerKeyPrefix${gatewayId.trim()}');
    if (val == null || val.trim().isEmpty) return null;
    return val.trim();
  }

  Future<void> putWebOptInWorkerApiKey(String gatewayId, String apiKey) async {
    if (!webRememberWorkerApiKey ||
        gatewayId.trim().isEmpty ||
        apiKey.trim().isEmpty) {
      return;
    }
    await _prefs.setString(
      '$_kWebOptInWorkerKeyPrefix${gatewayId.trim()}',
      apiKey.trim(),
    );
  }

  Future<void> deleteWebOptInWorkerApiKey(String gatewayId) async {
    if (gatewayId.trim().isEmpty) return;
    await _prefs.remove('$_kWebOptInWorkerKeyPrefix${gatewayId.trim()}');
  }

  Future<void> purgeAllWebOptInWorkerApiKeys() async {
    final keysToRemove = _prefs
        .getKeys()
        .where((k) => k.startsWith(_kWebOptInWorkerKeyPrefix))
        .toList(growable: false);
    for (final k in keysToRemove) {
      await _prefs.remove(k);
    }
  }

  bool get closeToTray => _prefs.getBool(_kCloseToTray) ?? true;

  Future<void> setCloseToTray(bool value) async {
    await _prefs.setBool(_kCloseToTray, value);
  }

  bool get launchAtStartupEnabled =>
      _prefs.getBool(_kLaunchAtStartup) ?? false;

  Future<void> setLaunchAtStartupEnabled(bool value) async {
    await _prefs.setBool(_kLaunchAtStartup, value);
  }

  /// macOS 顶部菜单栏图标旁是否显示当前/下节课文字（默认 `true`）。
  bool get showMenuBarLiveTitle =>
      _prefs.getBool(_kShowMenuBarLiveTitle) ?? true;

  Future<void> setShowMenuBarLiveTitle(bool value) async {
    await _prefs.setBool(_kShowMenuBarLiveTitle, value);
  }

  /// iOS 打开 App 时是否自动上岛显示今日课表灵动岛（默认 `false`）。
  bool get autoStartCourseLiveActivity =>
      _prefs.getBool(_kAutoStartCourseLiveActivity) ?? false;

  Future<void> setAutoStartCourseLiveActivity(bool value) async {
    await _prefs.setBool(_kAutoStartCourseLiveActivity, value);
  }

  /// iOS 抢课期间是否在灵动岛实时显示轮询进度（默认 `true`）。
  bool get grabLiveActivityEnabled =>
      _prefs.getBool(_kGrabLiveActivityEnabled) ?? true;

  Future<void> setGrabLiveActivityEnabled(bool value) async {
    await _prefs.setBool(_kGrabLiveActivityEnabled, value);
  }

  // ── AI 助手非敏感偏好、配置档元数据与会话历史 ──

  StoredLoad<List<AiEndpointProfile>> _loadAiProfiles() => _loadJsonList(
        _kAiProfiles,
        AiEndpointProfile.fromJson,
      );

  /// 加载已保存的 AI 端点配置档（仅含公开 URL/模型与脱敏尾号，绝不含明文 API Key）。
  List<AiEndpointProfile> loadAiProfiles() => _loadAiProfiles()
      .value
      .where((p) => p.id.isNotEmpty && p.baseUrl.isNotEmpty)
      .toList(growable: false);

  Future<void> saveAiProfiles(List<AiEndpointProfile> profiles) async {
    await backupCorruptKeyValueEntry(this, _kAiProfiles, _loadAiProfiles());
    await _prefs.setString(
      _kAiProfiles,
      jsonEncode(profiles.map((p) => p.toJson()).toList(growable: false)),
    );
  }

  String get aiActiveProfileId =>
      _prefs.getString(_kAiActiveProfileId)?.trim() ?? '';

  Future<void> setAiActiveProfileId(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) {
      await _prefs.remove(_kAiActiveProfileId);
    } else {
      await _prefs.setString(_kAiActiveProfileId, trimmed);
    }
  }

  /// 是否允许向 AI 附带学生真实姓名、学号与班级（默认 `false`，隐私最小化）。
  bool get aiSendStudentIdentity => _prefs.getBool(_kAiSendIdentity) ?? false;

  Future<void> setAiSendStudentIdentity(bool enabled) async {
    await _prefs.setBool(_kAiSendIdentity, enabled);
  }

  /// AI 推理思考等级偏好（默认 `auto` 跟随模型）。
  AiThinkingLevel get aiThinkingLevel =>
      AiThinkingLevel.fromName(_prefs.getString(_kAiThinkingLevel));

  Future<void> setAiThinkingLevel(AiThinkingLevel level) async {
    await _prefs.setString(_kAiThinkingLevel, level.name);
  }

  /// 是否在 AI 对话中展示可选的 Token 消耗统计（默认 `false`）。
  bool get aiShowTokenUsage => _prefs.getBool(_kAiShowTokenUsage) ?? false;

  Future<void> setAiShowTokenUsage(bool enabled) async {
    await _prefs.setBool(_kAiShowTokenUsage, enabled);
  }

  List<AiConversation> loadAiConversations(String scopeKey) => _loadJsonList(
        '$_kAiConversationsPrefix$scopeKey',
        AiConversation.fromJson,
      ).value;

  static const int _maxPersistedImageBase64Chars = 1500000;

  Future<void> saveAiConversations(
    String scopeKey,
    List<AiConversation> conversations,
  ) async {
    final key = '$_kAiConversationsPrefix$scopeKey';
    await backupCorruptKeyValueEntry(
      this,
      key,
      _loadJsonList(key, AiConversation.fromJson),
    );
    // 最多保留最近 20 个会话、每个会话最多 80 条消息；对最新图片保留完整 Base64，超出本地存储配额上限的旧历史图片自动裁剪字节但保留元信息。
    var remainingImageChars = _maxPersistedImageBase64Chars;
    final bounded = conversations.take(20).map((conv) {
      final msgs = conv.messages.length > 80
          ? conv.messages.sublist(conv.messages.length - 80)
          : conv.messages;
      final prunedReversed = <AiMessage>[];
      for (var i = msgs.length - 1; i >= 0; i--) {
        final msg = msgs[i];
        if (msg.attachments.isEmpty) {
          prunedReversed.add(msg);
          continue;
        }
        final nextAtts = <AiImageAttachment>[];
        for (final att in msg.attachments) {
          if (att.hasImageData &&
              att.base64Data.length <= remainingImageChars) {
            remainingImageChars -= att.base64Data.length;
            nextAtts.add(att);
          } else {
            nextAtts.add(att.copyWithoutData());
          }
        }
        prunedReversed.add(msg.copyWith(attachments: nextAtts));
      }
      return conv.copyWith(messages: prunedReversed.reversed.toList(growable: false));
    }).toList(growable: false);
    await _prefs.setString(
      key,
      jsonEncode(bounded.map((c) => c.toJson()).toList(growable: false)),
    );
  }

  Future<int> clearAllAiConversations() =>
      removeKeysWithPrefix(_kAiConversationsPrefix);

  /// Web 端显式可选的「在此浏览器记住可吊销的 AI API Key」开关（默认 `false`）。
  /// 关闭时立即擦除所有浏览器侧持久化 AI API Key。
  bool get webRememberAiApiKey => _prefs.getBool(_kWebRememberAiKey) ?? false;

  Future<void> setWebRememberAiApiKey(bool enabled) async {
    await _prefs.setBool(_kWebRememberAiKey, enabled);
    if (!enabled) {
      await purgeAllWebOptInAiApiKeys();
    }
  }

  String? getWebOptInAiApiKey(String profileId) {
    if (!webRememberAiApiKey || profileId.trim().isEmpty) return null;
    final val = _prefs.getString('$_kWebOptInAiKeyPrefix${profileId.trim()}');
    if (val == null || val.trim().isEmpty) return null;
    return val.trim();
  }

  Future<void> putWebOptInAiApiKey(String profileId, String apiKey) async {
    if (!webRememberAiApiKey ||
        profileId.trim().isEmpty ||
        apiKey.trim().isEmpty) {
      return;
    }
    await _prefs.setString(
      '$_kWebOptInAiKeyPrefix${profileId.trim()}',
      apiKey.trim(),
    );
  }

  Future<void> deleteWebOptInAiApiKey(String profileId) async {
    if (profileId.trim().isEmpty) return;
    await _prefs.remove('$_kWebOptInAiKeyPrefix${profileId.trim()}');
  }

  Future<void> purgeAllWebOptInAiApiKeys() =>
      removeKeysWithPrefix(_kWebOptInAiKeyPrefix);
}
