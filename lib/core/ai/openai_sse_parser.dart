import 'dart:convert';

import 'ai_models.dart';

/// 即时透传已解码 UTF-8 字符串分片的增量接收器。
///
/// 相比 `StringConversionSink.withCallback`（Dart SDK 会内部缓冲到 `close()` 才触发回调），
/// 该实现在每次 `utf8.decoder.startChunkedConversion` 解出可用字符时立即回调，同时完整保留跨分片的多字节 UTF-8 状态。
class IncrementalStringSink extends StringConversionSinkBase {
  IncrementalStringSink(this._onChunk);

  final void Function(String chunk) _onChunk;

  @override
  void add(String str) {
    if (str.isNotEmpty) {
      _onChunk(str);
    }
  }

  @override
  void addSlice(String str, int start, int end, bool isLast) {
    if (end > start) {
      _onChunk(str.substring(start, end));
    }
  }

  @override
  void close() {}
}

/// 增量拼装 OpenAI 流式 `delta.tool_calls` 分片的聚合器。
class AiToolCallAccumulator {
  final Map<int, _ToolCallDraft> _drafts = <int, _ToolCallDraft>{};

  bool get isEmpty => _drafts.isEmpty;

  void addDelta(AiToolCallDelta delta) {
    final draft = _drafts.putIfAbsent(delta.index, _ToolCallDraft.new);
    if (delta.id != null && delta.id!.isNotEmpty) {
      draft.id = delta.id!;
    }
    if (delta.name != null && delta.name!.isNotEmpty) {
      draft.nameBuffer.write(delta.name!);
    }
    if (delta.argumentsFragment != null &&
        delta.argumentsFragment!.isNotEmpty) {
      draft.argumentsBuffer.write(delta.argumentsFragment!);
    }
  }

  List<AiToolCall> finalize() {
    if (_drafts.isEmpty) return const <AiToolCall>[];
    final keys = _drafts.keys.toList()..sort();
    final result = <AiToolCall>[];
    for (final key in keys) {
      final draft = _drafts[key]!;
      final name = draft.nameBuffer.toString().trim();
      if (name.isEmpty) continue;
      final id = draft.id.trim().isEmpty ? 'call_$key' : draft.id.trim();
      final args = draft.argumentsBuffer.toString().trim();
      result.add(
        AiToolCall(
          id: id,
          name: name,
          argumentsJson: args.isEmpty ? '{}' : args,
        ),
      );
    }
    return List<AiToolCall>.unmodifiable(result);
  }
}

class _ToolCallDraft {
  String id = '';
  final StringBuffer nameBuffer = StringBuffer();
  final StringBuffer argumentsBuffer = StringBuffer();
}

/// 跨流式分片拆分 `<think>...</think>`（或 `<thought>...</thought>`）内联思考标签的状态机。
///
/// 部分兼容网关（如 Ollama / vLLM / NewAPI 部分渠道）将推理链以内联 `<think>` 标签放入 `content`
/// 而非独立 `reasoning_content` 字段；本拆分器可在任意字符分片边界无损提取思考内容与正文。
class AiThinkTagStreamSplitter {
  static const List<(String open, String close)> _tagPairs =
      <(String, String)>[
    ('<think>', '</think>'),
    ('<thought>', '</thought>'),
  ];

  bool _decidedLeading = false;
  bool _inThink = false;
  bool _strippedPostThinkLeadingNewline = false;
  String _activeCloseTag = '</think>';
  String _buffer = '';

