import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import 'ai_academic_tool_bridge.dart';
import 'app_controller.dart';

/// 独立 AI 教务助手状态控制器（与 [AppController] 解耦通知，确保 60fps 流式输出零全树重绘）。
class AiController extends ChangeNotifier {
  AiController({
    required AppController app,
    required PreferencesStore preferences,
    required SecureStore secureStore,
    required DateTime Function() nowProvider,
    AiTransport? transport,
  })  : _app = app,
        _prefs = preferences,
        _nowProvider = nowProvider,
        _transport = transport ?? createPlatformAiTransport(),
        _keyVault = CredentialVault(
          store: secureStore,
          service: 'dev.courselens.ai_keys',
        ),
        _toolBridge = AiAcademicToolBridge(app) {
    _profiles = _prefs.loadAiProfiles();
    _activeProfileId = _resolveInitialActiveProfileId();
    _sendStudentIdentity = _prefs.aiSendStudentIdentity;
    _thinkingLevel = _prefs.aiThinkingLevel;
    _showTokenUsage = _prefs.aiShowTokenUsage;
    _loadScopeConversations(_app.activeStorageScopeKey);
  }

  final AppController _app;
  final PreferencesStore _prefs;
  final DateTime Function() _nowProvider;
  final AiTransport _transport;
  final CredentialVault _keyVault;
  final AiAcademicToolBridge _toolBridge;

  // 配置档与连接探测状态
  List<AiEndpointProfile> _profiles = const <AiEndpointProfile>[];
  String _activeProfileId = '';
  bool _sendStudentIdentity = false;
  AiThinkingLevel _thinkingLevel = AiThinkingLevel.auto;
  bool _showTokenUsage = false;
  bool isTestingConnection = false;
  AiConnectionTestResult? lastConnectionTest;
  List<String> fetchedModels = const <String>[];
  String? configNotice;
  String? configError;

  // 会话与流式状态
  String _currentScopeKey = 'demo';
  List<AiConversation> _conversations = const <AiConversation>[];
  String _activeConversationId = '';
  bool isGenerating = false;
  AiCancelToken? _activeCancelToken;
  int _idCounter = 0;

  /// 用户停止生成且尚无正文时展示的界面提示（仅存入 `noticeMessage`，不进入助手正文）。
  static const String stoppedNotice = '已停止生成。';

  /// 各端点/模型在本次运行内已探明的请求参数兼容性（仅存内存，不落盘）。
  final Map<String, AiRequestQuirks> _quirksByEndpoint =
      <String, AiRequestQuirks>{};

  List<AiEndpointProfile> get profiles => _profiles;
  String get activeProfileId => _activeProfileId;
  bool get sendStudentIdentity => _sendStudentIdentity;
  AiThinkingLevel get thinkingLevel => _thinkingLevel;
  bool get showTokenUsage => _showTokenUsage;
  bool get webRememberAiApiKey => _prefs.webRememberAiApiKey;

  AiEndpointProfile? get activeProfile {
    if (_profiles.isEmpty) return null;
    return _profiles.where((p) => p.id == _activeProfileId).firstOrNull ??
        _profiles.first;
  }

  bool get isConfigured {
    final profile = activeProfile;
    if (profile == null) return false;
    return profile.baseUrl.isNotEmpty &&
        profile.model.isNotEmpty &&
        profile.hasStoredKeyOrOptional;
  }

  List<AiConversation> get conversations => _conversations;
  String get activeConversationId => _activeConversationId;

  AiConversation? get activeConversation =>
      _conversations.where((c) => c.id == _activeConversationId).firstOrNull;

  List<AiMessage> get activeMessages =>
      activeConversation?.messages ?? const <AiMessage>[];

  String _nextId(String prefix) {
    _idCounter += 1;
    return '${prefix}_${_nowProvider().millisecondsSinceEpoch}_$_idCounter';
  }

  String _resolveInitialActiveProfileId() {
    final stored = _prefs.aiActiveProfileId;
    if (stored.isNotEmpty && _profiles.any((p) => p.id == stored)) {
      return stored;
    }
    return _profiles.isNotEmpty ? _profiles.first.id : '';
  }

  /// 账号或演示模式切换时同步对话历史存储域。
  void syncScope(String scopeKey) {
    final clean = scopeKey.trim().isEmpty ? 'demo' : scopeKey.trim();
    if (_currentScopeKey == clean) return;
    stopGenerating();
    _loadScopeConversations(clean);
    notifyListeners();
  }

  void _loadScopeConversations(String scopeKey) {
    _currentScopeKey = scopeKey;
    _conversations = _prefs.loadAiConversations(scopeKey);
    _activeConversationId =
        _conversations.isNotEmpty ? _conversations.first.id : '';
  }

  Future<void> _persistConversations() async {
    await _prefs.saveAiConversations(_currentScopeKey, _conversations);
  }

