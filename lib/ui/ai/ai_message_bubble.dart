import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../shadcn/shadcn.dart';
import 'ai_action_card.dart';
import 'ai_markdown_view.dart';

/// 单条 AI 对话消息组件（支持用户气泡与图片缩略图预览、思考过程展示、工具执行轨迹、Markdown 富文本、可选 Token 统计与受控确认卡片）。
///
/// 组件自身不监听 `AiController`：展示所需的状态与操作回调全部由父级传入，
/// 这样流式输出期间未变化的历史消息可以整体复用、完全不参与重建。
class AiMessageBubble extends StatefulWidget {
  const AiMessageBubble({
    super.key,
    required this.message,
    this.compact = false,
    this.showTokenUsage = false,
    this.actionsEnabled = true,
    this.onRetry,
    this.onRegenerate,
    this.onEdit,
  });

  final AiMessage message;
  final bool compact;
  final bool showTokenUsage;

  /// 重试 / 重新生成 / 编辑等操作当前是否可点击（生成中为 `false`）。
  final bool actionsEnabled;

  /// 失败回复的「重试」回调；为 `null` 时不显示重试按钮。
  final VoidCallback? onRetry;

  /// 助手回复的「重新生成」回调；为 `null` 时不显示入口。
  final VoidCallback? onRegenerate;

  /// 用户消息的「编辑后重发」回调；为 `null` 时不显示入口。
  final VoidCallback? onEdit;

  @override
  State<AiMessageBubble> createState() => _AiMessageBubbleState();
}

class _AiMessageBubbleState extends State<AiMessageBubble> {
  bool? _userReasoningExpanded;
  bool _tracesExpanded = false;
  bool _copied = false;

  /// 默认直接展示思考内容，同时允许用户随时点击标题栏折叠/展开。
  bool get _reasoningExpanded => _userReasoningExpanded ?? true;

  Future<void> _copyContent() async {
    final text = widget.message.content.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message;
    if (msg.role == AiRole.user) {
      return _buildUserBubble(context, msg);
    }
    return _buildAssistantBubble(context, msg);
  }

