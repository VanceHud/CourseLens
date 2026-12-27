import 'dart:convert';
import 'dart:typed_data';

import 'ics_export.dart';

/// 零 PII 的个人占用时段快照（仅含昵称代号与 `(week, day, period)` 布尔占用掩码，不含任何课程名、教师、地点或学号）。
class FreeSlotParticipant {
  FreeSlotParticipant({
    required String alias,
    required int totalWeeks,
    required int maxPeriod,
    required Set<int> busyBitIndices,
  })  : alias = _sanitizeAlias(alias),
        totalWeeks = totalWeeks.clamp(1, 30),
        maxPeriod = maxPeriod.clamp(1, 16),
        _busyBits = Set.unmodifiable(busyBitIndices);

  static const String tokenPrefix = 'cl-free1:';

  final String alias;
  final int totalWeeks;
  final int maxPeriod;
  final Set<int> _busyBits;

  int get busySlotCount => _busyBits.length;

  static int bitIndex({
    required int week,
    required int day,
    required int period,
    required int maxPeriod,
  }) =>
      ((week - 1) * 7 + (day - 1)) * maxPeriod + (period - 1);

  bool isBusy({required int week, required int day, required int period}) {
    if (week < 1 || week > totalWeeks) return false;
    if (day < 1 || day > 7) return false;
    if (period < 1 || period > maxPeriod) return false;
    return _busyBits.contains(
      bitIndex(week: week, day: day, period: period, maxPeriod: maxPeriod),
    );
  }

  /// 从课表排课条目构建完全脱敏的占用掩码。
  factory FreeSlotParticipant.fromSchedule({
    required List<IcsEntry> entries,
    String alias = '我',
    int totalWeeks = 20,
    int maxPeriod = 12,
  }) {
    final safeWeeks = totalWeeks.clamp(1, 30);
    final safePeriods = maxPeriod.clamp(1, 16);
    final bits = <int>{};
    for (final entry in entries) {
      if (entry.day < 1 || entry.day > 7) continue;
      final startP = entry.startPeriod.clamp(1, safePeriods);
      final endP = entry.endPeriod.clamp(startP, safePeriods);
      for (final w in entry.weeks) {
        if (w < 1 || w > safeWeeks) continue;
        for (var p = startP; p <= endP; p++) {
          bits.add(
            bitIndex(week: w, day: entry.day, period: p, maxPeriod: safePeriods),
          );
        }
      }
    }
    return FreeSlotParticipant(
      alias: alias,
      totalWeeks: safeWeeks,
      maxPeriod: safePeriods,
      busyBitIndices: bits,
    );
  }

  /// 编码为紧凑的 URL-safe 口令（`cl-free1:<base64url>`），可直接通过微信/QQ/剪贴板分享。
  String encodeShareToken() {
    final totalBits = totalWeeks * 7 * maxPeriod;
    final byteLength = (totalBits + 7) >> 3;
    final bitBytes = Uint8List(byteLength);
    for (final idx in _busyBits) {
      if (idx < 0 || idx >= totalBits) continue;
      bitBytes[idx >> 3] |= 1 << (idx & 7);
    }
    final payload = <String, Object?>{
      'v': 1,
      'a': alias,
      'w': totalWeeks,
      'p': maxPeriod,
      'b': base64Url.encode(bitBytes).replaceAll('=', ''),
    };
    final raw = utf8.encode(jsonEncode(payload));
    return '$tokenPrefix${base64Url.encode(raw).replaceAll('=', '')}';
  }

  /// 解析好友分享的 `cl-free1:...` 口令（支持从带有前后说明文字的聊天消息中自动提取）。
  static FreeSlotParticipant? tryDecodeShareToken(String rawText) {
    final idx = rawText.indexOf(tokenPrefix);
    if (idx < 0) return null;
    final after = rawText.substring(idx + tokenPrefix.length).trim();
    final match = RegExp(r'^[A-Za-z0-9_-]+').firstMatch(after);
    if (match == null) return null;
    final tokenBody = match.group(0)!;
    try {
      final jsonBytes = base64Url.decode(_padBase64(tokenBody));
      final decoded = jsonDecode(utf8.decode(jsonBytes));
      if (decoded is! Map) return null;
      final totalWeeks = ((decoded['w'] as num?)?.toInt() ?? 20).clamp(1, 30);
      final maxPeriod = ((decoded['p'] as num?)?.toInt() ?? 12).clamp(1, 16);
      final alias = _sanitizeAlias(decoded['a'] as String? ?? '好友');
      final rawBitsB64 = decoded['b'] as String? ?? '';
      final bitBytes = base64Url.decode(_padBase64(rawBitsB64));
      final maxBits = totalWeeks * 7 * maxPeriod;
      final bits = <int>{};
      for (var bit = 0; bit < maxBits; bit++) {
        final byteIdx = bit >> 3;
        if (byteIdx >= bitBytes.length) break;
        if ((bitBytes[byteIdx] & (1 << (bit & 7))) != 0) {
          bits.add(bit);
        }
      }
      return FreeSlotParticipant(
        alias: alias,
        totalWeeks: totalWeeks,
        maxPeriod: maxPeriod,
        busyBitIndices: bits,
      );
    } on Object {
      return null;
    }
  }

