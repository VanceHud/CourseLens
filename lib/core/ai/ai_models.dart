/// 对话消息角色（对齐 OpenAI Chat Completions 协议）。
enum AiRole {
  system,
  user,
  assistant,
  tool;

  static AiRole fromName(String raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return AiRole.assistant;
  }
}

/// 一次模型发起的 Function Calling 工具调用。
class AiToolCall {
  const AiToolCall({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });

  final String id;
  final String name;
  final String argumentsJson;

  Map<String, Object?> toOpenAiJson() => <String, Object?>{
        'id': id,
        'type': 'function',
        'function': <String, Object?>{
          'name': name,
          'arguments': argumentsJson,
        },
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'argumentsJson': argumentsJson,
      };

  factory AiToolCall.fromJson(Map<String, dynamic> json) => AiToolCall(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        argumentsJson: json['argumentsJson'] as String? ?? '{}',
      );
}

/// 单次只读/提案工具执行的可视化轨迹（供消息气泡顶部透明展示）。
class AiToolExecutionTrace {
  const AiToolExecutionTrace({
    required this.callId,
    required this.toolName,
    required this.displayLabel,
    this.summary = '',
    this.isRunning = false,
    this.isError = false,
    this.durationMs = 0,
  });

  final String callId;
  final String toolName;
  final String displayLabel;
  final String summary;
  final bool isRunning;
  final bool isError;
  final int durationMs;

  AiToolExecutionTrace copyWith({
    String? summary,
    bool? isRunning,
    bool? isError,
    int? durationMs,
  }) =>
      AiToolExecutionTrace(
        callId: callId,
        toolName: toolName,
        displayLabel: displayLabel,
        summary: summary ?? this.summary,
        isRunning: isRunning ?? this.isRunning,
        isError: isError ?? this.isError,
        durationMs: durationMs ?? this.durationMs,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'callId': callId,
        'toolName': toolName,
        'displayLabel': displayLabel,
        'summary': summary,
        'isError': isError,
        'durationMs': durationMs,
      };

  factory AiToolExecutionTrace.fromJson(Map<String, dynamic> json) =>
      AiToolExecutionTrace(
        callId: json['callId'] as String? ?? '',
        toolName: json['toolName'] as String? ?? '',
        displayLabel: json['displayLabel'] as String? ?? '',
        summary: json['summary'] as String? ?? '',
        isRunning: false,
        isError: json['isError'] == true,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      );
}

/// 受控写操作提案类型（严守硬红线 2：所有写操作必须由用户点击卡片确认）。
enum AiActionKind {
  addCustomCourse,
  batchAddCustomCourses,
  selectCourse,
  dropCourse,
  enqueueGrab,
  exportIcs;

  static AiActionKind fromName(String raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return AiActionKind.addCustomCourse;
  }
}

/// 动作提案状态。
enum AiActionProposalStatus {
  pending,
  executing,
  confirmed,
  cancelled,
  failed;

  static AiActionProposalStatus fromName(String raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return AiActionProposalStatus.pending;
  }
}

/// AI 生成的交互式受控写操作提案卡片模型。
class AiActionProposal {
  AiActionProposal({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    Map<String, String> details = const <String, String>{},
    Map<String, Object?> payload = const <String, Object?>{},
    List<String> warnings = const <String>[],
    this.status = AiActionProposalStatus.pending,
    this.resultMessage = '',
    this.requiresDestructiveConfirm = false,
  })  : details = Map.unmodifiable(details),
        payload = Map.unmodifiable(payload),
        warnings = List.unmodifiable(warnings);

  final String id;
  final AiActionKind kind;
  final String title;
  final String subtitle;
  final Map<String, String> details;
  final Map<String, Object?> payload;
  final List<String> warnings;
  final AiActionProposalStatus status;
  final String resultMessage;
  final bool requiresDestructiveConfirm;

  bool get isActionable =>
      status == AiActionProposalStatus.pending ||
      status == AiActionProposalStatus.failed;

  AiActionProposal copyWith({
    String? title,
    String? subtitle,
    Map<String, String>? details,
    Map<String, Object?>? payload,
    List<String>? warnings,
    AiActionProposalStatus? status,
    String? resultMessage,
  }) =>
      AiActionProposal(
        id: id,
        kind: kind,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        details: details ?? this.details,
        payload: payload ?? this.payload,
        warnings: warnings ?? this.warnings,
        status: status ?? this.status,
        resultMessage: resultMessage ?? this.resultMessage,
        requiresDestructiveConfirm: requiresDestructiveConfirm,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'details': details,
        'payload': payload,
        'warnings': warnings,
        'status': status == AiActionProposalStatus.executing
            ? AiActionProposalStatus.pending.name
            : status.name,
        'resultMessage': resultMessage,
        'requiresDestructiveConfirm': requiresDestructiveConfirm,
      };

