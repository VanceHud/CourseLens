/// AI 推理模型的思考等级（对齐 OpenAI 兼容 `reasoning_effort` 参数）。
enum AiThinkingLevel {
  /// 不显式注入思考参数，完全跟随模型默认行为（兼容所有新老模型）。
  auto,

  /// 显式关闭思考（`reasoning_effort: "none"`），适合混合推理模型快速作答。
  off,

  /// 低强度思考（`reasoning_effort: "low"`）。
  low,

  /// 中等强度思考（`reasoning_effort: "medium"`）。
  medium,

  /// 高强度深度思考（`reasoning_effort: "high"`）。
  high;

  String get shortLabel => switch (this) {
        AiThinkingLevel.auto => '默认',
        AiThinkingLevel.off => '关闭',
        AiThinkingLevel.low => '低',
        AiThinkingLevel.medium => '中',
        AiThinkingLevel.high => '高',
      };

  String get displayLabel => switch (this) {
        AiThinkingLevel.auto => '默认（跟随模型）',
        AiThinkingLevel.off => '关闭思考',
        AiThinkingLevel.low => '低（快速）',
        AiThinkingLevel.medium => '中（均衡）',
        AiThinkingLevel.high => '高（深度推理）',
      };

  /// 序列化至 OpenAI 兼容 `/chat/completions` 请求体的 `reasoning_effort` 值；`auto` 返回 `null`。
  String? get wireEffort => switch (this) {
        AiThinkingLevel.auto => null,
        AiThinkingLevel.off => 'none',
        AiThinkingLevel.low => 'low',
        AiThinkingLevel.medium => 'medium',
        AiThinkingLevel.high => 'high',
      };

  static AiThinkingLevel fromName(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final item in values) {
      if (item.name == clean) return item;
    }
    if (clean == 'none') return AiThinkingLevel.off;
    return AiThinkingLevel.auto;
  }
}

/// 内置 OpenAI 兼容 AI 服务商预设。
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.suggestedModels,
    this.requiresApiKey = true,
    this.description = '',
  });

  final String id;
  final String name;
  final String defaultBaseUrl;
  final String defaultModel;
  final List<String> suggestedModels;
  final bool requiresApiKey;
  final String description;
}

/// 常用 OpenAI 兼容模型服务商预设表（纯客户端 BYOK）。
abstract final class AiProviderPresets {
  static const AiProviderPreset deepseek = AiProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
    suggestedModels: <String>['deepseek-chat', 'deepseek-reasoner'],
    description: '高性价比中文教务理解与推理，支持原生 Function Calling',
  );

  static const AiProviderPreset openai = AiProviderPreset(
    id: 'openai',
    name: 'OpenAI',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4.1-mini',
    suggestedModels: <String>['gpt-4.1-mini', 'gpt-4.1', 'gpt-4o-mini'],
    description: 'OpenAI 官方接口，工具调用与结构化输出稳定',
  );

  static const AiProviderPreset gemini = AiProviderPreset(
    id: 'gemini',
    name: 'Google Gemini',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultModel: 'gemini-2.5-flash',
    suggestedModels: <String>['gemini-2.5-flash', 'gemini-2.5-pro'],
    description: 'Google Gemini OpenAI 兼容端点，大上下文响应快',
  );

  static const AiProviderPreset siliconflow = AiProviderPreset(
    id: 'siliconflow',
    name: '硅基流动',
    defaultBaseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'Qwen/Qwen2.5-72B-Instruct',
    suggestedModels: <String>[
      'Qwen/Qwen2.5-72B-Instruct',
      'deepseek-ai/DeepSeek-V3',
      'deepseek-ai/DeepSeek-R1',
    ],
    description: '国内直连低延迟，聚合 Qwen 与 DeepSeek 开源大模型',
  );

  static const AiProviderPreset openrouter = AiProviderPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    defaultBaseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'google/gemini-2.5-flash',
    suggestedModels: <String>[
      'google/gemini-2.5-flash',
      'openai/gpt-4.1-mini',
      'anthropic/claude-sonnet-4',
    ],
    description: '统一网关路由多厂商模型，原生支持浏览器 CORS',
  );

  static const AiProviderPreset ollama = AiProviderPreset(
    id: 'ollama',
    name: 'Ollama 本地',
    defaultBaseUrl: 'http://127.0.0.1:11434/v1',
    defaultModel: 'qwen2.5:7b',
    suggestedModels: <String>['qwen2.5:7b', 'qwen2.5:14b', 'llama3.1:8b'],
    requiresApiKey: false,
    description: '完全离线运行本机开源模型，无需 API Key',
  );

  static const AiProviderPreset custom = AiProviderPreset(
    id: 'custom',
    name: '自定义兼容网关',
    defaultBaseUrl: '',
    defaultModel: '',
    suggestedModels: <String>[],
    description: '适配自建 NewAPI / OneAPI / vLLM / LiteLLM 等 OpenAI 兼容端点',
  );

  static const List<AiProviderPreset> all = <AiProviderPreset>[
    deepseek,
    openai,
    gemini,
    siliconflow,
    openrouter,
    ollama,
    custom,
  ];

  static AiProviderPreset byId(String id) {
    final normalized = id.trim().toLowerCase();
    for (final preset in all) {
      if (preset.id == normalized) return preset;
    }
    return custom;
  }
}