  static String _padBase64(String input) {
    final rem = input.length % 4;
    if (rem == 0) return input;
    return input.padRight(input.length + (4 - rem), '=');
  }

  static String _sanitizeAlias(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '成员';
    if (trimmed.runes.length <= 12) return trimmed;
    return String.fromCharCodes(trimmed.runes.take(12));
  }
}

/// 连续共同空闲节次块（可直接一键带入 `N2155` 空教室查询）。
class CommonFreeBlock {
  CommonFreeBlock({
    required this.week,
    required this.day,
    required this.startPeriod,
    required this.endPeriod,
    required this.freeCount,
    required this.totalParticipants,
    required List<String> busyAliases,
    this.startClock = '',
    this.endClock = '',
  }) : busyAliases = List.unmodifiable(busyAliases);

  final int week;
  final int day;
  final int startPeriod;
  final int endPeriod;
  final int freeCount;
  final int totalParticipants;
  final List<String> busyAliases;
  final String startClock;
  final String endClock;

  int get spanLength => endPeriod - startPeriod + 1;
  bool get isAllFree => freeCount == totalParticipants;

  List<int> get sectionList => <int>[
        for (var p = startPeriod; p <= endPeriod; p++) p,
      ];
}

/// 多人空课比对结果（含整周矩阵与推荐约自习时间块）。
class FreeSlotMatchResult {
  FreeSlotMatchResult({
    required this.week,
    required this.maxPeriod,
    required this.participantCount,
    required Map<(int, int), List<String>> busyByDayAndPeriod,
    required List<CommonFreeBlock> allFreeBlocks,
  })  : busyByDayAndPeriod = Map.unmodifiable(busyByDayAndPeriod),
        allFreeBlocks = List.unmodifiable(allFreeBlocks);

  final int week;
  final int maxPeriod;
  final int participantCount;
  final Map<(int, int), List<String>> busyByDayAndPeriod;
  final List<CommonFreeBlock> allFreeBlocks;

  List<String> busyAliasesAt(int day, int period) =>
      busyByDayAndPeriod[(day, period)] ?? const <String>[];

  int freeCountAt(int day, int period) =>
      (participantCount - busyAliasesAt(day, period).length)
          .clamp(0, participantCount);
}

/// 多人共同空闲时段纯函数匹配器。
abstract final class FreeSlotMatcher {
  static FreeSlotMatchResult matchWeek({
    required List<FreeSlotParticipant> participants,
    required int week,
    List<PeriodTime> periodTimes = const <PeriodTime>[],
    int maxPeriod = 12,
    int minConsecutivePeriods = 2,
    List<int> includeDays = const <int>[1, 2, 3, 4, 5, 6, 7],
  }) {
    final safeMaxPeriod = maxPeriod.clamp(1, 16);
    final periodMap = <int, PeriodTime>{
      for (final p in periodTimes) p.period: p,
    };
    final busyMap = <(int, int), List<String>>{};

    for (var day = 1; day <= 7; day++) {
      for (var p = 1; p <= safeMaxPeriod; p++) {
        final busyNames = <String>[];
        for (final member in participants) {
          if (member.isBusy(week: week, day: day, period: p)) {
            busyNames.add(member.alias);
          }
        }
        busyMap[(day, p)] = List.unmodifiable(busyNames);
      }
    }

    final blocks = <CommonFreeBlock>[];
    if (participants.isNotEmpty) {
      for (final day in includeDays) {
        if (day < 1 || day > 7) continue;
        var runStart = -1;
        for (var p = 1; p <= safeMaxPeriod; p++) {
          final isFree = (busyMap[(day, p)] ?? const <String>[]).isEmpty;
          if (isFree) {
            if (runStart < 0) runStart = p;
          } else if (runStart > 0) {
            final endP = p - 1;
            if (endP - runStart + 1 >= minConsecutivePeriods) {
              blocks.add(
                CommonFreeBlock(
                  week: week,
                  day: day,
                  startPeriod: runStart,
                  endPeriod: endP,
                  freeCount: participants.length,
                  totalParticipants: participants.length,
                  busyAliases: const <String>[],
                  startClock: periodMap[runStart]?.start ?? '',
                  endClock: periodMap[endP]?.end ?? '',
                ),
              );
            }
            runStart = -1;
          }
        }
        if (runStart > 0) {
          final endP = safeMaxPeriod;
          if (endP - runStart + 1 >= minConsecutivePeriods) {
            blocks.add(
              CommonFreeBlock(
                week: week,
                day: day,
                startPeriod: runStart,
                endPeriod: endP,
                freeCount: participants.length,
                totalParticipants: participants.length,
                busyAliases: const <String>[],
                startClock: periodMap[runStart]?.start ?? '',
                endClock: periodMap[endP]?.end ?? '',
              ),
            );
          }
        }
      }
    }

    blocks.sort((a, b) {
      final weekdayOrder = a.day.compareTo(b.day);
      if (weekdayOrder != 0) return weekdayOrder;
      return a.startPeriod.compareTo(b.startPeriod);
    });

    return FreeSlotMatchResult(
      week: week,
      maxPeriod: safeMaxPeriod,
      participantCount: participants.length,
      busyByDayAndPeriod: busyMap,
      allFreeBlocks: blocks,
    );
  }
}