  Future<String?> loadApiKeyForProfile(String profileId) async {
    if (profileId.trim().isEmpty) return null;
    try {
      final fromVault = await _keyVault.load('profile', profileId.trim());
      if (fromVault != null && fromVault.trim().isNotEmpty) {
        return fromVault.trim();
      }
    } catch (_) {
      // 回退检查 Web 显式 opt-in 存储（若已开启）。
    }
    if (kIsWeb && _prefs.webRememberAiApiKey) {
      return _prefs.getWebOptInAiApiKey(profileId.trim());
    }
    return null;
  }

  /// 新增或更新 BYOK 配置档（API Key 严格走系统安全存储，严禁明文写入 SharedPreferences）。
  Future<AiEndpointProfile?> saveProfile({
    String? existingId,
    required String presetId,
    required String name,
    required String baseUrl,
    required String model,
    String? apiKey,
    bool? requiresApiKey,
    double temperature = 0.4,
    int? maxTokens,
  }) async {
    configError = null;
    configNotice = null;
    final String normalizedUrl;
    try {
      normalizedUrl = AiEndpointProfile.normalizeBaseUrl(baseUrl);
    } on FormatException catch (e) {
      configError = e.message;
      notifyListeners();
      return null;
    }
    final cleanModel = model.trim();
    if (cleanModel.isEmpty) {
      configError = '请填写模型名称（例如 deepseek-chat / gpt-4.1-mini）';
      notifyListeners();
      return null;
    }

    final preset = AiProviderPresets.byId(presetId);
    final needKey = requiresApiKey ?? preset.requiresApiKey;
    final profileId = (existingId != null && existingId.trim().isNotEmpty)
        ? existingId.trim()
        : AiEndpointProfile.deriveId('$presetId|$normalizedUrl|$cleanModel');
    final previous = _profiles.where((p) => p.id == profileId).firstOrNull;
    final originChanged = previous != null &&
        AiEndpointProfile.originOf(previous.baseUrl) !=
            AiEndpointProfile.originOf(normalizedUrl);

    final providedKey = apiKey?.trim() ?? '';
    if (providedKey.isEmpty && originChanged && needKey) {
      configError = '检测到 API 端点主机已变更，为防止旧网关密钥泄露，请重新输入新端点的 API Key';
      notifyListeners();
      return null;
    }

    var keyPersisted = false;
    if (providedKey.isNotEmpty) {
      try {
        await _keyVault.save('profile', profileId, providedKey);
        keyPersisted = true;
      } catch (_) {
        keyPersisted = false;
      }
      if (kIsWeb && _prefs.webRememberAiApiKey) {
        await _prefs.putWebOptInAiApiKey(profileId, providedKey);
        keyPersisted = true;
      }
      if (!keyPersisted) {
        configError = '本机安全存储不可用，未能保存 API Key（严守安全红线，绝不降级明文落盘）';
        notifyListeners();
        return null;
      }
    } else if (originChanged) {
      // 跨原点切换为免密端点时，立即吊销旧网关密钥，避免残留凭据被复用。
      var revoked = true;
      try {
        await _keyVault.forget('profile', profileId);
      } catch (_) {
        revoked = false;
      }
      try {
        await _prefs.deleteWebOptInAiApiKey(profileId);
      } catch (_) {
        revoked = false;
      }
      if (!revoked &&
          ((await loadApiKeyForProfile(profileId)) ?? '').isNotEmpty) {
        configError = '无法清除旧端点的 API Key，为防止旧密钥被发送到新端点，已取消保存';
        notifyListeners();
        return null;
      }
    }

    final existingKey = keyPersisted
        ? providedKey
        : (originChanged ? '' : (await loadApiKeyForProfile(profileId) ?? ''));
    if (needKey && existingKey.isEmpty) {
      configError = '请填写该服务商的 API Key';
      notifyListeners();
      return null;
    }

    final keyHint = existingKey.isNotEmpty
        ? AiEndpointProfile.maskApiKeyHint(existingKey)
        : (originChanged ? '' : (previous?.keyHint ?? ''));

    final entry = AiEndpointProfile(
      id: profileId,
      name: name.trim().isEmpty ? preset.name : name.trim(),
      presetId: preset.id,
      baseUrl: normalizedUrl,
      model: cleanModel,
      keyHint: keyHint,
      requiresApiKey: needKey,
      temperature: temperature.clamp(0.0, 2.0),
      maxTokens: maxTokens,
      updatedAtEpochMs: _nowProvider().millisecondsSinceEpoch,
    );

    _profiles = <AiEndpointProfile>[
      entry,
      ..._profiles.where((p) => p.id != profileId),
    ];
    _activeProfileId = entry.id;
    _quirksByEndpoint.clear();
    await _prefs.saveAiProfiles(_profiles);
    await _prefs.setAiActiveProfileId(_activeProfileId);

    configNotice = '已保存并启用「${entry.displayTitle} · ${entry.model}」';
    notifyListeners();
    return entry;
  }

  Future<void> selectActiveProfile(String profileId) async {
    if (!_profiles.any((p) => p.id == profileId)) return;
    _activeProfileId = profileId;
    await _prefs.setAiActiveProfileId(profileId);
    notifyListeners();
  }

