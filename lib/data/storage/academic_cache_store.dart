import 'dart:convert';

import '../../core/courselens_core.dart';
import 'preferences_store.dart';

/// 本地业务数据缓存分类及其默认有效期（TTL）。
///
/// 仅用于存储非敏感教务展示数据（严禁写入密码、原始 Cookie、Worker API Key 或演示模式数据）。
enum AcademicCacheKind {
  /// 校历、学期列表、当前周次与开学首日。
  catalog(Duration(hours: 6)),

  /// 学期课表（含实践课与学籍摘要）。
  schedule(Duration(hours: 12)),

  /// 历年与当前学期成绩单（含已拉取分项明细）。
  grades(Duration(minutes: 30)),

  /// 考试安排、考场与座位信息。
  exams(Duration(hours: 2)),

  /// 学业修读情况总览与培养方案学分树。
  academicProgress(Duration(hours: 24)),

  /// 培养方案末级类别下的课程列表。
  planCourses(Duration(hours: 24)),

  /// 全天候已选/配课名单（`N255010`）。
  enrolledCourses(Duration(hours: 2)),

  /// 空教室校区与场地类别筛选元数据（`N2155`）。
  classroomFilters(Duration(days: 7));

  const AcademicCacheKind(this.defaultTtl);

  final Duration defaultTtl;
}

/// 一条已反序列化的本地缓存快照及其新鲜度判定。
class CachedValue<T> {
  const CachedValue({
    required this.value,
    required this.cachedAtMs,
    required this.ttlMs,
    required this.isFresh,
  });

  final T value;
  final int cachedAtMs;
  final int ttlMs;
  final bool isFresh;

  bool get isStale => !isFresh;

  DateTime get cachedAt => DateTime.fromMillisecondsSinceEpoch(cachedAtMs);
}

/// 本地业务缓存统计信息（供设置页展示，不含任何业务正文）。
class AcademicCacheStats {
  const AcademicCacheStats({
    required this.entryCount,
    required this.estimatedBytes,
  });

  final int entryCount;
  final int estimatedBytes;

  String get formattedSize {
    if (estimatedBytes <= 0) return '0 B';
    if (estimatedBytes < 1024) return '$estimatedBytes B';
    final kb = estimatedBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }
}

/// 跨五端（含 Web）的客户端分级本地缓存存储。
///
/// 键格式：`cl.cache.v1.<scopeKey>.<kind>[.<encodedSubKey>]`，严格按账号隔离；
/// 演示模式（`demo`）禁止读写，避免污染真实账号缓存。
class AcademicCacheStore {
  AcademicCacheStore(
    this._prefs, {
    DateTime Function()? nowProvider,
    Map<AcademicCacheKind, Duration> ttlOverrides =
        const <AcademicCacheKind, Duration>{},
  })  : _nowProvider = nowProvider ?? DateTime.now,
        _ttlOverrides = Map<AcademicCacheKind, Duration>.unmodifiable(
          ttlOverrides,
        );

  static const int schemaVersion = 1;
  static const String keyPrefix = 'cl.cache.v1.';

  final PreferencesStore _prefs;
  final DateTime Function() _nowProvider;
  final Map<AcademicCacheKind, Duration> _ttlOverrides;

  int get _nowMs => _nowProvider().millisecondsSinceEpoch;

  Duration ttlFor(AcademicCacheKind kind) =>
      _ttlOverrides[kind] ?? kind.defaultTtl;

  static bool _isValidScope(String scopeKey) {
    final trimmed = scopeKey.trim();
    return trimmed.isNotEmpty && trimmed != 'demo';
  }

  static String _scopePrefix(String scopeKey) =>
      '$keyPrefix${Uri.encodeComponent(scopeKey.trim())}.';

  static String _storageKey(
    String scopeKey,
    AcademicCacheKind kind, {
    String? subKey,
  }) {
    final base = '${_scopePrefix(scopeKey)}${kind.name}';
    final sub = subKey?.trim() ?? '';
    if (sub.isEmpty) return base;
    return '$base.${Uri.encodeComponent(sub)}';
  }