  Widget _buildUserBubble(BuildContext context, AiMessage msg) {
    final shad = context.shad;
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final bgColor = glass.primaryInk;
    final fgColor = glass.onPrimaryInk;
    final hasText = msg.content.trim().isNotEmpty;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.compact ? 310 : 540),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (msg.attachments.isNotEmpty) ...<Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  for (final att in msg.attachments)
                    _UserAttachmentThumb(
                      attachment: att,
                      singleImage: msg.attachments.length == 1,
                      compact: widget.compact,
                      cl: cl,
                      shad: shad,
                    ),
                ],
              ),
              if (hasText) const SizedBox(height: 6),
            ],
            if (hasText)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: ShapeDecoration(
                  color: bgColor,
                  shape: CourseLensTheme.adaptiveRoundedShape(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(5),
                    ),
                  ),
                ),
                child: SelectableText(
                  msg.content,
                  style: TextStyle(
                    fontSize: widget.compact ? 13.0 : 13.8,
                    height: 1.5,
                    color: fgColor,
                  ),
                ),
              ),
            if (widget.onEdit != null) ...<Widget>[
              const SizedBox(height: 3),
              _BubbleFooterAction(
                key: Key('ai-msg-edit-${msg.id}'),
                icon: LucideIcons.pencil,
                label: '编辑',
                color: cl.textTertiary,
                onTap: widget.actionsEnabled ? widget.onEdit : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAssistantBubble(BuildContext context, AiMessage msg) {
    final cl = context.clColors;
    final hasUsageToShow =
        widget.showTokenUsage && msg.usage != null && !msg.usage!.isEmpty;
    final hasCopyAction = !msg.isStreaming && msg.content.trim().isNotEmpty;
    final hasRegenerateAction =
        widget.onRegenerate != null && !msg.isStreaming;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(
            LucideIcons.aperture,
            size: 16,
            color: cl.textTertiary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (msg.toolTraces.isNotEmpty) ...<Widget>[
                _buildToolTraces(context, msg.toolTraces),
                const SizedBox(height: 8),
              ],
              if (msg.reasoningContent.trim().isNotEmpty) ...<Widget>[
                _buildReasoningBlock(context, msg),
                const SizedBox(height: 8),
              ],
              if (msg.noticeMessage.trim().isNotEmpty) ...<Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cl.warningSubtle.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                  ),
                  child: Text(
                    msg.noticeMessage,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cl.warningOnSubtle,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (msg.content.trim().isNotEmpty)
                AiMarkdownView(
                  markdown: msg.content,
                  compact: widget.compact,
                )
              else if (msg.isStreaming && msg.errorMessage.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: context.liquidGlass.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        msg.toolTraces.any((t) => t.isRunning)
                            ? '正在查询教务数据…'
                            : (msg.reasoningContent.trim().isNotEmpty
                                ? '正在整理回复…'
                                : '正在思考并生成回复…'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cl.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              if (msg.errorMessage.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cl.dangerSubtle,
                    borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
                    border: Border.all(
                      color: cl.danger.withValues(alpha: 0.35),
                      width: ShadMetrics.borderWidth,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Icon(LucideIcons.circleAlert, size: 15, color: cl.danger),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          msg.errorMessage,
                          style: TextStyle(
                            fontSize: 12.2,
                            height: 1.42,
                            color: cl.dangerOnSubtle,
                          ),
                        ),
                      ),
                      if (widget.onRetry != null && !msg.isStreaming) ...<Widget>[
                        const SizedBox(width: 8),
                        TextButton.icon(
                          key: Key('ai-msg-retry-${msg.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: cl.dangerOnSubtle,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          onPressed:
                              widget.actionsEnabled ? widget.onRetry : null,
                          icon: const Icon(LucideIcons.rotateCcw, size: 13),
                          label: const Text('重试'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (msg.proposals.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                for (var i = 0; i < msg.proposals.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 8),
                  AiActionCard(
                    messageId: msg.id,
                    proposal: msg.proposals[i],
                  ),
                ],
              ],
              if (hasCopyAction ||
                  hasRegenerateAction ||
                  hasUsageToShow) ...<Widget>[
                const SizedBox(height: 5),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (hasCopyAction)
                      _BubbleFooterAction(
                        icon: _copied ? LucideIcons.check : LucideIcons.copy,
                        label: _copied ? '已复制回复' : '复制',
                        color: cl.textTertiary,
                        onTap: _copyContent,
                      ),
                    if (hasRegenerateAction)
                      _BubbleFooterAction(
                        key: Key('ai-msg-regenerate-${msg.id}'),
                        icon: LucideIcons.refreshCw,
                        label: '重新生成',
                        color: cl.textTertiary,
                        onTap: widget.actionsEnabled
                            ? widget.onRegenerate
                            : null,
                      ),
                    if (hasUsageToShow)
                      Container(
                        key: Key('ai-msg-token-usage-${msg.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.liquidGlass.fillTertiary
                              .withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.coins,
                              size: 11,
                              color: cl.textTertiary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              msg.usage!.formatSummary(),
                              style: TextStyle(
                                fontSize: 10.8,
                                color: cl.textTertiary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToolTraces(
    BuildContext context,
    List<AiToolExecutionTrace> traces,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final anyRunning = traces.any((t) => t.isRunning);
    final isGlass = context.isLiquidGlassEnabled;

    return Container(
      decoration: BoxDecoration(
        color: isGlass
            ? context.liquidGlass.fillTertiary
            : shad.muted.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
        border: Border.all(
          color: shad.border.withValues(alpha: 0.75),
          width: ShadMetrics.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
            onTap: () => setState(() => _tracesExpanded = !_tracesExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
              child: Row(
                children: <Widget>[
                  if (anyRunning)
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    )
                  else
                    Icon(LucideIcons.database, size: 13, color: cl.brand),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      anyRunning
                          ? '正在调用教务工具（${traces.last.displayLabel}）…'
                          : '已读取 ${traces.length} 项教务工具数据：'
                              '${traces.map((t) => t.displayLabel).toSet().join("、")}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cl.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    _tracesExpanded
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 13.5,
                    color: cl.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (_tracesExpanded) ...<Widget>[
            Divider(
              height: 1,
              thickness: ShadMetrics.borderWidth,
              color: shad.border,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final trace in traces)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(
                            trace.isRunning
                                ? LucideIcons.loader
                                : (trace.isError
                                    ? LucideIcons.circleAlert
                                    : LucideIcons.circleCheck),
                            size: 12.5,
                            color: trace.isError
                                ? cl.danger
                                : (trace.isRunning
                                    ? cl.textSecondary
                                    : cl.success),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${trace.displayLabel}'
                              '${trace.summary.isNotEmpty ? " · ${trace.summary}" : ""}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cl.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReasoningBlock(BuildContext context, AiMessage msg) {
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final trimmed = msg.reasoningContent.trim();
    final activelyThinking = msg.isStreaming && msg.content.trim().isEmpty;
    final charCount = trimmed.runes.length;
    final expanded = _reasoningExpanded;

    return Container(
      key: Key('ai-reasoning-block-${msg.id}'),
      decoration: BoxDecoration(
        color: isGlass
            ? context.liquidGlass.fillTertiary.withValues(alpha: 0.7)
            : shad.muted.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
        border: Border.all(
          color: shad.border.withValues(alpha: 0.65),
          width: ShadMetrics.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            key: Key('ai-reasoning-toggle-${msg.id}'),
            borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
            onTap: () =>
                setState(() => _userReasoningExpanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
              child: Row(
                children: <Widget>[
                  if (activelyThinking)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: isGlass
                            ? context.liquidGlass.accent
                            : shad.primary,
                      ),
                    )
                  else
                    Icon(LucideIcons.brain, size: 13, color: cl.textSecondary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      activelyThinking
                          ? '正在深度思考…（$charCount 字）'
                          : '深度思考过程（$charCount 字）',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cl.textSecondary,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ),
                  Text(
                    expanded ? '收起' : '展开',
                    style: TextStyle(
                      fontSize: 11,
                      color: cl.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    expanded
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 13.5,
                    color: cl.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...<Widget>[
            Divider(
              height: 1,
              thickness: ShadMetrics.borderWidth,
              color: shad.border,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: (isGlass
                              ? context.liquidGlass.accent
                              : shad.primary)
                          .withValues(alpha: 0.35),
                      width: 2,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: _ReasoningParagraphs(
                    text: trimmed,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.52,
                      color: cl.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 消息气泡底部的轻量文字操作（复制 / 重新生成 / 编辑）。
class _BubbleFooterAction extends StatelessWidget {
  const _BubbleFooterAction({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        onTap == null ? color.withValues(alpha: 0.45) : color;
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 12.5, color: effectiveColor),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: effectiveColor),
            ),
          ],
        ),
      ),
    );
  }
}

/// 思考过程文本：按空行分段渲染并逐段复用，流式追加时只有最后一段需要重新排版。
class _ReasoningParagraphs extends StatefulWidget {
  const _ReasoningParagraphs({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_ReasoningParagraphs> createState() => _ReasoningParagraphsState();
}

class _ReasoningParagraphsState extends State<_ReasoningParagraphs> {
  static final RegExp _paragraphBreak = RegExp(r'\n\s*\n');

  List<String> _paragraphs = const <String>[];
  List<Widget> _views = const <Widget>[];

  @override
  void initState() {
    super.initState();
    _split(reuseUnchanged: false);
  }

  @override
  void didUpdateWidget(covariant _ReasoningParagraphs oldWidget) {
    super.didUpdateWidget(oldWidget);
    final styleChanged = oldWidget.style != widget.style;
    if (styleChanged || oldWidget.text != widget.text) {
      _split(reuseUnchanged: !styleChanged);
    }
  }

  void _split({required bool reuseUnchanged}) {
    final next = widget.text
        .split(_paragraphBreak)
        .where((p) => p.trim().isNotEmpty)
        .toList(growable: false);
    final views = <Widget>[];
    for (var i = 0; i < next.length; i++) {
      if (reuseUnchanged && i < _paragraphs.length && _paragraphs[i] == next[i]) {
        views.add(_views[i]);
      } else {
        views.add(Text(next[i], style: widget.style));
      }
    }
    _paragraphs = next;
    _views = views;
  }

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < _views.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 8),
            _views[i],
          ],
        ],
      ),
    );
  }
}

class _UserAttachmentThumb extends StatefulWidget {
  const _UserAttachmentThumb({
    required this.attachment,
    required this.singleImage,
    required this.compact,
    required this.cl,
    required this.shad,
  });

  final AiImageAttachment attachment;
  final bool singleImage;
  final bool compact;
  final CourseLensColors cl;
  final ShadColors shad;

  @override
  State<_UserAttachmentThumb> createState() => _UserAttachmentThumbState();
}

class _UserAttachmentThumbState extends State<_UserAttachmentThumb> {
  Uint8List? _decodedBytes;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(covariant _UserAttachmentThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.base64Data != widget.attachment.base64Data) {
      _decode();
    }
  }

  void _decode() {
    if (!widget.attachment.hasImageData) {
      _decodedBytes = null;
      return;
    }
    try {
      _decodedBytes = base64Decode(widget.attachment.base64Data);
    } catch (_) {
      _decodedBytes = null;
    }
  }

  void _openPreview(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: <Widget>[
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Center(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '无法预览该图片',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: '关闭预览',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(dialogCtx).pop(),
                icon: const Icon(LucideIcons.x, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _decodedBytes;
    if (bytes == null || bytes.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: widget.shad.muted,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: widget.shad.border,
            width: ShadMetrics.borderWidth,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(LucideIcons.image, size: 13.5, color: widget.cl.textSecondary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '图片附件：${widget.attachment.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: widget.cl.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final maxSide = widget.singleImage
        ? (widget.compact ? 156.0 : 210.0)
        : (widget.compact ? 92.0 : 112.0);

    return GestureDetector(
      onTap: () => _openPreview(context, bytes),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: maxSide,
            maxHeight: maxSide,
            minWidth: 68,
            minHeight: 68,
          ),
          decoration: BoxDecoration(
            color: widget.shad.muted,
            border: Border.all(
              color: widget.shad.border,
              width: ShadMetrics.borderWidth,
            ),
          ),
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.image,
                    size: 16,
                    color: widget.cl.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: widget.cl.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