  Future<void> removeProfile(String profileId) async {
    try {
      await _keyVault.forget('profile', profileId);
    } catch (_) {}
    await _prefs.deleteWebOptInAiApiKey(profileId);
    _quirksByEndpoint.clear();
    _profiles =
        _profiles.where((p) => p.id != profileId).toList(growable: false);
    if (_activeProfileId == profileId) {
      _activeProfileId = _profiles.isNotEmpty ? _profiles.first.id : '';
      await _prefs.setAiActiveProfileId(_activeProfileId);
    }
    await _prefs.saveAiProfiles(_profiles);
    configNotice = '已删除 AI 配置档及其安全密钥';
    notifyListeners();
  }

  Future<void> updateSendStudentIdentity(bool enabled) async {
    _sendStudentIdentity = enabled;
    await _prefs.setAiSendStudentIdentity(enabled);
    notifyListeners();
  }

  Future<void> updateThinkingLevel(AiThinkingLevel level) async {
    if (_thinkingLevel == level) return;
    _thinkingLevel = level;
    // 模型可能只拒绝某一档思考等级：切换档位后重新允许尝试发送该参数。
    _quirksByEndpoint.updateAll(
      (_, quirks) => quirks.copyWith(sendReasoningEffort: true),
    );
    await _prefs.setAiThinkingLevel(level);
    notifyListeners();
  }

  Future<void> updateShowTokenUsage(bool enabled) async {
    if (_showTokenUsage == enabled) return;
    _showTokenUsage = enabled;
    await _prefs.setAiShowTokenUsage(enabled);
    notifyListeners();
  }

  Future<void> updateWebRememberAiApiKey(bool enabled) async {
    await _prefs.setWebRememberAiApiKey(enabled);
    if (enabled && kIsWeb) {
      for (final profile in _profiles) {
        final key = await loadApiKeyForProfile(profile.id);
        if (key != null && key.isNotEmpty) {
          await _prefs.putWebOptInAiApiKey(profile.id, key);
        }
      }
    }
    notifyListeners();
  }

  /// 测试端点连通性并尝试拉取 `/models` 列表。
  ///
  /// 严守防凭据泄露策略（CWE-522）：仅当待测 `baseUrl` 与 `fallbackProfileId`
  /// 已保存配置的原点（`scheme://host:port`）完全一致时，才允许复用已保存的 API Key。
  Future<AiConnectionTestResult> testConnection({
    required String baseUrl,
    String? apiKey,
    String? fallbackProfileId,
    String? preferredModel,
    bool? requiresApiKey,
  }) async {
    isTestingConnection = true;
    lastConnectionTest = null;
    configError = null;
    notifyListeners();

    final String normalizedBase;
    try {
      normalizedBase = AiEndpointProfile.normalizeBaseUrl(baseUrl);
    } on FormatException catch (e) {
      final result = AiConnectionTestResult(ok: false, message: e.message);
      lastConnectionTest = result;
      isTestingConnection = false;
      notifyListeners();
      return result;
    }

    var effectiveKey = apiKey?.trim() ?? '';
    if (effectiveKey.isEmpty &&
        fallbackProfileId != null &&
        fallbackProfileId.trim().isNotEmpty) {
      final stored = _profiles
          .where((p) => p.id == fallbackProfileId.trim())
          .firstOrNull;
      final storedOrigin =
          stored == null ? null : AiEndpointProfile.originOf(stored.baseUrl);
      final targetOrigin = AiEndpointProfile.originOf(normalizedBase);
      if (stored != null &&
          storedOrigin != null &&
          storedOrigin == targetOrigin) {
        effectiveKey = (await loadApiKeyForProfile(stored.id)) ?? '';
      } else if (stored != null &&
          storedOrigin != targetOrigin &&
          (requiresApiKey ?? !AiEndpointProfile.isLoopbackUri(Uri.parse(normalizedBase)))) {
        final blocked = AiConnectionTestResult(
          ok: false,
          message: 'API 端点主机已变更，安全策略禁止自动将旧网关密钥发往新主机，请重新输入 API Key',
        );
        lastConnectionTest = blocked;
        isTestingConnection = false;
        notifyListeners();
        return blocked;
      }
    }

    try {
      final result = await _transport.testConnectionAndFetchModels(
        baseUrl: normalizedBase,
        apiKey: effectiveKey,
        preferredModel: preferredModel,
      );
      lastConnectionTest = result;
      if (result.models.isNotEmpty) {
        fetchedModels = result.models;
      }
      return result;
    } finally {
      isTestingConnection = false;
      notifyListeners();
    }
  }

  // ── 会话管理 ──

  void startNewConversation() {
    stopGenerating();
    _quirksByEndpoint.clear();
    _activeConversationId = '';
    notifyListeners();
  }

  void selectConversation(String conversationId) {
    if (_activeConversationId == conversationId) return;
    stopGenerating();
    if (_conversations.any((c) => c.id == conversationId)) {
      _activeConversationId = conversationId;
      notifyListeners();
    }
  }

