import 'dart:async';
import 'dart:convert';

import '../feature_flags.dart';
import 'ai_config.dart';
import 'ai_models.dart';
import 'ai_tool_output_limiter.dart';
import 'ai_tool_registry.dart';
import 'ai_transport.dart';
import 'openai_sse_parser.dart';

/// 单次工具执行返回值（含回传给模型的 JSON 字符串、给 UI 展示的简短摘要，以及可选提案对象）。
class AiToolExecutionResult {
  const AiToolExecutionResult({
    required this.outputJson,
    required this.summary,
    this.isError = false,
    this.proposal,
  });

  final String outputJson;
  final String summary;
  final bool isError;
  final AiActionProposal? proposal;
}

/// 由外层（如 `AiAcademicToolBridge`）实现的工具执行接口。
abstract class AiToolExecutor {
  Future<AiToolExecutionResult> executeTool(
    String name,
    Map<String, dynamic> arguments,
  );

  /// 当模型不支持 Function Calling 时，提供精简只读上下文摘要以支持降级问答。
  Future<String> buildFallbackContextSnapshot();
}

/// 系统提示词所需的运行时上下文（按隐私开关默认脱敏学号与姓名）。
///
/// 服务商的提示词缓存按前缀精确匹配，因此 [buildSystemPrompt] 只包含同一天内保持稳定的内容
/// （静态准则在前、会话上下文在后）；分钟级时间与当前页面等易变信息由 [buildTurnNote]
/// 生成并附在最后一条用户消息之后，不破坏系统提示词与历史消息的缓存前缀。
class AiSystemContext {
  const AiSystemContext({
    required this.todayText,
    required this.schoolName,
    required this.isDemoMode,
    required this.activeTermId,
    required this.currentWeek,
    this.clockText = '',
    this.studentIdentityLine = '',
    this.currentPageLabel = '',
    this.grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  });

  /// 今天的日期与星期（如 `2026-11-22（周日）`），同一天内保持不变。
  final String todayText;

  /// 当前时刻（如 `10:00`），仅用于 [buildTurnNote]。
  final String clockText;
  final String schoolName;
  final bool isDemoMode;
  final String activeTermId;
  final int? currentWeek;
  final String studentIdentityLine;
  final String currentPageLabel;
  final bool grabCourseEnabled;

  /// 用户消息末尾系统附注的固定前缀（系统提示词中会向模型说明其含义）。
  static const String turnNotePrefix = '[系统附注';