  factory AiActionProposal.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    final details = <String, String>{};
    if (rawDetails is Map) {
      for (final entry in rawDetails.entries) {
        details[entry.key.toString()] = entry.value?.toString() ?? '';
      }
    }
    final rawPayload = json['payload'];
    final payload = rawPayload is Map
        ? Map<String, Object?>.from(rawPayload)
        : const <String, Object?>{};
    final rawWarnings = json['warnings'];
    final warnings = rawWarnings is List
        ? rawWarnings.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    return AiActionProposal(
      id: json['id'] as String? ?? '',
      kind: AiActionKind.fromName(json['kind'] as String? ?? ''),
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      details: details,
      payload: payload,
      warnings: warnings,
      status: AiActionProposalStatus.fromName(json['status'] as String? ?? ''),
      resultMessage: json['resultMessage'] as String? ?? '',
      requiresDestructiveConfirm: json['requiresDestructiveConfirm'] == true,
    );
  }
}

/// 单轮或累计 Token 消耗统计。
class AiTokenUsage {
  const AiTokenUsage({
    required this.promptTokens,
    required this.completionTokens,
    this.reasoningTokens = 0,
    int? totalTokens,
    this.isEstimated = false,
  }) : totalTokens = totalTokens ?? (promptTokens + completionTokens);

  final int promptTokens;
  final int completionTokens;
  final int reasoningTokens;
  final int totalTokens;
  final bool isEstimated;

  bool get isEmpty =>
      promptTokens <= 0 && completionTokens <= 0 && totalTokens <= 0;

  AiTokenUsage operator +(AiTokenUsage other) => AiTokenUsage(
        promptTokens: promptTokens + other.promptTokens,
        completionTokens: completionTokens + other.completionTokens,
        reasoningTokens: reasoningTokens + other.reasoningTokens,
        totalTokens: totalTokens + other.totalTokens,
        isEstimated: isEstimated || other.isEstimated,
      );

  String formatSummary() {
    final prefix = isEstimated ? '≈ ' : '';
    final reasoningPart =
        reasoningTokens > 0 ? '（含思考 $reasoningTokens）' : '';
    return '$prefix输入 $promptTokens · 输出 $completionTokens$reasoningPart · 共 $totalTokens tokens';
  }

  /// 当兼容网关未在流式响应中返回 `usage` 时，基于字符/词元密度生成保守本地估算值。
  static AiTokenUsage estimate({
    required String promptText,
    required String completionText,
    String reasoningText = '',
    int imageCount = 0,
  }) {
    final p = _estimateTextTokens(promptText) + (imageCount * 256);
    final r = _estimateTextTokens(reasoningText);
    final c = _estimateTextTokens(completionText) + r;
    return AiTokenUsage(
      promptTokens: p,
      completionTokens: c,
      reasoningTokens: r,
      totalTokens: p + c,
      isEstimated: true,
    );
  }

  static int _estimateTextTokens(String text) {
    if (text.isEmpty) return 0;
    var cjkCount = 0;
    var otherChars = 0;
    for (final rune in text.runes) {
      if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF) ||
          (rune >= 0x3000 && rune <= 0x303F) ||
          (rune >= 0xFF00 && rune <= 0xFFEF)) {
        cjkCount += 1;
      } else {
        otherChars += 1;
      }
    }
    final estimated = (cjkCount * 0.7 + otherChars / 3.8).ceil();
    return estimated < 1 ? 1 : estimated;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        if (reasoningTokens > 0) 'reasoningTokens': reasoningTokens,
        'totalTokens': totalTokens,
        if (isEstimated) 'isEstimated': true,
      };

  factory AiTokenUsage.fromJson(Map<String, dynamic> json) {
    final prompt = (json['promptTokens'] as num?)?.toInt() ?? 0;
    final completion = (json['completionTokens'] as num?)?.toInt() ?? 0;
    final reasoning = (json['reasoningTokens'] as num?)?.toInt() ?? 0;
    final total = (json['totalTokens'] as num?)?.toInt() ?? (prompt + completion);
    return AiTokenUsage(
      promptTokens: prompt,
      completionTokens: completion,
      reasoningTokens: reasoning,
      totalTokens: total,
      isEstimated: json['isEstimated'] == true,
    );
  }
}

/// 附带在用户消息中的多模态图片附件（兼容 OpenAI Vision `image_url` data URL）。
class AiImageAttachment {
  const AiImageAttachment({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.base64Data,
    this.width,
    this.height,
    this.sizeBytes = 0,
  });