  Future<void> deleteConversation(String conversationId) async {
    if (_activeConversationId == conversationId) {
      stopGenerating();
    }
    _conversations = _conversations
        .where((c) => c.id != conversationId)
        .toList(growable: false);
    if (_activeConversationId == conversationId) {
      _activeConversationId =
          _conversations.isNotEmpty ? _conversations.first.id : '';
    }
    await _persistConversations();
    notifyListeners();
  }

  Future<void> clearAllConversations() async {
    stopGenerating();
    _conversations = const <AiConversation>[];
    _activeConversationId = '';
    await _prefs.clearAllAiConversations();
    notifyListeners();
  }

  void stopGenerating() {
    _activeCancelToken?.cancel();
    _activeCancelToken = null;
    if (isGenerating) {
      isGenerating = false;
      notifyListeners();
    }
  }

  /// 发送用户消息（可选附带多张图片）并启动流式多轮 Tool-Calling 生成。
  ///
  /// 返回 `true` 表示请求已被受理（此时触发 [onAccepted] 回调以清空输入框与待发附件）；
  /// 返回 `false` 表示因空内容、正在生成、配置缺失或密钥缺失被拒绝（保留用户草稿）。
  Future<bool> sendMessage(
    String rawText, {
    List<AiImageAttachment> attachments = const <AiImageAttachment>[],
    String currentPageLabel = '',
    VoidCallback? onAccepted,
  }) =>
      _send(
        rawText: rawText,
        attachments: attachments,
        currentPageLabel: currentPageLabel,
        onAccepted: onAccepted,
      );

