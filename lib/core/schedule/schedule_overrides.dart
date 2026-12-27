import 'dart:convert';

import '../model/term.dart';
import '../parse/civil_date.dart';

/// 单个公历日的调休覆盖类型。
enum ScheduleDateOverrideKind {
  /// 放假停课：目标公历日全天常规课程停上（不影响考试日程）。
  holiday,

  /// 调休补课：目标公历日全天改按另一来源教学日的课表上课（原当日课程不再生效）。
  makeup;

  static ScheduleDateOverrideKind fromName(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    if (clean == 'makeup') return ScheduleDateOverrideKind.makeup;
    return ScheduleDateOverrideKind.holiday;
  }
}

/// 单条节假日停课或调休补课日期映射规则（纯 Dart，可序列化至本地与云端 WebCAL）。
class ScheduleDateOverride {
  const ScheduleDateOverride({
    required this.id,
    required this.date,
    required this.kind,
    this.label = '',
    this.sourceDate = '',
    this.sourceWeek,
    this.sourceWeekday,
    this.enabled = true,
  });

  /// 规则唯一标识。
  final String id;

  /// 生效的目标公历日期（`YYYY-MM-DD`）。
  final String date;

  /// `holiday`（停课）或 `makeup`（调休补课）。
  final ScheduleDateOverrideKind kind;

  /// 展示标签（如 `国庆节放假`、`国庆调休（补周三课）`）。
  final String label;

  /// 调休补课的来源公历日期（`YYYY-MM-DD`，可选；若填写则据此结合开学首周自动推算周次与星期）。
  final String sourceDate;

  /// 调休补课显式指定的来源教学周（`1..30`，可选；优先于 [sourceDate] 推算值）。
  final int? sourceWeek;

  /// 调休补课显式指定的来源星期（`1=周一 .. 7=周日`，可选；优先于 [sourceDate] 推算值）。
  final int? sourceWeekday;

  /// 是否启用本条规则。
  final bool enabled;

  ScheduleDateOverride copyWith({
    String? id,
    String? date,
    ScheduleDateOverrideKind? kind,
    String? label,
    String? sourceDate,
    int? sourceWeek,
    int? sourceWeekday,
    bool? enabled,
  }) =>
      ScheduleDateOverride(
        id: id ?? this.id,
        date: date ?? this.date,
        kind: kind ?? this.kind,
        label: label ?? this.label,
        sourceDate: sourceDate ?? this.sourceDate,
        sourceWeek: sourceWeek ?? this.sourceWeek,
        sourceWeekday: sourceWeekday ?? this.sourceWeekday,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'date': date,
        'kind': kind.name,
        if (label.isNotEmpty) 'label': label,
        if (sourceDate.isNotEmpty) 'sourceDate': sourceDate,
        if (sourceWeek != null) 'sourceWeek': sourceWeek,
        if (sourceWeekday != null) 'sourceWeekday': sourceWeekday,
        'enabled': enabled,
      };

  factory ScheduleDateOverride.fromJson(Map<String, dynamic> json) {
    final normalizedTarget =
        ScheduleOverrideResolver.normalizeIsoDate(json['date'] as String? ?? '');
    final normalizedSource = ScheduleOverrideResolver.normalizeIsoDate(
      json['sourceDate'] as String? ?? '',
    );
    final rawWeek = (json['sourceWeek'] as num?)?.toInt();
    final rawDay = (json['sourceWeekday'] as num?)?.toInt();
    return ScheduleDateOverride(
      id: (json['id'] as String? ?? '').trim().isEmpty
          ? 'ovr_${normalizedTarget}_${json['kind'] ?? 'holiday'}'
          : (json['id'] as String).trim(),
      date: normalizedTarget,
      kind: ScheduleDateOverrideKind.fromName(json['kind'] as String?),
      label: (json['label'] as String? ?? '').trim(),
      sourceDate: normalizedSource,
      sourceWeek:
          rawWeek != null && rawWeek >= 1 && rawWeek <= 30 ? rawWeek : null,
      sourceWeekday:
          rawDay != null && rawDay >= 1 && rawDay <= 7 ? rawDay : null,
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  static List<ScheduleDateOverride> decodeList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const <ScheduleDateOverride>[];
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const <ScheduleDateOverride>[];
      final result = <ScheduleDateOverride>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = ScheduleDateOverride.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed.date.isNotEmpty) {
            result.add(parsed);
          }
        }
      }
      result.sort((a, b) => a.date.compareTo(b.date));
      return result;
    } on FormatException {
      return const <ScheduleDateOverride>[];
    }
  }

  static String encodeList(Iterable<ScheduleDateOverride> items) => jsonEncode(
        items.map((e) => e.toJson()).toList(growable: false),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduleDateOverride &&
          id == other.id &&
          date == other.date &&
          kind == other.kind &&
          label == other.label &&
          sourceDate == other.sourceDate &&
          sourceWeek == other.sourceWeek &&
          sourceWeekday == other.sourceWeekday &&
          enabled == other.enabled;

  @override
  int get hashCode => Object.hash(
        id,
        date,
        kind,
        label,
        sourceDate,
        sourceWeek,
        sourceWeekday,
        enabled,
      );
}

