import 'dart:convert';

/// 工具输出长度限幅器：超限时按 JSON 结构裁剪最大的列表并标注截断元数据，
/// 保证回传给模型的仍是合法 JSON，且模型能感知「列表不完整」。
abstract final class AiToolOutputLimiter {
  static const String truncationNotice =
      '部分列表因长度限制已截断（见 *_truncated 字段：returned 为已返回条数，total 为总条数），'
      '如需其余数据请使用更精确的筛选参数重新查询。';

  static const int _maxTrimPasses = 24;

  /// 未超限时原样返回；超限时优先裁剪列表，否则返回带有原文预览的 JSON。
  static String limit(String raw, int maxChars) {
    if (maxChars < 2) throw RangeError.range(maxChars, 2, null, 'maxChars');
    if (raw.length <= maxChars) return raw;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return _boundedPreview(raw, maxChars);
    }
    if (decoded is! Map<String, dynamic>) {
      return _boundedPreview(raw, maxChars);
    }

    final root = decoded;
    _pruneEmptyScalars(root);
    var encoded = jsonEncode(root);
    if (encoded.length <= maxChars) return encoded;

    root['_notice'] = truncationNotice;
    for (var pass = 0; pass < _maxTrimPasses; pass++) {
      encoded = jsonEncode(root);
      if (encoded.length <= maxChars) return encoded;
      final target = _findLargestTrimmableList(root);
      if (target == null) break;
      _trimTail(target, overflow: encoded.length - maxChars);
    }

    encoded = jsonEncode(root);
    if (encoded.length <= maxChars) return encoded;
    return _boundedPreview(raw, maxChars);
  }

  /// 递归剔除 `null` 与空字符串字段；空列表与空对象带有语义（如「无冲突」），予以保留。
  static void _pruneEmptyScalars(Object? node) {
    if (node is Map<String, dynamic>) {
      node.removeWhere((_, value) => value == null || value == '');
      for (final value in node.values) {
        _pruneEmptyScalars(value);
      }
    } else if (node is List) {
      for (final item in node) {
        _pruneEmptyScalars(item);
      }
    }
  }

  /// 在整棵树中找出编码体积最大、且仍可继续裁剪（长度大于 1）的「对象字段直属列表」。
  static _ListSlot? _findLargestTrimmableList(Map<String, dynamic> root) {
    _ListSlot? best;
    void visit(Object? node) {
      if (node is Map<String, dynamic>) {
        for (final entry in node.entries) {
          final value = entry.value;
          if (value is List && value.length > 1) {
            final size = jsonEncode(value).length;
            if (best == null || size > best!.encodedSize) {
              best = _ListSlot(node, entry.key, value, size);
            }
          }
          visit(value);
        }
      } else if (node is List) {
        for (final item in node) {
          visit(item);
        }
      }
    }

    visit(root);
    return best;
  }

  /// 从列表尾部移除足以抵消 [overflow] 的元素（至少保留 1 条），并在父对象写入截断元数据。
  static void _trimTail(_ListSlot slot, {required int overflow}) {
    final list = slot.list;
    final metaKey = '${slot.key}_truncated';
    final existingMeta = slot.parent[metaKey];
    final total = existingMeta is Map && existingMeta['total'] is int
        ? existingMeta['total'] as int
        : list.length;

    // 预留截断元数据自身的体积，避免裁剪后恰好仍然超限而多跑一轮。
    var remaining = overflow + metaKey.length + 48;
    while (list.length > 1 && remaining > 0) {
      final removed = list.removeLast();
      remaining -= jsonEncode(removed).length + 1;
    }
    slot.parent[metaKey] = <String, Object?>{
      'returned': list.length,
      'total': total,
    };
  }

  static String _boundedPreview(String raw, int maxChars) {
    final envelope = <String, Object>{
      '_notice': '工具输出已截断，preview 仅含原文开头。',
      'originalLength': raw.length,
    };
    final notice = jsonEncode(envelope);
    var best = notice.length <= maxChars ? notice : '{}';
    var low = 1;
    var high = maxChars.clamp(0, raw.length);
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      // 避免在 UTF-16 代理对中间切断；以实际 JSON 编码长度计算转义后的预算。
      final unit = raw.codeUnitAt(mid - 1);
      final end = unit >= 0xd800 && unit <= 0xdbff ? mid - 1 : mid;
      envelope['preview'] = raw.substring(0, end);
      final encoded = jsonEncode(envelope);
      if (encoded.length <= maxChars) {
        best = encoded;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }
}

class _ListSlot {
  const _ListSlot(this.parent, this.key, this.list, this.encodedSize);

  final Map<String, dynamic> parent;
  final String key;
  final List<dynamic> list;
  final int encodedSize;
}