  /// 统一发送入口：内容、配置、密钥与目标会话的全部校验均先于任何状态变更完成，
  /// 因此被拒绝时既不会清空草稿，也不会丢失 [replaceMessageIds] 指向的原有消息。
  ///
  /// [replaceMessageIds] 非空时，受理后先从 [replaceInConversation] 会话中移除这些消息，
  /// 再追加新的用户消息与助手占位（用于重试、重新生成与编辑后重发）。
  Future<bool> _send({
    required String rawText,
    required List<AiImageAttachment> attachments,
    required String currentPageLabel,
    VoidCallback? onAccepted,
    AiConversation? replaceInConversation,
    Set<String> replaceMessageIds = const <String>{},
    bool keepStrippedAttachments = false,
  }) async {
    final text = rawText.trim();
    final hasUsableImage = attachments.any((a) => a.hasImageData);
    // 重试与重新生成时保留已被存储配额清理原图的附件元信息，使气泡与历史占位保持一致。
    final validAttachments = keepStrippedAttachments
        ? List<AiImageAttachment>.of(attachments)
        : attachments.where((a) => a.hasImageData).toList(growable: false);
    if ((text.isEmpty && !hasUsableImage) || isGenerating) {
      return false;
    }

    final profile = activeProfile;
    if (profile == null || profile.baseUrl.isEmpty || profile.model.isEmpty) {
      configError = '请先配置 AI 模型接口（Base URL、API Key 与模型名称）';
      notifyListeners();
      return false;
    }

    final apiKey = (await loadApiKeyForProfile(profile.id)) ?? '';
    if (profile.requiresApiKey && apiKey.isEmpty) {
      configError = '当前配置的 API Key 未找到或已在浏览器会话结束后清空，请重新填写';
      notifyListeners();
      return false;
    }
    if (isGenerating) return false;

    // 消息和提案的更新都会替换不可变的会话对象。读取密钥期间若状态有变，
    // 原先的替换决定已过期，尤其不能删除刚开始执行或已确认的提案。
    final existingConv = activeConversation;
    final isReplacing = replaceInConversation != null;
    if (isReplacing && !identical(existingConv, replaceInConversation)) {
      return false;
    }

    configError = null;
    final nowMs = _nowProvider().millisecondsSinceEpoch;
    final userMsg = AiMessage(
      id: _nextId('user'),
      role: AiRole.user,
      content: text,
      attachments: validAttachments,
      createdAtEpochMs: nowMs,
    );
    final assistantMsgId = _nextId('asst');
    final assistantPlaceholder = AiMessage(
      id: assistantMsgId,
      role: AiRole.assistant,
      content: '',
      createdAtEpochMs: nowMs + 1,
      isStreaming: true,
    );

    // 若当前为空会话，则新建会话并取首条消息前 22 字（纯图片时取图片名）作标题。
    AiConversation conv;
    if (existingConv == null) {
      conv = AiConversation(
        id: _nextId('conv'),
        title: _deriveConversationTitle(text, validAttachments),
        createdAtEpochMs: nowMs,
        updatedAtEpochMs: nowMs,
        messages: <AiMessage>[userMsg, assistantPlaceholder],
      );
      _conversations = <AiConversation>[conv, ..._conversations];
      _activeConversationId = conv.id;
    } else {
      final kept = isReplacing
          ? existingConv.messages
              .where((m) => !replaceMessageIds.contains(m.id))
              .toList(growable: false)
          : existingConv.messages;
      conv = existingConv.copyWith(
        // 首轮被整体替换（编辑后重发）时，会话标题随新内容更新。
        title: kept.isEmpty
            ? _deriveConversationTitle(text, validAttachments)
            : null,
        updatedAtEpochMs: nowMs,
        messages: <AiMessage>[
          ...kept,
          userMsg,
          assistantPlaceholder,
        ],
      );
      _replaceConversation(conv);
    }

    final historyForRequest = conv.messages
        .where((m) => m.id != assistantMsgId)
        .toList(growable: false);

    final cancelToken = AiCancelToken();
    _activeCancelToken = cancelToken;
    isGenerating = true;
    onAccepted?.call();
    notifyListeners();

    final runner = AiAgentRunner(
      transport: _transport,
      toolExecutor: _toolBridge,
      nowMsProvider: () => _nowProvider().millisecondsSinceEpoch,
    );

    final now = _app.now;
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    final todayText =
        '${now.year}-${twoDigits(now.month)}-${twoDigits(now.day)}'
        '（${AiAcademicAnalytics.weekdayLabels[(now.weekday - 1).clamp(0, 6)]}）';
    final clockText = '${twoDigits(now.hour)}:${twoDigits(now.minute)}';
    final identityLine = _sendStudentIdentity
        ? <String>[
            if (_app.identity.name.trim().isNotEmpty) _app.identity.name.trim(),
            if (_app.identity.studentId.trim().isNotEmpty)
              _app.identity.studentId.trim(),
            if (_app.identity.department.trim().isNotEmpty)
              _app.identity.department.trim(),
            if (_app.identity.className.trim().isNotEmpty)
              _app.identity.className.trim(),
          ].join(' · ')
        : '';

    final systemCtx = AiSystemContext(
      todayText: todayText,
      clockText: clockText,
      schoolName: _app.schoolName,
      isDemoMode: _app.isDemoMode,
      activeTermId: _app.scheduleTermId,
      currentWeek: _app.actualCurrentWeek ?? _app.currentWeek,
      studentIdentityLine: identityLine,
      currentPageLabel: currentPageLabel,
      grabCourseEnabled: _app.isGrabFeatureEnabled,
    );
    final quirksKey = _quirksKeyFor(profile);

    final traces = <AiToolExecutionTrace>[];
    final proposals = <AiActionProposal>[];
    final contentBuf = StringBuffer();
    final reasoningBuf = StringBuffer();
    AiTokenUsage? latestUsage;
    var notice = '';

    void updateAssistantMessage({
      bool? streaming,
      String? errorMessage,
    }) {
      _mutateMessage(conv.id, assistantMsgId, (msg) {
        // 保留用户在流式输出期间已做出的确认/取消/编辑决定，绝不被原始提案列表覆盖回 pending。
        final existingById = <String, AiActionProposal>{
          for (final existing in msg.proposals) existing.id: existing,
        };
        final mergedProposals = <AiActionProposal>[
          for (final incoming in proposals)
            existingById[incoming.id] ?? incoming,
        ];
        return msg.copyWith(
          content: contentBuf.toString(),
          reasoningContent: reasoningBuf.toString(),
          toolTraces: List<AiToolExecutionTrace>.of(traces),
          proposals: mergedProposals,
          usage: latestUsage ?? msg.usage,
          isStreaming: streaming ?? msg.isStreaming,
          errorMessage: errorMessage ?? msg.errorMessage,
          noticeMessage: notice,
        );
      });
      notifyListeners();
    }

    try {
      final result = await runner.runTurn(
        profile: profile,
        apiKey: apiKey,
        history: historyForRequest,
        systemContext: systemCtx,
        cancelToken: cancelToken,
        thinkingLevel: _thinkingLevel,
        initialQuirks: _quirksByEndpoint[quirksKey] ?? AiRequestQuirks.standard,
        callbacks: AiAgentCallbacks(
          onQuirksLearned: (quirks) => _quirksByEndpoint[quirksKey] = quirks,
          onContentDelta: (delta) {
            contentBuf.write(delta);
            updateAssistantMessage(streaming: true);
          },
          onReasoningDelta: (delta) {
            reasoningBuf.write(delta);
            updateAssistantMessage(streaming: true);
          },
          onToolStart: (trace) {
            traces.add(trace);
            updateAssistantMessage(streaming: true);
          },
          onToolFinish: (trace) {
            final idx = traces.lastIndexWhere((t) => t.callId == trace.callId);
            if (idx >= 0) {
              traces[idx] = trace;
            } else {
              traces.add(trace);
            }
            updateAssistantMessage(streaming: true);
          },
          onProposalCreated: (proposal) {
            proposals.add(proposal);
            updateAssistantMessage(streaming: true);
          },
          onUsageUpdated: (usage) {
            latestUsage = usage;
            updateAssistantMessage(streaming: true);
          },
          onNotice: (msg) {
            notice = msg;
            updateAssistantMessage(streaming: true);
          },
        ),
      );

      latestUsage = result.usage ?? latestUsage;
      notice = result.noticeMessage;
      if (contentBuf.toString().trim().isEmpty) contentBuf.clear();
      if (contentBuf.isEmpty && proposals.isNotEmpty) {
        contentBuf.write('已为你整理好操作提案，请核对下方卡片后点击确认执行。');
      }
      var finalError = '';
      if (result.wasCancelled) {
        // 停止提示只作为界面提示保存，不写入正文，避免它被当作助手原话回传给模型。
        if (contentBuf.isEmpty) {
          notice = notice.isEmpty ? stoppedNotice : '$notice\n$stoppedNotice';
        }
      } else if (contentBuf.isEmpty) {
        finalError = _emptyReplyMessage(
          result.finishReason,
          hadReasoning: reasoningBuf.toString().trim().isNotEmpty,
        );
      }
      updateAssistantMessage(streaming: false, errorMessage: finalError);
    } on AiTransportException catch (error) {
      updateAssistantMessage(streaming: false, errorMessage: error.message);
    } catch (error) {
      updateAssistantMessage(
        streaming: false,
        errorMessage: 'AI 对话发生异常：$error',
      );
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
      isGenerating = false;
      await _persistConversations();
      notifyListeners();
    }
    return true;
  }

