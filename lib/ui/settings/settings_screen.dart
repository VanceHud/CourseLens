import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../ai/ai_assistant_screen.dart';
import '../ai/ai_quick_setup_sheet.dart';
import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/active_tab_controller.dart';
import '../core/motion.dart';
import '../core/status_header.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';
import 'cloud_tasks_sheet.dart';
import 'login_shared.dart';
import 'self_test_sheet.dart';
import 'settings_components.dart';

export 'login_shared.dart' show LoginProtocolMode;

enum _SettingsSectionId {
  account,
  login,
  ai,
  cloud,
  appearance,
  reminders,
  relay,
  data,
}

/// 「设置」标签页：
/// - 桌面宽屏（`>= 980px`）：左侧极简无框分区目录（滚动联动高亮 + 平滑锚点跳转）+ 居中阅读宽度单栏（`maxWidth: 720px`）；
/// - 中等窗口（`720–979px`）：纯净居中单栏（`maxWidth: 680px`）；
/// - 手机窄屏（`< 720px`）：Inset Grouped 分组列表 + 统一三段协议条 + 随滚动收起的 Apple 液态玻璃大标题。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const double _desktopRailBreakpoint = 980.0;
  static const double _maxContentWidth = 720.0;

  final ScrollController _scrollCtrl = ScrollController();
  final Map<_SettingsSectionId, GlobalKey> _sectionKeys =
      <_SettingsSectionId, GlobalKey>{
    for (final id in _SettingsSectionId.values) id: GlobalKey(),
  };

  final ValueNotifier<bool> _isScrolledNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<_SettingsSectionId> _activeSectionNotifier =
      ValueNotifier<_SettingsSectionId>(_SettingsSectionId.account);
  bool _showingSectionRail = false;
  double _lastSpyOffset = -9999.0;
  int _jumpEpoch = 0;
  bool _isJumping = false;
  _SettingsSectionId? _pinnedJumpSection;
  double? _pinnedJumpOffset;
  bool _showOptionalSchoolMeta = false;
  bool _webhookExpanded = false;
  bool _shortcutsGuideExpanded = false;

  final TextEditingController _schoolNameCtrl = TextEditingController();
  final TextEditingController _schoolIdCtrl = TextEditingController();
  final TextEditingController _academicUrlCtrl = TextEditingController();
  final TextEditingController _casUrlCtrl = TextEditingController();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _captchaCtrl = TextEditingController();
  final TextEditingController _workerLabelCtrl = TextEditingController();
  final TextEditingController _workerUrlCtrl = TextEditingController();
  final TextEditingController _workerApiKeyCtrl = TextEditingController();
  final TextEditingController _webhookUrlCtrl = TextEditingController();
  final TextEditingController _webhookSecretCtrl = TextEditingController();
  final TextEditingController _webhookChatIdCtrl = TextEditingController();
  final TextEditingController _relayCtrl = TextEditingController();
  final FocusNode _usernameFocus = FocusNode();

  LoginProtocolMode _protocolMode = LoginProtocolMode.jwglxt;
  AcademicSystem _system = AcademicSystem.AUTO;
  bool _requireSecure = false;
  bool _obscurePassword = true;
  bool _obscureWorkerKey = true;

  String _webhookProvider = 'auto';
  bool _obscureWebhookSecret = true;
  bool _webhookOnGrabSuccess = true;
  bool _webhookOnGrabError = true;
  bool _webhookOnGradeChange = true;
  bool _webhookOnExamChange = true;
  bool _webhookOnScheduleChange = true;
  String _syncedWebhookSig = '';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_handleScroll);
    final controller = context.read<AppController>();
    if (!controller.isDemoMode &&
        controller.activeAcademicBaseUrl.trim().isNotEmpty) {
      _schoolNameCtrl.text = controller.schoolName;
      _schoolIdCtrl.text = controller.schoolId;
      _academicUrlCtrl.text = controller.activeAcademicBaseUrl;
      _casUrlCtrl.text = controller.activeCasBaseUrl;
      _protocolMode = controller.isWorkerSessionActive
          ? LoginProtocolMode.worker
          : (controller.activeCasBaseUrl.trim().isNotEmpty
              ? LoginProtocolMode.cas
              : LoginProtocolMode.jwglxt);
      _system = AcademicSystem.fromIdOrAuto(controller.studySystemId);
      _requireSecure =
          controller.activeAcademicBaseUrl.toLowerCase().startsWith('https://');
    } else {
      final profile = controller.lastActiveProfile;
      if (profile != null) {
        _schoolNameCtrl.text = profile.schoolName;
        _schoolIdCtrl.text = profile.schoolId;
        _academicUrlCtrl.text = profile.academicBaseUrl;
        _casUrlCtrl.text = profile.casBaseUrl;
        _usernameCtrl.text = profile.accountKey;
        _protocolMode = profile.workerUrl.trim().isNotEmpty
            ? LoginProtocolMode.worker
            : (profile.casBaseUrl.trim().isNotEmpty
                ? LoginProtocolMode.cas
                : LoginProtocolMode.jwglxt);
        _system = AcademicSystem.fromIdOrAuto(profile.systemId);
        _requireSecure = profile.requireSecure;
      }
    }
    final savedProfileWorkerUrl =
        controller.lastActiveProfile?.workerUrl.trim() ?? '';
    final initialWorkerUrl = controller.isWorkerSessionActive
        ? controller.activeWorkerUrl
        : (savedProfileWorkerUrl.isNotEmpty
            ? savedProfileWorkerUrl
            : controller.workerBaseUrl);
    _workerUrlCtrl.text = initialWorkerUrl;
    final matchedGw = controller.savedGatewayForUrl(initialWorkerUrl);
    if (matchedGw != null && matchedGw.label.isNotEmpty) {
      _workerLabelCtrl.text = matchedGw.label;
    }
    if (controller.isWorkerSessionActive) {
      _protocolMode = LoginProtocolMode.worker;
    }
    _relayCtrl.text = controller.relayBaseUrl;
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_handleScroll);
    _scrollCtrl.dispose();
    _isScrolledNotifier.dispose();
    _activeSectionNotifier.dispose();
    _schoolNameCtrl.dispose();
    _schoolIdCtrl.dispose();
    _academicUrlCtrl.dispose();
    _casUrlCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _captchaCtrl.dispose();
    _workerLabelCtrl.dispose();
    _workerUrlCtrl.dispose();
    _workerApiKeyCtrl.dispose();
    _webhookUrlCtrl.dispose();
    _webhookSecretCtrl.dispose();
    _webhookChatIdCtrl.dispose();
    _relayCtrl.dispose();
    _usernameFocus.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients || !mounted) return;
    final pos = _scrollCtrl.position;
    final offset = pos.pixels;
    final currentScrolled = _isScrolledNotifier.value;
    final nextScrolled = currentScrolled ? offset > 4.0 : offset > 22.0;
    if (nextScrolled != currentScrolled) {
      _isScrolledNotifier.value = nextScrolled;
    }

    if (!_showingSectionRail || _isJumping) {
      return;
    }

    if (_pinnedJumpSection != null && _pinnedJumpOffset != null) {
      if ((offset - _pinnedJumpOffset!).abs() <= 24.0) {
        if (_activeSectionNotifier.value != _pinnedJumpSection) {
          _activeSectionNotifier.value = _pinnedJumpSection!;
        }
        return;
      }
      _pinnedJumpSection = null;
      _pinnedJumpOffset = null;
    }

    final nearTop = offset <= 8.0;
    final nearBottom =
        pos.maxScrollExtent > 0 && offset >= pos.maxScrollExtent - 20.0;
    if (!nearTop && !nearBottom && (offset - _lastSpyOffset).abs() < 24.0) {
      return;
    }
    _lastSpyOffset = offset;

    final nextActive = _resolveVisibleSection();
    if (nextActive != _activeSectionNotifier.value) {
      _activeSectionNotifier.value = nextActive;
    }
  }

  _SettingsSectionId _resolveVisibleSection() {
    if (_scrollCtrl.hasClients) {
      final pos = _scrollCtrl.position;
      if (pos.maxScrollExtent > 0 &&
          pos.pixels >= pos.maxScrollExtent - 16.0) {
        _SettingsSectionId? bottomMost;
        double maxTop = double.negativeInfinity;
        for (final entry in _sectionKeys.entries) {
          final ro = entry.value.currentContext?.findRenderObject();
          if (ro is RenderBox && ro.hasSize) {
            final top = ro.localToGlobal(Offset.zero).dy;
            if (top > maxTop) {
              maxTop = top;
              bottomMost = entry.key;
            }
          }
        }
        if (bottomMost != null) return bottomMost;
      }
    }

    final screenRo = context.findRenderObject();
    if (screenRo is! RenderBox || !screenRo.hasSize) {
      return _activeSectionNotifier.value;
    }
    final topThreshold = screenRo.localToGlobal(Offset.zero).dy + 148.0;
    _SettingsSectionId candidate = _SettingsSectionId.account;
    double bestDelta = double.negativeInfinity;

    for (final entry in _sectionKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final top = ro.localToGlobal(Offset.zero).dy;
      final delta = top - topThreshold;
      if (delta <= 0 && delta > bestDelta) {
        bestDelta = delta;
        candidate = entry.key;
      }
    }
    return candidate;
  }

  Future<void> _jumpToSection(_SettingsSectionId id) async {
    final epoch = ++_jumpEpoch;
    _activeSectionNotifier.value = id;
    _pinnedJumpSection = id;
    _pinnedJumpOffset = null;
    _isJumping = true;
    final ctx = _sectionKeys[id]?.currentContext;
    if (ctx == null) {
      _isJumping = false;
      return;
    }
    final motion = CourseLensMotion.of(context);
    await Scrollable.ensureVisible(
      ctx,
      duration: motion.allowsTransform ? motion.normal : Duration.zero,
      curve: motion.enterCurve,
      alignment: 0.04,
    );
    if (!mounted || epoch != _jumpEpoch) return;
    _isJumping = false;
    _activeSectionNotifier.value = id;
    _pinnedJumpSection = id;
    _pinnedJumpOffset = _scrollCtrl.hasClients ? _scrollCtrl.offset : null;
    _lastSpyOffset = _pinnedJumpOffset ?? -9999.0;
    _isScrolledNotifier.value =
        _scrollCtrl.hasClients && _scrollCtrl.offset > 8.0;
  }

  void _syncWebhookControlsIfNeeded(WorkerWebhookConfig? cfg) {
    if (cfg == null) return;
    final sig =
        '${cfg.updatedAt}|${cfg.provider}|${cfg.telegramChatId}|${cfg.onGrabSuccess}|${cfg.onGrabError}|${cfg.onGradeChange}|${cfg.onExamChange}|${cfg.onScheduleChange}';
    if (_syncedWebhookSig == sig) return;
    _syncedWebhookSig = sig;
    _webhookProvider = cfg.provider.isNotEmpty ? cfg.provider : 'auto';
    if (_webhookChatIdCtrl.text.trim().isEmpty &&
        cfg.telegramChatId.isNotEmpty) {
      _webhookChatIdCtrl.text = cfg.telegramChatId;
    }
    _webhookOnGrabSuccess = cfg.onGrabSuccess;
    _webhookOnGrabError = cfg.onGrabError;
    _webhookOnGradeChange = cfg.onGradeChange;
    _webhookOnExamChange = cfg.onExamChange;
    _webhookOnScheduleChange = cfg.onScheduleChange;
  }

  void _applyPreset(SchoolPreset preset) {
    final profile = preset.profile;
    setState(() {
      _schoolNameCtrl.text = profile.schoolName;
      _schoolIdCtrl.text = profile.schoolId;
      _academicUrlCtrl.text = profile.academicBaseUrl;
      _casUrlCtrl.text = profile.casBaseUrl;
      _protocolMode = profile.casBaseUrl.trim().isNotEmpty
          ? LoginProtocolMode.cas
          : LoginProtocolMode.jwglxt;
      _system = AcademicSystem.fromIdOrAuto(profile.systemId);
      _requireSecure = profile.requireSecure;
    });
    context.read<AppController>().clearLastError();
  }

  Future<void> _showSchoolPresetDialog(
    BuildContext context,
    AppController controller,
  ) async {
    final chosen = await showSchoolPresetPickerDialog(context);
    if (chosen != null && mounted) {
      _applyPreset(chosen);
    }
  }

  AccountProfile _draftProfile() => buildDraftAcademicProfile(
        academicBaseUrl: _academicUrlCtrl.text,
        protocolMode: _protocolMode,
        casBaseUrl: _casUrlCtrl.text,
        username: _usernameCtrl.text,
        system: _system,
        requireSecure: _requireSecure,
        schoolName: _schoolNameCtrl.text,
        schoolId: _schoolIdCtrl.text,
      );

  bool get _hasPlainTextHttpUrl {
    final a = _academicUrlCtrl.text.trim().toLowerCase();
    final c = _protocolMode == LoginProtocolMode.cas
        ? _casUrlCtrl.text.trim().toLowerCase()
        : '';
    return a.startsWith('http://') || c.startsWith('http://');
  }

  bool get _canSubmitDirectLogin =>
      _academicUrlCtrl.text.trim().isNotEmpty &&
      _usernameCtrl.text.trim().isNotEmpty &&
      _passwordCtrl.text.isNotEmpty;

  bool _canSubmitWorkerLogin(AppController controller) =>
      _workerUrlCtrl.text.trim().isNotEmpty &&
      (_workerApiKeyCtrl.text.trim().isNotEmpty ||
          controller.hasSavedKeyHintForUrl(_workerUrlCtrl.text));

  bool _canSaveWorkerConfigOnly(AppController controller) =>
      _workerUrlCtrl.text.trim().isNotEmpty &&
      (_workerApiKeyCtrl.text.trim().isNotEmpty ||
          controller.savedGatewayForUrl(_workerUrlCtrl.text) != null);

  Future<void> _syncRelayInputIfDirty(AppController controller) async {
    final relayText = _relayCtrl.text.trim();
    if (relayText.isNotEmpty && relayText != controller.relayBaseUrl) {
      await controller.updateRelayBaseUrl(relayText);
    }
  }

  Future<void> _submitWorkerLogin(
    BuildContext context,
    AppController controller,
  ) async {
    final ok = await controller.loginWithWorkerApiKey(
      workerUrl: _workerUrlCtrl.text,
      apiKey: _workerApiKeyCtrl.text,
      label: _workerLabelCtrl.text,
      preferredSchoolId: _schoolIdCtrl.text,
      preferredSchoolName: _schoolNameCtrl.text,
    );
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final warning = controller.lastError ?? '';
    if (ok && warning.isNotEmpty) {
      _workerApiKeyCtrl.clear();
      setState(() {});
      messenger.showSnackBar(
        SnackBar(
          content: Text(warning),
          backgroundColor: CourseLensTheme.dangerRed,
        ),
      );
    } else if (ok) {
      _workerApiKeyCtrl.clear();
      setState(() {});
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '已连接并保存 Worker 网关：${controller.identity.name.isEmpty ? controller.accountKey : controller.identity.name}（${controller.scheduleTermId}）',
          ),
        ),
      );
    } else if ((controller.lastError ?? '').isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(controller.lastError!),
          backgroundColor: CourseLensTheme.dangerRed,
        ),
      );
    }
  }

  Future<void> _handleSaveWorkerConfigOnly(
    BuildContext context,
    AppController controller,
  ) async {
    final saved = await controller.saveWorkerGatewayConfig(
      workerUrl: _workerUrlCtrl.text,
      apiKey: _workerApiKeyCtrl.text,
      label: _workerLabelCtrl.text,
      schoolId: _schoolIdCtrl.text,
      schoolName: _schoolNameCtrl.text,
    );
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final warning = controller.lastError ?? '';
    if (saved != null) {
      _workerApiKeyCtrl.clear();
      setState(() {
        _workerUrlCtrl.text = saved.workerUrl;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            warning.isNotEmpty
                ? warning
                : '已离线保存网关配置：${saved.displayTitle}${saved.keyHint.isNotEmpty ? "（${saved.keyHint}）" : ""}',
          ),
          backgroundColor:
              warning.isNotEmpty ? CourseLensTheme.dangerRed : null,
        ),
      );
    } else if ((controller.lastError ?? '').isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(controller.lastError!),
          backgroundColor: CourseLensTheme.dangerRed,
        ),
      );
    }
  }

  Future<void> _handlePushWebViewCookiesToWorker(
    BuildContext context,
    AppController controller,
  ) async {
    final portalUrl = _academicUrlCtrl.text.trim().isNotEmpty
        ? _academicUrlCtrl.text.trim()
        : (!controller.isDemoMode
            ? controller.activeAcademicBaseUrl.trim()
            : '');
    if (portalUrl.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('请先填写学校教务系统根地址，或点击「选择预设模板」后再扫码注入'),
          ),
        );
      return;
    }
    final profile = _draftProfile();
    final hosts = <String>{...profile.allowedHosts};
    for (final raw in <String>[portalUrl, profile.casBaseUrl]) {
      final parsed = Urls.parseUrl(raw.trim());
      if (parsed != null && parsed.host.isNotEmpty) hosts.add(parsed.host);
    }
    final capture = await openBrowserSessionLogin(
      context,
      initialUrl: portalUrl,
      academicBaseUrl: portalUrl,
      allowedHosts: hosts.toList(growable: false),
      requireSecure: profile.requireSecure,
    );
    if (capture == null || !context.mounted) return;

    final ok = await controller.pushBrowserCaptureToWorker(
      capture: capture,
      portalUrl: portalUrl,
      workerUrlOverride: _workerUrlCtrl.text,
      apiKeyOverride: _workerApiKeyCtrl.text,
      label: _workerLabelCtrl.text,
      systemId: _system.name,
    );
    if (!context.mounted) return;
    if (ok) {
      _workerApiKeyCtrl.clear();
      setState(() {});
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? controller.statusMessage
                : (controller.lastError ?? '注入云端会话 Cookie 失败'),
          ),
          backgroundColor: ok && (controller.lastError ?? '').isEmpty
              ? null
              : CourseLensTheme.dangerRed,
        ),
      );
  }

  Future<void> _handleProbeWorker(
    BuildContext context,
    AppController controller,
  ) async {
    final status =
        await controller.probeWorkerGatewayHealth(_workerUrlCtrl.text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(status.message),
          backgroundColor: status.ok
              ? CourseLensTheme.successGreen
              : CourseLensTheme.dangerRed,
        ),
      );
  }

  Future<void> _submitDirectLogin(
    BuildContext context,
    AppController controller,
  ) async {
    final submittedCaptcha = _captchaCtrl.text.trim();
    if (_protocolMode == LoginProtocolMode.cas &&
        _casUrlCtrl.text.trim().isEmpty) {
      const msg = 'CAS 统一认证模式下请填写学校 CAS 地址，或切换为「正方原生直连 (jwglxt)」';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(msg)));
      return;
    }

    await _syncRelayInputIfDirty(controller);
    final ok = await controller.loginWithCredentials(
      profile: _draftProfile(),
      username: _usernameCtrl.text,
      password: _passwordCtrl.text,
      captcha: submittedCaptcha.isEmpty ? null : submittedCaptcha,
    );
    _captchaCtrl.clear();
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (ok) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '登录成功：${controller.identity.name.isEmpty ? controller.accountKey : controller.identity.name}（${controller.scheduleTermId}）',
          ),
        ),
      );
    } else if ((controller.lastError ?? '').isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(controller.lastError!),
          backgroundColor: CourseLensTheme.dangerRed,
        ),
      );
    }
  }

  Future<void> _handleRefreshCaptcha(AppController controller) async {
    _captchaCtrl.clear();
    await _syncRelayInputIfDirty(controller);
    await controller.refreshCaptcha(
      profile: _draftProfile(),
      username: _usernameCtrl.text,
      password: _passwordCtrl.text,
    );
  }

  Future<void> _handleBrowserLogin(
    BuildContext context,
    AppController controller,
  ) async {
    final profile = _draftProfile();
    final initial = (_protocolMode == LoginProtocolMode.cas &&
            profile.casBaseUrl.trim().isNotEmpty)
        ? profile.casBaseUrl.trim()
        : profile.academicBaseUrl.trim();
    if (initial.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写学校教务地址')),
      );
      return;
    }
    final hosts = <String>{...profile.allowedHosts};
    for (final raw in <String>[profile.academicBaseUrl, profile.casBaseUrl]) {
      final parsed = Urls.parseUrl(raw.trim());
      if (parsed != null && parsed.host.isNotEmpty) hosts.add(parsed.host);
    }

    await _syncRelayInputIfDirty(controller);
    if (!context.mounted) return;
    final capture = await openBrowserSessionLogin(
      context,
      initialUrl: initial,
      academicBaseUrl: profile.academicBaseUrl.trim(),
      allowedHosts: hosts.toList(growable: false),
      requireSecure: profile.requireSecure,
    );
    if (capture != null && context.mounted) {
      final ok = await controller.adoptBrowserCapture(
        profile: profile,
        capture: capture,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? '已成功接管浏览器会话：${controller.accountKey}'
                  : (controller.lastError ?? '接管浏览器会话失败'),
            ),
            backgroundColor: ok ? null : CourseLensTheme.dangerRed,
          ),
        );
    }
  }

  Future<void> _handleProbeRelay(
    BuildContext context,
    AppController controller,
  ) async {
    final status = await controller.probeRelayHealth(_relayCtrl.text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(status.message),
          backgroundColor: status.ok
              ? CourseLensTheme.successGreen
              : CourseLensTheme.dangerRed,
        ),
      );
  }

  Future<void> _confirmClearAll(
    BuildContext context,
    AppController controller,
  ) async {
    final confirmed = await showGlassConfirmDialog(
      context: context,
      icon: LucideIcons.trash2,
      title: '确认清除全部本地数据？',
      message: controller.isGrabFeatureEnabled
          ? '这将抹除系统安全存储中的口令、API Key、已保存 Cookie 会话、自定义课程与抢课队列，并恢复至离线演示模式。'
          : '这将抹除系统安全存储中的口令、API Key、已保存 Cookie 会话与自定义课程，并恢复至离线演示模式。',
      confirmLabel: '彻底清除',
      destructive: true,
    );
    if (confirmed == true && context.mounted) {
      await controller.clearAllLocalData();
      setState(() {
        _relayCtrl.text = controller.relayBaseUrl;
        _workerLabelCtrl.clear();
        _workerUrlCtrl.text = controller.workerBaseUrl;
        _workerApiKeyCtrl.clear();
        _webhookUrlCtrl.clear();
        _webhookSecretCtrl.clear();
        _webhookChatIdCtrl.clear();
        _syncedWebhookSig = '';
        _captchaCtrl.clear();
      });
      if (context.mounted) {
        showCourseLensSnackBar(
          context,
          '已彻底清除本机凭据与本地偏好数据',
          tone: InfoBannerTone.success,
        );
      }
    }
  }

  List<SettingsNavItem<_SettingsSectionId>> _buildNavItems(
    AppController controller,
  ) {
    final hasDesktopOptions = controller.supportsDesktopTray ||
        controller.supportsLaunchAtStartup ||
        controller.supportsMacOsMenuBar ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS);
    final hasLiveActivities = controller.supportsLiveActivities;
    return <SettingsNavItem<_SettingsSectionId>>[
      const SettingsNavItem(
        id: _SettingsSectionId.account,
        label: '账号与连接',
        icon: LucideIcons.userCheck,
      ),
      const SettingsNavItem(
        id: _SettingsSectionId.login,
        label: '教务登录',
        icon: LucideIcons.keyRound,
      ),
      const SettingsNavItem(
        id: _SettingsSectionId.ai,
        label: 'AI 模型',
        icon: LucideIcons.aperture,
      ),
      if (controller.isWorkerSessionActive)
        const SettingsNavItem(
          id: _SettingsSectionId.cloud,
          label: '云端托管',
          icon: LucideIcons.cloudCog,
        ),
      if (kIsWeb)
        const SettingsNavItem(
          id: _SettingsSectionId.relay,
          label: '网络中继',
          icon: LucideIcons.globe,
        ),
      const SettingsNavItem(
        id: _SettingsSectionId.appearance,
        label: '外观与体验',
        icon: LucideIcons.palette,
      ),
      SettingsNavItem(
        id: _SettingsSectionId.reminders,
        label: hasDesktopOptions
            ? '提醒与桌面'
            : (hasLiveActivities ? '提醒与灵动岛' : '课程提醒'),
        icon: LucideIcons.bell,
      ),
      if (!kIsWeb)
        const SettingsNavItem(
          id: _SettingsSectionId.relay,
          label: '网络中继',
          icon: LucideIcons.globe,
        ),
      const SettingsNavItem(
        id: _SettingsSectionId.data,
        label: '数据与诊断',
        icon: LucideIcons.database,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ActiveAppControllerBuilder(
      builder: (context, controller) {
        final pendingTarget = controller.consumePendingSettingsSection();
        if (pendingTarget != null) {
          final mapped = _mapSectionTarget(pendingTarget);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_jumpToSection(mapped));
          });
        }
        final shad = context.shad;
        final isGlass = context.isLiquidGlassEnabled;
        final glass = context.liquidGlass;
        _syncWebhookControlsIfNeeded(controller.workerWebhookConfig);

        return Scaffold(
          backgroundColor: isGlass ? Colors.transparent : null,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final windowWidth = MediaQuery.sizeOf(context).width;
              final showSectionRail =
                  windowWidth >= _desktopRailBreakpoint && width >= 640;
              _showingSectionRail = showSectionRail;
              final isDesktop = width > CourseLensMetrics.desktopBreakpoint;
              final hasShellSidebar =
                  windowWidth > CourseLensMetrics.desktopBreakpoint;
              final isNarrow = width < CourseLensMetrics.narrowBreakpoint;
              final horizontalPad = isGlass
                  ? (isNarrow ? 16.0 : 24.0)
                  : (isNarrow ? 14.0 : 24.0);
              final railWidth = width < 900 ? 152.0 : 168.0;
              final railGap = width < 900 ? 18.0 : 28.0;
              final railLeadingPad = width < 900 ? 18.0 : horizontalPad;
              final bottomPad =
                  (width <= CourseLensMetrics.desktopBreakpoint && isGlass)
                      ? AppleGlassBottomBar.listBottomClearance +
                          MediaQuery.paddingOf(context).bottom
                      : (isGlass ? 36.0 : CourseLensMetrics.space7);

              final navItems = _buildNavItems(controller);

              final sectionsColumn = _buildSectionsColumn(
                context,
                controller: controller,
                isNarrow: isNarrow,
              );

              final showTransientStatus = controller.isBusy ||
                  controller.statusMessage.trim().isNotEmpty;

              final Widget statusBanner = StatusHeaderBanner(
                isDemoMode: false,
                schoolName: controller.schoolName,
                studentName: controller.identity.name,
                studentId: controller.identity.studentId,
                department: controller.identity.department,
                className: controller.identity.className,
                statusMessage: controller.statusMessage,
                isBusy: controller.isBusy,
              );

              final Widget scrollBody = RepaintBoundary(
                child: ListView(
                  controller: _scrollCtrl,
                  padding: EdgeInsets.fromLTRB(
                    showSectionRail ? 0 : horizontalPad,
                    isDesktop ? 10 : (isGlass ? 4 : 12),
                    horizontalPad,
                    bottomPad,
                  ),
                  children: <Widget>[
                    Align(
                      alignment: showSectionRail
                          ? Alignment.topLeft
                          : Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              isDesktop ? _maxContentWidth : double.infinity,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (!isGlass && !isDesktop) ...<Widget>[
                              _buildShadHeader(
                                context,
                                controller,
                                isNarrow: isNarrow,
                                showBackButton: !hasShellSidebar,
                              ),
                              const SizedBox(height: CourseLensMetrics.space4),
                            ],
                            if (showTransientStatus) statusBanner,
                            sectionsColumn,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );

              final Widget mainContent = showSectionRail
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            railLeadingPad,
                            10,
                            railGap,
                            24,
                          ),
                          child: ValueListenableBuilder<_SettingsSectionId>(
                            valueListenable: _activeSectionNotifier,
                            builder: (_, activeSection, _) {
                              final effectiveActive =
                                  navItems.any((e) => e.id == activeSection)
                                      ? activeSection
                                      : navItems.first.id;
                              return SettingsSectionRail<_SettingsSectionId>(
                                key: const Key('settings-section-rail'),
                                width: railWidth,
                                items: navItems,
                                activeId: effectiveActive,
                                onSelect: (id) => unawaited(_jumpToSection(id)),
                              );
                            },
                          ),
                        ),
                        Expanded(child: scrollBody),
                      ],
                    )
                  : scrollBody;

              if (isGlass) {
                final headerSubtitle = controller.isDemoMode
                    ? '演示沙盒'
                    : (controller.schoolName.trim().isEmpty
                        ? null
                        : controller.schoolName);
                final (glassStatusLabel, glassStatusColor) = switch (
                  controller.serverConnectionState
                ) {
                  ServerConnectionState.demo => ('演示模式', glass.systemOrange),
                  ServerConnectionState.offlineCached => (
                      '离线缓存',
                      glass.systemOrange,
                    ),
                  ServerConnectionState.unreachable => (
                      '连接受限',
                      glass.systemOrange,
                    ),
                  ServerConnectionState.sessionExpired => (
                      '待重新登录',
                      glass.systemRed,
                    ),
                  ServerConnectionState.online => ('实连在线', glass.systemGreen),
                };
                final pillHeight =
                    AppleToolbarMetrics.pillHeight(isNarrow: !isDesktop);
                final leadingWidget = !hasShellSidebar
                    ? AppleToolbarGlassCluster(
                        height: pillHeight,
                        children: <Widget>[
                          AppleToolbarActionItem(
                            key: const Key('settings-back-button'),
                            tooltip: '返回',
                            icon: LucideIcons.chevronLeft,
                            onPressed: controller.closeSettings,
                          ),
                        ],
                      )
                    : null;
                final trailingPill = AppleToolbarStatusPill(
                  height: pillHeight,
                  label: glassStatusLabel,
                  dotColor: glassStatusColor,
                );
                final Widget header = isDesktop
                    ? ApplePageHeader(
                        title: '设置',
                        subtitle: headerSubtitle,
                        isWide: true,
                        isScrolled: false,
                        showScrolledHairline: false,
                        horizontalPadding: horizontalPad,
                        leading: leadingWidget,
                        trailing: trailingPill,
                      )
                    : ValueListenableBuilder<bool>(
                        valueListenable: _isScrolledNotifier,
                        builder: (_, isScrolled, _) => ApplePageHeader(
                          title: '设置',
                          subtitle: headerSubtitle,
                          isWide: false,
                          isScrolled: isScrolled,
                          showScrolledHairline: true,
                          horizontalPadding: horizontalPad,
                          leading: leadingWidget,
                          trailing: trailingPill,
                        ),
                      );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    header,
                    Expanded(
                      child: !isDesktop
                          ? ValueListenableBuilder<bool>(
                              valueListenable: _isScrolledNotifier,
                              child: mainContent,
                              builder: (_, isScrolled, child) =>
                                  AppleScrollEdgeContainer(
                                isScrolled: isScrolled,
                                child: child!,
                              ),
                            )
                          : mainContent,
                    ),
                  ],
                );
              }

              if (isDesktop) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        showSectionRail ? railLeadingPad : horizontalPad,
                        18,
                        horizontalPad,
                        14,
                      ),
                      child: Align(
                        alignment: showSectionRail
                            ? Alignment.centerLeft
                            : Alignment.center,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: showSectionRail
                                ? (_maxContentWidth + railWidth + railGap)
                                : _maxContentWidth,
                          ),
                          child: _buildShadHeader(
                            context,
                            controller,
                            isNarrow: false,
                            showBackButton: false,
                          ),
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: ShadMetrics.borderWidth,
                      color: shad.border.withValues(alpha: 0.7),
                    ),
                    Expanded(child: mainContent),
                  ],
                );
              }

              return mainContent;
            },
          ),
        );
      },
    );
  }

  Widget _buildShadHeader(
    BuildContext context,
    AppController controller, {
    required bool isNarrow,
    required bool showBackButton,
  }) {
    final shad = context.shad;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (showBackButton) ...<Widget>[
          IconButton(
            key: const Key('settings-back-button'),
            tooltip: '返回',
            visualDensity: VisualDensity.compact,
            onPressed: controller.closeSettings,
            icon: Icon(
              LucideIcons.arrowLeft,
              size: 19,
              color: shad.foreground,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '设置',
                style: TextStyle(
                  fontSize: isNarrow ? 21 : 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: shad.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '管理教务连接、外观偏好与本地数据',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: shad.mutedForeground,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        StatusPill(
          label: switch (controller.serverConnectionState) {
            ServerConnectionState.demo => '演示模式',
            ServerConnectionState.offlineCached => '离线缓存',
            ServerConnectionState.unreachable => '连接受限',
            ServerConnectionState.sessionExpired => '待重新登录',
            ServerConnectionState.online => '实连在线',
          },
          color: switch (controller.serverConnectionState) {
            ServerConnectionState.demo ||
            ServerConnectionState.offlineCached ||
            ServerConnectionState.unreachable =>
              CourseLensTheme.warningAmber,
            ServerConnectionState.sessionExpired => CourseLensTheme.dangerRed,
            ServerConnectionState.online => CourseLensTheme.successGreen,
          },
          compact: true,
        ),
      ],
    );
  }

  Widget _buildSectionsColumn(
    BuildContext context, {
    required AppController controller,
    required bool isNarrow,
  }) {
    final shad = context.shad;
    final sectionGap = SizedBox(height: isNarrow ? 20 : 24);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildAccountSection(context, controller),
        sectionGap,
        _buildLoginSection(context, controller),
        sectionGap,
        _buildAiSection(context, controller),
        if (controller.isWorkerSessionActive) ...<Widget>[
          sectionGap,
          _buildWorkerCloudSection(context, controller),
        ],
        if (kIsWeb) ...<Widget>[
          sectionGap,
          _buildWebRelaySection(context, controller),
        ],
        sectionGap,
        _buildAppearanceSection(context, controller),
        sectionGap,
        _buildRemindersAndDesktopSection(context, controller),
        if (!kIsWeb) ...<Widget>[
          sectionGap,
          _buildWebRelaySection(context, controller),
        ],
        sectionGap,
        _buildStorageAndDiagnosticsSection(context, controller),
        const SizedBox(height: 24),
        Center(
          child: Text(
            'CourseLens · 账号凭据仅保存于系统安全存储',
            style: TextStyle(
              fontSize: 11.5,
              color: shad.textTertiary,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 1: 账号与连接（身份概览 Hero + 已归档会话）
  // ---------------------------------------------------------------------------

  Widget _buildAccountSection(
    BuildContext context,
    AppController controller,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final isDemo = controller.isDemoMode;

    final primaryName = isDemo
        ? '演示沙盒模式'
        : (controller.identity.name.trim().isNotEmpty
            ? controller.identity.name.trim()
            : (controller.accountKey.trim().isNotEmpty
                ? controller.accountKey.trim()
                : '已连接教务账号'));

    final orgParts = <String>[
      if (controller.identity.department.trim().isNotEmpty)
        controller.identity.department.trim(),
      if (controller.identity.className.trim().isNotEmpty)
        controller.identity.className.trim(),
    ].join(' / ');

    final liveMeta = <String>[
      if (controller.accountKey.trim().isNotEmpty &&
          controller.accountKey.trim() != primaryName)
        controller.accountKey.trim(),
      if (controller.schoolName.trim().isNotEmpty) controller.schoolName.trim(),
      if (orgParts.isNotEmpty) orgParts,
    ].join(' · ');

    final secondaryText = isDemo
        ? '离线模拟数据 · 可在下方连接真实高校教务'
        : (liveMeta.isNotEmpty
            ? liveMeta
            : (controller.isWorkerSessionActive
                ? 'Worker 托管 · ${controller.activeWorkerUrl}'
                : controller.activeAcademicBaseUrl));

    final avatarText =
        !isDemo && primaryName.isNotEmpty ? primaryName.characters.first : null;

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: isDemo
                ? (isGlass
                    ? glass.systemOrange
                        .withValues(alpha: glass.isDark ? 0.22 : 0.14)
                    : cl.warningSubtle)
                : (isGlass ? glass.accentTint : shad.muted),
            shape: CourseLensTheme.adaptiveRoundedShape(
              borderRadius: BorderRadius.circular(isGlass ? 13 : 10),
              side: isGlass
                  ? BorderSide.none
                  : BorderSide(
                      color: isDemo
                          ? cl.warning.withValues(alpha: 0.28)
                          : shad.border,
                      width: ShadMetrics.borderWidth,
                    ),
            ),
          ),
          child: avatarText != null
              ? Text(
                  avatarText,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isGlass ? glass.accent : shad.foreground,
                  ),
                )
              : Icon(
                  isDemo ? LucideIcons.flaskConical : LucideIcons.graduationCap,
                  size: 19,
                  color: isDemo
                      ? (isGlass ? glass.systemOrange : cl.warningOnSubtle)
                      : (isGlass ? glass.accent : shad.foreground),
                ),
        ),
        Positioned(
          right: -1.5,
          bottom: -1.5,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: switch (controller.serverConnectionState) {
                ServerConnectionState.demo ||
                ServerConnectionState.offlineCached ||
                ServerConnectionState.unreachable =>
                  cl.warning,
                ServerConnectionState.sessionExpired => cl.danger,
                ServerConnectionState.online => cl.success,
              },
              shape: BoxShape.circle,
              border: Border.all(
                color: isGlass ? glass.cardTint : shad.card,
                width: 2,
              ),
            ),
          ),
        ),
      ],
    );

    final liveActionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          ),
          onPressed: controller.isBusy ? null : controller.startDemoMode,
          icon: const Icon(LucideIcons.flaskConical, size: 13.5),
          label: const Text('切回演示模式'),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: isGlass ? glass.systemRed : cl.dangerOnSubtle,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          ),
          onPressed: controller.isBusy ? null : controller.signOutCurrentAccount,
          icon: const Icon(LucideIcons.logOut, size: 13.5),
          label: const Text('退出当前账号'),
        ),
      ],
    );

    final profileRow = Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inlineActions = !isDemo && constraints.maxWidth >= 520;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  avatar,
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                primaryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.25,
                                  color: shad.foreground,
                                ),
                              ),
                            ),
                            if (!isDemo && controller.isWorkerSessionActive) ...<Widget>[
                              const SizedBox(width: 7),
                              const StatusPill(
                                label: 'Worker 云端',
                                color: CourseLensTheme.tealAccent,
                                compact: true,
                              ),
                            ],
                            if (!isDemo && controller.isOfflineReadOnly) ...<Widget>[
                              const SizedBox(width: 7),
                              const StatusPill(
                                label: '离线只读快照',
                                color: CourseLensTheme.warningAmber,
                                compact: true,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2.5),
                        Text(
                          secondaryText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.38,
                            color: shad.mutedForeground,
                            fontFeatures: CourseLensTheme.tabularFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (inlineActions) ...<Widget>[
                    const SizedBox(width: 12),
                    liveActionButtons,
                  ],
                ],
              ),
              if (!isDemo && !inlineActions) ...<Widget>[
                const SizedBox(height: 12),
                liveActionButtons,
              ],
            ],
          );
        },
      ),
    );

    final savedRows = <Widget>[
      for (final s in controller.savedSessions)
        Builder(
          builder: (_) {
            final isActive = !controller.isDemoMode &&
                controller.schoolId == s.schoolId &&
                controller.accountKey == s.accountKey;
            final isWorker = s.protocol == 'worker';
            return SettingsRow(
              icon: isWorker ? LucideIcons.cloud : LucideIcons.building2,
              iconTint: isWorker ? glass.accent : glass.systemGreen,
              title: '${s.schoolId.toUpperCase()} · ${s.accountKey}',
              subtitle: isWorker && s.workerUrl.trim().isNotEmpty
                  ? 'WORKER · ${s.workerUrl}'
                  : '${s.protocol.toUpperCase()} · ${s.baseUrl}',
              tabularSubtitle: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (isActive)
                    const StatusPill(
                      label: '当前在线',
                      color: CourseLensTheme.successGreen,
                      compact: true,
                    )
                  else
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                      ),
                      onPressed: controller.isBusy
                          ? null
                          : () async {
                              final ok =
                                  await controller.activateSavedSession(s);
                              if (!ok &&
                                  context.mounted &&
                                  (controller.lastError ?? '').isNotEmpty) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(controller.lastError!),
                                      backgroundColor:
                                          CourseLensTheme.dangerRed,
                                    ),
                                  );
                              }
                            },
                      child: const Text('切换'),
                    ),
                  const SizedBox(width: 2),
                  IconButton(
                    tooltip: '移除归档账号',
                    visualDensity: VisualDensity.compact,
                    onPressed: controller.isBusy
                        ? null
                        : () => controller.removeSavedSession(s),
                    icon: Icon(
                      LucideIcons.trash2,
                      size: 15,
                      color: shad.textTertiary,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
    ];

    final footnote = kIsWeb
        ? 'Web 端仅在当前标签页内存维护教务会话，不向浏览器 localStorage 写入明文密码或 Cookie。'
        : (controller.savedSessions.isEmpty
            ? '登录真实教务后将自动安全归档至此处，支持多账号一键切换。'
            : null);

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.account],
      title: '账号与连接',
      dividerIndent: 0,
      footnote: footnote,
      children: <Widget>[
        profileRow,
        ...savedRows,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: 教务登录
  // ---------------------------------------------------------------------------

  Widget _buildLoginSection(BuildContext context, AppController controller) {
    final theme = Theme.of(context);
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final captcha = controller.pendingCaptcha;
    final inlineError = controller.lastError;
    final hasCustomSchoolMeta = _schoolNameCtrl.text.trim().isNotEmpty ||
        _schoolIdCtrl.text.trim().isNotEmpty;
    final showSchoolMetaFields = _showOptionalSchoolMeta;
    final schoolMetaSummary = <String>[
      if (_schoolNameCtrl.text.trim().isNotEmpty) _schoolNameCtrl.text.trim(),
      if (_schoolIdCtrl.text.trim().isNotEmpty) _schoolIdCtrl.text.trim(),
    ].join(' / ');

    final presetTrigger = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(
        isGlass ? 999 : ShadMetrics.radiusSm,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(
          isGlass ? 999 : ShadMetrics.radiusSm,
        ),
        onTap: () => _showSchoolPresetDialog(context, controller),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                LucideIcons.school,
                size: 13.5,
                color: isGlass ? context.liquidGlass.accent : shad.foreground,
              ),
              const SizedBox(width: 5),
              Text(
                '选择预设模板',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color:
                      isGlass ? context.liquidGlass.accent : shad.foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final loginFootnote = _protocolMode == LoginProtocolMode.worker
        ? (controller.isGrabFeatureEnabled
            ? '云端托管模式由自建 Cloudflare Worker 加密维护会话，支持多网关保存、云端抢课与成绩/考试巡检。'
            : '云端托管模式由自建 Cloudflare Worker 加密维护会话，支持多网关保存与成绩/考试/课表定时巡检。')
        : '面向全国高校通用：支持粘贴教务根域名自动识别上下文路径与新旧正方/强智协议。';

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.login],
      title: '教务登录',
      trailing: presetTrigger,
      footnote: loginFootnote,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SettingsProtocolBar<LoginProtocolMode>(
            selected: _protocolMode,
            onChanged: (mode) {
              if (_protocolMode == mode) return;
              setState(() => _protocolMode = mode);
              controller.clearLastError();
            },
            options: const <EditorialSegmentOption<LoginProtocolMode>>[
              EditorialSegmentOption(
                value: LoginProtocolMode.jwglxt,
                label: '正方原生直连 (jwglxt)',
              ),
              EditorialSegmentOption(
                value: LoginProtocolMode.cas,
                label: 'CAS 统一认证',
              ),
              EditorialSegmentOption(
                value: LoginProtocolMode.worker,
                label: 'Worker API Key 托管',
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_protocolMode == LoginProtocolMode.worker)
            _buildWorkerModeSection(context, theme, controller, inlineError)
          else ...<Widget>[
            TextField(
              controller: _academicUrlCtrl,
              decoration: const InputDecoration(
                labelText: '教务系统根地址',
                hintText: 'https://jwglxt.example.edu.cn/jwglxt',
              ),
              onChanged: (_) => setState(() {}),
            ),
            MotionExpandable(
              expanded: _protocolMode == LoginProtocolMode.cas,
              child: _protocolMode == LoginProtocolMode.cas
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TextField(
                        controller: _casUrlCtrl,
                        decoration: const InputDecoration(
                          labelText:
                              'CAS 统一认证地址 (如 https://cas.example.edu.cn)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            MotionExpandable(
              expanded: _hasPlainTextHttpUrl,
              child: _hasPlainTextHttpUrl
                  ? const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: PlainTextHttpWarning(),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final stack = constraints.maxWidth < 460;
                final usernameField = TextField(
                  controller: _usernameCtrl,
                  focusNode: _usernameFocus,
                  decoration: const InputDecoration(
                    labelText: '学号 / 工号',
                    prefixIcon: Icon(LucideIcons.user, size: 15.5),
                  ),
                  onChanged: (_) => setState(() {}),
                );
                final passwordField = TextField(
                  controller: _passwordCtrl,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: '登录密码',
                    prefixIcon: const Icon(LucideIcons.lock, size: 15.5),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                      icon: Icon(
                        _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                        size: 16,
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (_canSubmitDirectLogin && !controller.isBusy) {
                      _submitDirectLogin(context, controller);
                    }
                  },
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      usernameField,
                      const SizedBox(height: 10),
                      passwordField,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: usernameField),
                    const SizedBox(width: 10),
                    Expanded(child: passwordField),
                  ],
                );
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: ShadSeparator(),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final stack =
                    constraints.maxWidth < CourseLensMetrics.narrowBreakpoint;
                final systemDropdown = StyledDropdownField<AcademicSystem>(
                  value: _system,
                  labelText: '教务系统类型',
                  items: <DropdownMenuItem<AcademicSystem>>[
                    for (final system in academicSystemDropdownOrder)
                      DropdownMenuItem(
                        value: system,
                        child: Text(
                          academicSystemLabel(system),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _system = v ?? AcademicSystem.AUTO),
                );
                final httpsChip = FilterChip(
                  label: const Text('仅允许 HTTPS 安全传输'),
                  selected: _requireSecure,
                  onSelected: (v) => setState(() => _requireSecure = v),
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      systemDropdown,
                      const SizedBox(height: 8),
                      httpsChip,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: systemDropdown),
                    const SizedBox(width: 12),
                    httpsChip,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
                onTap: () => setState(
                  () => _showOptionalSchoolMeta = !showSchoolMetaFields,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        showSchoolMetaFields
                            ? LucideIcons.chevronDown
                            : LucideIcons.chevronRight,
                        size: 14,
                        color: shad.mutedForeground,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          (!showSchoolMetaFields && hasCustomSchoolMeta)
                              ? '自定义高校名称与代号（可选）· $schoolMetaSummary'
                              : '自定义高校名称与代号（可选）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            MotionExpandable(
              expanded: showSchoolMetaFields,
              child: showSchoolMetaFields
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final stack = constraints.maxWidth < 460;
                          final schoolNameField = TextField(
                            controller: _schoolNameCtrl,
                            decoration: const InputDecoration(
                              labelText: '高校名称（选填）',
                              hintText: '留空自动从教务域名识别',
                            ),
                            onChanged: (_) => setState(() {}),
                          );
                          final schoolIdField = TextField(
                            controller: _schoolIdCtrl,
                            decoration: const InputDecoration(
                              labelText: '学校代号（选填）',
                              hintText: '如 myuniv',
                            ),
                            onChanged: (_) => setState(() {}),
                          );
                          if (stack) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                schoolNameField,
                                const SizedBox(height: 10),
                                schoolIdField,
                              ],
                            );
                          }
                          return Row(
                            children: <Widget>[
                              Expanded(flex: 2, child: schoolNameField),
                              const SizedBox(width: 10),
                              Expanded(child: schoolIdField),
                            ],
                          );
                        },
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (captcha != null) ...<Widget>[
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  InkWell(
                    borderRadius:
                        BorderRadius.circular(CourseLensMetrics.radiusXs),
                    onTap: controller.isBusy
                        ? null
                        : () => _handleRefreshCaptcha(controller),
                    child: Tooltip(
                      message: '点击换一张验证码',
                      child: Container(
                        height: 44,
                        width: 112,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius:
                              BorderRadius.circular(CourseLensMetrics.radiusXs),
                          border: Border.all(
                            color: cl.borderStrong,
                            width: CourseLensMetrics.hairline,
                          ),
                        ),
                        child: captcha.image.isNotEmpty
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: Image.memory(
                                  captcha.image,
                                  height: 40,
                                  width: 110,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) =>
                                      const Text('点击刷新验证码'),
                                ),
                              )
                            : const Text('点击刷新验证码'),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '换一张验证码',
                    onPressed: controller.isBusy
                        ? null
                        : () => _handleRefreshCaptcha(controller),
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _captchaCtrl,
                      decoration: const InputDecoration(labelText: '请输入图片验证码'),
                    ),
                  ),
                ],
              ),
            ],
            if (inlineError != null &&
                inlineError.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              InfoBanner(
                tone: InfoBannerTone.danger,
                message: inlineError,
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: (controller.isBusy || !_canSubmitDirectLogin)
                      ? null
                      : () => _submitDirectLogin(context, controller),
                  icon: const Icon(LucideIcons.keyRound, size: 15),
                  label: const Text('直连协议登录'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.isBusy
                      ? null
                      : () => _handleBrowserLogin(context, controller),
                  icon: const Icon(LucideIcons.globe, size: 15),
                  label: const Text('内嵌浏览器 SSO / 扫码接管'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkerModeSection(
    BuildContext context,
    ThemeData theme,
    AppController controller,
    String? inlineError,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final workerHealth = controller.lastWorkerHealth;
    final savedGateways = controller.savedWorkerGateways;
    final matchedSaved = controller.savedGatewayForUrl(_workerUrlCtrl.text);
    final hasSavedKey = matchedSaved?.keyHint.isNotEmpty == true;
    final canConnect = _canSubmitWorkerLogin(controller);
    final canSaveOnly = _canSaveWorkerConfigOnly(controller);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (savedGateways.isNotEmpty) ...<Widget>[
          PaperGroup(
            subtle: true,
            dividerIndent: 0,
            children: <Widget>[
              for (final gw in savedGateways)
                Builder(
                  builder: (_) {
                    final isOnlineHere = controller.isWorkerSessionActive &&
                        controller.activeWorkerUrl.trim() ==
                            gw.workerUrl.trim();
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 160,
                              maxWidth: 400,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      gw.displayTitle,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: shad.foreground,
                                      ),
                                    ),
                                    if (gw.keyHint.isNotEmpty)
                                      StatusPill(
                                        label: 'Key ${gw.keyHint}',
                                        color: CourseLensTheme.brandBlue,
                                        compact: true,
                                      ),
                                    if (isOnlineHere)
                                      const StatusPill(
                                        label: '当前在线',
                                        color: CourseLensTheme.successGreen,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  gw.displaySubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: shad.mutedForeground,
                                    fontFeatures:
                                        CourseLensTheme.tabularFeatures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (!isOnlineHere)
                                FilledButton.tonal(
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 5,
                                    ),
                                  ),
                                  onPressed: controller.isBusy
                                      ? null
                                      : () async {
                                          final ok = await controller
                                              .connectSavedWorkerGateway(gw);
                                          if (!context.mounted) return;
                                          setState(() {
                                            _workerUrlCtrl.text = gw.workerUrl;
                                            _workerLabelCtrl.text = gw.label;
                                          });
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  ok
                                                      ? '已一键重连网关：${gw.displayTitle}'
                                                      : (controller.lastError ??
                                                          '重连网关失败'),
                                                ),
                                                backgroundColor: ok
                                                    ? null
                                                    : CourseLensTheme.dangerRed,
                                              ),
                                            );
                                        },
                                  child: const Text('一键连接'),
                                )
                              else
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 5,
                                    ),
                                  ),
                                  onPressed: () => showCloudTasksSheet(context),
                                  child: const Text('云端任务'),
                                ),
                              IconButton(
                                tooltip: '填入下方表单编辑',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  setState(() {
                                    _workerUrlCtrl.text = gw.workerUrl;
                                    _workerLabelCtrl.text = gw.label;
                                    _workerApiKeyCtrl.clear();
                                  });
                                },
                                icon: Icon(
                                  LucideIcons.pencil,
                                  size: 14.5,
                                  color: shad.mutedForeground,
                                ),
                              ),
                              IconButton(
                                tooltip: '删除此已存网关与 API Key',
                                visualDensity: VisualDensity.compact,
                                onPressed: controller.isBusy
                                    ? null
                                    : () =>
                                        controller.removeWorkerGateway(gw.id),
                                icon: Icon(
                                  LucideIcons.trash2,
                                  size: 14.5,
                                  color: isGlass
                                      ? context.liquidGlass.systemRed
                                      : cl.dangerOnSubtle,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final stack = constraints.maxWidth < 460;
            final urlField = TextField(
              controller: _workerUrlCtrl,
              decoration: const InputDecoration(
                labelText: '有状态 Worker 网关地址',
                hintText: 'https://courselens-session.example.workers.dev',
              ),
              onChanged: (_) => setState(() {}),
            );
            final labelField = TextField(
              controller: _workerLabelCtrl,
              decoration: const InputDecoration(
                labelText: '网关备注名称（选填）',
                hintText: '如 校内主网关',
              ),
              onChanged: (_) => setState(() {}),
            );
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  urlField,
                  const SizedBox(height: 10),
                  labelField,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 2, child: urlField),
                const SizedBox(width: 10),
                Expanded(child: labelField),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _workerApiKeyCtrl,
          obscureText: _obscureWorkerKey,
          decoration: InputDecoration(
            labelText: 'Worker API Key',
            hintText: hasSavedKey
                ? '已保存密钥 ${matchedSaved!.keyHint}（留空可直接重连）'
                : '对应 Worker Secret 中的 COURSELENS_API_KEY',
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureWorkerKey = !_obscureWorkerKey),
              icon: Icon(
                _obscureWorkerKey ? LucideIcons.eye : LucideIcons.eyeOff,
                size: 16,
              ),
            ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (canConnect && !controller.isBusy) {
              _submitWorkerLogin(context, controller);
            }
          },
        ),
        if (kIsWeb) ...<Widget>[
          const SizedBox(height: 10),
          PaperGroup(
            subtle: true,
            child: SettingsToggleRow(
              title: '在此浏览器记住 Worker 地址与可吊销 API Key',
              subtitle: '默认关闭；教务原始密码与 Cookie 仍严禁写入浏览器存储',
              value: controller.webRememberWorkerApiKey,
              onChanged: controller.updateWebRememberWorkerApiKey,
            ),
          ),
        ],
        if (workerHealth != null) ...<Widget>[
          const SizedBox(height: 10),
          InfoBanner(
            tone: workerHealth.ok
                ? InfoBannerTone.success
                : InfoBannerTone.danger,
            message: workerHealth.message,
          ),
        ],
        if (inlineError != null && inlineError.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          InfoBanner(
            tone: InfoBannerTone.danger,
            message: inlineError,
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            FilledButton.icon(
              onPressed: (controller.isBusy || !canConnect)
                  ? null
                  : () => _submitWorkerLogin(context, controller),
              icon: const Icon(LucideIcons.keyRound, size: 15),
              label: Text(
                hasSavedKey && _workerApiKeyCtrl.text.trim().isEmpty
                    ? '使用已存密钥连接'
                    : '通过 API Key 连接',
              ),
            ),
            OutlinedButton.icon(
              onPressed: (controller.isBusy || !canSaveOnly)
                  ? null
                  : () => _handleSaveWorkerConfigOnly(context, controller),
              icon: const Icon(LucideIcons.bookmarkPlus, size: 15),
              label: const Text('仅保存地址与密钥'),
            ),
            OutlinedButton.icon(
              onPressed: (controller.isBusy ||
                      controller.isProbingWorker ||
                      _workerUrlCtrl.text.trim().isEmpty)
                  ? null
                  : () => _handleProbeWorker(context, controller),
              icon: controller.isProbingWorker
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.cloud, size: 15),
              label: const Text('测试 Worker 网关'),
            ),
            if (!kIsWeb)
              OutlinedButton.icon(
                onPressed: (controller.isBusy || !canConnect)
                    ? null
                    : () => _handlePushWebViewCookiesToWorker(
                          context,
                          controller,
                        ),
                icon: const Icon(LucideIcons.qrCode, size: 15),
                label: const Text('扫码 / SSO 注入 Cookie 到云端'),
              ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: 云端托管中心（仅 Worker 激活时显示）
  // ---------------------------------------------------------------------------

  Widget _buildWorkerCloudSection(
    BuildContext context,
    AppController controller,
  ) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    final snap = controller.cloudTasksSnapshot;
    final scheduled = snap?.scheduledCheckTasks ?? const <CloudTaskSummary>[];
    final busy = controller.isLoadingCloudTasks ||
        controller.isMutatingCloudState ||
        controller.isLoadingCloudCalendar ||
        controller.isMutatingCloudCalendar;
    final cacheStats = controller.workerCacheStats;
    final webhookCfg = controller.workerWebhookConfig;
    final webhookConfigured = webhookCfg?.configured ?? false;

    final rows = <Widget>[
      if (busy) const LinearProgressIndicator(minHeight: 2),
      SettingsRow(
        icon: LucideIcons.listChecks,
        iconTint: glass.accent,
        title: '云端任务列表',
        subtitle: scheduled.isEmpty
            ? (controller.isGrabFeatureEnabled
                ? '查看云端抢课队列、巡检排期与实时运行日志'
                : '查看云端定时巡检排期、会话心跳与实时运行日志')
            : '共 ${scheduled.length} 项巡检配置 · 点击进入完整任务面板',
        onTap: () => showCloudTasksSheet(context),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: '刷新云端状态',
              visualDensity: VisualDensity.compact,
              onPressed: busy ? null : controller.refreshWorkerCloudState,
              icon: Icon(
                LucideIcons.refreshCw,
                size: 15,
                color: shad.mutedForeground,
              ),
            ),
          ],
        ),
        showChevron: true,
      ),
      for (final task in scheduled)
        SettingsRow(
          icon: LucideIcons.activity,
          iconTint: task.enabled ? glass.systemGreen : shad.mutedForeground,
          title: task.title,
          titleBadge: StatusPill(
            label: task.enabled ? '已开启' : '默认关闭',
            color: task.enabled
                ? CourseLensTheme.successGreen
                : Colors.blueGrey,
            compact: true,
          ),
          subtitle: task.lastSummary.isNotEmpty
              ? task.lastSummary
              : task.subtitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () =>
                    showCloudTaskDetailSheet(context, task.taskId),
                child: const Text('详情'),
              ),
              AppleGlassSwitch(
                value: task.enabled,
                semanticLabel: task.title,
                onChanged: busy
                    ? null
                    : (val) => controller.updateCloudTaskConfig(
                          task.taskId,
                          <String, Object?>{'enabled': val},
                        ),
              ),
            ],
          ),
        ),
      SettingsRow(
        icon: LucideIcons.cloud,
        iconTint: glass.accent,
        title: '云端代理缓存',
        subtitle: cacheStats == null
            ? '按需缓存只读教务响应，降低上游请求频次'
            : (cacheStats.enabled
                ? '${cacheStats.entryCount} 项（${cacheStats.formattedSize}）· 命中 ${cacheStats.hits}（L1 ${cacheStats.l1Hits} / L2 ${cacheStats.l2Hits}）· 穿透 ${cacheStats.misses}'
                : '已通过环境变量禁用'),
        tabularSubtitle: true,
        trailing: OutlinedButton(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          ),
          onPressed: (busy || controller.isClearingRemoteCache)
              ? null
              : () => controller.clearRemoteWorkerCache(),
          child: Text(
            controller.isClearingRemoteCache ? '清理中...' : '清除云端网关缓存',
          ),
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SettingsRow(
            icon: LucideIcons.bellRing,
            iconTint: glass.systemOrange,
            title: '云端 Webhook 消息推送',
            subtitle: webhookConfigured
                ? '已配置 ${webhookCfg!.resolvedProvider}（${webhookCfg.maskedUrl}）'
                : 'Bark / 飞书 / 钉钉 / 企微 / Telegram 主动推送',
            tabularSubtitle: true,
            onTap: () => setState(() => _webhookExpanded = !_webhookExpanded),
            trailing: Icon(
              _webhookExpanded
                  ? LucideIcons.chevronDown
                  : LucideIcons.chevronRight,
              size: 16,
              color: shad.textTertiary,
            ),
          ),
          MotionExpandable(
            expanded: _webhookExpanded,
            child: _webhookExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                    child: _buildWebhookConfigBody(context, controller, busy),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      _buildWebCalSubscriptionCard(context, controller, busy),
    ];

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.cloud],
      title: '云端托管',
      elevated: true,
      trailing: snap != null
          ? StatusPill(
              label: snap.activeTaskCount == 0
                  ? '零后台唤醒'
                  : '${snap.activeTaskCount} 项启用中',
              color: snap.activeTaskCount == 0
                  ? Colors.blueGrey
                  : CourseLensTheme.successGreen,
              compact: true,
            )
          : null,
      footnote: '定时巡检与心跳默认关闭（零后台 Alarm 唤醒），不影响密码按需懒保活。',
      children: rows,
    );
  }

  Widget _buildWebhookConfigBody(
    BuildContext context,
    AppController controller,
    bool busy,
  ) {
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final cfg = controller.workerWebhookConfig;
    final configured = cfg?.configured ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const ShadSeparator(),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final stack = constraints.maxWidth < 460;
            final providerField = StyledDropdownField<String>(
              value: _webhookProvider,
              labelText: '推送通道类型',
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'auto', child: Text('自动识别 (Auto)')),
                DropdownMenuItem(value: 'bark', child: Text('Bark (iOS)')),
                DropdownMenuItem(value: 'feishu', child: Text('飞书群机器人')),
                DropdownMenuItem(value: 'dingtalk', child: Text('钉钉群机器人')),
                DropdownMenuItem(value: 'wecom', child: Text('企业微信机器人')),
                DropdownMenuItem(
                  value: 'telegram',
                  child: Text('Telegram Bot'),
                ),
                DropdownMenuItem(
                  value: 'generic',
                  child: Text('通用 JSON Webhook'),
                ),
              ],
              onChanged: (v) => setState(() => _webhookProvider = v ?? 'auto'),
            );
            if (_webhookProvider != 'telegram') return providerField;
            final chatIdField = TextField(
              controller: _webhookChatIdCtrl,
              decoration: const InputDecoration(
                labelText: 'Telegram Chat ID',
                hintText: '例如 123456789',
              ),
            );
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  providerField,
                  const SizedBox(height: 10),
                  chatIdField,
                ],
              );
            }
            return Row(
              children: <Widget>[
                Expanded(child: providerField),
                const SizedBox(width: 10),
                Expanded(child: chatIdField),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _webhookUrlCtrl,
          decoration: InputDecoration(
            labelText: 'Webhook HTTPS 地址',
            hintText: configured
                ? '已保存 ${cfg!.maskedUrl}（留空仅修改事件开关）'
                : 'https://api.day.app/<bark_key>/ 或机器人 Webhook 地址',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _webhookSecretCtrl,
          obscureText: _obscureWebhookSecret,
          decoration: InputDecoration(
            labelText: '加签密钥 / Bearer Secret（选填）',
            hintText: (cfg?.hasSecret ?? false)
                ? '云端已加密保存加签密钥（留空保持不变）'
                : '钉钉 SEC... / 飞书签名密钥 / 通用 HMAC 密钥',
            suffixIcon: IconButton(
              onPressed: () => setState(
                () => _obscureWebhookSecret = !_obscureWebhookSecret,
              ),
              icon: Icon(
                _obscureWebhookSecret ? LucideIcons.eye : LucideIcons.eyeOff,
                size: 16,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            if (controller.isGrabFeatureEnabled) ...<Widget>[
              FilterChip(
                label: const Text('抢课成功通知'),
                selected: _webhookOnGrabSuccess,
                onSelected: (v) => setState(() => _webhookOnGrabSuccess = v),
              ),
              FilterChip(
                label: const Text('抢课异常告警'),
                selected: _webhookOnGrabError,
                onSelected: (v) => setState(() => _webhookOnGrabError = v),
              ),
            ],
            FilterChip(
              label: const Text('成绩出分/变动'),
              selected: _webhookOnGradeChange,
              onSelected: (v) => setState(() => _webhookOnGradeChange = v),
            ),
            FilterChip(
              label: const Text('考试/考场变动'),
              selected: _webhookOnExamChange,
              onSelected: (v) => setState(() => _webhookOnExamChange = v),
            ),
            FilterChip(
              label: const Text('课表调课/教室变动'),
              selected: _webhookOnScheduleChange,
              onSelected: (v) => setState(() => _webhookOnScheduleChange = v),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              onPressed: (busy ||
                      (_webhookUrlCtrl.text.trim().isEmpty && !configured))
                  ? null
                  : () async {
                      final payload = <String, Object?>{
                        'enabled': true,
                        'provider': _webhookProvider,
                        if (_webhookUrlCtrl.text.trim().isNotEmpty)
                          'url': _webhookUrlCtrl.text.trim(),
                        if (_webhookSecretCtrl.text.trim().isNotEmpty)
                          'secret': _webhookSecretCtrl.text.trim(),
                        if (_webhookChatIdCtrl.text.trim().isNotEmpty)
                          'telegramChatId': _webhookChatIdCtrl.text.trim(),
                        if (controller.isGrabFeatureEnabled) ...<String, Object?>{
                          'onGrabSuccess': _webhookOnGrabSuccess,
                          'onGrabError': _webhookOnGrabError,
                        },
                        'onGradeChange': _webhookOnGradeChange,
                        'onExamChange': _webhookOnExamChange,
                        'onScheduleChange': _webhookOnScheduleChange,
                      };
                      final saved = await controller.saveWorkerWebhook(payload);
                      if (saved != null && mounted) {
                        _webhookUrlCtrl.clear();
                        _webhookSecretCtrl.clear();
                        setState(() {});
                      }
                    },
              icon: const Icon(LucideIcons.bellRing, size: 15),
              label: const Text('保存推送配置'),
            ),
            OutlinedButton.icon(
              onPressed: (busy || !configured)
                  ? null
                  : controller.sendWorkerWebhookTest,
              icon: const Icon(LucideIcons.send, size: 15),
              label: const Text('发送测试推送'),
            ),
            if (configured)
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: isGlass
                      ? context.liquidGlass.systemRed
                      : cl.dangerOnSubtle,
                ),
                onPressed: busy ? null : controller.deleteWorkerWebhook,
                icon: const Icon(LucideIcons.trash2, size: 15),
                label: const Text('清除推送'),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _copyCalendarUrl(
    BuildContext context, {
    required String label,
    required String url,
  }) async {
    if (url.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url.trim()));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('已复制「$label」订阅链接')),
      );
  }

  String _formatCloudTimestamp(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return '尚未同步快照';
    final parsed = DateTime.tryParse(trimmed)?.toLocal();
    if (parsed == null) return trimmed;
    String pad2(int v) => v.toString().padLeft(2, '0');
    return '${parsed.year}-${pad2(parsed.month)}-${pad2(parsed.day)} '
        '${pad2(parsed.hour)}:${pad2(parsed.minute)}';
  }

  Widget _buildWebCalSubscriptionCard(
    BuildContext context,
    AppController controller,
    bool busy,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final calCfg = controller.cloudCalendarConfig;
    final rotated = controller.lastRotatedCalendarUrls;
    final enabled = calCfg?.enabled ?? false;
    final hasToken = (calCfg?.hasToken ?? false) || rotated != null;
    final tokenHint = (calCfg?.tokenHint.isNotEmpty ?? false)
        ? calCfg!.tokenHint
        : (rotated?.tokenHint ?? '');

    final statusSummaryParts = <String>[
      if (calCfg != null && calCfg.hasSnapshot)
        '${calCfg.classCount} 门排课 · ${calCfg.examCount} 场考试'
            '${calCfg.mergedMonitorExamCount > 0 ? '（含巡检合并 ${calCfg.mergedMonitorExamCount} 场）' : ''}'
      else
        '尚未同步课表与考期快照',
      '最近同步：${_formatCloudTimestamp(calCfg?.snapshotUpdatedAt)}',
    ];

    Widget buildFeedCopyRow({
      required String title,
      required String keyPrefix,
      required String webcalUrl,
      required String httpsUrl,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: shad.foreground,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              key: Key('webcal-copy-$keyPrefix-webcal'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 30),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              onPressed: webcalUrl.isEmpty
                  ? null
                  : () => _copyCalendarUrl(
                        context,
                        label: '$title (webcal://)',
                        url: webcalUrl,
                      ),
              icon: const Icon(LucideIcons.copy, size: 13),
              label: const Text('webcal://'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              key: Key('webcal-copy-$keyPrefix-https'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 30),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              onPressed: httpsUrl.isEmpty
                  ? null
                  : () => _copyCalendarUrl(
                        context,
                        label: '$title (https://)',
                        url: httpsUrl,
                      ),
              icon: const Icon(LucideIcons.copy, size: 13),
              label: const Text('https://'),
            ),
          ],
        ),
      );
    }

    return Padding(
      key: const Key('settings-webcal-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SettingsIconBadge(
                icon: LucideIcons.calendarRange,
                tint: enabled ? glass.systemGreen : glass.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          'WebCAL 实时日历订阅',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                          ),
                        ),
                        StatusPill(
                          label: enabled ? '已开启' : '未开启',
                          color: enabled
                              ? CourseLensTheme.successGreen
                              : Colors.blueGrey,
                          compact: true,
                        ),
                        if (tokenHint.isNotEmpty)
                          StatusPill(
                            label: tokenHint,
                            color: CourseLensTheme.brandBlue,
                            compact: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      statusSummaryParts.join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: shad.mutedForeground,
                        fontFeatures: CourseLensTheme.tabularFeatures,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '刷新 WebCAL 订阅状态',
                visualDensity: VisualDensity.compact,
                onPressed: busy
                    ? null
                    : () => controller.refreshCloudCalendarConfig(),
                icon: Icon(
                  LucideIcons.refreshCw,
                  size: 15,
                  color: shad.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: isGlass
                  ? glass.systemGreen.withValues(alpha: glass.isDark ? 0.14 : 0.08)
                  : shad.muted,
              borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
              border: Border.all(
                color: isGlass
                    ? glass.systemGreen.withValues(alpha: 0.28)
                    : shad.border,
                width: ShadMetrics.borderWidth,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  LucideIcons.shieldCheck,
                  size: 14,
                  color: isGlass ? glass.systemGreen : CourseLensTheme.successGreen,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '只读订阅令牌与主 API Key 完全隔离 · 零教务上游请求与隐私字段 · 随时可一键吊销',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: shad.mutedForeground,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (rotated != null &&
              (rotated.urls.isNotEmpty || rotated.webcalUrls.isNotEmpty)) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              key: const Key('settings-webcal-rotated-urls'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isGlass
                    ? glass.accent.withValues(alpha: glass.isDark ? 0.14 : 0.07)
                    : shad.muted,
                borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
                border: Border.all(
                  color: isGlass
                      ? glass.accent.withValues(alpha: 0.30)
                      : shad.border,
                  width: ShadMetrics.borderWidth,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '只读订阅链接已生成（仅本次展示，请立即复制添加至 Apple / Google / Outlook 日历）：',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: shad.foreground,
                    ),
                  ),
                  buildFeedCopyRow(
                    title: '全部',
                    keyPrefix: 'all',
                    webcalUrl: rotated.webcalUrls.all,
                    httpsUrl: rotated.urls.all,
                  ),
                  buildFeedCopyRow(
                    title: '仅课程',
                    keyPrefix: 'classes',
                    webcalUrl: rotated.webcalUrls.classes,
                    httpsUrl: rotated.urls.classes,
                  ),
                  buildFeedCopyRow(
                    title: '仅考试',
                    keyPrefix: 'exams',
                    webcalUrl: rotated.webcalUrls.exams,
                    httpsUrl: rotated.urls.exams,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton.icon(
                key: const Key('settings-webcal-rotate-btn'),
                onPressed: busy ? null : controller.rotateCloudCalendarToken,
                icon: const Icon(LucideIcons.link, size: 14.5),
                label: Text(
                  enabled ? '重置只读订阅链接' : '开启 / 重置只读订阅链接',
                ),
              ),
              OutlinedButton.icon(
                key: const Key('settings-webcal-sync-btn'),
                onPressed: busy
                    ? null
                    : () => controller.syncCloudCalendarSnapshot(),
                icon: const Icon(LucideIcons.refreshCw, size: 14.5),
                label: const Text('立即同步课表与考期'),
              ),
              if (enabled || hasToken)
                TextButton.icon(
                  key: const Key('settings-webcal-disable-btn'),
                  style: TextButton.styleFrom(
                    foregroundColor: isGlass
                        ? context.liquidGlass.systemRed
                        : cl.dangerOnSubtle,
                  ),
                  onPressed: busy ? null : controller.disableCloudCalendar,
                  icon: const Icon(LucideIcons.trash2, size: 14.5),
                  label: const Text('吊销并关闭'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: 外观与体验
  // ---------------------------------------------------------------------------

  Widget _buildAppearanceSection(
    BuildContext context,
    AppController controller,
  ) {
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    final (String appearanceBadgeLabel, Color appearanceBadgeColor) = switch (
      controller.appleGlassPreference
    ) {
      AppleGlassPreference.reduced =>
        highContrast
            ? ('高对比降级', glass.systemOrange)
            : ('无模糊省电', glass.systemGreen),
      AppleGlassPreference.auto =>
        highContrast
            ? ('高对比降级', glass.systemOrange)
            : (!motion.isEnabled
                  ? ('无模糊降级', glass.systemGreen)
                  : ('已生效', glass.accent)),
    };

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.appearance],
      title: '外观与体验',
      footnote:
          '全平台默认启用液态玻璃，Apple 端优先调用原生材质，其余平台自动渐进降级；可随时切换「柔光省电」关闭实时模糊。',
      children: <Widget>[
        SettingsControlRow(
          icon: LucideIcons.sunMoon,
          title: '外观主题',
          wideControlMaxWidth: 292,
          control: EditorialSegmentedControl<ThemeMode>(
            compact: true,
            selected: controller.themeMode,
            onChanged: controller.updateThemeMode,
            options: const <EditorialSegmentOption<ThemeMode>>[
              EditorialSegmentOption(
                value: ThemeMode.system,
                icon: LucideIcons.monitor,
                label: '跟随系统',
              ),
              EditorialSegmentOption(
                value: ThemeMode.light,
                icon: LucideIcons.sun,
                label: '浅色模式',
              ),
              EditorialSegmentOption(
                value: ThemeMode.dark,
                icon: LucideIcons.moon,
                label: '深色模式',
              ),
            ],
          ),
        ),
        SettingsControlRow(
          icon: LucideIcons.layers,
          title: '材质渲染',
          titleBadge: StatusPill(
            label: appearanceBadgeLabel,
            color: appearanceBadgeColor,
            compact: true,
          ),
          wideControlMaxWidth: 232,
          control: EditorialSegmentedControl<AppleGlassPreference>(
            compact: true,
            selected: controller.appleGlassPreference,
            onChanged: controller.updateAppleGlassPreference,
            options: const <EditorialSegmentOption<AppleGlassPreference>>[
              EditorialSegmentOption(
                value: AppleGlassPreference.auto,
                icon: LucideIcons.droplets,
                label: '液态玻璃',
              ),
              EditorialSegmentOption(
                value: AppleGlassPreference.reduced,
                icon: LucideIcons.layers,
                label: '柔光省电',
              ),
            ],
          ),
        ),
        SettingsControlRow(
          icon: LucideIcons.wind,
          title: '界面动效',
          wideControlMaxWidth: 232,
          control: EditorialSegmentedControl<MotionPreference>(
            compact: true,
            selected: controller.motionPreference,
            onChanged: controller.updateMotionPreference,
            options: const <EditorialSegmentOption<MotionPreference>>[
              EditorialSegmentOption(
                value: MotionPreference.standard,
                label: '标准',
              ),
              EditorialSegmentOption(
                value: MotionPreference.reduced,
                label: '精简',
              ),
              EditorialSegmentOption(
                value: MotionPreference.off,
                label: '关闭',
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 5: 提醒与桌面
  // ---------------------------------------------------------------------------

  Widget _buildRemindersAndDesktopSection(
    BuildContext context,
    AppController controller,
  ) {
    final glass = context.liquidGlass;
    final showMacOsMenuBarToggle = controller.supportsMacOsMenuBar ||
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS);
    final hasDesktopOptions = controller.supportsDesktopTray ||
        controller.supportsLaunchAtStartup ||
        showMacOsMenuBarToggle;
    final hasLiveActivities = controller.supportsLiveActivities;

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.reminders],
      title: hasDesktopOptions
          ? '提醒与桌面'
          : (hasLiveActivities ? '提醒与灵动岛' : '课程提醒'),
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SettingsToggleRow(
              icon: LucideIcons.bellRing,
              iconTint: glass.systemOrange,
              title: '开启本地课前通知提醒',
              subtitle: '按校历滚动注册最近 60 节未来课程提醒',
              value: controller.remindersEnabled,
              onChanged: (v) => controller.updateReminderSettings(
                enabled: v,
                leadMinutes: controller.reminderLeadMinutes,
              ),
            ),
            MotionExpandable(
              expanded: controller.remindersEnabled,
              child: controller.remindersEnabled
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ShadSeparator(
                          indent: context.isLiquidGlassEnabled ? 56.0 : 0.0,
                        ),
                        SettingsControlRow(
                          icon: LucideIcons.clock,
                          iconTint: glass.accent,
                          title: '提前提醒时长',
                          wideControlMaxWidth: 268,
                          control: EditorialSegmentedControl<int>(
                            compact: true,
                            selected: controller.reminderLeadMinutes,
                            onChanged: (v) => controller.updateReminderSettings(
                              enabled: true,
                              leadMinutes: v,
                            ),
                            options: const <EditorialSegmentOption<int>>[
                              EditorialSegmentOption(value: 10, label: '10 分'),
                              EditorialSegmentOption(value: 15, label: '15 分'),
                              EditorialSegmentOption(value: 20, label: '20 分'),
                              EditorialSegmentOption(value: 30, label: '30 分'),
                            ],
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
        if (showMacOsMenuBarToggle)
          SettingsToggleRow(
            key: const Key('settings-menubar-live-title-toggle'),
            icon: LucideIcons.panelTop,
            iconTint: glass.accent,
            title: '菜单栏显示当前/下节课文字',
            subtitle: controller.isGrabFeatureEnabled
                ? '仅在上课中、课前 2 小时内或抢课期间显示，其余时段保持纯图标'
                : '仅在上课中或课前 2 小时内显示，其余时段保持纯图标',
            value: controller.showMenuBarLiveTitle,
            onChanged: controller.updateShowMenuBarLiveTitle,
          ),
        if (controller.supportsDesktopTray)
          SettingsToggleRow(
            icon: LucideIcons.panelBottomClose,
            iconTint: glass.accent,
            title: '点击关闭按钮时最小化到系统托盘',
            subtitle: controller.isGrabFeatureEnabled
                ? '后台维持抢课/捡漏轮询并随时从托盘唤起'
                : '关闭窗口后最小化至系统托盘，随时从托盘唤起',
            value: controller.closeToTray,
            onChanged: controller.updateCloseToTray,
          ),
        if (controller.supportsLaunchAtStartup)
          SettingsToggleRow(
            icon: LucideIcons.rocket,
            iconTint: glass.systemGreen,
            title: '登录桌面系统时自动启动 CourseLens',
            value: controller.launchAtStartupEnabled,
            onChanged: controller.updateLaunchAtStartup,
          ),
        if (controller.supportsMobileWidgets)
          _buildMobileWidgetSyncCard(context, controller),
        if (hasLiveActivities) _buildLiveActivityCard(context, controller),
      ],
    );
  }

  Widget _buildMobileWidgetSyncCard(
    BuildContext context,
    AppController controller,
  ) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    final diag = controller.glanceDiagnostics;
    final syncing = controller.isSyncingGlanceWidgets;

    final (String statusLabel, Color statusColor, String subtitle) = switch (
        diag?.storageChannel) {
      'app_group' => (
          diag!.hasSnapshot ? 'App Group 已同步' : 'App Group 就绪',
          CourseLensTheme.successGreen,
          diag.appGroupId.isNotEmpty
              ? '共享容器 ${diag.appGroupId} · 课表变动后自动刷新桌面/锁屏小组件'
              : '已通过系统 App Group 共享容器同步桌面/锁屏小组件',
        ),
      'keychain' => (
          '共享 Keychain 已同步',
          CourseLensTheme.successGreen,
          diag!.keychainAccessGroup.isNotEmpty
              ? '共享 Keychain 通道（${diag.keychainAccessGroup}）· 兼容无 App Group 重签证书'
              : '已通过共享 Keychain 通道同步，兼容无 App Group 重签证书',
        ),
      'keychain_ready' => (
          '共享 Keychain 就绪',
          CourseLensTheme.successGreen,
          '检测到共享 Keychain 通道，点击「立即同步小组件」即可写入课表快照',
        ),
      'shared_preferences' => (
          diag!.hasSnapshot ? '已同步' : '待同步',
          diag.hasSnapshot ? CourseLensTheme.successGreen : Colors.blueGrey,
          '已启用本地桌面小组件同步，课表或考试更新后自动刷新',
        ),
      'local_only' || 'none' => (
          '签名通道受限',
          CourseLensTheme.warningAmber,
          '当前签名未授予共享 App Group 或共享 Keychain 权限，桌面小组件无法读取课表；建议重签时启用共享 App Group 或保留通配 Keychain 权限',
        ),
      _ => (
          '已启用',
          Colors.blueGrey,
          '自动向系统桌面与锁屏小组件同步未来 14 天课表与考试安排',
        ),
    };

    Future<void> handleSyncNow() async {
      final refreshed = await controller.syncGlanceWidgetsNow();
      if (!context.mounted) return;
      final msg = controller.statusMessage.trim();
      if (msg.isEmpty) return;
      final isWarning = refreshed != null && !refreshed.hasCrossProcessChannel;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: isWarning ? CourseLensTheme.warningAmber : null,
          ),
        );
    }

    return Padding(
      key: const Key('settings-widget-sync-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SettingsIconBadge(
                icon: LucideIcons.layers,
                tint: (diag != null && !diag.hasCrossProcessChannel)
                    ? glass.systemOrange
                    : glass.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '桌面与锁屏小组件',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: shad.foreground,
                          ),
                        ),
                        StatusPill(
                          key: const Key('settings-widget-sync-status-pill'),
                          label: statusLabel,
                          color: statusColor,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: shad.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '检查小组件同步状态',
                visualDensity: VisualDensity.compact,
                onPressed: syncing ? null : controller.refreshGlanceDiagnostics,
                icon: Icon(
                  LucideIcons.refreshCw,
                  size: 15,
                  color: shad.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                key: const Key('settings-widget-sync-now-btn'),
                onPressed: syncing ? null : handleSyncNow,
                icon: syncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 14.5),
                label: Text(syncing ? '正在同步…' : '立即同步小组件'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveActivityCard(
    BuildContext context,
    AppController controller,
  ) {
    final shad = context.shad;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final status = controller.liveActivityStatus;

    final (String statusLabel, Color statusColor) = !status.activitiesEnabled
        ? ('系统未授权', CourseLensTheme.warningAmber)
        : (status.hasAnyActive
            ? ('运行中', CourseLensTheme.successGreen)
            : ('待命', Colors.blueGrey));

    final String statusSubtitle;
    if (!status.activitiesEnabled) {
      statusSubtitle = '请在 iOS「设置 → CourseLens → 实时活动」开启权限';
    } else if (controller.isGrabFeatureEnabled &&
        status.courseActivityActive &&
        status.grabActivityActive) {
      statusSubtitle = '今日课表与抢课进度均正在灵动岛实时展示';
    } else if (status.courseActivityActive) {
      statusSubtitle = '今日课表灵动岛运行中 · 锁屏实时倒计时并支持免解锁切课';
    } else if (controller.isGrabFeatureEnabled && status.grabActivityActive) {
      statusSubtitle = '抢课进度灵动岛运行中 · 实时跟踪尝试次数与冷却倒计时';
    } else {
      statusSubtitle = '零服务器 / 零 APNs 实时倒计时，适配免费 Apple ID / SideStore';
    }

    Future<void> handleToggleCourseActivity() async {
      final result = await controller.toggleCourseLiveActivity();
      if (!context.mounted) return;
      final msg = controller.statusMessage.trim();
      if (msg.isEmpty) return;
      final isWarning = !result.active &&
          (result.reason == 'activities_disabled' ||
              result.reason == 'disabled' ||
              result.reason == 'not_authorized');
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: isWarning ? CourseLensTheme.warningAmber : null,
          ),
        );
    }

    return Column(
      key: const Key('settings-live-activity-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  SettingsIconBadge(
                    icon: LucideIcons.activity,
                    tint: status.hasAnyActive
                        ? glass.systemGreen
                        : (!status.activitiesEnabled
                            ? glass.systemOrange
                            : glass.accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              '灵动岛与快捷指令（iOS）',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: shad.foreground,
                              ),
                            ),
                            StatusPill(
                              key: const Key('settings-live-activity-status-pill'),
                              label: statusLabel,
                              color: statusColor,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          statusSubtitle,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新灵动岛状态',
                    visualDensity: VisualDensity.compact,
                    onPressed: controller.refreshLiveActivityStatus,
                    icon: Icon(
                      LucideIcons.refreshCw,
                      size: 15,
                      color: shad.mutedForeground,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (status.courseActivityActive)
                    OutlinedButton.icon(
                      key: const Key('settings-course-live-activity-btn'),
                      onPressed: handleToggleCourseActivity,
                      icon: const Icon(LucideIcons.square, size: 14.5),
                      label: const Text('结束课表灵动岛'),
                    )
                  else
                    FilledButton.icon(
                      key: const Key('settings-course-live-activity-btn'),
                      onPressed: handleToggleCourseActivity,
                      icon: const Icon(LucideIcons.play, size: 14.5),
                      label: const Text('开启今日课表灵动岛'),
                    ),
                ],
              ),
            ],
          ),
        ),
        ShadSeparator(indent: isGlass ? 56.0 : 0.0),
        SettingsToggleRow(
          key: const Key('settings-auto-course-live-activity-switch'),
          icon: LucideIcons.clock,
          iconTint: glass.accent,
          title: '打开 App 时自动上岛显示今日课程',
          subtitle: '进入应用或课表同步后自动开启并刷新今日课表灵动岛',
          value: controller.autoStartCourseLiveActivity,
          onChanged: controller.setAutoStartCourseLiveActivity,
        ),
        if (controller.isGrabFeatureEnabled) ...<Widget>[
          ShadSeparator(indent: isGlass ? 56.0 : 0.0),
          SettingsToggleRow(
            key: const Key('settings-grab-live-activity-switch'),
            icon: LucideIcons.zap,
            iconTint: glass.systemOrange,
            title: '抢课期间在灵动岛显示轮询进度',
            subtitle: '实时展示目标课程、尝试次数、冷却倒计时与待核实状态',
            value: controller.grabLiveActivityEnabled,
            onChanged: controller.setGrabLiveActivityEnabled,
          ),
        ],
        ShadSeparator(indent: isGlass ? 56.0 : 0.0),
        SettingsRow(
          key: const Key('settings-shortcuts-guide-toggle'),
          icon: LucideIcons.command,
          title: '快捷指令定时上岛引导',
          subtitle: '配合系统自动化实现每日零 APNs 自动上岛与锁屏切课',
          onTap: () => setState(
            () => _shortcutsGuideExpanded = !_shortcutsGuideExpanded,
          ),
          trailing: Icon(
            _shortcutsGuideExpanded
                ? LucideIcons.chevronDown
                : LucideIcons.chevronRight,
            size: 16,
            color: shad.textTertiary,
          ),
        ),
        MotionExpandable(
          expanded: _shortcutsGuideExpanded,
          child: _shortcutsGuideExpanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Container(
                    key: const Key('settings-shortcuts-guide-body'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isGlass
                          ? glass.accent
                              .withValues(alpha: glass.isDark ? 0.14 : 0.07)
                          : shad.muted,
                      borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
                      border: Border.all(
                        color: isGlass
                            ? glass.accent.withValues(alpha: 0.28)
                            : shad.border,
                        width: ShadMetrics.borderWidth,
                      ),
                    ),
                    child: Text(
                      '打开 iPhone 自带「快捷指令 → 自动化 → 特定时间（如每天 07:45）→ 添加操作“启动今日课表灵动岛”」，'
                      '即可零服务器 / 零 APNs 每日自动上岛，并可在锁屏点「下一节 ▸」免解锁切课！\n\n'
                      '还可配合 Siri 与快捷指令直接执行「关闭课表灵动岛」或「查下一节课」。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: shad.foreground,
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 6: 网络中继
  // ---------------------------------------------------------------------------

  Widget _buildWebRelaySection(
    BuildContext context,
    AppController controller,
  ) {
    final health = controller.lastRelayHealth;

    return SettingsSectionBlock(
      anchorKey: _sectionKeys[_SettingsSectionId.relay],
      title: '网络中继',
      trailing: health != null
          ? StatusPill(
              label: health.ok ? '在线 ${health.latencyMs}ms' : '未连通',
              color: health.ok
                  ? CourseLensTheme.successGreen
                  : CourseLensTheme.dangerRed,
              compact: true,
            )
          : null,
      footnote: kIsWeb
          ? 'Web 端连接真实高校教务必填，用于跨越浏览器 CORS 与多跳 Cookie 限制（演示模式无需中继）。'
          : '仅 Web 浏览器端需要；桌面与移动原生端可直连教务系统。',
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              final stack = constraints.maxWidth < 480;
              final relayField = TextField(
                controller: _relayCtrl,
                decoration: const InputDecoration(
                  labelText: '中继服务地址',
                  hintText: 'http://127.0.0.1:8787',
                ),
              );
              final saveBtn = FilledButton.tonal(
                onPressed: () async {
                  await controller.updateRelayBaseUrl(_relayCtrl.text);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text('已保存中继地址：${controller.relayBaseUrl}'),
                        ),
                      );
                  }
                },
                child: const Text('保存地址'),
              );
              final probeBtn = OutlinedButton.icon(
                onPressed: controller.isProbingRelay
                    ? null
                    : () => _handleProbeRelay(context, controller),
                icon: controller.isProbingRelay
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.cloud, size: 15),
                label: const Text('测试中继连通性'),
              );

              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    relayField,
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[saveBtn, probeBtn],
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(child: relayField),
                  const SizedBox(width: 8),
                  saveBtn,
                  const SizedBox(width: 8),
                  probeBtn,
                ],
              );
            },
          ),
          if (health != null) ...<Widget>[
            const SizedBox(height: 10),
            InfoBanner(
              tone: health.ok ? InfoBannerTone.success : InfoBannerTone.danger,
              message: health.message,
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 7: 数据、诊断与危险区
  // ---------------------------------------------------------------------------

  Widget _buildStorageAndDiagnosticsSection(
    BuildContext context,
    AppController controller,
  ) {
    final glass = context.liquidGlass;
    final stats = controller.isDemoMode
        ? controller.allLocalCacheStats
        : controller.localCacheStats;

    return Column(
      key: _sectionKeys[_SettingsSectionId.data],
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsSectionBlock(
          title: '数据与诊断',
          children: <Widget>[
            SettingsRow(
              icon: LucideIcons.hardDrive,
              iconTint: glass.accent,
              title: '本地业务缓存',
              subtitle:
                  '${stats.entryCount} 项 · ${stats.formattedSize} · 仅保存课表与成绩只读快照',
              tabularSubtitle: true,
              trailing: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                ),
                onPressed: controller.isBusy
                    ? null
                    : () => controller.clearLocalAcademicCache(
                          allAccounts: controller.isDemoMode,
                        ),
                child: const Text('清除本地缓存'),
              ),
            ),
            SettingsRow(
              icon: LucideIcons.shieldCheck,
              iconTint: glass.systemGreen,
              title: '运行离线全链路自检',
              subtitle: '离线校验加密、协议解析、Cookie 隔离与导出链路',
              onTap: () => showSelfTestSheet(context),
              showChevron: true,
            ),
            SettingsRow(
              key: const Key('settings-reopen-onboarding'),
              icon: LucideIcons.compass,
              iconTint: glass.accent,
              title: '重新查看初始引导',
              subtitle: '回顾核心功能、快速连接高校教务或配置 AI 助手',
              onTap: controller.reopenOnboarding,
              showChevron: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        PaperGroup(
          child: SettingsRow(
            icon: LucideIcons.trash2,
            isDanger: true,
            title: '清除全部本地数据',
            subtitle: '抹除安全存储凭据、AI 密钥与对话历史、归档会话与本地偏好，恢复演示模式',
            onTap: () => _confirmClearAll(context, controller),
            showChevron: true,
          ),
        ),
      ],
    );
  }

  _SettingsSectionId _mapSectionTarget(SettingsSectionTarget target) =>
      switch (target) {
        SettingsSectionTarget.account => _SettingsSectionId.account,
        SettingsSectionTarget.login => _SettingsSectionId.login,
        SettingsSectionTarget.ai => _SettingsSectionId.ai,
        SettingsSectionTarget.cloud => _SettingsSectionId.cloud,
        SettingsSectionTarget.appearance => _SettingsSectionId.appearance,
        SettingsSectionTarget.reminders => _SettingsSectionId.reminders,
        SettingsSectionTarget.relay => _SettingsSectionId.relay,
        SettingsSectionTarget.data => _SettingsSectionId.data,
      };

  // ---------------------------------------------------------------------------
  // Section: AI 助手与 BYOK 模型配置
  // ---------------------------------------------------------------------------

  Widget _buildAiSection(
    BuildContext context,
    AppController controller,
  ) {
    return ListenableBuilder(
      listenable: controller.ai,
      builder: (context, _) {
        final ai = controller.ai;
        final glass = context.liquidGlass;
        final cl = context.clColors;
        final activeProfile = ai.activeProfile;

        return SettingsSectionBlock(
          anchorKey: _sectionKeys[_SettingsSectionId.ai],
          title: 'AI 教务助手（BYOK）',
          footnote:
              '纯客户端直连 OpenAI 兼容端点，API Key 仅保存在本机系统安全存储中，完全独立于高校教务 Cookie 与账号凭据。',
          trailing: TextButton.icon(
            key: const Key('settings-ai-add-profile'),
            onPressed: () => showAiQuickSetupSheet(context),
            icon: const Icon(LucideIcons.plus, size: 14),
            label: Text(ai.profiles.isEmpty ? '配置模型' : '新增配置'),
          ),
          children: <Widget>[
            SettingsRow(
              icon: LucideIcons.aperture,
              title: activeProfile != null
                  ? '当前模型：${activeProfile.displayTitle}'
                  : '尚未配置 AI 模型',
              subtitle: activeProfile != null
                  ? '${activeProfile.model} · ${activeProfile.baseUrl}'
                      '${activeProfile.keyHint.isNotEmpty ? " · ${activeProfile.keyHint}" : ""}'
                  : '支持 DeepSeek / OpenAI / Gemini / 硅基流动 / Ollama / 自定义兼容网关',
              trailing: FilledButton.tonal(
                onPressed: () => showAiQuickSetupSheet(
                  context,
                  editingProfile: activeProfile,
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                ),
                child: Text(activeProfile != null ? '编辑' : '立即配置'),
              ),
            ),
            for (final profile in ai.profiles)
              SettingsRow(
                icon: profile.id == ai.activeProfileId
                    ? LucideIcons.circleCheck
                    : LucideIcons.cpu,
                iconTint: profile.id == ai.activeProfileId
                    ? glass.systemGreen
                    : cl.textSecondary,
                title: '${profile.displayTitle} · ${profile.model}',
                subtitle:
                    '${profile.baseUrl}${profile.keyHint.isNotEmpty ? " · ${profile.keyHint}" : ""}',
                onTap: () => ai.selectActiveProfile(profile.id),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: '编辑此配置档',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showAiQuickSetupSheet(
                        context,
                        editingProfile: profile,
                      ),
                      icon: Icon(
                        LucideIcons.pencil,
                        size: 15,
                        color: cl.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '删除配置档与密钥',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => ai.removeProfile(profile.id),
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 15,
                        color: cl.danger,
                      ),
                    ),
                  ],
                ),
              ),
            SettingsRow(
              icon: LucideIcons.brain,
              iconTint: glass.accent,
              title: '模型思考等级',
              subtitle: '当前：${ai.thinkingLevel.displayLabel}（不支持的模型会自动回退默认）',
              onTap: () => showAiThinkingLevelSheet(context, ai),
              trailing: OutlinedButton(
                key: const Key('settings-ai-thinking-level-btn'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                ),
                onPressed: () => showAiThinkingLevelSheet(context, ai),
                child: Text(ai.thinkingLevel.shortLabel),
              ),
            ),
            SettingsToggleRow(
              icon: LucideIcons.coins,
              iconTint: glass.systemOrange,
              title: '显示 Token 用量统计',
              subtitle: '可选开启：在每条回复底部及会话状态栏显示输入、输出与累计 Token 数',
              value: ai.showTokenUsage,
              onChanged: ai.updateShowTokenUsage,
            ),
            SettingsToggleRow(
              icon: LucideIcons.shield,
              iconTint: glass.systemGreen,
              title: '向 AI 附带姓名、学号与班级',
              subtitle: '默认关闭（隐私最小化：仅向模型提供课表、成绩、培养方案等业务数据）',
              value: ai.sendStudentIdentity,
              onChanged: ai.updateSendStudentIdentity,
            ),
            if (kIsWeb)
              SettingsToggleRow(
                icon: LucideIcons.keyRound,
                iconTint: glass.systemOrange,
                title: '在此浏览器记住可吊销的 AI API Key',
                subtitle: '默认仅驻留当前标签页内存；关闭将立即清除所有浏览器侧 AI 密钥',
                value: ai.webRememberAiApiKey,
                onChanged: ai.updateWebRememberAiApiKey,
              ),
            SettingsRow(
              icon: LucideIcons.messageSquareOff,
              iconTint: cl.textSecondary,
              title: '清空 AI 对话历史',
              subtitle: ai.conversations.isEmpty
                  ? '当前无本地保存的对话记录'
                  : '当前共 ${ai.conversations.length} 条历史会话',
              trailing: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                ),
                onPressed: ai.conversations.isEmpty
                    ? null
                    : () => ai.clearAllConversations(),
                child: const Text('清空历史'),
              ),
            ),
          ],
        );
      },
    );
  }
}