/// 某一公历日经调休覆盖解析后的实际教学日语义。
class ResolvedTeachingDay {
  const ResolvedTeachingDay({
    required this.dateIso,
    required this.daySerial,
    required this.naturalWeekday,
    required this.nominalTeachingWeek,
    required this.nominalInTerm,
    required this.effectiveTeachingWeek,
    required this.effectiveWeekday,
    required this.isHolidayCancelled,
    required this.isMakeup,
    this.overrideLabel = '',
  });

  /// 公历 `YYYY-MM-DD`。
  final String dateIso;

  /// 公历连续日序号（1970-01-01 为 0）。
  final int daySerial;

  /// 自然星期（`1=周一 .. 7=周日`）。
  final int naturalWeekday;

  /// 未叠加调休时的原始教学周（非学期内为 `null`）。
  final int? nominalTeachingWeek;

  /// 自然日是否落在学期周次范围内。
  final bool nominalInTerm;

  /// 叠加停课/补课后实际应展示哪一教学周的课程（停课或无课日为 `null`）。
  final int? effectiveTeachingWeek;

  /// 叠加停课/补课后实际应展示星期几的课程（停课或无课日为 `null`）。
  final int? effectiveWeekday;

  /// 是否因节假日停课而清空当日排课。
  final bool isHolidayCancelled;

  /// 是否为调休补课日。
  final bool isMakeup;

  /// 命中的规则说明文案。
  final String overrideLabel;

  /// 当日是否有常规/补课教学安排需要匹配课表。
  bool get hasActiveClasses =>
      !isHolidayCancelled &&
      effectiveTeachingWeek != null &&
      effectiveWeekday != null;
}

/// 节假日停课与调休补课解析引擎。
class ScheduleOverrideResolver {
  ScheduleOverrideResolver({
    required this.semesterStart,
    required int totalWeeks,
    Iterable<ScheduleDateOverride> overrides = const <ScheduleDateOverride>[],
  })  : totalWeeks = totalWeeks < 1 ? 1 : totalWeeks,
        _startSerial = CivilDate.daysFromCivil(
          semesterStart.year,
          semesterStart.month,
          semesterStart.day,
        ),
        _activeBySerial = _indexActiveOverrides(overrides);

  final SemesterStart semesterStart;
  final int totalWeeks;
  final int _startSerial;
  final Map<int, ScheduleDateOverride> _activeBySerial;

  bool get hasActiveOverrides => _activeBySerial.isNotEmpty;

  static final RegExp _isoPattern = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

