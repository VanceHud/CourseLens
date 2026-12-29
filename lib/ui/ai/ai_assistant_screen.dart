import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/active_tab_controller.dart';
import '../core/folded_settings_button.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/ai_controller.dart';
import '../state/app_controller.dart';
import 'ai_message_bubble.dart';
import 'ai_quick_setup_sheet.dart';

/// 检测当前软键盘是否处于升起状态（同时兼容外层 `MediaQuery.viewInsets` 与被 `Scaffold` 剥离内边距后的底层 `View.viewInsets`）。
bool _isSoftKeyboardVisible(BuildContext context) {
  final mqBottom = MediaQuery.viewInsetsOf(context).bottom;
  if (mqBottom > 20) return true;
  final view = View.maybeOf(context);
  if (view == null || view.devicePixelRatio <= 0) return false;
  return (view.viewInsets.bottom / view.devicePixelRatio) > 20;
}

class _AiPromptStarter {
  const _AiPromptStarter({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.prompt,
    this.requiresImagePick = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String prompt;
  final bool requiresImagePick;
}

const String _kBatchImageImportPrompt =
    '请仔细识别图片中的全部课程、实验排班或补课通知（提取每条的课程名、星期几、起止节次、上课周次、教室与教师），并调用 propose_batch_add_custom_courses 生成一张批量导入确认卡片供我核对。';

const List<_AiPromptStarter> _kPromptStarters = <_AiPromptStarter>[
  _AiPromptStarter(
    icon: LucideIcons.calendarClock,
    title: '今日与明日简报',
    subtitle: '查看上课安排、空闲自习时段与考试倒计时',
    prompt: '请帮我汇总今天和明天的课程安排、哪些空闲时段适合自习，以及最近还有哪些考试。',
  ),
  _AiPromptStarter(
    icon: LucideIcons.layers,
    title: '无冲突选课推荐',
    subtitle: '结合培养方案学分缺口与当前课表，自动避冲突排课',
    prompt: '请结合我的培养方案学分缺口和当前课表，帮我从可选课程中推荐不冲突的教学班组合，并说明余量情况。',
  ),
  _AiPromptStarter(
    icon: LucideIcons.trendingUp,
    title: 'GPA 推演与学业诊断',
    subtitle: '分析成绩分布与薄弱科目，精确反推目标绩点',
    prompt: '请分析我目前的成绩单与培养方案进度，并帮我测算如果下学期再修 18 学分，平均绩点达到多少才能让总 GPA 提升 0.1？',
  ),
  _AiPromptStarter(
    icon: LucideIcons.calendarPlus,
    title: '通知文本转自定义课表',
    subtitle: '粘贴补课/社团/讲座通知，自动解析并预览冲突',
    prompt: '请帮我把这条补课通知添加为自定义课程：第 5-8 周每周四第 9-10 节在信息楼 204 上「编译原理实验辅导」，主讲周维教授。',
  ),
  _AiPromptStarter(
    icon: LucideIcons.scanText,
    title: '拍照/截图批量导实验课',
    subtitle: '上传纸质实验课表或群排班截图，一键生成批量确认卡',
    prompt: _kBatchImageImportPrompt,
    requiresImagePick: true,
  ),
];

/// 主导航正中「AI」全幅标签页（Tab 2），同时适配 shadcn/ui Zinc 与 Apple Liquid Glass。
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen>
    with WidgetsBindingObserver {
  bool _lastObservedKeyboardOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lastObservedKeyboardOpen = _isSoftKeyboardVisible(context);
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final open = _isSoftKeyboardVisible(context);
    if (open != _lastObservedKeyboardOpen) {
      setState(() => _lastObservedKeyboardOpen = open);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.read<AiController>();
    return ActiveAppControllerBuilder(
      extraListenable: ai,
      builder: (context, app) {
        final isWide =
            MediaQuery.sizeOf(context).width > CourseLensMetrics.desktopBreakpoint;
        final horizontalPad = isWide ? 24.0 : 16.0;
        final keyboardOpen = _isSoftKeyboardVisible(context);
        _lastObservedKeyboardOpen = keyboardOpen;

        final activeProfile = ai.activeProfile;
        final subtitle = activeProfile != null
            ? '${activeProfile.displayTitle} · ${activeProfile.model}'
            : '点击配置模型端点';

        void dismissKeyboard() => FocusManager.instance.primaryFocus?.unfocus();
        Future<void> openHistory() {
          dismissKeyboard();
          return _showConversationHistorySheet(context, ai);
        }

        Future<void> openModelPicker() {
          dismissKeyboard();
          return _showModelSwitcherSheet(context, app, ai);
        }

        final pillHeight = AppleToolbarMetrics.pillHeight(isNarrow: !isWide);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: dismissKeyboard,
              child: ApplePageHeader(
                title: 'AI 助手',
                subtitle: subtitle,
                isScrolled: !isWide && keyboardOpen,
                isWide: isWide,
                showScrolledHairline: true,
                horizontalPadding: horizontalPad,
                trailing: AppleToolbarGlassCluster(
                  height: pillHeight,
                  children: <Widget>[
                    AppleToolbarActionItem(
                      tooltip: '切换或配置模型',
                      onPressed: openModelPicker,
                      icon: LucideIcons.cpu,
                      label: isWide && activeProfile != null
                          ? activeProfile.model
                          : null,
                    ),
                    const AppleToolbarDivider(),
                    AppleToolbarActionItem(
                      tooltip: '历史会话',
                      onPressed: openHistory,
                      icon: LucideIcons.history,
                    ),
                    AppleToolbarActionItem(
                      tooltip: '新建对话',
                      onPressed: () {
                        dismissKeyboard();
                        ai.startNewConversation();
                      },
                      icon: LucideIcons.squarePen,
                    ),
                    if (!isWide) ...<Widget>[
                      const AppleToolbarDivider(),
                      const FoldedSettingsToolbarButton(
                        appleToolbarStyle: true,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: AiChatWorkspace(
                isSidePanel: false,
                bottomNavClearance: (isWide || keyboardOpen)
                    ? 0.0
                    : AppleGlassBottomBar.barHeight + 24.0,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 可复用的 AI 对话核心工作区（同时服务于全幅 AI 页 Tab 2 与桌面宽屏右侧 AI 对照分栏）。
class AiChatWorkspace extends StatefulWidget {
  const AiChatWorkspace({
    super.key,
    required this.isSidePanel,
    this.bottomNavClearance = 0,
    this.onExpandFullScreen,
    this.onCloseSidePanel,
  });

  final bool isSidePanel;
  final double bottomNavClearance;
  final VoidCallback? onExpandFullScreen;
  final VoidCallback? onCloseSidePanel;

  @override
  State<AiChatWorkspace> createState() => _AiChatWorkspaceState();
}

class _AiChatWorkspaceState extends State<AiChatWorkspace>
    with WidgetsBindingObserver {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _inputFocus = FocusNode();
  final List<AiImageAttachment> _pendingAttachments = <AiImageAttachment>[];
  String? _attachmentError;
  int _lastMsgSignature = 0;
  bool _lastObservedKeyboardOpen = false;

  // 贴底跟随：仅当内容增长前用户就停留在底部附近时才跟随新内容。
  static const double _stickToBottomThreshold = 80;
  bool _stickToBottom = true;
  bool _autoScrolling = false;
  int _lastMessageCount = 0;
  String _lastConversationId = '';

  // 按消息 ID 缓存已构建的气泡：消息对象与展示参数均未变化时直接复用同一实例，
  // 使流式输出期间的历史消息完全不参与重建与重新排版。
  final Map<String, _CachedBubble> _bubbleCache = <String, _CachedBubble>{};

  // 「编辑后重发」状态：记录被编辑的用户消息及进入编辑前的草稿，取消时原样恢复。
  String? _editingMessageId;
  String _draftBeforeEdit = '';
  List<AiImageAttachment> _attachmentsBeforeEdit = const <AiImageAttachment>[];

  bool get _isTouchMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inputFocus.addListener(_onInputFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lastObservedKeyboardOpen = _isSoftKeyboardVisible(context);
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final open = _isSoftKeyboardVisible(context);
    if (open != _lastObservedKeyboardOpen) {
      setState(() => _lastObservedKeyboardOpen = open);
    }
  }

  void _onInputFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inputFocus.removeListener(_onInputFocusChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _dismissKeyboard() {
    _inputFocus.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 内容变化后跟随到底部。流式追加用 `jumpTo`（逐帧发起动画只会互相打断），
  /// 新消息等离散事件才用短动画；懒加载列表的总高度是估算值，跳转后最多再校正 [settlePasses] 次。
  void _followBottom({required bool animate, int settlePasses = 6}) {
    if (!_stickToBottom || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final target = pos.maxScrollExtent;
    if (target - pos.pixels <= 0.5) return;
    if (animate) {
      _autoScrolling = true;
      unawaited(
        _scrollCtrl
            .animateTo(
              target,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
            )
            .whenComplete(_onAutoScrollEnded),
      );
      return;
    }
    _scrollCtrl.jumpTo(target);
    if (settlePasses > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _followBottom(animate: false, settlePasses: settlePasses - 1);
        }
      });
    }
  }

  /// 跟随动画结束（自然完成或被打断）后按实际位置重新判定是否继续贴底：
  /// 已到达底部附近则补齐剩余偏差，否则说明用户中途接管了滚动，停止跟随。
  void _onAutoScrollEnded() {
    _autoScrolling = false;
    if (!mounted || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final gap = pos.maxScrollExtent - pos.pixels;
    if (gap > _stickToBottomThreshold) {
      if (_stickToBottom) {
        setState(() => _stickToBottom = false);
      }
    } else if (gap > 0.5) {
      _followBottom(animate: false);
    }
  }

  bool _onListScrolled(ScrollUpdateNotification notification) {
    // depth > 0 来自表格、代码块等内嵌横向滚动区；自动跟随动画过程中的中间位置也不参与判定。
    if (notification.depth == 0 && !_autoScrolling) {
      final metrics = notification.metrics;
      final nextStick =
          metrics.maxScrollExtent - metrics.pixels <= _stickToBottomThreshold;
      if (nextStick != _stickToBottom) {
        setState(() => _stickToBottom = nextStick);
      }
    }
    return false;
  }

  void _scrollToBottomManually() {
    if (!_stickToBottom) {
      setState(() => _stickToBottom = true);
    }
    _followBottom(animate: true);
  }

  static String _pageLabelFor(AppController app) =>
      switch (app.selectedTabIndex) {
        CourseLensTabs.courses => '课程与选课页',
        CourseLensTabs.schedule => '课表周视图',
        CourseLensTabs.academic => '学业与成绩页',
        CourseLensTabs.grab => '抢课与捡漏队列',
        _ => 'AI 助手全幅页',
      };

  void _clearEditState() {
    _editingMessageId = null;
    _draftBeforeEdit = '';
    _attachmentsBeforeEdit = const <AiImageAttachment>[];
  }

  void _setInputText(String text) {
    _inputCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _beginEdit(String userMessageId) {
    final ai = context.read<AiController>();
    final message =
        ai.activeMessages.where((m) => m.id == userMessageId).firstOrNull;
    if (message == null || ai.isGenerating) return;
    setState(() {
      if (_editingMessageId == null) {
        _draftBeforeEdit = _inputCtrl.text;
        _attachmentsBeforeEdit = List<AiImageAttachment>.of(_pendingAttachments);
      }
      _editingMessageId = userMessageId;
      _setInputText(message.content);
      _pendingAttachments
        ..clear()
        ..addAll(message.attachments.where((a) => a.hasImageData));
      _attachmentError = null;
    });
    _inputFocus.requestFocus();
  }

  void _cancelEdit() {
    setState(() {
      _setInputText(_draftBeforeEdit);
      _pendingAttachments
        ..clear()
        ..addAll(_attachmentsBeforeEdit);
      _attachmentError = null;
      _clearEditState();
    });
  }

  Future<void> _retryMessage(String assistantMessageId) async {
    final ai = context.read<AiController>();
    final app = context.read<AppController>();
    final conversation = ai.activeConversation;
    _stickToBottom = true;
    final accepted = await ai.retryFailedMessage(
      assistantMessageId,
      currentPageLabel: _pageLabelFor(app),
    );
    if (identical(conversation, ai.activeConversation)) {
      _notifyIfResendRejected(ai, accepted);
    }
  }

  Future<void> _regenerateMessage(String assistantMessageId) async {
    final ai = context.read<AiController>();
    final app = context.read<AppController>();
    final conversation = ai.activeConversation;
    _stickToBottom = true;
    final accepted = await ai.regenerateLastReply(
      assistantMessageId,
      currentPageLabel: _pageLabelFor(app),
    );
    if (identical(conversation, ai.activeConversation)) {
      _notifyIfResendRejected(ai, accepted);
    }
  }

  /// 重发被拒绝且并非配置问题或正在生成时，说明原消息内容已不可用（原对话保持不变）。
  void _notifyIfResendRejected(AiController ai, bool accepted) {
    if (accepted || !mounted || ai.isGenerating) return;
    if ((ai.configError ?? '').trim().isNotEmpty) return;
    showCourseLensSnackBar(
      context,
      '无法重新发送：原消息的图片原图已不在本机保存，请重新附图后发送。',
      tone: InfoBannerTone.warning,
    );
  }

  Widget _bubbleFor(
    AiMessage message, {
    required bool showTokenUsage,
    required bool actionsEnabled,
    required bool canEdit,
    required bool canRegenerate,
  }) {
    final compact = widget.isSidePanel;
    final cached = _bubbleCache[message.id];
    if (cached != null &&
        identical(cached.message, message) &&
        cached.compact == compact &&
        cached.showTokenUsage == showTokenUsage &&
        cached.actionsEnabled == actionsEnabled &&
        cached.canEdit == canEdit &&
        cached.canRegenerate == canRegenerate) {
      return cached.widget;
    }
    final messageId = message.id;
    final built = Center(
      key: ValueKey<String>('ai-bubble-$messageId'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: compact ? double.infinity : 780,
        ),
        child: AiMessageBubble(
          message: message,
          compact: compact,
          showTokenUsage: showTokenUsage,
          actionsEnabled: actionsEnabled,
          onRetry: message.role == AiRole.assistant
              ? () => unawaited(_retryMessage(messageId))
              : null,
          onRegenerate: canRegenerate
              ? () => unawaited(_regenerateMessage(messageId))
              : null,
          onEdit: canEdit ? () => _beginEdit(messageId) : null,
        ),
      ),
    );
    _bubbleCache[messageId] = _CachedBubble(
      message: message,
      compact: compact,
      showTokenUsage: showTokenUsage,
      actionsEnabled: actionsEnabled,
      canEdit: canEdit,
      canRegenerate: canRegenerate,
      widget: built,
    );
    return built;
  }

  Future<void> _handleInsertedContent(KeyboardInsertedContent content) async {
    final data = content.data;
    if (data == null || data.isEmpty) return;
    final remaining =
        AiImagePickerService.maxAttachmentsPerMessage - _pendingAttachments.length;
    if (remaining <= 0) {
      setState(() {
        _attachmentError =
            '单条消息最多附带 ${AiImagePickerService.maxAttachmentsPerMessage} 张图片';
      });
      return;
    }
    try {
      final fileName = content.uri.split('/').last;
      final attachment = await AiImagePickerService.fromRawBytes(
        bytes: data,
        fileName: fileName.isEmpty ? 'pasted_image.png' : fileName,
        declaredMimeType: content.mimeType,
      );
      if (!mounted) return;
      setState(() {
        _attachmentError = null;
        _pendingAttachments.add(attachment);
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _attachmentError = e.message);
    }
  }

  Future<void> _onAttachImagePressed() async {
    final remaining =
        AiImagePickerService.maxAttachmentsPerMessage - _pendingAttachments.length;
    if (remaining <= 0) {
      setState(() {
        _attachmentError =
            '单条消息最多附带 ${AiImagePickerService.maxAttachmentsPerMessage} 张图片';
      });
      return;
    }

    AiImagePickSource source = AiImagePickSource.files;
    if (AiImagePickerService.shouldPromptIOSImageSource) {
      _dismissKeyboard();
      final chosen = await _showIOSImageSourceSheet(context);
      if (chosen == null || !mounted) return;
      source = chosen;
    }

    try {
      final picked = await AiImagePickerService.pickImages(
        source: source,
        maxImages: remaining,
      );
      if (!mounted || picked.isEmpty) return;
      setState(() {
        _attachmentError = null;
        for (final item in picked) {
          if (_pendingAttachments.length <
              AiImagePickerService.maxAttachmentsPerMessage) {
            _pendingAttachments.add(item);
          }
        }
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _attachmentError = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _attachmentError = '选择图片失败：$e');
    }
  }

  Future<void> _submitText(
    String text, {
    bool includePendingAttachments = false,
  }) async {
    final clean = text.trim();
    final attachmentsToSend = includePendingAttachments
        ? List<AiImageAttachment>.of(_pendingAttachments)
        : const <AiImageAttachment>[];
    if (clean.isEmpty && attachmentsToSend.isEmpty) return;

    final ai = context.read<AiController>();
    final app = context.read<AppController>();
    if (ai.isGenerating) return;

    if (!ai.isConfigured) {
      _dismissKeyboard();
      final saved = await showAiQuickSetupSheet(context);
      if (saved != true || !mounted) return;
    }

    final pageLabel = _pageLabelFor(app);
    void onAccepted() {
      if (!mounted) return;
      _stickToBottom = true;
      if (_inputCtrl.text.trim() == clean) {
        _inputCtrl.clear();
      }
      if (_editingMessageId != null ||
          (includePendingAttachments && _pendingAttachments.isNotEmpty)) {
        setState(() {
          if (includePendingAttachments) _pendingAttachments.clear();
          _attachmentError = null;
          _clearEditState();
        });
      }
      if (_isTouchMobilePlatform) {
        _dismissKeyboard();
      }
    }

    final editingId = _editingMessageId;
    if (editingId != null && includePendingAttachments) {
      // 编辑后重发：受理后才替换原消息及其回复；被拒绝时保持编辑态与草稿不变。
      await ai.editAndResendLast(
        editingId,
        clean,
        attachments: attachmentsToSend,
        currentPageLabel: pageLabel,
        onAccepted: onAccepted,
      );
      return;
    }
    await ai.sendMessage(
      clean,
      attachments: attachmentsToSend,
      currentPageLabel: pageLabel,
      onAccepted: onAccepted,
    );
  }

  KeyEventResult _handleInputKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isDesktopPlatform = kIsWeb ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
    if (!isDesktopPlatform) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !HardwareKeyboard.instance.isControlPressed) {
      final text = _inputCtrl.text.trim();
      if (text.isNotEmpty || _pendingAttachments.isNotEmpty) {
        unawaited(_submitText(text, includePendingAttachments: true));
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.read<AiController>();
    return ActiveAppControllerBuilder(
      extraListenable: ai,
      builder: (context, app) => _buildWorkspaceContent(context, app, ai),
    );
  }

  Widget _buildWorkspaceContent(
    BuildContext context,
    AppController app,
    AiController ai,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final messages = ai.activeMessages;

    // 随新消息、思考内容、工具轨迹或流式文本推进平滑贴底。
    final sig = messages.isEmpty
        ? 0
        : Object.hash(
            messages.length,
            messages.last.content.length,
            messages.last.reasoningContent.length,
            messages.last.attachments.length,
            messages.last.toolTraces.length,
            messages.last.proposals.length,
            messages.last.usage?.totalTokens ?? 0,
          );
    final conversationId = ai.activeConversationId;
    final conversationSwitched = conversationId != _lastConversationId;
    if (conversationSwitched) {
      // 切换或新建会话：丢弃旧会话的气泡缓存与编辑态，并定位到最新消息。
      _lastConversationId = conversationId;
      _bubbleCache.clear();
      _stickToBottom = true;
    } else if (_bubbleCache.length > messages.length) {
      final liveIds = <String>{for (final m in messages) m.id};
      _bubbleCache.removeWhere((id, _) => !liveIds.contains(id));
    }
    if (sig != _lastMsgSignature || conversationSwitched) {
      _lastMsgSignature = sig;
      // 同一会话内消息条数变化属于离散事件（用短动画过渡）；条数不变即流式追加，
      // 切换会话则可能相距很远，二者都直接定位到底部。
      final discrete =
          !conversationSwitched && messages.length != _lastMessageCount;
      _lastMessageCount = messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _followBottom(animate: discrete);
      });
    }

    final rewritable = ai.rewritableLastTurn;
    final editingId = _editingMessageId;
    if (editingId != null &&
        (conversationSwitched || rewritable.userMessageId != editingId)) {
      // TextEditingController 会通知输入框和选区，等本帧构建结束再恢复编辑前的草稿和附件。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editingMessageId == editingId) _cancelEdit();
      });
    }
    final showTokenUsage = ai.showTokenUsage;
    final actionsEnabled = !ai.isGenerating;

    final keyboardOpen = _isSoftKeyboardVisible(context);
    _lastObservedKeyboardOpen = keyboardOpen;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final effectiveBottomPadding = keyboardOpen
        ? 8.0
        : (widget.bottomNavClearance > 0
            ? widget.bottomNavClearance + safeBottom
            : 12.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.isSidePanel) _buildSidePanelHeader(context, app, ai),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _dismissKeyboard,
            child: messages.isEmpty
                ? _buildEmptyState(context, app, ai)
                : Stack(
                    children: <Widget>[
                      NotificationListener<ScrollUpdateNotification>(
                        onNotification: _onListScrolled,
                        child: ListView.separated(
                          controller: _scrollCtrl,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.fromLTRB(
                            widget.isSidePanel ? 14 : 18,
                            14,
                            widget.isSidePanel ? 14 : 18,
                            16,
                          ),
                          itemCount: messages.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 16),
                          itemBuilder: (context, index) {
                            final message = messages[index];
                            return _bubbleFor(
                              message,
                              showTokenUsage: showTokenUsage,
                              actionsEnabled: actionsEnabled,
                              canEdit: message.id == rewritable.userMessageId,
                              canRegenerate:
                                  message.id == rewritable.assistantMessageId,
                            );
                          },
                        ),
                      ),
                      if (!_stickToBottom)
                        Positioned(
                          right: widget.isSidePanel ? 14 : 20,
                          bottom: 10,
                          child: LiquidGlassButton(
                            key: const Key('ai-scroll-to-bottom-btn'),
                            circular: true,
                            compact: true,
                            height: 36,
                            icon: LucideIcons.arrowDown,
                            sfSymbol: 'arrow.down',
                            allowNativeGlass: true,
                            useNativeControl: !keyboardOpen,
                            tooltip: '回到底部',
                            onPressed: _scrollToBottomManually,
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        if (ai.configError != null && ai.configError!.trim().isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.isSidePanel ? 12 : 18,
              vertical: 4,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: widget.isSidePanel ? double.infinity : 780,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: cl.dangerSubtle,
                    borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(LucideIcons.circleAlert, size: 14, color: cl.danger),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          ai.configError!,
                          style: TextStyle(
                            fontSize: 11.8,
                            color: cl.dangerOnSubtle,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          _dismissKeyboard();
                          showAiQuickSetupSheet(context);
                        },
                        child: const Text('去配置'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_attachmentError != null && _attachmentError!.trim().isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.isSidePanel ? 12 : 18,
              vertical: 2,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: widget.isSidePanel ? double.infinity : 780,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cl.warningSubtle,
                    borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(LucideIcons.imageOff, size: 13.5, color: cl.warning),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _attachmentError!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cl.warningOnSubtle,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            setState(() => _attachmentError = null),
                        icon: Icon(
                          LucideIcons.x,
                          size: 13,
                          color: cl.warningOnSubtle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        // 底部输入区（在 iOS 悬浮液态玻璃底栏上方精确留白，键盘弹出时底栏隐身且输入区自动贴紧键盘）
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.isSidePanel ? 12 : 16,
            6,
            widget.isSidePanel ? 12 : 16,
            effectiveBottomPadding,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.isSidePanel ? double.infinity : 780,
              ),
              child: _buildComposer(
                context,
                app,
                ai,
                shad,
                cl,
                isGlass,
                keyboardOpen: keyboardOpen,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSidePanelHeader(
    BuildContext context,
    AppController app,
    AiController ai,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final activeProfile = ai.activeProfile;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
          child: Row(
            children: <Widget>[
              Icon(
                LucideIcons.aperture,
                size: 16,
                color: context.liquidGlass.accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _showModelSwitcherSheet(context, app, ai),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'AI 教务分栏',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: cl.textPrimary,
                        ),
                      ),
                      Text(
                        activeProfile != null
                            ? '${activeProfile.displayTitle} · ${activeProfile.model}'
                            : '未配置模型 · 点击接入',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: cl.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '新建对话',
                visualDensity: VisualDensity.compact,
                onPressed: ai.startNewConversation,
                icon: Icon(
                  LucideIcons.squarePen,
                  size: 15.5,
                  color: cl.textSecondary,
                ),
              ),
              if (widget.onExpandFullScreen != null)
                IconButton(
                  tooltip: '展开全幅 AI 页',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onExpandFullScreen,
                  icon: Icon(
                    LucideIcons.maximize2,
                    size: 15.5,
                    color: cl.textSecondary,
                  ),
                ),
              if (widget.onCloseSidePanel != null)
                IconButton(
                  key: const Key('desktop-ai-panel-close'),
                  tooltip: '收起分栏',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onCloseSidePanel,
                  icon: Icon(LucideIcons.x, size: 16, color: cl.textSecondary),
                ),
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: ShadMetrics.borderWidth,
          color: shad.border.withValues(alpha: 0.7),
        ),
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AppController app,
    AiController ai,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final glass = context.liquidGlass;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        widget.isSidePanel ? 16 : 24,
        widget.isSidePanel ? 20 : 44,
        widget.isSidePanel ? 16 : 24,
        24,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.isSidePanel ? double.infinity : 640,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (!ai.isConfigured) ...<Widget>[
                _buildUnconfiguredCard(context, app, shad, cl),
                const SizedBox(height: 22),
              ] else ...<Widget>[
                Column(
                  crossAxisAlignment: widget.isSidePanel
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: glass.fillTertiary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        LucideIcons.aperture,
                        size: 19,
                        color: cl.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '有什么教务问题需要帮忙？',
                      textAlign: widget.isSidePanel
                          ? TextAlign.start
                          : TextAlign.center,
                      style: TextStyle(
                        fontSize: widget.isSidePanel ? 16 : 20,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.45,
                        color: cl.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '结合当前课表、成绩与培养方案作答，所有写操作均须你二次确认。',
                      textAlign: widget.isSidePanel
                          ? TextAlign.start
                          : TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.48,
                        color: cl.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
              ],
              // 轻盈一行式玻璃建议胶囊，彻底告别 2×2 模板化大卡片。
              Wrap(
                alignment: widget.isSidePanel
                    ? WrapAlignment.start
                    : WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final starter in _kPromptStarters)
                    _buildStarterPill(context, starter, cl, glass),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnconfiguredCard(
    BuildContext context,
    AppController app,
    ShadColors shad,
    CourseLensColors cl,
  ) {
    final glass = context.liquidGlass;
    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      enableBlur: false,
      enableShader: false,
      elevationShadow: true,
      borderRadius: BorderRadius.circular(glass.radiusCard),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                LucideIcons.keyRound,
                size: 15.5,
                color: cl.textPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '接入你的模型 API（BYOK）即可开始对话',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: cl.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '支持 DeepSeek、OpenAI、Gemini、Ollama 及任意 OpenAI 兼容网关，密钥仅保存于本机安全存储。',
            style: TextStyle(
              fontSize: 12.2,
              height: 1.5,
              color: cl.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final preset in const <AiProviderPreset>[
                AiProviderPresets.deepseek,
                AiProviderPresets.openai,
                AiProviderPresets.gemini,
                AiProviderPresets.ollama,
                AiProviderPresets.custom,
              ])
                LiquidGlassChoicePill(
                  compact: true,
                  label: preset.name,
                  selected: false,
                  onTap: () {
                    _dismissKeyboard();
                    showAiQuickSetupSheet(
                      context,
                      initialPresetId: preset.id,
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                key: const Key('ai-empty-quick-setup-btn'),
                onPressed: () {
                  _dismissKeyboard();
                  showAiQuickSetupSheet(context);
                },
                icon: const Icon(LucideIcons.slidersHorizontal, size: 14.5),
                label: const Text('快速配置 API Key'),
              ),
              OutlinedButton(
                onPressed: () {
                  _dismissKeyboard();
                  app.openSettings(section: SettingsSectionTarget.ai);
                },
                child: const Text('前往设置页管理'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStarterPill(
    BuildContext context,
    _AiPromptStarter starter,
    CourseLensColors cl,
    LiquidGlassTheme glass,
  ) {
    return MotionPressable(
      pressedScale: 0.97,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            if (starter.requiresImagePick) {
              if (_pendingAttachments.isEmpty) {
                await _onAttachImagePressed();
              }
              if (!mounted || _pendingAttachments.isEmpty) return;
            }
            _submitText(starter.prompt);
          },
          child: LiquidGlassSurface(
            variant: LiquidGlassVariant.card,
            borderRadius: BorderRadius.circular(glass.radiusPill),
            enableBlur: false,
            enableShader: false,
            elevationShadow: false,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  starter.icon,
                  size: 13.5,
                  color: cl.textSecondary,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    starter.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: cl.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(
    BuildContext context,
    AppController app,
    AiController ai,
    ShadColors shad,
    CourseLensColors cl,
    bool isGlass, {
    required bool keyboardOpen,
  }) {
    final scopeLabel = app.isDemoMode
        ? '演示沙盒'
        : (app.schoolName.trim().isEmpty ? '实连教务' : app.schoolName.trim());
    final totalUsage =
        ai.showTokenUsage ? ai.activeConversation?.totalTokenUsage : null;
    final showDismissKeyboardBtn =
        keyboardOpen || (_isTouchMobilePlatform && _inputFocus.hasFocus);
    final thinkingActive = ai.thinkingLevel != AiThinkingLevel.auto;
    final activeAccent =
        isGlass ? context.liquidGlass.accent : shad.primary;

    final statusSegments = <String>[
      scopeLabel,
      ai.sendStudentIdentity ? '已附带学籍' : '已隐藏姓名学号',
      if (totalUsage != null && !totalUsage.isEmpty)
        '累计 ${totalUsage.totalTokens} tokens',
    ];

    final isEditing = _editingMessageId != null;

    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (isEditing)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 0),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.pencil, size: 12.5, color: activeAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '正在编辑上一条消息，发送后将替换原消息及其回复',
                    key: const Key('ai-edit-banner-text'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: cl.textSecondary),
                  ),
                ),
                TextButton(
                  key: const Key('ai-edit-cancel-btn'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                  ),
                  onPressed: _cancelEdit,
                  child: const Text('取消', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        if (_pendingAttachments.isNotEmpty) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
            child: SizedBox(
              height: 60,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _pendingAttachments.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, idx) {
                  final att = _pendingAttachments[idx];
                  return _ComposerPendingAttachmentTile(
                    key: ValueKey<String>(att.id),
                    attachment: att,
                    shad: shad,
                    cl: cl,
                    onRemove: () => setState(() {
                      _pendingAttachments.removeAt(idx);
                    }),
                  );
                },
              ),
            ),
          ),
          if (!ai.isGenerating)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: LiquidGlassChoicePill(
                  key: const Key('ai-composer-batch-import-image-pill'),
                  compact: true,
                  icon: LucideIcons.scanText,
                  label: '识别图中课表/实验排班并批量导入',
                  selected: false,
                  onTap: () => _submitText(_kBatchImageImportPrompt),
                ),
              ),
            ),
        ],
        Focus(
          onKeyEvent: _handleInputKey,
          child: TextField(
            key: const Key('ai-chat-input'),
            controller: _inputCtrl,
            focusNode: _inputFocus,
            minLines: 1,
            maxLines: 5,
            textInputAction: TextInputAction.newline,
            contentInsertionConfiguration: ContentInsertionConfiguration(
              allowedMimeTypes: const <String>[
                'image/png',
                'image/jpeg',
                'image/webp',
                'image/gif',
              ],
              onContentInserted: _handleInsertedContent,
            ),
            style: TextStyle(fontSize: 13.8, color: cl.textPrimary),
            decoration: InputDecoration(
              hintText: ai.isConfigured
                  ? (_pendingAttachments.isNotEmpty
                      ? '补充说明图片问题，或直接点击发送…'
                      : '问课表、算 GPA、发课表截图识别或粘贴补课通知…')
                  : '点击发送或先配置 API Key 即可开始对话…',
              hintStyle: TextStyle(fontSize: 13, color: cl.textTertiary),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
          child: Row(
            children: <Widget>[
              // 1. 附带图片按钮
              Tooltip(
                message: '附带图片对话',
                child: InkWell(
                  key: const Key('ai-attach-image-btn'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: ai.isGenerating ? null : _onAttachImagePressed,
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: _pendingAttachments.isNotEmpty
                          ? activeAccent.withValues(alpha: 0.14)
                          : shad.muted.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.imagePlus,
                          size: 13.5,
                          color: _pendingAttachments.isNotEmpty
                              ? activeAccent
                              : cl.textSecondary,
                        ),
                        if (_pendingAttachments.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 4),
                          Text(
                            '${_pendingAttachments.length}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: activeAccent,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 2. 思考等级快速调节按钮
              Tooltip(
                message: '调节模型思考等级（当前：${ai.thinkingLevel.displayLabel}）',
                child: InkWell(
                  key: const Key('ai-thinking-level-btn'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _showThinkingLevelSheet(context, ai),
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8.5),
                    decoration: BoxDecoration(
                      color: thinkingActive
                          ? activeAccent.withValues(alpha: 0.14)
                          : shad.muted.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.brain,
                          size: 13,
                          color:
                              thinkingActive ? activeAccent : cl.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.isSidePanel
                              ? ai.thinkingLevel.shortLabel
                              : '思考:${ai.thinkingLevel.shortLabel}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: thinkingActive
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: thinkingActive
                                ? activeAccent
                                : cl.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Icon(
                      ai.sendStudentIdentity
                          ? LucideIcons.userCheck
                          : LucideIcons.shieldCheck,
                      size: 12,
                      color: cl.textTertiary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        statusSegments.join(' · '),
                        key: const Key('ai-composer-status-text'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.8,
                          color: cl.textTertiary,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (showDismissKeyboardBtn) ...<Widget>[
                const SizedBox(width: 4),
                Tooltip(
                  message: '收起键盘',
                  child: InkWell(
                    key: const Key('ai-dismiss-keyboard-btn'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: _dismissKeyboard,
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: shad.muted.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        LucideIcons.chevronDown,
                        size: 15,
                        color: cl.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              if (ai.isGenerating)
                FilledButton.tonalIcon(
                  key: const Key('ai-stop-btn'),
                  onPressed: ai.stopGenerating,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  icon: const Icon(LucideIcons.square, size: 12),
                  label: const Text('停止', style: TextStyle(fontSize: 12)),
                )
              else
                FilledButton.icon(
                  key: const Key('ai-send-btn'),
                  onPressed: () => _submitText(
                    _inputCtrl.text,
                    includePendingAttachments: true,
                  ),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  icon: const Icon(LucideIcons.arrowUp, size: 14),
                  label: Text(
                    isEditing ? '重发' : '发送',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final wrappedInner = TextFieldTapRegion(
      child: Material(
        type: MaterialType.transparency,
        child: inner,
      ),
    );

    return LiquidGlassSurface(
      variant: LiquidGlassVariant.card,
      enableBlur: false,
      enableShader: false,
      elevationShadow: true,
      borderRadius: BorderRadius.circular(20),
      child: wrappedInner,
    );
  }
}

/// 已构建气泡的缓存条目：记录构建时所依据的全部输入，任一变化即视为失效。
class _CachedBubble {
  const _CachedBubble({
    required this.message,
    required this.compact,
    required this.showTokenUsage,
    required this.actionsEnabled,
    required this.canEdit,
    required this.canRegenerate,
    required this.widget,
  });

  final AiMessage message;
  final bool compact;
  final bool showTokenUsage;
  final bool actionsEnabled;
  final bool canEdit;
  final bool canRegenerate;
  final Widget widget;
}

class _ComposerPendingAttachmentTile extends StatelessWidget {
  const _ComposerPendingAttachmentTile({
    super.key,
    required this.attachment,
    required this.shad,
    required this.cl,
    required this.onRemove,
  });

  final AiImageAttachment attachment;
  final ShadColors shad;
  final CourseLensColors cl;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    Uint8List? bytes;
    if (attachment.hasImageData) {
      try {
        bytes = base64Decode(attachment.base64Data);
      } catch (_) {
        bytes = null;
      }
    }

    return SizedBox(
      width: 60,
      height: 60,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: shad.muted,
                  border: Border.all(
                    color: shad.border,
                    width: ShadMetrics.borderWidth,
                  ),
                ),
                child: bytes != null && bytes.isNotEmpty
                    ? Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          LucideIcons.image,
                          size: 18,
                          color: cl.textSecondary,
                        ),
                      )
                    : Icon(
                        LucideIcons.image,
                        size: 18,
                        color: cl.textSecondary,
                      ),
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: GestureDetector(
              key: Key('ai-remove-attachment-${attachment.id}'),
              onTap: onRemove,
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: Colors.black87,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  LucideIcons.x,
                  size: 11,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<AiImagePickSource?> _showIOSImageSourceSheet(BuildContext context) {
  return showShadSheet<AiImagePickSource>(
    context: context,
    builder: (sheetCtx) {
      final cl = sheetCtx.clColors;
      return ShadSheetScaffold(
        title: '添加图片附件',
        subtitle: '支持识别课表截图、考试通知或教务系统页面照片',
        showCloseButton: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: Icon(LucideIcons.images, size: 18, color: cl.brand),
                title: const Text('从系统相册选择', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  '选择最多 ${AiImagePickerService.maxAttachmentsPerMessage} 张截图或照片',
                  style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                ),
                onTap: () =>
                    Navigator.of(sheetCtx).pop(AiImagePickSource.photos),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: Icon(LucideIcons.camera, size: 18, color: cl.brand),
                title: const Text('拍照上传', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  '拍摄纸质课表、黑板或通知公告',
                  style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                ),
                onTap: () =>
                    Navigator.of(sheetCtx).pop(AiImagePickSource.camera),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: Icon(
                  LucideIcons.folderOpen,
                  size: 18,
                  color: cl.textSecondary,
                ),
                title: const Text('从「文件」选择', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  '浏览 iCloud Drive 或本地图片文件',
                  style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                ),
                onTap: () =>
                    Navigator.of(sheetCtx).pop(AiImagePickSource.files),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showAiThinkingLevelSheet(
  BuildContext context,
  AiController ai,
) =>
    _showThinkingLevelSheet(context, ai);

Future<void> _showThinkingLevelSheet(
  BuildContext context,
  AiController ai,
) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showShadSheet<void>(
    context: context,
    builder: (sheetCtx) {
      final watchedAi = sheetCtx.watch<AiController>();
      final cl = sheetCtx.clColors;
      const descriptions = <AiThinkingLevel, String>{
        AiThinkingLevel.auto: '不强行指定参数，完全遵循所选模型的原生默认配置（推荐）',
        AiThinkingLevel.off: '请求关闭思考链（reasoning_effort: none），最快返回结果',
        AiThinkingLevel.low: '轻量思考（reasoning_effort: low），兼顾响应速度与准确度',
        AiThinkingLevel.medium: '均衡思考（reasoning_effort: medium），适合排课推荐与成绩分析',
        AiThinkingLevel.high: '深度思考（reasoning_effort: high），适合复杂多约束规划与推演',
      };

      return ShadSheetScaffold(
        title: '模型思考等级',
        subtitle: '若当前模型不支持指定思考等级参数，系统会自动降级并继续回答',
        showCloseButton: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final level in AiThinkingLevel.values)
                ListTile(
                  key: Key('ai-thinking-option-${level.name}'),
                  selected: watchedAi.thinkingLevel == level,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  leading: Icon(
                    watchedAi.thinkingLevel == level
                        ? LucideIcons.circleCheck
                        : LucideIcons.brain,
                    size: 16,
                    color: watchedAi.thinkingLevel == level
                        ? cl.brand
                        : cl.textSecondary,
                  ),
                  title: Text(
                    level.displayLabel,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  subtitle: Text(
                    descriptions[level] ?? '',
                    style: TextStyle(fontSize: 11.5, color: cl.textTertiary),
                  ),
                  onTap: () async {
                    await watchedAi.updateThinkingLevel(level);
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _showConversationHistorySheet(
  BuildContext context,
  AiController ai,
) {
  return showShadSheet<void>(
    context: context,
    builder: (sheetCtx) {
      final watchedAi = sheetCtx.watch<AiController>();
      final cl = sheetCtx.clColors;
      final list = watchedAi.conversations;

      return ShadSheetScaffold(
        title: 'AI 对话历史',
        subtitle: list.isEmpty ? '当前暂无历史记录' : '保留最近 ${list.length} 条会话',
        showCloseButton: true,
        trailing: list.isNotEmpty
            ? TextButton(
                onPressed: () async {
                  await watchedAi.clearAllConversations();
                },
                child: const Text('清空'),
              )
            : null,
        child: list.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(
                    '发出第一条消息后会自动保存于此',
                    style: TextStyle(color: cl.textSecondary),
                  ),
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (ctx, index) {
                    final conv = list[index];
                    final active = conv.id == watchedAi.activeConversationId;
                    final convUsage =
                        watchedAi.showTokenUsage ? conv.totalTokenUsage : null;
                    return ListTile(
                      selected: active,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      leading: Icon(
                        LucideIcons.messageSquare,
                        size: 16,
                        color: active ? cl.brand : cl.textSecondary,
                      ),
                      title: Text(
                        conv.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                      subtitle: Text(
                        '${conv.messages.length} 条消息'
                        '${convUsage != null && !convUsage.isEmpty ? " · 共 ${convUsage.totalTokens} tokens" : ""}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cl.textTertiary,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: '删除会话',
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 15,
                          color: cl.textTertiary,
                        ),
                        onPressed: () => watchedAi.deleteConversation(conv.id),
                      ),
                      onTap: () {
                        watchedAi.selectConversation(conv.id);
                        Navigator.of(sheetCtx).pop();
                      },
                    );
                  },
                ),
              ),
      );
    },
  );
}

Future<void> _showModelSwitcherSheet(
  BuildContext context,
  AppController app,
  AiController ai,
) {
  return showShadSheet<void>(
    context: context,
    builder: (sheetCtx) {
      final watchedAi = sheetCtx.watch<AiController>();
      final cl = sheetCtx.clColors;
      final shad = sheetCtx.shad;
      final profiles = watchedAi.profiles;

      return ShadSheetScaffold(
        title: 'AI 模型与对话偏好',
        subtitle: '随时切换服务商、修改模型或调整思考等级与 Token 统计',
        showCloseButton: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (profiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '尚未配置任何 AI 模型端点。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cl.textSecondary),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: profiles.length,
                    itemBuilder: (_, idx) {
                      final p = profiles[idx];
                      final selected = p.id == watchedAi.activeProfileId;
                      return ListTile(
                        selected: selected,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: Icon(
                          selected ? LucideIcons.circleCheck : LucideIcons.cpu,
                          size: 16,
                          color: selected ? cl.brand : cl.textSecondary,
                        ),
                        title: Text(
                          '${p.displayTitle} · ${p.model}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                        subtitle: Text(
                          '${p.baseUrl}${p.keyHint.isNotEmpty ? " · ${p.keyHint}" : ""}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cl.textTertiary,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: '编辑或切换此网关下的模型',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            showAiQuickSetupSheet(context, editingProfile: p);
                          },
                          icon: Icon(
                            LucideIcons.pencil,
                            size: 15,
                            color: cl.textSecondary,
                          ),
                        ),
                        onTap: () async {
                          await watchedAi.selectActiveProfile(p.id);
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Divider(
                height: 1,
                thickness: ShadMetrics.borderWidth,
                color: shad.border,
              ),
              const SizedBox(height: 6),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('ai-sheet-token-usage-toggle'),
                  borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                  onTap: () =>
                      watchedAi.updateShowTokenUsage(!watchedAi.showTokenUsage),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          LucideIcons.coins,
                          size: 16,
                          color: cl.textSecondary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Text(
                                '显示 Token 用量统计',
                                style: TextStyle(fontSize: 13.2),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '在回复底部与会话栏展示输入、输出与总 Token 消耗',
                                style: TextStyle(
                                  fontSize: 11.2,
                                  color: cl.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppleGlassSwitch(
                          value: watchedAi.showTokenUsage,
                          semanticLabel: '显示 Token 用量统计',
                          onChanged: watchedAi.updateShowTokenUsage,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        app.openSettings(section: SettingsSectionTarget.ai);
                      },
                      child: const Text('在设置中管理'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        showAiQuickSetupSheet(context);
                      },
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text('新增模型配置'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