  /// 重新发送某条失败助手回复对应的紧邻用户消息（完整保留文本与图片附件，免重新输入）。
  Future<bool> retryFailedMessage(
    String assistantMessageId, {
    String currentPageLabel = '',
  }) async {
    if (isGenerating) return false;
    final conv = activeConversation;
    if (conv == null) return false;
    final asstIdx =
        conv.messages.indexWhere((m) => m.id == assistantMessageId);
    if (asstIdx <= 0) return false;
    final targetAsst = conv.messages[asstIdx];
    if (targetAsst.role != AiRole.assistant) return false;

    var userIdx = asstIdx - 1;
    while (userIdx >= 0 && conv.messages[userIdx].role != AiRole.user) {
      userIdx -= 1;
    }
    if (userIdx < 0) return false;
    final userMsg = conv.messages[userIdx];
    final replaced = conv.messages.sublist(userIdx, asstIdx + 1);

    return _send(
      rawText: userMsg.content,
      attachments: userMsg.attachments,
      currentPageLabel: currentPageLabel,
      replaceInConversation: conv,
      // 失败回复中若已有执行过的操作卡片，则保留原消息对，仅在末尾追加新一轮，绝不抹掉执行记录。
      replaceMessageIds: _hasAttemptedProposals(replaced)
          ? const <String>{}
          : <String>{for (final m in replaced) m.id},
      keepStrippedAttachments: true,
    );
  }

  /// 当前会话最后一轮中允许「编辑后重发 / 重新生成」的消息 ID。
  ///
  /// 生成中，或该轮含已执行、执行中或执行失败（即已发起过写操作尝试）的操作卡片时，
  /// 二者均为 `null`，以免覆盖写操作的执行记录。
  ({String? userMessageId, String? assistantMessageId}) get rewritableLastTurn {
    const ({String? userMessageId, String? assistantMessageId}) none =
        (userMessageId: null, assistantMessageId: null);
    if (isGenerating) return none;
    final msgs = activeMessages;
    final userIdx = msgs.lastIndexWhere((m) => m.role == AiRole.user);
    if (userIdx < 0) return none;
    if (_hasAttemptedProposals(msgs.sublist(userIdx))) return none;
    final last = msgs.last;
    final canRegenerate = last.role == AiRole.assistant &&
        !last.isStreaming &&
        last.errorMessage.isEmpty &&
        last.content.trim().isNotEmpty;
    return (
      userMessageId: msgs[userIdx].id,
      assistantMessageId: canRegenerate ? last.id : null,
    );
  }

  /// 丢弃最后一条助手回复并基于同一条用户消息重新生成。
  Future<bool> regenerateLastReply(
    String assistantMessageId, {
    String currentPageLabel = '',
  }) async {
    final conv = activeConversation;
    final target = rewritableLastTurn;
    if (conv == null ||
        target.assistantMessageId == null ||
        target.assistantMessageId != assistantMessageId) {
      return false;
    }
    final userIdx =
        conv.messages.indexWhere((m) => m.id == target.userMessageId);
    if (userIdx < 0) return false;
    final userMsg = conv.messages[userIdx];
    return _send(
      rawText: userMsg.content,
      attachments: userMsg.attachments,
      currentPageLabel: currentPageLabel,
      replaceInConversation: conv,
      replaceMessageIds: <String>{
        for (final m in conv.messages.sublist(userIdx)) m.id,
      },
      keepStrippedAttachments: true,
    );
  }