  final String id;
  final String name;
  final String mimeType;
  final String base64Data;
  final int? width;
  final int? height;
  final int sizeBytes;

  bool get hasImageData => base64Data.isNotEmpty;

  String get dataUrl => 'data:$mimeType;base64,$base64Data';

  /// 超出本地存储配额裁剪历史旧消息时保留图片元信息，剥离大体积 Base64。
  AiImageAttachment copyWithoutData() => AiImageAttachment(
        id: id,
        name: name,
        mimeType: mimeType,
        base64Data: '',
        width: width,
        height: height,
        sizeBytes: sizeBytes,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'mimeType': mimeType,
        if (base64Data.isNotEmpty) 'base64Data': base64Data,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (sizeBytes > 0) 'sizeBytes': sizeBytes,
      };

  factory AiImageAttachment.fromJson(Map<String, dynamic> json) =>
      AiImageAttachment(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'image.jpg',
        mimeType: json['mimeType'] as String? ?? 'image/jpeg',
        base64Data: json['base64Data'] as String? ?? '',
        width: (json['width'] as num?)?.toInt(),
        height: (json['height'] as num?)?.toInt(),
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      );
}

/// 一条持久化与渲染共用的对话消息。
class AiMessage {
  AiMessage({
    required this.id,
    required this.role,
    required this.content,
    this.reasoningContent = '',
    List<AiImageAttachment> attachments = const <AiImageAttachment>[],
    List<AiToolCall> toolCalls = const <AiToolCall>[],
    this.toolCallId = '',
    List<AiToolExecutionTrace> toolTraces = const <AiToolExecutionTrace>[],
    List<AiActionProposal> proposals = const <AiActionProposal>[],
    this.usage,
    required this.createdAtEpochMs,
    this.isStreaming = false,
    this.errorMessage = '',
    this.noticeMessage = '',
  })  : attachments = List.unmodifiable(attachments),
        toolCalls = List.unmodifiable(toolCalls),
        toolTraces = List.unmodifiable(toolTraces),
        proposals = List.unmodifiable(proposals);

  final String id;
  final AiRole role;
  final String content;
  final String reasoningContent;
  final List<AiImageAttachment> attachments;
  final List<AiToolCall> toolCalls;
  final String toolCallId;
  final List<AiToolExecutionTrace> toolTraces;
  final List<AiActionProposal> proposals;
  final AiTokenUsage? usage;
  final int createdAtEpochMs;
  final bool isStreaming;
  final String errorMessage;
  final String noticeMessage;