  /// 输入一段增量正文，输出提取出的 `(reasoning, content)`。
  /// 当服务端已通过原生 `reasoning_content` 返回思考文本时可设 [bypass] 为 `true` 直接透传。
  ({String reasoning, String content}) add(
    String text, {
    bool bypass = false,
  }) {
    if (text.isEmpty) return (reasoning: '', content: '');
    if (bypass) {
      _decidedLeading = true;
      return (reasoning: '', content: text);
    }

    _buffer += text;
    final reasoningOut = StringBuffer();
    final contentOut = StringBuffer();

    while (_buffer.isNotEmpty) {
      if (!_decidedLeading) {
        final trimmedLeft = _buffer.trimLeft();
        if (trimmedLeft.isEmpty) {
          // 仅含前导空白，继续等待以判定是否紧跟 `<think>`
          if (_buffer.length > 32) {
            _decidedLeading = true;
            contentOut.write(_buffer);
            _buffer = '';
          }
          break;
        }
        var matchedOpen = false;
        var couldStillMatchOpen = false;
        final lower = trimmedLeft.toLowerCase();
        for (final (open, close) in _tagPairs) {
          if (lower.startsWith(open)) {
            _decidedLeading = true;
            _inThink = true;
            _activeCloseTag = close;
            _buffer = trimmedLeft.substring(open.length);
            if (_buffer.startsWith('\r\n')) {
              _buffer = _buffer.substring(2);
            } else if (_buffer.startsWith('\n')) {
              _buffer = _buffer.substring(1);
            }
            matchedOpen = true;
            break;
          }
          if (open.startsWith(lower)) {
            couldStillMatchOpen = true;
          }
        }
        if (matchedOpen) continue;
        if (couldStillMatchOpen) {
          break;
        }
        _decidedLeading = true;
        contentOut.write(_buffer);
        _buffer = '';
        break;
      }

      if (_inThink) {
        final lower = _buffer.toLowerCase();
        final closeIdx = lower.indexOf(_activeCloseTag);
        if (closeIdx >= 0) {
          reasoningOut.write(_buffer.substring(0, closeIdx));
          _buffer = _buffer.substring(closeIdx + _activeCloseTag.length);
          _inThink = false;
          _strippedPostThinkLeadingNewline = false;
          continue;
        }
        final holdBack = _partialSuffixMatchLength(lower, _activeCloseTag);
        final safeLen = _buffer.length - holdBack;
        if (safeLen > 0) {
          reasoningOut.write(_buffer.substring(0, safeLen));
          _buffer = _buffer.substring(safeLen);
        }
        break;
      }

      if (!_strippedPostThinkLeadingNewline) {
        _buffer = _buffer.replaceFirst(RegExp(r'^[\r\n]+'), '');
        if (_buffer.isEmpty) break;
        _strippedPostThinkLeadingNewline = true;
      }
      contentOut.write(_buffer);
      _buffer = '';
    }

    return (
      reasoning: reasoningOut.toString(),
      content: contentOut.toString(),
    );
  }

  /// 流结束时冲洗残留缓冲。
  ({String reasoning, String content}) close() {
    if (_buffer.isEmpty) return (reasoning: '', content: '');
    final rest = _buffer;
    _buffer = '';
    if (_inThink) {
      _inThink = false;
      return (reasoning: rest, content: '');
    }
    return (reasoning: '', content: rest);
  }

  static ({String reasoning, String content}) splitCompleteText(
    String raw, {
    bool bypass = false,
  }) {
    final splitter = AiThinkTagStreamSplitter();
    final p1 = splitter.add(raw, bypass: bypass);
    final p2 = splitter.close();
    return (
      reasoning: '${p1.reasoning}${p2.reasoning}',
      content: '${p1.content}${p2.content}',
    );
  }

  static int _partialSuffixMatchLength(String lowerText, String targetTag) {
    final maxCheck =
        lowerText.length < targetTag.length - 1 ? lowerText.length : targetTag.length - 1;
    for (var len = maxCheck; len >= 1; len--) {
      if (lowerText.endsWith(targetTag.substring(0, len))) {
        return len;
      }
    }
    return 0;
  }
}

/// 纯 Dart OpenAI Chat Completions 增量 SSE 解码器。
///
/// 兼容任意网络分片、`\r\n` / `\n` 换行、多行 `data:` 字段、心跳注释行、
/// `reasoning_content` / `reasoning` / `<think>`（DeepSeek / Gemini / OpenRouter / Ollama 等推理模型）、
/// `usage` Token 统计与 `tool_calls` 流式分片。
class OpenAiSseDecoder {
  String _lineBuffer = '';
  final List<String> _eventDataLines = <String>[];
  final AiThinkTagStreamSplitter _thinkSplitter = AiThinkTagStreamSplitter();
  bool _sawNativeReasoning = false;
  bool _done = false;