  static (int, int, int)? parseIsoDate(String raw) {
    final m = _isoPattern.firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null) return null;
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final serial = CivilDate.daysFromCivil(y, mo, d);
    final roundTrip = CivilDate.civilFromDays(serial);
    if (roundTrip.$1 != y || roundTrip.$2 != mo || roundTrip.$3 != d) {
      return null;
    }
    return (y, mo, d);
  }

  static String normalizeIsoDate(String raw) {
    final parsed = parseIsoDate(raw);
    if (parsed == null) return '';
    return formatIsoDate(parsed.$1, parsed.$2, parsed.$3);
  }

  static String formatIsoDate(int year, int month, int day) =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  static int isoWeekdayFromSerial(int daySerial) =>
      ((daySerial + 3) % 7 + 7) % 7 + 1;

  static Map<int, ScheduleDateOverride> _indexActiveOverrides(
    Iterable<ScheduleDateOverride> overrides,
  ) {
    final map = <int, ScheduleDateOverride>{};
    for (final item in overrides) {
      if (!item.enabled) continue;
      final parsed = parseIsoDate(item.date);
      if (parsed == null) continue;
      final serial = CivilDate.daysFromCivil(parsed.$1, parsed.$2, parsed.$3);
      map[serial] = item;
    }
    return map;
  }

  /// 解析指定公历连续日序号的实际排课映射。
  ResolvedTeachingDay resolveSerial(int daySerial) {
    final (y, m, d) = CivilDate.civilFromDays(daySerial);
    final dateIso = formatIsoDate(y, m, d);
    final naturalWeekday = isoWeekdayFromSerial(daySerial);
    final diffDays = daySerial - _startSerial;
    final nominalInTerm = diffDays >= 0 && diffDays < totalWeeks * 7;
    final nominalWeek = nominalInTerm ? (diffDays ~/ 7 + 1) : null;
    final nominalTermDay = nominalInTerm ? ((diffDays % 7) + 1) : null;

    final rule = _activeBySerial[daySerial];
    if (rule == null) {
      return ResolvedTeachingDay(
        dateIso: dateIso,
        daySerial: daySerial,
        naturalWeekday: naturalWeekday,
        nominalTeachingWeek: nominalWeek,
        nominalInTerm: nominalInTerm,
        effectiveTeachingWeek: nominalWeek,
        effectiveWeekday: nominalTermDay,
        isHolidayCancelled: false,
        isMakeup: false,
      );
    }

    if (rule.kind == ScheduleDateOverrideKind.holiday) {
      return ResolvedTeachingDay(
        dateIso: dateIso,
        daySerial: daySerial,
        naturalWeekday: naturalWeekday,
        nominalTeachingWeek: nominalWeek,
        nominalInTerm: nominalInTerm,
        effectiveTeachingWeek: null,
        effectiveWeekday: null,
        isHolidayCancelled: true,
        isMakeup: false,
        overrideLabel: rule.label.isNotEmpty ? rule.label : '节假日停课',
      );
    }

    // 调休补课：优先使用显式指定的 sourceWeek / sourceWeekday，否则根据 sourceDate 推算。
    int? srcWeek = rule.sourceWeek;
    int? srcDay = rule.sourceWeekday;
    if ((srcWeek == null || srcDay == null) && rule.sourceDate.isNotEmpty) {
      final parsedSrc = parseIsoDate(rule.sourceDate);
      if (parsedSrc != null) {
        final srcSerial = CivilDate.daysFromCivil(
          parsedSrc.$1,
          parsedSrc.$2,
          parsedSrc.$3,
        );
        final srcDiff = srcSerial - _startSerial;
        if (srcDiff >= 0 && srcDiff < totalWeeks * 7) {
          srcWeek ??= srcDiff ~/ 7 + 1;
          srcDay ??= (srcDiff % 7) + 1;
        }
      }
    }

    final validMakeup = srcWeek != null &&
        srcWeek >= 1 &&
        srcWeek <= totalWeeks &&
        srcDay != null &&
        srcDay >= 1 &&
        srcDay <= 7;

    const weekdayNames = <String>[
      '周一',
      '周二',
      '周三',
      '周四',
      '周五',
      '周六',
      '周日',
    ];
    final fallbackLabel = validMakeup
        ? '调休补第$srcWeek周${weekdayNames[srcDay - 1]}课'
        : '调休补课';

    return ResolvedTeachingDay(
      dateIso: dateIso,
      daySerial: daySerial,
      naturalWeekday: naturalWeekday,
      nominalTeachingWeek: nominalWeek,
      nominalInTerm: nominalInTerm,
      effectiveTeachingWeek: validMakeup ? srcWeek : null,
      effectiveWeekday: validMakeup ? srcDay : null,
      isHolidayCancelled: false,
      isMakeup: true,
      overrideLabel: rule.label.isNotEmpty ? rule.label : fallbackLabel,
    );
  }

  ResolvedTeachingDay resolveCivil(int year, int month, int day) =>
      resolveSerial(CivilDate.daysFromCivil(year, month, day));

  /// 遍历整个学期及学期的扩展覆盖窗口，返回每一条启用中的调休补课映射结果
  /// （用于 `.ics` 导出与课前提醒在不遗漏学期首尾周末补课的前提下精确生成事件）。
  List<ResolvedTeachingDay> activeMakeupDays() {
    if (_activeBySerial.isEmpty) return const <ResolvedTeachingDay>[];
    final sortedKeys = _activeBySerial.keys.toList()..sort();
    final out = <ResolvedTeachingDay>[];
    for (final serial in sortedKeys) {
      final rule = _activeBySerial[serial]!;
      if (rule.kind != ScheduleDateOverrideKind.makeup) continue;
      final resolved = resolveSerial(serial);
      if (resolved.hasActiveClasses) {
        out.add(resolved);
      }
    }
    return out;
  }

  /// 判断某个自然公历日是否被停课或调休覆盖替换（用于跳过原排课事件）。
  bool isNominalDateOverridden(int daySerial) =>
      _activeBySerial.containsKey(daySerial);
}