  String buildSystemPrompt({String? fallbackSnapshot}) {
    final buf = StringBuffer()
      ..writeln('你是 CourseLens 高校教务客户端内置的 AI 教务助手，专业、克制、严谨，默认使用简体中文作答。')
      ..writeln()
      ..writeln('【行为准则】')
      ..writeln('1. 事实严谨：课表、成绩、考试、培养方案、空教室与选课余量一律以工具返回的真实数据为准，绝不编造任何课程、成绩或时间。')
      ..writeln('2. 数学严谨：凡涉及 GPA 模拟或目标绩点反推，必须调用 `simulate_gpa` 工具；凡涉及选课冲突判断，必须依据工具检测结果说明。')
      ..writeln(
        grabCourseEnabled
            ? '3. 安全红线：选课、退课、加入抢课队列、添加自定义课程与导出日历只能调用 `propose_*` 工具生成确认卡片，严禁宣称已替用户直接完成提交，务必提示用户点击下方卡片确认。'
            : '3. 安全红线：选课、退课、添加自定义课程与导出日历只能调用 `propose_*` 工具生成确认卡片，严禁宣称已替用户直接完成提交，务必提示用户点击下方卡片确认。',
      )
      ..writeln('4. 排版简洁：善用清晰的 Markdown 列表与精炼表格展示对比信息，结论先行，避免冗长套话。')
      ..writeln('5. 高效取数：回答需要多项教务数据时，请在同一轮内一次性发起多个只读工具调用，避免逐个往返。')
      ..writeln('6. 截断感知：工具结果中出现 `*_truncated` 字段，表示对应列表因长度限制只返回了前 returned 条（共 total 条）；需要其余数据时请改用更精确的筛选参数重新查询，切勿把不完整的列表当作全部数据下结论。')
      ..writeln('7. 多模态批量日程识别：当用户上传纸质实验课表照片、群排班截图或输入包含 ≥2 条日程的通知文本时，请完整提取每条课程的名称、星期、起止节次、周次、地点与教师，优先调用一次 `propose_batch_add_custom_courses` 生成单张合并确认卡片，而非分多次调用单条添课。')
      ..writeln()
      ..writeln('【会话上下文】')
      ..writeln('- 今天：${todayText.trim()}')
      ..writeln(
        '- 运行模式：${isDemoMode ? "离线演示沙盒（Demo 数据）" : "真实高校教务已连接"}',
      )
      ..writeln('- 学校：${schoolName.trim().isEmpty ? "未命名高校" : schoolName.trim()}')
      ..writeln(
        '- 当前学期：${activeTermId.trim().isEmpty ? "默认学期" : activeTermId.trim()}'
        '${currentWeek != null ? "（第 $currentWeek 教学周）" : ""}',
      );
    if (studentIdentityLine.trim().isNotEmpty) {
      buf.writeln('- 学生信息：${studentIdentityLine.trim()}');
    }
    buf.writeln(
      '- 用户消息末尾以「$turnNotePrefix」开头的内容由客户端自动附加，用于提供当前时刻与用户所在页面，并非用户输入，无需回应或复述。',
    );

    if (fallbackSnapshot != null && fallbackSnapshot.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('【当前只读教务数据快照（本轮未启用工具调用）】')
        ..writeln(fallbackSnapshot.trim());
    }
    return buf.toString();
  }

  /// 生成附在最后一条用户消息之后的实时上下文附注；无可附加信息时返回空串。
  String buildTurnNote() {
    final parts = <String>[
      if (clockText.trim().isNotEmpty)
        '当前时间 ${todayText.trim()} ${clockText.trim()}',
      if (currentPageLabel.trim().isNotEmpty)
        '用户当前所在视图：${currentPageLabel.trim()}',
    ];
    if (parts.isEmpty) return '';
    return '$turnNotePrefix｜非用户输入，无需回应或复述] ${parts.join('；')}';
  }
}

/// 单轮对话流式回调。
class AiAgentCallbacks {
  const AiAgentCallbacks({
    this.onContentDelta,
    this.onReasoningDelta,
    this.onToolStart,
    this.onToolFinish,
    this.onProposalCreated,
    this.onUsageUpdated,
    this.onNotice,
    this.onQuirksLearned,
  });

  final void Function(String delta)? onContentDelta;
  final void Function(String delta)? onReasoningDelta;
  final void Function(AiToolExecutionTrace trace)? onToolStart;
  final void Function(AiToolExecutionTrace trace)? onToolFinish;
  final void Function(AiActionProposal proposal)? onProposalCreated;
  final void Function(AiTokenUsage usage)? onUsageUpdated;

  /// 当前应展示的完整提示文案（多条以换行拼接；可能包含「正在自动重试」等临时提示）。
  final void Function(String notice)? onNotice;

  /// 探明当前端点/模型不接受某个请求参数并完成降级时回调，供上层缓存以免后续每轮重复失败。
  final void Function(AiRequestQuirks quirks)? onQuirksLearned;
}

/// 单轮多步 Tool-Calling 编排最终结果。
class AiAgentTurnResult {
  AiAgentTurnResult({
    required this.content,
    required this.reasoningContent,
    required List<AiToolExecutionTrace> toolTraces,
    required List<AiActionProposal> proposals,
    this.usage,
    this.noticeMessage = '',
    this.finishReason = '',
    this.wasCancelled = false,
  })  : toolTraces = List.unmodifiable(toolTraces),
        proposals = List.unmodifiable(proposals);

  final String content;
  final String reasoningContent;
  final List<AiToolExecutionTrace> toolTraces;
  final List<AiActionProposal> proposals;
  final AiTokenUsage? usage;
  final String noticeMessage;

