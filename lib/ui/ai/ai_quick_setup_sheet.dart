import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../shadcn/shadcn.dart';
import '../state/ai_controller.dart';
import '../state/app_controller.dart';

/// 轻量 BYOK 快速配置抽屉（供 AI 助手空状态与模型切换菜单一键弹出，30 秒完成接入）。
Future<bool?> showAiQuickSetupSheet(
  BuildContext context, {
  String? initialPresetId,
  AiEndpointProfile? editingProfile,
}) {
  return showShadSheet<bool>(
    context: context,
    builder: (_) => AiQuickSetupSheet(
      initialPresetId: initialPresetId,
      editingProfile: editingProfile,
    ),
  );
}

class AiQuickSetupSheet extends StatefulWidget {
  const AiQuickSetupSheet({
    super.key,
    this.initialPresetId,
    this.editingProfile,
  });

  final String? initialPresetId;
  final AiEndpointProfile? editingProfile;

  @override
  State<AiQuickSetupSheet> createState() => _AiQuickSetupSheetState();
}

class _AiQuickSetupSheetState extends State<AiQuickSetupSheet> {
  late String _presetId;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _modelFilterCtrl;
  bool _obscureKey = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingProfile;
    _presetId = editing?.presetId ??
        widget.initialPresetId ??
        AiProviderPresets.deepseek.id;
    final preset = AiProviderPresets.byId(_presetId);
    _nameCtrl = TextEditingController(text: editing?.name ?? preset.name);
    _baseUrlCtrl =
        TextEditingController(text: editing?.baseUrl ?? preset.defaultBaseUrl);
    _apiKeyCtrl = TextEditingController();
    _modelCtrl =
        TextEditingController(text: editing?.model ?? preset.defaultModel);
    _modelFilterCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _modelFilterCtrl.dispose();
    super.dispose();
  }

  void _selectPreset(AiProviderPreset preset) {
    setState(() {
      _presetId = preset.id;
      _nameCtrl.text = preset.name;
      _baseUrlCtrl.text = preset.defaultBaseUrl;
      if (preset.defaultModel.isNotEmpty) {
        _modelCtrl.text = preset.defaultModel;
      }
      _modelFilterCtrl.clear();
    });
  }

  Future<void> _testConnection(AiController ai) async {
    final preset = AiProviderPresets.byId(_presetId);
    await ai.testConnection(
      baseUrl: _baseUrlCtrl.text,
      apiKey: _apiKeyCtrl.text,
      fallbackProfileId: widget.editingProfile?.id,
      preferredModel: _modelCtrl.text,
      requiresApiKey: preset.requiresApiKey,
    );
  }

  Future<void> _openFullModelPicker(List<String> allModels) async {
    final picked = await showAiModelCatalogSheet(
      context,
      models: allModels,
      selectedModel: _modelCtrl.text.trim(),
    );
    if (picked != null && picked.isNotEmpty && mounted) {
      setState(() => _modelCtrl.text = picked);
    }
  }

  Future<void> _save(AiController ai) async {
    setState(() => _saving = true);
    try {
      final preset = AiProviderPresets.byId(_presetId);
      final saved = await ai.saveProfile(
        existingId: widget.editingProfile?.id,
        presetId: _presetId,
        name: _nameCtrl.text,
        baseUrl: _baseUrlCtrl.text,
        model: _modelCtrl.text,
        apiKey: _apiKeyCtrl.text,
        requiresApiKey: preset.requiresApiKey,
      );
      if (saved != null && mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ai = Provider.of<AiController?>(context) ??
        context.read<AppController>().ai;
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) => _buildSheetBody(context, ai),
    );
  }

  Widget _buildSheetBody(BuildContext context, AiController ai) {
    final shad = context.shad;
    final cl = context.clColors;
    final preset = AiProviderPresets.byId(_presetId);
    // 完整合并服务商推荐模型与接口实际拉取到的全部模型（不再截断为 8/12 个）。
    final allModels = <String>{
      ...preset.suggestedModels,
      ...ai.fetchedModels,
    }.toList(growable: false);

    final filterQuery = _modelFilterCtrl.text.trim().toLowerCase();
    final filteredModels = filterQuery.isEmpty
        ? allModels
        : allModels
            .where((m) => m.toLowerCase().contains(filterQuery))
            .toList(growable: false);
    final currentModel = _modelCtrl.text.trim();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ShadSheetScaffold(
        title: widget.editingProfile != null ? '编辑 AI 模型配置' : '配置 BYOK AI 模型',
        subtitle: '纯客户端直连 OpenAI 兼容端点，API Key 仅存于本机系统安全存储',
        showCloseButton: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '服务商预设',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cl.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final item in AiProviderPresets.all)
                    LiquidGlassChoicePill(
                      compact: true,
                      label: item.name,
                      selected: _presetId == item.id,
                      onTap: () => _selectPreset(item),
                    ),
                ],
              ),
              if (preset.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  preset.description,
                  style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '配置档名称',
                  hintText: '例如 DeepSeek 日常 / 公司网关',
                  prefixIcon: Icon(LucideIcons.tag, size: 16),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _baseUrlCtrl,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'API Base URL',
                  hintText: 'https://api.deepseek.com/v1',
                  prefixIcon: Icon(LucideIcons.globe, size: 16),
                ),
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (_) {
                  final editing = widget.editingProfile;
                  final sameOrigin = editing != null &&
                      AiEndpointProfile.originOf(editing.baseUrl) != null &&
                      AiEndpointProfile.originOf(editing.baseUrl) ==
                          AiEndpointProfile.originOf(_baseUrlCtrl.text);
                  final hint = editing != null && editing.keyHint.isNotEmpty
                      ? (sameOrigin
                          ? '留空则沿用已保存密钥（${editing.keyHint}）'
                          : '端点主机已变更，请重新输入新端点的 API Key')
                      : 'sk-...';
                  return TextField(
                    controller: _apiKeyCtrl,
                    obscureText: _obscureKey,
                    decoration: InputDecoration(
                      labelText: preset.requiresApiKey
                          ? 'API Key'
                          : 'API Key（本地模型可留空）',
                      hintText: hint,
                      prefixIcon: const Icon(LucideIcons.keyRound, size: 16),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                        icon: Icon(
                          _obscureKey ? LucideIcons.eye : LucideIcons.eyeOff,
                          size: 16,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('ai-quick-setup-model-field'),
                controller: _modelCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '模型名称（Model ID）',
                  hintText: 'deepseek-chat / gpt-4.1-mini',
                  prefixIcon: const Icon(LucideIcons.cpu, size: 16),
                  suffixIcon: allModels.isNotEmpty
                      ? TextButton.icon(
                          key: const Key('ai-open-model-picker-btn'),
                          onPressed: () => _openFullModelPicker(allModels),
                          icon: const Icon(LucideIcons.chevronsUpDown, size: 14),
                          label: Text(
                            '全部 (${allModels.length})',
                            style: const TextStyle(fontSize: 12),
                          ),
                        )
                      : null,
                ),
              ),
              if (allModels.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                if (allModels.length <= 10)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final m in allModels)
                        LiquidGlassChoicePill(
                          compact: true,
                          label: m,
                          selected: currentModel == m,
                          onTap: () => setState(() => _modelCtrl.text = m),
                        ),
                    ],
                  )
                else
                  _buildExpandableModelCatalog(
                    context,
                    allModels: allModels,
                    filteredModels: filteredModels,
                    currentModel: currentModel,
                    shad: shad,
                    cl: cl,
                  ),
              ],
              if (kIsWeb) ...<Widget>[
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: ai.webRememberAiApiKey,
                  onChanged: (v) => ai.updateWebRememberAiApiKey(v == true),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    '在此浏览器记住可吊销的 AI API Key（默认仅当前标签页内存生效）',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
              if (ai.lastConnectionTest != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: ai.lastConnectionTest!.ok
                        ? cl.successSubtle
                        : cl.dangerSubtle,
                    borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                  ),
                  child: Text(
                    ai.lastConnectionTest!.message,
                    style: TextStyle(
                      fontSize: 12,
                      color: ai.lastConnectionTest!.ok
                          ? cl.successOnSubtle
                          : cl.dangerOnSubtle,
                    ),
                  ),
                ),
              ],
              if (ai.configError != null &&
                  ai.configError!.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  ai.configError!,
                  style: TextStyle(fontSize: 12, color: cl.danger),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: ai.isTestingConnection
                        ? null
                        : () => _testConnection(ai),
                    icon: ai.isTestingConnection
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.8),
                          )
                        : const Icon(LucideIcons.plugZap, size: 15),
                    label: const Text('测试并拉取模型'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    key: const Key('ai-quick-setup-save'),
                    onPressed: _saving ? null : () => _save(ai),
                    style: FilledButton.styleFrom(
                      backgroundColor: shad.primary,
                      foregroundColor: shad.primaryForeground,
                    ),
                    icon: const Icon(LucideIcons.check, size: 15),
                    label: const Text('保存并启用'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpandableModelCatalog(
    BuildContext context, {
    required List<String> allModels,
    required List<String> filteredModels,
    required String currentModel,
    required ShadColors shad,
    required CourseLensColors cl,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: shad.muted.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
        border: Border.all(
          color: shad.border.withValues(alpha: 0.8),
          width: ShadMetrics.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                _modelFilterCtrl.text.trim().isEmpty
                    ? '可用模型（共 ${allModels.length} 个，可滚动或搜索）'
                    : '匹配到 ${filteredModels.length} / ${allModels.length} 个模型',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: cl.textSecondary,
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _openFullModelPicker(allModels),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(LucideIcons.maximize2, size: 12, color: cl.brand),
                      const SizedBox(width: 4),
                      Text(
                        '展开列表',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cl.brand,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('ai-inline-model-search'),
            controller: _modelFilterCtrl,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索筛选模型（如 deepseek / gemini / gpt / claude）…',
              hintStyle: TextStyle(fontSize: 12, color: cl.textTertiary),
              prefixIcon: const Icon(LucideIcons.search, size: 14),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 32,
                minHeight: 32,
              ),
              suffixIcon: _modelFilterCtrl.text.isNotEmpty
                  ? IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '清除筛选',
                      onPressed: () => setState(_modelFilterCtrl.clear),
                      icon: const Icon(LucideIcons.x, size: 13.5),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (filteredModels.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '没有匹配「${_modelFilterCtrl.text.trim()}」的模型，可直接上方手动输入模型名',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
              ),
            )
          else if (filteredModels.length <= 80)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 168),
              child: Scrollbar(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final m in filteredModels)
                        LiquidGlassChoicePill(
                          compact: true,
                          label: m,
                          selected: currentModel == m,
                          onTap: () => setState(() => _modelCtrl.text = m),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 176,
              child: Scrollbar(
                child: ListView.builder(
                  itemCount: filteredModels.length,
                  itemExtent: 34,
                  itemBuilder: (ctx, idx) {
                    final m = filteredModels[idx];
                    final selected = currentModel == m;
                    return InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() => _modelCtrl.text = m),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              selected
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.cpu,
                              size: 13.5,
                              color: selected ? cl.brand : cl.textTertiary,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                m,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: selected
                                      ? cl.brand
                                      : cl.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 大容量可搜索模型目录选择抽屉（支持数百个网关模型丝滑滚动与关键词过滤）。
Future<String?> showAiModelCatalogSheet(
  BuildContext context, {
  required List<String> models,
  required String selectedModel,
}) {
  return showShadSheet<String>(
    context: context,
    builder: (_) => _AiModelCatalogSheet(
      models: models,
      selectedModel: selectedModel,
    ),
  );
}

class _AiModelCatalogSheet extends StatefulWidget {
  const _AiModelCatalogSheet({
    required this.models,
    required this.selectedModel,
  });

  final List<String> models;
  final String selectedModel;

  @override
  State<_AiModelCatalogSheet> createState() => _AiModelCatalogSheetState();
}

class _AiModelCatalogSheetState extends State<_AiModelCatalogSheet> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cl = context.clColors;
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.models
        : widget.models
            .where((m) => m.toLowerCase().contains(query))
            .toList(growable: false);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ShadSheetScaffold(
        title: '选择可用模型',
        subtitle: query.isEmpty
            ? '共 ${widget.models.length} 个模型，点击即可选用'
            : '筛选出 ${filtered.length} / ${widget.models.length} 个模型',
        showCloseButton: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.68,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: TextField(
                  key: const Key('ai-catalog-sheet-search'),
                  controller: _searchCtrl,
                  autofocus: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '输入关键词搜索模型（如 deepseek / gemini / o3 / claude）…',
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            onPressed: () => setState(_searchCtrl.clear),
                            icon: const Icon(LucideIcons.x, size: 15),
                          )
                        : null,
                  ),
                ),
              ),
              Flexible(
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Center(
                          child: Text(
                            '未找到匹配的模型名称',
                            style: TextStyle(color: cl.textSecondary),
                          ),
                        ),
                      )
                    : Scrollbar(
                        child: ListView.separated(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 2),
                          itemBuilder: (ctx, index) {
                            final modelId = filtered[index];
                            final selected = modelId == widget.selectedModel;
                            return ListTile(
                              dense: true,
                              selected: selected,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: Icon(
                                selected
                                    ? LucideIcons.circleCheck
                                    : LucideIcons.cpu,
                                size: 16,
                                color: selected ? cl.brand : cl.textSecondary,
                              ),
                              title: Text(
                                modelId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.2,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                              onTap: () => Navigator.of(ctx).pop(modelId),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