  /// 用修改后的内容替换最后一条用户消息（连同其后的回复）并重新发送。
  ///
  /// 校验通过并受理后才会移除原消息；被拒绝时原有对话保持不变。
  Future<bool> editAndResendLast(
    String userMessageId,
    String newText, {
    List<AiImageAttachment> attachments = const <AiImageAttachment>[],
    String currentPageLabel = '',
    VoidCallback? onAccepted,
  }) async {
    final conv = activeConversation;
    if (conv == null || rewritableLastTurn.userMessageId != userMessageId) {
      return false;
    }
    final userIdx = conv.messages.indexWhere((m) => m.id == userMessageId);
    if (userIdx < 0) return false;
    return _send(
      rawText: newText,
      attachments: attachments,
      currentPageLabel: currentPageLabel,
      onAccepted: onAccepted,
      replaceInConversation: conv,
      replaceMessageIds: <String>{
        for (final m in conv.messages.sublist(userIdx)) m.id,
      },
    );
  }

  static bool _hasAttemptedProposals(Iterable<AiMessage> messages) =>
      messages.any(
        (m) => m.proposals.any(
          (p) =>
              p.status == AiActionProposalStatus.confirmed ||
              p.status == AiActionProposalStatus.executing ||
              p.status == AiActionProposalStatus.failed,
        ),
      );

  static String _deriveConversationTitle(
    String text,
    List<AiImageAttachment> attachments,
  ) {
    final rawTitle = text.isNotEmpty
        ? text
        : '图片对话 · ${attachments.isEmpty ? "未命名图片" : attachments.first.name}';
    final cleanTitle = rawTitle.replaceAll(RegExp(r'\s+'), ' ');
    return cleanTitle.length > 22
        ? '${cleanTitle.substring(0, 22)}…'
        : cleanTitle;
  }

  static String _emptyReplyMessage(
    String finishReason, {
    required bool hadReasoning,
  }) {
    final reason = finishReason.trim().toLowerCase();
    if (reason == 'length' || reason == 'max_tokens') {
      return hadReasoning
          ? '模型在思考阶段就用尽了输出长度上限，未能给出正文。可调低思考等级后重试。'
          : '模型因达到输出长度上限未能给出正文，请重试或更换模型。';
    }
    if (reason == 'content_filter') {
      return '回复被模型服务商的内容安全策略拦截，未返回正文。';
    }
    return '模型未返回任何内容，请重试或更换模型。';
  }

  String _quirksKeyFor(AiEndpointProfile profile) =>
      '${profile.id}|${profile.baseUrl}|${profile.model}';

  /// 用户点击动作确认卡片上的「确认执行」按钮。
  Future<AiActionExecutionResult> confirmProposal(
    String messageId,
    String proposalId,
  ) async {
    final conv = activeConversation;
    if (conv == null) {
      return const AiActionExecutionResult(ok: false, message: '未找到当前会话');
    }
    final msg = conv.messages.where((m) => m.id == messageId).firstOrNull;
    final proposal =
        msg?.proposals.where((p) => p.id == proposalId).firstOrNull;
    if (msg == null || proposal == null) {
      return const AiActionExecutionResult(ok: false, message: '未找到对应提案');
    }
    if (!proposal.isActionable) {
      return AiActionExecutionResult(
        ok: proposal.status == AiActionProposalStatus.confirmed,
        message: proposal.resultMessage,
      );
    }

    _updateProposal(
      conv.id,
      messageId,
      proposalId,
      (p) => p.copyWith(status: AiActionProposalStatus.executing),
    );
    notifyListeners();

    final result = await _toolBridge.executeConfirmedProposal(proposal);
    _updateProposal(
      conv.id,
      messageId,
      proposalId,
      (p) => p.copyWith(
        status: result.ok
            ? AiActionProposalStatus.confirmed
            : AiActionProposalStatus.failed,
        resultMessage: result.message,
      ),
    );
    await _persistConversations();
    notifyListeners();
    return result;
  }

  /// 用户在自定义课程提案卡片中点击「编辑」并保存草稿修改后，同步更新卡片载荷、摘要与实时冲突警告。
  Future<void> updateCustomCourseProposal(
    String messageId,
    String proposalId,
    CustomCourseItem editedDraft,
  ) async {
    final conv = activeConversation;
    if (conv == null) return;
    final conflicts = _app.previewCustomCourseConflicts(editedDraft);
    final dayLabel =
        AiAcademicAnalytics.weekdayLabels[(editedDraft.day - 1).clamp(0, 6)];
    final details = <String, String>{
      '课程名称': editedDraft.name,
      '上课时间': '$dayLabel 第${editedDraft.startPeriod}-${editedDraft.endPeriod}节',
      '周次': editedDraft.weeksText,
      if (editedDraft.location.trim().isNotEmpty) '地点': editedDraft.location.trim(),
      if (editedDraft.teacher.trim().isNotEmpty) '教师/主讲': editedDraft.teacher.trim(),
    };
    final warnings = <String>[
      if (conflicts.isNotEmpty) '与当前课表存在 ${conflicts.length} 处时间重叠，请确认后再添加',
    ];
    _updateProposal(
      conv.id,
      messageId,
      proposalId,
      (p) => p.copyWith(
        title: '添加自定义课程：${editedDraft.name}',
        subtitle:
            '$dayLabel 第${editedDraft.startPeriod}-${editedDraft.endPeriod}节 · ${editedDraft.weeksText}',
        details: details,
        payload: editedDraft.toJson(),
        warnings: warnings,
      ),
    );
    await _persistConversations();
    notifyListeners();
  }