/// 一条已保存的 AI 端点配置档（仅含公开元数据与脱敏密钥尾号，绝不含明文 API Key）。
class AiEndpointProfile {
  const AiEndpointProfile({
    required this.id,
    required this.name,
    required this.presetId,
    required this.baseUrl,
    required this.model,
    this.keyHint = '',
    this.requiresApiKey = true,
    this.temperature = 0.4,
    this.maxTokens,
    this.updatedAtEpochMs = 0,
  });

  final String id;
  final String name;
  final String presetId;
  final String baseUrl;
  final String model;
  final String keyHint;
  final bool requiresApiKey;
  final double temperature;
  final int? maxTokens;
  final int updatedAtEpochMs;

  String get displayTitle {
    final cleanName = name.trim();
    if (cleanName.isNotEmpty) return cleanName;
    final preset = AiProviderPresets.byId(presetId);
    if (preset.id != AiProviderPresets.custom.id) return preset.name;
    final uri = Uri.tryParse(baseUrl);
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return '自定义 AI 端点';
  }

  /// 是否已具备发起请求的基础凭据条件（本地无密端点允许空 Key）。
  bool get hasStoredKeyOrOptional => !requiresApiKey || keyHint.trim().isNotEmpty;

  /// 是否需要按服务商契约在后续请求与工具续轮中回传 `reasoning_content`（如 DeepSeek Thinking Mode）。
  bool get preservesReasoningContent {
    final preset = presetId.trim().toLowerCase();
    final lowerModel = model.trim().toLowerCase();
    final lowerUrl = baseUrl.trim().toLowerCase();
    return preset == AiProviderPresets.deepseek.id ||
        lowerUrl.contains('deepseek') ||
        lowerModel.contains('deepseek') ||
        lowerModel.contains('reasoner');
  }

  Uri get chatCompletionsUri => Uri.parse('$baseUrl/chat/completions');

  Uri get modelsUri => Uri.parse('$baseUrl/models');

