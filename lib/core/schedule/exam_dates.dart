import '../model/study.dart';
import '../parse/civil_date.dart';

/// 考试日期与时间段的统一提取规则。
abstract final class ExamDates {
  static final RegExp _embeddedDatePattern = RegExp(
    r'(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})',
  );

  static final RegExp _singleClockPattern = RegExp(
    r'^(\d{1,2})[:：](\d{2})(?::\d{2})?$',
  );

  static final RegExp _embeddedTimeRangePattern = RegExp(
    r'(?<!\d)(\d{1,2})[:：](\d{2})(?::\d{2})?\s*[-~～–—至到]\s*(\d{1,2})[:：](\d{2})(?::\d{2})?(?!\d)',
  );

  /// 从任意文本中提取首个 `YYYY-M-D` / `YYYY/M/D` / `YYYY.M.D` / `YYYY年M月D` 日期；
  /// 未找到或不是真实存在的日历日期时返回 `null`。
  static (int, int, int)? parse(String raw) {
    final match = _embeddedDatePattern.firstMatch(raw);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final roundTrip = CivilDate.civilFromDays(
      CivilDate.daysFromCivil(year, month, day),
    );
    if (roundTrip != (year, month, day)) return null;
    return (year, month, day);
  }

  /// 考试日期：优先解析 [ExamEntry.examDate]，为空或不含合法日期时回退到 [ExamEntry.time]。
  static (int, int, int)? of(ExamEntry exam) =>
      parse(exam.examDate) ?? parse(exam.time);

  /// 从任意文本中提取首个合法时间区间 `(startHour, startMin, endHour, endMin)`，
  /// 支持 `HH:mm-HH:mm` / `HH:mm~HH:mm` / `HH:mm–HH:mm` 等常见分隔符，要求结束时刻晚于开始时刻。
  static (int, int, int, int)? parseTimeRangeText(String raw) {
    if (raw.trim().isEmpty) return null;
    for (final match in _embeddedTimeRangePattern.allMatches(raw)) {
      final startHour = int.parse(match.group(1)!);
      final startMin = int.parse(match.group(2)!);
      final endHour = int.parse(match.group(3)!);
      final endMin = int.parse(match.group(4)!);
      if (_isValidRange(startHour, startMin, endHour, endMin)) {
        return (startHour, startMin, endHour, endMin);
      }
    }
    return null;
  }

  /// 考试时间区间：优先解析 [ExamEntry.startTime] 与 [ExamEntry.endTime]，
  /// 缺失或不合法时回退解析 [ExamEntry.time] 中的 `HH:mm-HH:mm` / `HH:mm~HH:mm` / `HH:mm–HH:mm`。
  static (int, int, int, int)? parseTimeRange(ExamEntry exam) {
    final start = _parseSingleClock(exam.startTime);
    final end = _parseSingleClock(exam.endTime);
    if (start != null &&
        end != null &&
        _isValidRange(start.$1, start.$2, end.$1, end.$2)) {
      return (start.$1, start.$2, end.$1, end.$2);
    }
    return parseTimeRangeText(exam.time);
  }

  static (int, int)? _parseSingleClock(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final match = _singleClockPattern.firstMatch(trimmed);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final min = int.parse(match.group(2)!);
    if (hour < 0 || hour > 23 || min < 0 || min > 59) return null;
    return (hour, min);
  }

  static bool _isValidRange(
    int startHour,
    int startMin,
    int endHour,
    int endMin,
  ) {
    if (startHour < 0 || startHour > 23 || startMin < 0 || startMin > 59) {
      return false;
    }
    if (endHour < 0 || endHour > 23 || endMin < 0 || endMin > 59) {
      return false;
    }
    return endHour * 60 + endMin > startHour * 60 + startMin;
  }
}