  /// 最终一轮模型返回的 `finish_reason`（如 `stop` / `length` / `content_filter`），未知时为空串。
  final String finishReason;
  final bool wasCancelled;
}

/// 纯 Dart 多轮 Function Calling 编排器。
class AiAgentRunner {
  AiAgentRunner({
    required AiTransport transport,
    required AiToolExecutor toolExecutor,
    this.maxToolRounds = 6,
    this.maxToolOutputChars = 14000,
    this.maxParallelTools = 3,
    this.maxTransientRetries = 2,
    int Function()? nowMsProvider,
    Future<void> Function(Duration delay)? retryDelay,
  })  : _transport = transport,
        _toolExecutor = toolExecutor,
        _nowMs = nowMsProvider ?? (() => DateTime.now().millisecondsSinceEpoch),
        _retryDelay = retryDelay ?? ((delay) => Future<void>.delayed(delay));

  /// 历史窗口上限与滑动步长：窗口起点只按步长整档前移，使相邻多轮请求共享稳定的缓存前缀。
  static const int historyWindowMaxMessages = 24;
  static const int historyWindowStep = 8;

  /// 随请求上传原图的最近「带图用户消息」条数，更早的图片以文字占位。
  static const int maxImageBearingUserMessages = 2;

  /// 服务端 `Retry-After` 超过该时长时不再自动等待重试，直接把错误交给用户。
  static const int maxHonoredRetryAfterMs = 10000;

  /// 旧版本在用户停止生成时写入助手正文的占位文本（不应作为助手原话回传给模型）。
  static const String legacyStoppedPlaceholder = '已停止生成。';

  static const String toolFallbackNotice = '当前模型不支持工具调用，已自动降级为只读快照问答模式。';
  static const String reasoningFallbackNotice =
      '当前模型不支持显式指定思考等级参数，已自动按模型默认模式继续回答。';
  static const String lengthTruncatedNotice = '回复因达到输出长度上限被截断，可发送「继续」让我接着回答。';
  static const String contentFilteredNotice = '回复被模型服务商的内容安全策略中断，内容可能不完整。';

  static const List<int> _transientBackoffScheduleMs = <int>[800, 2400];

  final AiTransport _transport;
  final AiToolExecutor _toolExecutor;
  final int maxToolRounds;
  final int maxToolOutputChars;

  /// 同一轮内连续的只读工具最多并发执行的个数。
  final int maxParallelTools;

  /// 单次请求遇到限流或 5xx 时的最大自动重试次数。
  final int maxTransientRetries;
  final int Function() _nowMs;
  final Future<void> Function(Duration delay) _retryDelay;

  /// 规范化后历史消息的窗口起点（≤ [historyWindowMaxMessages] 条时全取）。
  static int historyWindowStart(int length) {
    if (length <= historyWindowMaxMessages) return 0;
    return ((length - historyWindowMaxMessages - 1) ~/ historyWindowStep + 1) *
        historyWindowStep;
  }