  AiEndpointProfile copyWith({
    String? id,
    String? name,
    String? presetId,
    String? baseUrl,
    String? model,
    String? keyHint,
    bool? requiresApiKey,
    double? temperature,
    Object? maxTokens = _unset,
    int? updatedAtEpochMs,
  }) =>
      AiEndpointProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        presetId: presetId ?? this.presetId,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        keyHint: keyHint ?? this.keyHint,
        requiresApiKey: requiresApiKey ?? this.requiresApiKey,
        temperature: temperature ?? this.temperature,
        maxTokens: identical(maxTokens, _unset)
            ? this.maxTokens
            : maxTokens as int?,
        updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      );

  static const Object _unset = Object();

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'presetId': presetId,
        'baseUrl': baseUrl,
        'model': model,
        'keyHint': keyHint,
        'requiresApiKey': requiresApiKey,
        'temperature': temperature,
        if (maxTokens != null) 'maxTokens': maxTokens,
        'updatedAtEpochMs': updatedAtEpochMs,
      };

  factory AiEndpointProfile.fromJson(Map<String, dynamic> json) {
    final rawUrl = json['baseUrl'] as String? ?? '';
    String safeUrl = rawUrl.trim();
    try {
      if (safeUrl.isNotEmpty) {
        safeUrl = normalizeBaseUrl(safeUrl);
      }
    } on FormatException {
      safeUrl = '';
    }
    return AiEndpointProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      presetId: json['presetId'] as String? ?? 'custom',
      baseUrl: safeUrl,
      model: (json['model'] as String? ?? '').trim(),
      keyHint: (json['keyHint'] as String? ?? '').trim(),
      requiresApiKey: json['requiresApiKey'] != false,
      temperature: ((json['temperature'] as num?)?.toDouble() ?? 0.4)
          .clamp(0.0, 2.0),
      maxTokens: (json['maxTokens'] as num?)?.toInt(),
      updatedAtEpochMs: (json['updatedAtEpochMs'] as num?)?.toInt() ?? 0,
    );
  }

  /// 判断主机是否为本机回环地址（仅本机回环允许明文 `http://`，如本地 Ollama）。
  static bool isLoopbackHost(String host) {
    final h = host.trim().toLowerCase();
    if (h == 'localhost' || h == '::1' || h == '[::1]') return true;
    if (h.startsWith('127.')) {
      final parts = h.split('.');
      if (parts.length == 4 &&
          parts.every((p) {
            final n = int.tryParse(p);
            return n != null && n >= 0 && n <= 255;
          })) {
        return true;
      }
    }
    return false;
  }

  /// 判断 URI 是否指向本机回环地址。
  static bool isLoopbackUri(Uri uri) => isLoopbackHost(uri.host);

  /// 提取规范化原点标识（`scheme://host:port`），用于编辑配置档时识别跨主机变更、防止旧密钥泄露。
  static String? originOf(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.trim().isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://${uri.host.toLowerCase()}:$port';
  }

  /// 校验并规范化 OpenAI 兼容 API Base URL：
  /// - 远程地址强制要求 `https://`，明文 `http://` 仅允许本机回环地址（防 CWE-319 凭据与学业数据明文外泄）；
  /// - 拒绝包含 `userinfo`（防钓鱼 URL）；
  /// - 自动去除末尾 `/` 与误粘贴的 `/chat/completions` 或 `/models` 后缀。
  static String normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('请填写 API Base URL');
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.trim().isEmpty) {
      throw const FormatException('API Base URL 格式无效，请以 https:// 开头（本地模型可使用 http://127.0.0.1）');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      throw FormatException('不支持的协议「$scheme」，仅允许 https（或本机回环 http）');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const FormatException('安全拦截：API 地址不得包含用户名或密码凭据段');
    }
    if (scheme == 'http' && !isLoopbackHost(uri.host)) {
      throw const FormatException(
        '安全拦截：远程 AI 接口必须使用 HTTPS 加密连接，明文 HTTP 仅允许本机回环地址（localhost / 127.0.0.1 / ::1）',
      );
    }
    if (uri.hasQuery || uri.hasFragment) {
      throw const FormatException('API Base URL 不应包含查询参数或锚点');
    }

    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final lowerPath = path.toLowerCase();
    if (lowerPath.endsWith('/chat/completions')) {
      path = path.substring(0, path.length - '/chat/completions'.length);
    } else if (lowerPath.endsWith('/models')) {
      path = path.substring(0, path.length - '/models'.length);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final normalized = Uri(
      scheme: scheme,
      host: uri.host.toLowerCase(),
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString();
    return normalized;
  }

  /// 生成安全脱敏后的 API Key 尾号提示（绝不泄露完整密钥）。
  static String maskApiKeyHint(String rawKey) {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 4) {
      return '••••';
    }
    final tail = trimmed.substring(trimmed.length - 4);
    if (trimmed.startsWith('sk-') && trimmed.length >= 10) {
      return 'sk-••••$tail';
    }
    if (trimmed.startsWith('AIza') && trimmed.length >= 10) {
      return 'AIza••••$tail';
    }
    return '••••$tail';
  }

  /// 基于 `presetId + baseUrl + model` 推导稳定 ID（使用 FNV-1a 64-bit，避免跨端 hashCode 漂移）。
  static String deriveId(String seed) {
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final unit in seed.trim().toLowerCase().codeUnits) {
      hash ^= BigInt.from(unit);
      hash = (hash * prime) & mask;
    }
    return 'ai_${hash.toRadixString(16).padLeft(16, '0')}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiEndpointProfile &&
          id == other.id &&
          name == other.name &&
          presetId == other.presetId &&
          baseUrl == other.baseUrl &&
          model == other.model &&
          keyHint == other.keyHint &&
          requiresApiKey == other.requiresApiKey &&
          temperature == other.temperature &&
          maxTokens == other.maxTokens &&
          updatedAtEpochMs == other.updatedAtEpochMs;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        presetId,
        baseUrl,
        model,
        keyHint,
        requiresApiKey,
        temperature,
        maxTokens,
        updatedAtEpochMs,
      );
}