  /// 用户在「批量导入课程」提案卡片中编辑或移除单条草稿后，同步更新批量卡片载荷与冲突提示。
  Future<void> updateBatchCustomCourseProposal(
    String messageId,
    String proposalId,
    List<CustomCourseItem> updatedDrafts,
  ) async {
    final conv = activeConversation;
    if (conv == null || updatedDrafts.isEmpty) return;
    final conflicts = _app.previewBatchCustomCourseConflicts(updatedDrafts);
    final previewNames = updatedDrafts.take(3).map((d) => d.name).join('、');
    final subtitle = updatedDrafts.length > 3
        ? '共 ${updatedDrafts.length} 条排课（$previewNames 等）'
        : '共 ${updatedDrafts.length} 条排课（$previewNames）';
    final warnings = <String>[
      if (conflicts.isNotEmpty)
        '检测到 ${conflicts.length} 处时间冲突（含现有课表或批次内部重叠），可在下方逐条核对/微调后再确认导入',
    ];
    _updateProposal(
      conv.id,
      messageId,
      proposalId,
      (p) {
        final batchTitle = (p.payload['batchTitle'] as String? ?? '').trim();
        return p.copyWith(
          title: batchTitle.isNotEmpty
              ? '批量导入：$batchTitle'
              : '批量导入 ${updatedDrafts.length} 条课程/实验日程',
          subtitle: subtitle,
          details: <String, String>{
            '识别条数': '${updatedDrafts.length} 条',
            '冲突预检': conflicts.isEmpty ? '无冲突' : '${conflicts.length} 处冲突',
          },
          payload: <String, Object?>{
            if (batchTitle.isNotEmpty) 'batchTitle': batchTitle,
            'courses': updatedDrafts.map((d) => d.toJson()).toList(growable: false),
          },
          warnings: warnings,
        );
      },
    );
    await _persistConversations();
    notifyListeners();
  }

  /// 用户点击动作确认卡片上的「取消」。
  Future<void> cancelProposal(String messageId, String proposalId) async {
    final conv = activeConversation;
    if (conv == null) return;
    _updateProposal(
      conv.id,
      messageId,
      proposalId,
      (p) => p.copyWith(
        status: AiActionProposalStatus.cancelled,
        resultMessage: '已取消操作',
      ),
    );
    await _persistConversations();
    notifyListeners();
  }

  /// 随全局「一键清除本地数据」彻底清除全部 AI 密钥、配置档与历史对话。
  Future<bool> clearAllData() async {
    stopGenerating();
    var vaultCleared = true;
    try {
      await _keyVault.forgetAll();
    } catch (_) {
      vaultCleared = false;
    }
    await _prefs.purgeAllWebOptInAiApiKeys();
    await _prefs.clearAllAiConversations();
    await _prefs.setAiThinkingLevel(AiThinkingLevel.auto);
    await _prefs.setAiShowTokenUsage(false);
    _profiles = const <AiEndpointProfile>[];
    _activeProfileId = '';
    _sendStudentIdentity = false;
    _thinkingLevel = AiThinkingLevel.auto;
    _showTokenUsage = false;
    _quirksByEndpoint.clear();
    _conversations = const <AiConversation>[];
    _activeConversationId = '';
    lastConnectionTest = null;
    fetchedModels = const <String>[];
    configNotice = null;
    configError = null;
    notifyListeners();
    return vaultCleared;
  }

  void _replaceConversation(AiConversation updated) {
    _conversations = <AiConversation>[
      updated,
      ..._conversations.where((c) => c.id != updated.id),
    ];
  }

  void _mutateMessage(
    String conversationId,
    String messageId,
    AiMessage Function(AiMessage msg) transform,
  ) {
    final idx = _conversations.indexWhere((c) => c.id == conversationId);
    if (idx < 0) return;
    final conv = _conversations[idx];
    final nextMessages = <AiMessage>[
      for (final m in conv.messages) m.id == messageId ? transform(m) : m,
    ];
    final nextConv = conv.copyWith(
      updatedAtEpochMs: _nowProvider().millisecondsSinceEpoch,
      messages: nextMessages,
    );
    final list = List<AiConversation>.of(_conversations);
    list[idx] = nextConv;
    _conversations = List<AiConversation>.unmodifiable(list);
  }

  void _updateProposal(
    String conversationId,
    String messageId,
    String proposalId,
    AiActionProposal Function(AiActionProposal p) transform,
  ) {
    _mutateMessage(conversationId, messageId, (msg) {
      return msg.copyWith(
        proposals: <AiActionProposal>[
          for (final p in msg.proposals) p.id == proposalId ? transform(p) : p,
        ],
      );
    });
  }

  @override
  void dispose() {
    stopGenerating();
    _transport.dispose();
    super.dispose();
  }
}