  bool get isDone => _done;

  /// 喂入一段 UTF-8 文本分片，返回解析出的流式事件列表。
  List<AiStreamChunk> addChunk(String textChunk) {
    if (_done || textChunk.isEmpty) return const <AiStreamChunk>[];
    final out = <AiStreamChunk>[];
    _lineBuffer += textChunk;

    while (true) {
      final nlIndex = _lineBuffer.indexOf('\n');
      if (nlIndex < 0) break;
      var line = _lineBuffer.substring(0, nlIndex);
      _lineBuffer = _lineBuffer.substring(nlIndex + 1);
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      _processLine(line, out);
      if (_done) break;
    }
    if (_done) {
      _flushThinkTail(out);
    }
    return out;
  }

  /// 流结束时冲洗剩余未以换行结尾的缓冲内容。
  List<AiStreamChunk> close() {
    if (_done) return const <AiStreamChunk>[];
    final out = <AiStreamChunk>[];
    if (_lineBuffer.isNotEmpty) {
      var line = _lineBuffer;
      _lineBuffer = '';
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      _processLine(line, out);
    }
    _flushEvent(out);
    _flushThinkTail(out);
    _done = true;
    return out;
  }

  void _flushThinkTail(List<AiStreamChunk> out) {
    final tail = _thinkSplitter.close();
    if (tail.reasoning.isNotEmpty) {
      out.add(AiReasoningDelta(tail.reasoning));
    }
    if (tail.content.isNotEmpty) {
      out.add(AiContentDelta(tail.content));
    }
  }

  void _processLine(String line, List<AiStreamChunk> out) {
    if (line.isEmpty) {
      _flushEvent(out);
      return;
    }
    if (line.startsWith(':')) {
      // SSE 注释/心跳行（如 `: OPENROUTER PROCESSING`）直接忽略。
      return;
    }
    if (line.startsWith('data:')) {
      var payload = line.substring(5);
      if (payload.startsWith(' ')) {
        payload = payload.substring(1);
      }
      if (payload.trim() == '[DONE]') {
        _flushEvent(out);
        _done = true;
        return;
      }
      _eventDataLines.add(payload);
    }
  }

  void _flushEvent(List<AiStreamChunk> out) {
    if (_eventDataLines.isEmpty) return;
    final payload = _eventDataLines.join('\n').trim();
    _eventDataLines.clear();
    if (payload.isEmpty) return;
    if (payload == '[DONE]') {
      _done = true;
      return;
    }
    _parseDataJson(payload, out);
  }

  void _parseDataJson(String payload, List<AiStreamChunk> out) {
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final root = Map<String, dynamic>.from(decoded);

    final usageChunk = _extractUsageDelta(root['usage']);
    if (usageChunk != null) {
      out.add(usageChunk);
    }

    final choices = root['choices'];
    if (choices is! List || choices.isEmpty) return;
    final first = choices.first;
    if (first is! Map) return;

    final delta = first['delta'];
    if (delta is Map) {
      final reasoning = _extractReasoningField(delta);
      final parts = _extractContentAndThinkingParts(delta['content']);
      final mergedNativeReasoning =
          '${reasoning ?? ''}${parts.reasoning}';
      if (mergedNativeReasoning.isNotEmpty) {
        _sawNativeReasoning = true;
        out.add(AiReasoningDelta(mergedNativeReasoning));
      }

      if (parts.content.isNotEmpty) {
        final split = _thinkSplitter.add(
          parts.content,
          bypass: _sawNativeReasoning,
        );
        if (split.reasoning.isNotEmpty) {
          out.add(AiReasoningDelta(split.reasoning));
        }
        if (split.content.isNotEmpty) {
          out.add(AiContentDelta(split.content));
        }
      }

      final rawToolCalls = delta['tool_calls'];
      if (rawToolCalls is List) {
        for (var i = 0; i < rawToolCalls.length; i++) {
          final item = rawToolCalls[i];
          if (item is! Map) continue;
          final idx = (item['index'] as num?)?.toInt() ?? i;
          final fn = item['function'];
          String? name;
          String? args;
          if (fn is Map) {
            name = fn['name'] as String?;
            final rawArgs = fn['arguments'];
            if (rawArgs is String) {
              args = rawArgs;
            } else if (rawArgs is Map) {
              args = jsonEncode(rawArgs);
            }
          }
          out.add(
            AiToolCallDelta(
              index: idx,
              id: item['id'] as String?,
              name: name,
              argumentsFragment: args,
            ),
          );
        }
      }
    }

    final finishReason = first['finish_reason'];
    if (finishReason is String && finishReason.isNotEmpty) {
      _flushThinkTail(out);
      out.add(AiFinishChunk(finishReason));
    }
  }