  CachedValue<T>? _read<T>(
    String scopeKey,
    AcademicCacheKind kind,
    T Function(Object? rawData) decode, {
    String? subKey,
  }) {
    if (!_isValidScope(scopeKey)) return null;
    final raw = _prefs.getString(_storageKey(scopeKey, kind, subKey: subKey));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if ((decoded['v'] as num?)?.toInt() != schemaVersion) return null;
      final cachedAtMs = (decoded['cachedAtMs'] as num?)?.toInt();
      if (cachedAtMs == null || cachedAtMs <= 0) return null;
      final storedTtlMs = (decoded['ttlMs'] as num?)?.toInt();
      final effectiveTtlMs = storedTtlMs != null && storedTtlMs > 0
          ? storedTtlMs
          : ttlFor(kind).inMilliseconds;
      final value = decode(decoded['data']);
      final ageMs = _nowMs - cachedAtMs;
      // 系统时钟回拨（ageMs < 0）时保守判定为已过期以触发刷新，但仍返回快照供 SWR 立即展示。
      final isFresh = ageMs >= 0 && ageMs < effectiveTtlMs;
      return CachedValue<T>(
        value: value,
        cachedAtMs: cachedAtMs,
        ttlMs: effectiveTtlMs,
        isFresh: isFresh,
      );
    } catch (_) {
      return null;
    }
  }

  Future<int?> _write(
    String scopeKey,
    AcademicCacheKind kind,
    Object? encodedData, {
    String? subKey,
    Duration? ttlOverride,
  }) async {
    if (!_isValidScope(scopeKey)) return null;
    final nowMs = _nowMs;
    final ttlMs = (ttlOverride ?? ttlFor(kind)).inMilliseconds;
    final envelope = <String, Object?>{
      'v': schemaVersion,
      'cachedAtMs': nowMs,
      'ttlMs': ttlMs,
      'data': encodedData,
    };
    await _prefs.putString(
      _storageKey(scopeKey, kind, subKey: subKey),
      jsonEncode(envelope),
    );
    return nowMs;
  }

  // ===================== 校历与学期目录 =====================

  CachedValue<StudyCatalog>? readCatalog(String scopeKey) => _read(
        scopeKey,
        AcademicCacheKind.catalog,
        (data) {
          if (data is! Map) {
            throw const FormatException('catalog cache is not an object');
          }
          return StudyCatalog.fromJson(Map<String, dynamic>.from(data));
        },
      );

  Future<int?> writeCatalog(String scopeKey, StudyCatalog catalog) =>
      _write(scopeKey, AcademicCacheKind.catalog, catalog.toJson());

  // ===================== 课表 =====================

  CachedValue<Schedule>? readSchedule(String scopeKey, String termId) {
    final normalized = termId.trim().isEmpty ? '_default' : termId.trim();
    return _read(
      scopeKey,
      AcademicCacheKind.schedule,
      (data) {
        if (data is! Map) {
          throw const FormatException('schedule cache is not an object');
        }
        return Schedule.fromJson(Map<String, dynamic>.from(data));
      },
      subKey: normalized,
    );
  }

  Future<int?> writeSchedule(
    String scopeKey,
    String termId,
    Schedule schedule,
  ) {
    final normalized = termId.trim().isEmpty ? '_default' : termId.trim();
    return _write(
      scopeKey,
      AcademicCacheKind.schedule,
      schedule.toJson(),
      subKey: normalized,
    );
  }

  // ===================== 成绩单 =====================

  CachedValue<GradeReport>? readGrades(String scopeKey) => _read(
        scopeKey,
        AcademicCacheKind.grades,
        (data) {
          if (data is! Map) {
            throw const FormatException('grades cache is not an object');
          }
          return GradeReport.fromJson(Map<String, dynamic>.from(data));
        },
      );

  Future<int?> writeGrades(String scopeKey, GradeReport report) =>
      _write(scopeKey, AcademicCacheKind.grades, report.toJson());

  // ===================== 考试安排 =====================

  CachedValue<List<ExamEntry>>? readExams(String scopeKey) => _read(
        scopeKey,
        AcademicCacheKind.exams,
        (data) {
          if (data is! List) {
            throw const FormatException('exams cache is not a list');
          }
          return List<ExamEntry>.unmodifiable(
            data
                .whereType<Map<dynamic, dynamic>>()
                .map((m) => ExamEntry.fromJson(Map<String, dynamic>.from(m))),
          );
        },
      );

  Future<int?> writeExams(String scopeKey, List<ExamEntry> exams) => _write(
        scopeKey,
        AcademicCacheKind.exams,
        exams.map((e) => e.toJson()).toList(growable: false),
      );

  // ===================== 学业修读进度与培养方案 =====================

  CachedValue<AcademicProgressReport>? readAcademicProgress(String scopeKey) =>
      _read(
        scopeKey,
        AcademicCacheKind.academicProgress,
        (data) {
          if (data is! Map) {
            throw const FormatException('progress cache is not an object');
          }
          return AcademicProgressReport.fromJson(
            Map<String, dynamic>.from(data),
          );
        },
      );

  Future<int?> writeAcademicProgress(
    String scopeKey,
    AcademicProgressReport report,
  ) =>
      _write(scopeKey, AcademicCacheKind.academicProgress, report.toJson());

  CachedValue<List<PlanCourseEntry>>? readPlanCourses(
    String scopeKey,
    String categoryId,
  ) {
    final cleanId = categoryId.trim();
    if (cleanId.isEmpty) return null;
    return _read(
      scopeKey,
      AcademicCacheKind.planCourses,
      (data) {
        if (data is! List) {
          throw const FormatException('planCourses cache is not a list');
        }
        return List<PlanCourseEntry>.unmodifiable(
          data
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (m) => PlanCourseEntry.fromJson(Map<String, dynamic>.from(m)),
              ),
        );
      },
      subKey: cleanId,
    );
  }

  Future<int?> writePlanCourses(
    String scopeKey,
    String categoryId,
    List<PlanCourseEntry> courses,
  ) {
    final cleanId = categoryId.trim();
    if (cleanId.isEmpty) return Future<int?>.value(null);
    return _write(
      scopeKey,
      AcademicCacheKind.planCourses,
      courses.map((c) => c.toJson()).toList(growable: false),
      subKey: cleanId,
    );
  }

  // ===================== 全天候已选课程名单 =====================

  CachedValue<List<EnrolledCourseEntry>>? readEnrolledCourses(
    String scopeKey,
    String termId,
  ) {
    final normalized = termId.trim().isEmpty ? '_default' : termId.trim();
    return _read(
      scopeKey,
      AcademicCacheKind.enrolledCourses,
      (data) {
        if (data is! List) {
          throw const FormatException('enrolledCourses cache is not a list');
        }
        return List<EnrolledCourseEntry>.unmodifiable(
          data
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (m) =>
                    EnrolledCourseEntry.fromJson(Map<String, dynamic>.from(m)),
              ),
        );
      },
      subKey: normalized,
    );
  }

  Future<int?> writeEnrolledCourses(
    String scopeKey,
    String termId,
    List<EnrolledCourseEntry> items,
  ) {
    final normalized = termId.trim().isEmpty ? '_default' : termId.trim();
    return _write(
      scopeKey,
      AcademicCacheKind.enrolledCourses,
      items.map((e) => e.toJson()).toList(growable: false),
      subKey: normalized,
    );
  }

  // ===================== 空教室校区与场地筛选元数据 =====================

  CachedValue<EmptyClassroomFilterOptions>? readClassroomFilters(
    String scopeKey,
  ) =>
      _read(
        scopeKey,
        AcademicCacheKind.classroomFilters,
        (data) {
          if (data is! Map) {
            throw const FormatException(
              'classroomFilters cache is not an object',
            );
          }
          return EmptyClassroomFilterOptions.fromJson(
            Map<String, dynamic>.from(data),
          );
        },
      );

  Future<int?> writeClassroomFilters(
    String scopeKey,
    EmptyClassroomFilterOptions options,
  ) =>
      _write(scopeKey, AcademicCacheKind.classroomFilters, options.toJson());

  // ===================== 失效、清理与统计 =====================

  Future<void> invalidate(
    String scopeKey,
    AcademicCacheKind kind, {
    String? subKey,
  }) async {
    if (!_isValidScope(scopeKey)) return;
    if (subKey != null) {
      final normalized = subKey.trim().isEmpty ? '_default' : subKey.trim();
      await _prefs.remove(
        _storageKey(scopeKey, kind, subKey: normalized),
      );
      return;
    }
    final exactKey = _storageKey(scopeKey, kind);
    await _prefs.remove(exactKey);
    await _prefs.removeKeysWithPrefix('$exactKey.');
  }

  Future<int> clearAccount(String scopeKey) async {
    if (!_isValidScope(scopeKey)) return 0;
    return _prefs.removeKeysWithPrefix(_scopePrefix(scopeKey));
  }

  Future<int> clearAll() => _prefs.removeKeysWithPrefix(keyPrefix);

  AcademicCacheStats inspectStats({String? scopeKey}) {
    final prefix = scopeKey != null && _isValidScope(scopeKey)
        ? _scopePrefix(scopeKey)
        : keyPrefix;
    var count = 0;
    var bytes = 0;
    for (final key in _prefs.keysWithPrefix(prefix)) {
      final val = _prefs.getString(key);
      if (val != null) {
        count += 1;
        bytes += utf8.encode(val).length;
      }
    }
    return AcademicCacheStats(entryCount: count, estimatedBytes: bytes);
  }
}