  AiMessage copyWith({
    String? content,
    String? reasoningContent,
    List<AiImageAttachment>? attachments,
    List<AiToolCall>? toolCalls,
    List<AiToolExecutionTrace>? toolTraces,
    List<AiActionProposal>? proposals,
    AiTokenUsage? usage,
    bool? isStreaming,
    String? errorMessage,
    String? noticeMessage,
  }) =>
      AiMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        reasoningContent: reasoningContent ?? this.reasoningContent,
        attachments: attachments ?? this.attachments,
        toolCalls: toolCalls ?? this.toolCalls,
        toolCallId: toolCallId,
        toolTraces: toolTraces ?? this.toolTraces,
        proposals: proposals ?? this.proposals,
        usage: usage ?? this.usage,
        createdAtEpochMs: createdAtEpochMs,
        isStreaming: isStreaming ?? this.isStreaming,
        errorMessage: errorMessage ?? this.errorMessage,
        noticeMessage: noticeMessage ?? this.noticeMessage,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'role': role.name,
        'content': content,
        if (reasoningContent.isNotEmpty) 'reasoningContent': reasoningContent,
        if (attachments.isNotEmpty)
          'attachments':
              attachments.map((a) => a.toJson()).toList(growable: false),
        if (toolCalls.isNotEmpty)
          'toolCalls': toolCalls.map((t) => t.toJson()).toList(growable: false),
        if (toolCallId.isNotEmpty) 'toolCallId': toolCallId,
        if (toolTraces.isNotEmpty)
          'toolTraces':
              toolTraces.map((t) => t.toJson()).toList(growable: false),
        if (proposals.isNotEmpty)
          'proposals': proposals.map((p) => p.toJson()).toList(growable: false),
        if (usage != null && !usage!.isEmpty) 'usage': usage!.toJson(),
        'createdAtEpochMs': createdAtEpochMs,
        if (errorMessage.isNotEmpty) 'errorMessage': errorMessage,
        if (noticeMessage.isNotEmpty) 'noticeMessage': noticeMessage,
      };

  factory AiMessage.fromJson(Map<String, dynamic> json) {
    final rawAttachments = json['attachments'];
    final attachments = <AiImageAttachment>[];
    if (rawAttachments is List) {
      for (final item in rawAttachments) {
        if (item is Map) {
          attachments.add(
            AiImageAttachment.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final rawCalls = json['toolCalls'];
    final calls = <AiToolCall>[];
    if (rawCalls is List) {
      for (final item in rawCalls) {
        if (item is Map) {
          calls.add(AiToolCall.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final rawTraces = json['toolTraces'];
    final traces = <AiToolExecutionTrace>[];
    if (rawTraces is List) {
      for (final item in rawTraces) {
        if (item is Map) {
          traces.add(
            AiToolExecutionTrace.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final rawProposals = json['proposals'];
    final proposals = <AiActionProposal>[];
    if (rawProposals is List) {
      for (final item in rawProposals) {
        if (item is Map) {
          proposals.add(
            AiActionProposal.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final rawUsage = json['usage'];
    final usage = rawUsage is Map
        ? AiTokenUsage.fromJson(Map<String, dynamic>.from(rawUsage))
        : null;
    return AiMessage(
      id: json['id'] as String? ?? '',
      role: AiRole.fromName(json['role'] as String? ?? 'assistant'),
      content: json['content'] as String? ?? '',
      reasoningContent: json['reasoningContent'] as String? ?? '',
      attachments: attachments,
      toolCalls: calls,
      toolCallId: json['toolCallId'] as String? ?? '',
      toolTraces: traces,
      proposals: proposals,
      usage: usage,
      createdAtEpochMs: (json['createdAtEpochMs'] as num?)?.toInt() ?? 0,
      isStreaming: false,
      errorMessage: json['errorMessage'] as String? ?? '',
      noticeMessage: json['noticeMessage'] as String? ?? '',
    );
  }
}

/// 一段完整的多轮对话会话。
class AiConversation {
  AiConversation({
    required this.id,
    required this.title,
    required this.createdAtEpochMs,
    required this.updatedAtEpochMs,
    List<AiMessage> messages = const <AiMessage>[],
  }) : messages = List.unmodifiable(messages);

  final String id;
  final String title;
  final int createdAtEpochMs;
  final int updatedAtEpochMs;
  final List<AiMessage> messages;

  /// 当前会话累计消耗的 Token 统计（若无任何统计记录则返回 `null`）。
  AiTokenUsage? get totalTokenUsage {
    AiTokenUsage? acc;
    for (final msg in messages) {
      final u = msg.usage;
      if (u != null && !u.isEmpty) {
        acc = acc == null ? u : (acc + u);
      }
    }
    return acc;
  }

  AiConversation copyWith({
    String? title,
    int? updatedAtEpochMs,
    List<AiMessage>? messages,
  }) =>
      AiConversation(
        id: id,
        title: title ?? this.title,
        createdAtEpochMs: createdAtEpochMs,
        updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
        messages: messages ?? this.messages,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        'createdAtEpochMs': createdAtEpochMs,
        'updatedAtEpochMs': updatedAtEpochMs,
        'messages': messages.map((m) => m.toJson()).toList(growable: false),
      };

  factory AiConversation.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'];
    final msgs = <AiMessage>[];
    if (rawMsgs is List) {
      for (final item in rawMsgs) {
        if (item is Map) {
          msgs.add(AiMessage.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return AiConversation(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '新对话',
      createdAtEpochMs: (json['createdAtEpochMs'] as num?)?.toInt() ?? 0,
      updatedAtEpochMs: (json['updatedAtEpochMs'] as num?)?.toInt() ?? 0,
      messages: msgs,
    );
  }
}

/// 流式响应统一增量事件。
sealed class AiStreamChunk {
  const AiStreamChunk();
}

final class AiContentDelta extends AiStreamChunk {
  const AiContentDelta(this.text);
  final String text;
}

final class AiReasoningDelta extends AiStreamChunk {
  const AiReasoningDelta(this.text);
  final String text;
}

final class AiToolCallDelta extends AiStreamChunk {
  const AiToolCallDelta({
    required this.index,
    this.id,
    this.name,
    this.argumentsFragment,
  });

  final int index;
  final String? id;
  final String? name;
  final String? argumentsFragment;
}

final class AiUsageDelta extends AiStreamChunk {
  const AiUsageDelta({
    this.promptTokens,
    this.completionTokens,
    this.reasoningTokens,
    this.totalTokens,
  });

  final int? promptTokens;
  final int? completionTokens;
  final int? reasoningTokens;
  final int? totalTokens;
}

final class AiFinishChunk extends AiStreamChunk {
  const AiFinishChunk(this.finishReason);
  final String finishReason;
}