  Future<AiAgentTurnResult> runTurn({
    required AiEndpointProfile profile,
    required String apiKey,
    required List<AiMessage> history,
    required AiSystemContext systemContext,
    required AiCancelToken cancelToken,
    AiThinkingLevel thinkingLevel = AiThinkingLevel.auto,
    AiRequestQuirks initialQuirks = AiRequestQuirks.standard,
    AiAgentCallbacks callbacks = const AiAgentCallbacks(),
  }) async {
    var quirks = initialQuirks;
    var skipToolsThisTurn = false;
    final notices = <String>[];

    String composeNotice([String transient = '']) => <String>[
          ...notices,
          if (transient.isNotEmpty) transient,
        ].join('\n');

    void addNotice(String text) {
      if (!notices.contains(text)) notices.add(text);
      callbacks.onNotice?.call(composeNotice());
    }

    void learn(AiRequestQuirks next) {
      quirks = next;
      callbacks.onQuirksLearned?.call(next);
    }

    var systemPrompt = systemContext.buildSystemPrompt();
    if (!quirks.allowTools) {
      // 已探明该模型不支持工具调用：直接进入只读快照模式，不再先发一次必然失败的请求。
      final snapshot = await _toolExecutor.buildFallbackContextSnapshot();
      systemPrompt = systemContext.buildSystemPrompt(fallbackSnapshot: snapshot);
      addNotice(toolFallbackNotice);
    }
    if (!quirks.sendReasoningEffort && thinkingLevel != AiThinkingLevel.auto) {
      addNotice(reasoningFallbackNotice);
    }

    final wireMessages = _buildInitialWireMessages(
      profile: profile,
      systemPrompt: systemPrompt,
      history: history,
      turnNote: systemContext.buildTurnNote(),
    );
    final toolsPayload = AiToolRegistry.toOpenAiToolsJson(
      grabCourseEnabled: systemContext.grabCourseEnabled,
    );

    final contentBuffer = StringBuffer();
    final reasoningBuffer = StringBuffer();
    final traces = <AiToolExecutionTrace>[];
    final proposals = <AiActionProposal>[];
    var observedReasoningInTurn = false;
    var finishReason = '';
    AiTokenUsage? accumulatedServerUsage;

    AiTokenUsage? resolveFinalUsage() {
      if (accumulatedServerUsage != null && !accumulatedServerUsage.isEmpty) {
        return accumulatedServerUsage;
      }
      if (contentBuffer.isEmpty && reasoningBuffer.isEmpty) {
        return null;
      }
      var imageCount = 0;
      final promptBuf = StringBuffer(systemPrompt);
      for (final m in history) {
        promptBuf.write(m.content);
        imageCount += m.attachments.where((a) => a.hasImageData).length;
      }
      for (final t in traces) {
        promptBuf.write(t.summary);
      }
      return AiTokenUsage.estimate(
        promptText: promptBuf.toString(),
        completionText: contentBuffer.toString(),
        reasoningText: reasoningBuffer.toString(),
        imageCount: imageCount,
      );
    }

    AiAgentTurnResult buildResult({required bool wasCancelled}) =>
        AiAgentTurnResult(
          content: contentBuffer.toString(),
          reasoningContent: reasoningBuffer.toString(),
          toolTraces: traces,
          proposals: proposals,
          usage: resolveFinalUsage(),
          noticeMessage: composeNotice(),
          finishReason: finishReason,
          wasCancelled: wasCancelled,
        );

    var round = 0;
    var transientRetries = 0;
    while (round <= maxToolRounds) {
      if (cancelToken.isCancelled) {
        return buildResult(wasCancelled: true);
      }

      final request = AiChatRequest(
        baseUrl: profile.baseUrl,
        apiKey: apiKey,
        model: profile.model,
        messages: wireMessages,
        tools: (quirks.allowTools && !skipToolsThisTurn && round < maxToolRounds)
            ? toolsPayload
            : const <Map<String, Object?>>[],
        temperature: profile.temperature,
        maxTokens: profile.maxTokens,
        thinkingLevel:
            quirks.sendReasoningEffort ? thinkingLevel : AiThinkingLevel.auto,
        includeUsage: quirks.includeStreamUsage,
        sendTemperature: quirks.sendTemperature,
        useMaxCompletionTokens: quirks.useMaxCompletionTokens,
        stream: true,
      );

      final roundContent = StringBuffer();
      final roundReasoning = StringBuffer();
      final toolAccumulator = AiToolCallAccumulator();
      AiTokenUsage? roundUsage;
      var roundFinishReason = '';

      try {
        await for (final chunk in _transport.streamChatCompletion(
          request: request,
          cancelToken: cancelToken,
        )) {
          if (cancelToken.isCancelled) {
            if (roundUsage != null) {
              accumulatedServerUsage = accumulatedServerUsage == null
                  ? roundUsage
                  : (accumulatedServerUsage + roundUsage);
            }
            return buildResult(wasCancelled: true);
          }
          switch (chunk) {
            case AiContentDelta(:final text):
              roundContent.write(text);
              contentBuffer.write(text);
              callbacks.onContentDelta?.call(text);
            case AiReasoningDelta(:final text):
              observedReasoningInTurn = true;
              if (roundReasoning.isEmpty && reasoningBuffer.isNotEmpty) {
                reasoningBuffer.write('\n\n');
                callbacks.onReasoningDelta?.call('\n\n');
              }
              roundReasoning.write(text);
              reasoningBuffer.write(text);
              callbacks.onReasoningDelta?.call(text);
            case AiToolCallDelta():
              toolAccumulator.addDelta(chunk);
            case AiUsageDelta(
                :final promptTokens,
                :final completionTokens,
                :final reasoningTokens,
                :final totalTokens,
              ):
              final p = promptTokens ?? roundUsage?.promptTokens ?? 0;
              final c = completionTokens ?? roundUsage?.completionTokens ?? 0;
              final r = reasoningTokens ?? roundUsage?.reasoningTokens ?? 0;
              final t = totalTokens ?? (p + c);
              roundUsage = AiTokenUsage(
                promptTokens: p,
                completionTokens: c,
                reasoningTokens: r,
                totalTokens: t,
              );
              final previewTotal = accumulatedServerUsage == null
                  ? roundUsage
                  : (accumulatedServerUsage + roundUsage);
              callbacks.onUsageUpdated?.call(previewTotal);
            case AiFinishChunk(finishReason: final reason):
              roundFinishReason = reason;
          }
        }
      } on AiTransportException catch (error) {
        if (error.isCancelled || cancelToken.isCancelled) {
          return buildResult(wasCancelled: true);
        }
        // 仅当本次请求尚未产出任何内容时才允许降级或自动重试，避免重复输出已展示的文本。
        final roundHasOutput = roundContent.isNotEmpty ||
            roundReasoning.isNotEmpty ||
            !toolAccumulator.isEmpty;
        if (!roundHasOutput) {
          if (error.isStreamOptionsUnsupported && quirks.includeStreamUsage) {
            learn(quirks.copyWith(includeStreamUsage: false));
            continue;
          }
          if (error.isTemperatureUnsupported && quirks.sendTemperature) {
            learn(quirks.copyWith(sendTemperature: false));
            continue;
          }
          if (error.isMaxTokensParamUnsupported &&
              !quirks.useMaxCompletionTokens &&
              (profile.maxTokens ?? 0) > 0) {
            learn(quirks.copyWith(useMaxCompletionTokens: true));
            continue;
          }
          if (error.isReasoningUnsupported &&
              quirks.sendReasoningEffort &&
              thinkingLevel != AiThinkingLevel.auto) {
            learn(quirks.copyWith(sendReasoningEffort: false));
            addNotice(reasoningFallbackNotice);
            continue;
          }
          if (error.isToolUnsupported && request.tools.isNotEmpty) {
            // 自动降级：关闭 tools 并注入只读快照后重试一次。
            final snapshot = await _toolExecutor.buildFallbackContextSnapshot();
            systemPrompt = systemContext.buildSystemPrompt(
              fallbackSnapshot: snapshot,
            );
            wireMessages[0] = <String, Object?>{
              'role': 'system',
              'content': systemPrompt,
            };
            // 带原图的请求使用多段 content。拒绝这种组合不能证明纯文本请求也不支持工具。
            if (request.messages.any((m) => m['content'] is List)) {
              skipToolsThisTurn = true;
              addNotice('当前带图请求无法使用工具，本轮已改用只读快照回答。');
            } else {
              learn(quirks.copyWith(allowTools: false));
              addNotice(toolFallbackNotice);
            }
            continue;
          }
          if (error.isTransientServerError &&
              transientRetries < maxTransientRetries) {
            final waitMs = _transientBackoffMs(
              transientRetries,
              error.retryAfterMs,
            );
            if (waitMs != null) {
              transientRetries += 1;
              callbacks.onNotice?.call(
                composeNotice(
                  '模型服务暂时繁忙（HTTP ${error.statusCode}），'
                  '正在自动重试（$transientRetries/$maxTransientRetries）…',
                ),
              );
              final cancelledWhileWaiting = await _waitOrCancel(
                Duration(milliseconds: waitMs),
                cancelToken,
              );
              callbacks.onNotice?.call(composeNotice());
              if (cancelledWhileWaiting) {
                return buildResult(wasCancelled: true);
              }
              continue;
            }
          }
        }
        if (error.isVisionUnsupported) {
          throw AiTransportException(
            '当前模型不支持图片输入（Vision），请切换为支持视觉理解的多模态模型（如 gpt-4.1-mini、gemini-2.5-flash 等）。\n(${error.message})',
            statusCode: error.statusCode,
            isVisionUnsupported: true,
          );
        }
        rethrow;
      }

      transientRetries = 0;
      if (roundUsage != null && !roundUsage.isEmpty) {
        accumulatedServerUsage = accumulatedServerUsage == null
            ? roundUsage
            : (accumulatedServerUsage + roundUsage);
        callbacks.onUsageUpdated?.call(accumulatedServerUsage);
      }

      final toolCalls = toolAccumulator.finalize();
      if (toolCalls.isEmpty) {
        finishReason = roundFinishReason;
        break;
      }

      // 将助手的 tool_calls 消息写入后续上下文（对 DeepSeek Thinking Mode 等服务商保留本轮原始 reasoning_content）。
      final assistantToolMsg = <String, Object?>{
        'role': 'assistant',
        'content': roundContent.isEmpty ? null : roundContent.toString(),
        'tool_calls': toolCalls
            .map((t) => t.toOpenAiJson())
            .toList(growable: false),
      };
      if (profile.preservesReasoningContent &&
          (roundReasoning.isNotEmpty ||
              observedReasoningInTurn ||
              profile.model.trim().toLowerCase().contains('reasoner'))) {
        assistantToolMsg['reasoning_content'] = roundReasoning.toString();
      }
      wireMessages.add(assistantToolMsg);

      // 执行本轮全部工具：连续的只读工具按批并发，提案类与选课目录类工具逐个串行；
      // role=tool 消息始终按 tool_calls 的原始顺序回填。
      final outputs = List<String>.filled(toolCalls.length, '');
      final batchLimit = maxParallelTools < 1 ? 1 : maxParallelTools;
      var index = 0;
      while (index < toolCalls.length) {
        if (cancelToken.isCancelled) {
          return buildResult(wasCancelled: true);
        }
        var end = index + 1;
        if (AiToolRegistry.isParallelSafe(toolCalls[index].name)) {
          while (end < toolCalls.length &&
              end - index < batchLimit &&
              AiToolRegistry.isParallelSafe(toolCalls[end].name)) {
            end += 1;
          }
        }
        final batchOutputs = await Future.wait(<Future<String>>[
          for (var k = index; k < end; k++)
            _executeToolCall(
              toolCalls[k],
              traces: traces,
              proposals: proposals,
              callbacks: callbacks,
            ),
        ]);
        for (var k = index; k < end; k++) {
          outputs[k] = batchOutputs[k - index];
        }
        index = end;
      }
      for (var k = 0; k < toolCalls.length; k++) {
        wireMessages.add(<String, Object?>{
          'role': 'tool',
          'tool_call_id': toolCalls[k].id,
          'content': outputs[k],
        });
      }
      round += 1;
    }

    final normalizedFinish = finishReason.trim().toLowerCase();
    if ((normalizedFinish == 'length' || normalizedFinish == 'max_tokens') &&
        contentBuffer.toString().trim().isNotEmpty) {
      addNotice(lengthTruncatedNotice);
    } else if (normalizedFinish == 'content_filter') {
      addNotice(contentFilteredNotice);
    }

    final finalUsage = resolveFinalUsage();
    if (finalUsage != null) {
      callbacks.onUsageUpdated?.call(finalUsage);
    }

    return buildResult(wasCancelled: cancelToken.isCancelled);
  }