  /// 非流式 JSON 响应（`application/json`）兜底解析，等价转为 [AiStreamChunk] 列表。
  static List<AiStreamChunk> parseNonStreamingJson(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const <AiStreamChunk>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const <AiStreamChunk>[];
    }
    if (decoded is! Map) return const <AiStreamChunk>[];
    final root = Map<String, dynamic>.from(decoded);
    final out = <AiStreamChunk>[];

    final usageChunk = _extractUsageDelta(root['usage']);
    if (usageChunk != null) {
      out.add(usageChunk);
    }

    final choices = root['choices'];
    if (choices is! List || choices.isEmpty) return out;
    final first = choices.first;
    if (first is! Map) return out;

    final message = first['message'];
    if (message is Map) {
      final reasoning = _extractReasoningField(message);
      final parts = _extractContentAndThinkingParts(message['content']);
      final nativeReasoning = '${reasoning ?? ''}${parts.reasoning}';
      if (nativeReasoning.isNotEmpty) {
        out.add(AiReasoningDelta(nativeReasoning));
      }
      if (parts.content.isNotEmpty) {
        final split = AiThinkTagStreamSplitter.splitCompleteText(
          parts.content,
          bypass: nativeReasoning.isNotEmpty,
        );
        if (split.reasoning.isNotEmpty) {
          out.add(AiReasoningDelta(split.reasoning));
        }
        if (split.content.isNotEmpty) {
          out.add(AiContentDelta(split.content));
        }
      }
      final rawToolCalls = message['tool_calls'];
      if (rawToolCalls is List) {
        for (var i = 0; i < rawToolCalls.length; i++) {
          final item = rawToolCalls[i];
          if (item is! Map) continue;
          final fn = item['function'];
          String? name;
          String? args;
          if (fn is Map) {
            name = fn['name'] as String?;
            final rawArgs = fn['arguments'];
            if (rawArgs is String) {
              args = rawArgs;
            } else if (rawArgs is Map) {
              args = jsonEncode(rawArgs);
            }
          }
          out.add(
            AiToolCallDelta(
              index: i,
              id: item['id'] as String?,
              name: name,
              argumentsFragment: args,
            ),
          );
        }
      }
    }