/// 常见法定节假日快速预设模板生成器（根据开学首周年份生成常见停课日，用户可按本校通知微调调休补课日）。
abstract final class HolidayPresetTemplates {
  static List<({String id, String title, String subtitle, List<ScheduleDateOverride> rules})>
      presetsForSemester(SemesterStart start) {
    final year = start.year;
    final isAutumn = start.month >= 7;
    if (isAutumn) {
      return <({String id, String title, String subtitle, List<ScheduleDateOverride> rules})>[
        (
          id: 'national_day_$year',
          title: '$year 国庆节停课模板（10.1–10.7）',
          subtitle: '一键添加 10 月 1 日至 7 日放假停课，可再按校历补充周末补课映射',
          rules: <ScheduleDateOverride>[
            for (var d = 1; d <= 7; d++)
              ScheduleDateOverride(
                id: 'preset_nd_${year}_100$d',
                date: '$year-10-0$d',
                kind: ScheduleDateOverrideKind.holiday,
                label: '国庆节放假',
              ),
          ],
        ),
        (
          id: 'new_year_${year + 1}',
          title: '${year + 1} 元旦停课（1.1）',
          subtitle: '添加 1 月 1 日元旦当天停课规则',
          rules: <ScheduleDateOverride>[
            ScheduleDateOverride(
              id: 'preset_ny_${year + 1}_0101',
              date: '${year + 1}-01-01',
              kind: ScheduleDateOverrideKind.holiday,
              label: '元旦放假',
            ),
          ],
        ),
      ];
    }
    return <({String id, String title, String subtitle, List<ScheduleDateOverride> rules})>[
      (
        id: 'labor_day_$year',
        title: '$year 劳动节停课模板（5.1–5.5）',
        subtitle: '一键添加 5 月 1 日至 5 日放假停课，可再按校历补充调休周末补课映射',
        rules: <ScheduleDateOverride>[
          for (var d = 1; d <= 5; d++)
            ScheduleDateOverride(
              id: 'preset_ld_${year}_050$d',
              date: '$year-05-0$d',
              kind: ScheduleDateOverrideKind.holiday,
              label: '劳动节放假',
            ),
        ],
      ),
      (
        id: 'qingming_$year',
        title: '$year 清明节停课（4.4）',
        subtitle: '添加 4 月 4 日清明节当天停课规则',
        rules: <ScheduleDateOverride>[
          ScheduleDateOverride(
            id: 'preset_qm_${year}_0404',
            date: '$year-04-04',
            kind: ScheduleDateOverrideKind.holiday,
            label: '清明节放假',
          ),
        ],
      ),
    ];
  }
}