  /// 执行单个工具调用并返回回填给模型的（已限幅）输出；内部吞掉全部异常并转为错误结果。
  Future<String> _executeToolCall(
    AiToolCall call, {
    required List<AiToolExecutionTrace> traces,
    required List<AiActionProposal> proposals,
    required AiAgentCallbacks callbacks,
  }) async {
    final startedAt = _nowMs();
    final startTrace = AiToolExecutionTrace(
      callId: call.id,
      toolName: call.name,
      displayLabel: AiToolRegistry.labelFor(call.name),
      isRunning: true,
    );
    traces.add(startTrace);
    callbacks.onToolStart?.call(startTrace);

    Map<String, dynamic> parsedArgs = const <String, dynamic>{};
    String? parseError;
    try {
      final decoded = jsonDecode(call.argumentsJson);
      if (decoded is Map) {
        parsedArgs = Map<String, dynamic>.from(decoded);
      }
    } on FormatException catch (e) {
      parseError = '工具参数 JSON 解析失败：${e.message}';
    }

    AiToolExecutionResult execResult;
    if (parseError != null) {
      execResult = AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{'error': parseError}),
        summary: parseError,
        isError: true,
      );
    } else {
      try {
        execResult = await _toolExecutor.executeTool(call.name, parsedArgs);
      } catch (error) {
        execResult = AiToolExecutionResult(
          outputJson: jsonEncode(<String, Object?>{
            'error': '工具执行异常：$error',
          }),
          summary: '执行失败：$error',
          isError: true,
        );
      }
    }

    final elapsed = (_nowMs() - startedAt).clamp(0, 600000);
    final finishedTrace = startTrace.copyWith(
      summary: execResult.summary,
      isRunning: false,
      isError: execResult.isError,
      durationMs: elapsed,
    );
    // 并发执行时完成顺序不定，按对象定位自己的轨迹槽位而非假定其位于末尾。
    final slot = traces.indexWhere((t) => identical(t, startTrace));
    if (slot >= 0) {
      traces[slot] = finishedTrace;
    }
    callbacks.onToolFinish?.call(finishedTrace);

    final proposal = execResult.proposal;
    if (proposal != null) {
      proposals.add(proposal);
      callbacks.onProposalCreated?.call(proposal);
    }

    return AiToolOutputLimiter.limit(execResult.outputJson, maxToolOutputChars);
  }

  /// 计算第 [attemptIndex] 次自动重试前的等待毫秒数；返回 `null` 表示不应自动重试。
  int? _transientBackoffMs(int attemptIndex, int? retryAfterMs) {
    final base = attemptIndex < _transientBackoffScheduleMs.length
        ? _transientBackoffScheduleMs[attemptIndex]
        : _transientBackoffScheduleMs.last;
    if (retryAfterMs == null) return base;
    if (retryAfterMs > maxHonoredRetryAfterMs) return null;
    return retryAfterMs > base ? retryAfterMs : base;
  }

  /// 等待 [delay]，期间若被取消则立即返回 `true`。
  Future<bool> _waitOrCancel(Duration delay, AiCancelToken cancelToken) async {
    if (cancelToken.isCancelled) return true;
    final cancelled = Completer<void>();
    void onCancel() {
      if (!cancelled.isCompleted) cancelled.complete();
    }

    cancelToken.addListener(onCancel);
    try {
      await Future.any<void>(<Future<void>>[
        _retryDelay(delay),
        cancelled.future,
      ]);
    } finally {
      cancelToken.removeListener(onCancel);
    }
    return cancelToken.isCancelled;
  }

  /// 将可见历史规范化为严格 user/assistant 交替、以 user 开头的线上消息序列。
  List<Map<String, Object?>> _buildInitialWireMessages({
    required AiEndpointProfile profile,
    required String systemPrompt,
    required List<AiMessage> history,
    required String turnNote,
  }) {
    final out = <Map<String, Object?>>[
      <String, Object?>{'role': 'system', 'content': systemPrompt},
    ];

    // 按原始用户消息分配图片预算，避免连续失败的回复被过滤后合并多轮原图。
    final imageCarriers = history.reversed
        .where((m) =>
            m.role == AiRole.user && m.attachments.any((a) => a.hasImageData))
        .take(maxImageBearingUserMessages)
        .toSet();
    final entries = <_HistoryEntry>[];
    for (final msg in history) {
      final text = msg.content.trim().isEmpty ? '' : msg.content;
      final last = entries.isEmpty ? null : entries.last;
      if (msg.role == AiRole.user) {
        if (text.isEmpty && msg.attachments.isEmpty) continue;
        final attachments = msg.attachments.isEmpty || imageCarriers.contains(msg)
            ? msg.attachments
            : [
                for (final a in msg.attachments)
                  a.hasImageData ? a.copyWithoutData() : a,
              ];
        if (last != null && last.isUser) {
          last.absorbUser(text, attachments);
        } else {
          entries.add(_HistoryEntry.user(text, attachments));
        }
      } else if (msg.role == AiRole.assistant) {
        if (text.isEmpty || msg.content.trim() == legacyStoppedPlaceholder) {
          continue;
        }
        if (last != null && !last.isUser) {
          last.absorbAssistant(text, msg.reasoningContent);
        } else {
          entries.add(_HistoryEntry.assistant(text, msg.reasoningContent));
        }
      }
    }

    // 分段滑动窗口，并保证窗口首条为 user。
    var start = historyWindowStart(entries.length);
    while (start < entries.length && !entries[start].isUser) {
      start += 1;
    }

    final preserveReasoning = profile.preservesReasoningContent;
    for (var i = start; i < entries.length; i++) {
      final entry = entries[i];
      if (!entry.isUser) {
        final wire = <String, Object?>{
          'role': AiRole.assistant.name,
          'content': entry.text,
        };
        if (preserveReasoning && entry.reasoning.isNotEmpty) {
          wire['reasoning_content'] = entry.reasoning;
        }
        out.add(wire);
        continue;
      }

      final images = entry.attachments.where((a) => a.hasImageData);
      final omitted = entry.attachments.where((a) => !a.hasImageData);
      var text = entry.text;
      if (omitted.isNotEmpty) {
        final placeholder = '[本条消息附带的图片（${omitted.map((a) => a.name).join("、")}）'
            '原图已省略；如需再次查看请让用户重新发送]';
        text = text.isEmpty ? placeholder : '$text\n$placeholder';
      }
      // 实时附注只跟随最后一条用户消息，且始终位于其末尾（图片之后），
      // 这样下一轮去掉附注后，该消息的正文与图片仍能命中缓存前缀。
      final note = i == entries.length - 1 ? turnNote : '';

      final Object wireContent;
      if (images.isNotEmpty) {
        wireContent = <Map<String, Object?>>[
          <String, Object?>{
            'type': 'text',
            'text': text.isEmpty ? '请查看并分析附带的图片。' : text,
          },
          for (final att in images)
            <String, Object?>{
              'type': 'image_url',
              'image_url': <String, Object?>{'url': att.dataUrl},
            },
          if (note.isNotEmpty)
            <String, Object?>{'type': 'text', 'text': note},
        ];
      } else if (note.isEmpty) {
        wireContent = text;
      } else {
        wireContent = text.isEmpty ? note : '$text\n\n$note';
      }
      out.add(<String, Object?>{
        'role': AiRole.user.name,
        'content': wireContent,
      });
    }
    return out;
  }
}

/// 规范化历史时使用的可合并消息条目。
class _HistoryEntry {
  _HistoryEntry.user(this.text, List<AiImageAttachment> attachments)
      : isUser = true,
        reasoning = '',
        attachments = List<AiImageAttachment>.of(attachments);

  _HistoryEntry.assistant(this.text, this.reasoning)
      : isUser = false,
        attachments = <AiImageAttachment>[];

  final bool isUser;
  String text;
  String reasoning;
  final List<AiImageAttachment> attachments;

  void absorbUser(String moreText, List<AiImageAttachment> moreAttachments) {
    if (moreText.isNotEmpty) {
      text = text.isEmpty ? moreText : '$text\n\n$moreText';
    }
    attachments.addAll(moreAttachments);
  }

  void absorbAssistant(String moreText, String moreReasoning) {
    text = '$text\n\n$moreText';
    if (moreReasoning.isNotEmpty) reasoning = moreReasoning;
  }
}