    final finishReason = first['finish_reason'];
    if (finishReason is String && finishReason.isNotEmpty) {
      out.add(AiFinishChunk(finishReason));
    }
    return out;
  }

  /// 解析 `GET /models` 返回的可用模型 ID 列表。
  static List<String> parseModelsListJson(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return const <String>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const <String>[];
    }
    final List<dynamic>? list;
    if (decoded is Map && decoded['data'] is List) {
      list = decoded['data'] as List<dynamic>;
    } else if (decoded is List) {
      list = decoded;
    } else {
      list = null;
    }
    if (list == null) return const <String>[];
    final ids = <String>{};
    for (final item in list) {
      if (item is Map) {
        final id = (item['id'] as String? ?? '').trim();
        if (id.isNotEmpty) ids.add(id);
      } else if (item is String && item.trim().isNotEmpty) {
        ids.add(item.trim());
      }
    }
    final sorted = ids.toList()..sort();
    return List<String>.unmodifiable(sorted);
  }

  /// 提取 OpenAI 兼容错误响应中的可读错误信息，并判定能力不支持类别以支持自动降级重试。
  static ({
    String message,
    bool isToolUnsupported,
    bool isAuthError,
    bool isReasoningUnsupported,
    bool isStreamOptionsUnsupported,
    bool isVisionUnsupported,
    bool isTemperatureUnsupported,
    bool isMaxTokensParamUnsupported,
    bool isQuotaExhausted,
  }) parseHttpError(int statusCode, String body) {
    var detail = '';
    var param = '';
    var code = '';
    var type = '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          final rawMessage = err['message'];
          if (rawMessage is String) detail = rawMessage.trim();
          final rawParam = err['param'];
          if (rawParam is String) param = rawParam.trim().toLowerCase();
          final rawCode = err['code'];
          if (rawCode is String) code = rawCode.trim().toLowerCase();
          final rawType = err['type'];
          if (rawType is String) type = rawType.trim().toLowerCase();
        } else if (err is String) {
          detail = err.trim();
        } else if (decoded['message'] is String) {
          detail = (decoded['message'] as String).trim();
        }
      }
    } on FormatException {
      detail = body.trim();
    }
    if (detail.length > 260) {
      detail = '${detail.substring(0, 260)}…';
    }

    final lower = detail.toLowerCase();
    final isBadParamStatus = statusCode == 400 || statusCode == 422;
    final hasUnsupportedKeyword = lower.contains('not support') ||
        lower.contains('unsupported') ||
        lower.contains('does not support') ||
        lower.contains('invalid parameter') ||
        lower.contains('unrecognized request argument') ||
        lower.contains('unknown field') ||
        lower.contains('extra inputs are not permitted') ||
        lower.contains('not allowed') ||
        code == 'unsupported_parameter' ||
        code == 'unsupported_value';

    // 服务端通过 `error.param` 明确点名采样/长度参数时，以其为准，
    // 避免报错文案中顺带提到的「reasoning model」「function」等字样误触发其他降级。
    final paramIsTemperature = param == 'temperature';
    final paramIsMaxTokens =
        param == 'max_tokens' || param == 'max_completion_tokens';
    final paramNamesSampling = paramIsTemperature || paramIsMaxTokens;

    final isTemperatureUnsupported = isBadParamStatus &&
        (paramIsTemperature ||
            (!paramIsMaxTokens &&
                lower.contains('temperature') &&
                (hasUnsupportedKeyword ||
                    lower.contains('only the default'))));
    final isMaxTokensParamUnsupported = isBadParamStatus &&
        !paramIsTemperature &&
        (lower.contains('max_completion_tokens') ||
            ((paramIsMaxTokens || lower.contains('max_tokens')) &&
                hasUnsupportedKeyword));

    final isToolUnsupported = isBadParamStatus &&
        !paramNamesSampling &&
        (lower.contains('tool') || lower.contains('function')) &&
        hasUnsupportedKeyword;
    final isReasoningUnsupported = isBadParamStatus &&
        !paramNamesSampling &&
        (lower.contains('reasoning_effort') ||
            lower.contains('reasoning') ||
            lower.contains('thinking')) &&
        (hasUnsupportedKeyword || lower.contains('reasoning_effort'));
    final isStreamOptionsUnsupported = isBadParamStatus &&
        (lower.contains('stream_options') || lower.contains('include_usage'));
    final isVisionUnsupported = isBadParamStatus &&
        !paramNamesSampling &&
        (lower.contains('image_url') ||
            lower.contains('vision') ||
            lower.contains('image input') ||
            lower.contains('multimodal')) &&
        hasUnsupportedKeyword;
    final isAuthError = statusCode == 401 || statusCode == 403;
    final isQuotaExhausted = statusCode == 402 ||
        code == 'insufficient_quota' ||
        type == 'insufficient_quota' ||
        lower.contains('insufficient_quota') ||
        lower.contains('insufficient balance') ||
        lower.contains('balance is insufficient') ||
        lower.contains('exceeded your current quota') ||
        lower.contains('余额不足');

    final prefix = switch (statusCode) {
      401 => 'API Key 无效或已过期（HTTP 401）',
      402 => '账户余额不足或额度已用尽（HTTP 402）',
      403 => '当前 API Key 无权限访问该模型（HTTP 403）',
      404 => '接口地址或模型名称不存在（HTTP 404）',
      429 => isQuotaExhausted
          ? '账户额度已用尽或余额不足（HTTP 429）'
          : '请求频率超限或账户余额不足（HTTP 429）',
      >= 500 => '模型服务端暂时不可用（HTTP $statusCode）',
      _ => '请求失败（HTTP $statusCode）',
    };
    final message = detail.isEmpty ? prefix : '$prefix：$detail';
    return (
      message: message,
      isToolUnsupported: isToolUnsupported,
      isAuthError: isAuthError,
      isReasoningUnsupported: isReasoningUnsupported,
      isStreamOptionsUnsupported: isStreamOptionsUnsupported,
      isVisionUnsupported: isVisionUnsupported,
      isTemperatureUnsupported: isTemperatureUnsupported,
      isMaxTokensParamUnsupported: isMaxTokensParamUnsupported,
      isQuotaExhausted: isQuotaExhausted,
    );
  }

  static AiUsageDelta? _extractUsageDelta(Object? rawUsage) {
    if (rawUsage is! Map) return null;
    final prompt = (rawUsage['prompt_tokens'] as num?)?.toInt() ??
        (rawUsage['input_tokens'] as num?)?.toInt();
    final completion = (rawUsage['completion_tokens'] as num?)?.toInt() ??
        (rawUsage['output_tokens'] as num?)?.toInt();
    final total = (rawUsage['total_tokens'] as num?)?.toInt();
    int? reasoning;
    final compDetails = rawUsage['completion_tokens_details'] ??
        rawUsage['output_tokens_details'];
    if (compDetails is Map) {
      reasoning = (compDetails['reasoning_tokens'] as num?)?.toInt();
    }
    if (prompt == null && completion == null && total == null) {
      return null;
    }
    return AiUsageDelta(
      promptTokens: prompt,
      completionTokens: completion,
      reasoningTokens: reasoning,
      totalTokens: total,
    );
  }

  static String? _extractReasoningField(Map<dynamic, dynamic> map) {
    for (final key in const <String>[
      'reasoning_content',
      'reasoning',
      'thinking',
      'thought',
    ]) {
      final val = map[key];
      if (val is String && val.isNotEmpty) return val;
      if (val is List) {
        final buf = StringBuffer();
        for (final item in val) {
          if (item is String) {
            buf.write(item);
          } else if (item is Map) {
            final t = item['text'] ?? item['thinking'] ?? item['content'];
            if (t is String) buf.write(t);
          }
        }
        if (buf.isNotEmpty) return buf.toString();
      }
    }
    final details = map['reasoning_details'];
    if (details is List) {
      final buf = StringBuffer();
      for (final item in details) {
        if (item is Map) {
          final text = item['text'] ?? item['summary'];
          if (text is String) buf.write(text);
        }
      }
      if (buf.isNotEmpty) return buf.toString();
    }
    return null;
  }

  static ({String reasoning, String content}) _extractContentAndThinkingParts(
    Object? raw,
  ) {
    if (raw is String) return (reasoning: '', content: raw);
    if (raw is List) {
      final reasoningBuf = StringBuffer();
      final contentBuf = StringBuffer();
      for (final part in raw) {
        if (part is Map) {
          final type = (part['type'] as String? ?? '').toLowerCase();
          final isThought = part['thought'] == true ||
              type == 'thinking' ||
              type == 'reasoning' ||
              type == 'thought';
          if (isThought) {
            final t = part['thinking'] ?? part['text'] ?? part['content'];
            if (t is String) reasoningBuf.write(t);
          } else {
            final text = part['text'];
            if (text is String) contentBuf.write(text);
          }
        }
      }
      return (
        reasoning: reasoningBuf.toString(),
        content: contentBuf.toString(),
      );
    }
    return (reasoning: '', content: '');
  }
}
