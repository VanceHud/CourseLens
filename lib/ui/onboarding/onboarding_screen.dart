import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../apple/apple_glass_shell.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../settings/login_shared.dart';
import '../shadcn/shadcn.dart';
import '../state/ai_controller.dart';
import '../state/app_controller.dart';
import 'onboarding_steps.dart';

/// CourseLens 全屏三步初始引导页：
/// - Step 0：欢迎、四大核心特性与纯本地隐私说明；
/// - Step 1：教务接入分流与内置轻量登录（直连 / CAS / Worker / 浏览器 SSO 接管 / 离线演示）；
/// - Step 2：可选 BYOK AI 教务助手引导配置与就绪汇总。
///
/// 同时适配 shadcn/ui Zinc 与 Apple Liquid Glass（含 macOS 红绿灯顶距与动效档位降级）。
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _totalSteps = 3;

  final ScrollController _scrollCtrl = ScrollController();

  // 第 2 步表单草稿状态提升至向导根部，切换步骤往返时不丢失已填内容。
  final TextEditingController _academicUrlCtrl = TextEditingController();
  final TextEditingController _casUrlCtrl = TextEditingController();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _captchaCtrl = TextEditingController();
  final TextEditingController _workerUrlCtrl = TextEditingController();
  final TextEditingController _workerApiKeyCtrl = TextEditingController();
  final TextEditingController _relayUrlCtrl = TextEditingController();

  int _stepIndex = 0;
  int _highestStepReached = 0;
  int _stepDirection = 1;

  LoginProtocolMode _protocolMode = LoginProtocolMode.jwglxt;
  AcademicSystem _system = AcademicSystem.AUTO;
  bool _requireSecure = false;
  bool _obscurePassword = true;
  bool _obscureWorkerKey = true;
  bool _showAdvancedOptions = false;
  bool _showSwitchAccountForm = false;
  String _selectedSchoolName = '';
  String _selectedSchoolId = '';
  bool _authenticatedDuringOnboarding = false;

  @override
  void initState() {
    super.initState();
    final controller = context.read<AppController>();
    _relayUrlCtrl.text = controller.relayBaseUrl;
    if (controller.workerBaseUrl.trim().isNotEmpty) {
      _workerUrlCtrl.text = controller.workerBaseUrl;
    }
    if (!controller.isDemoMode &&
        controller.activeAcademicBaseUrl.trim().isNotEmpty) {
      _selectedSchoolName = controller.schoolName;
      _selectedSchoolId = controller.schoolId;
      _academicUrlCtrl.text = controller.activeAcademicBaseUrl;
      _casUrlCtrl.text = controller.activeCasBaseUrl;
      _usernameCtrl.text = controller.accountKey;
      _protocolMode = controller.isWorkerSessionActive
          ? LoginProtocolMode.worker
          : (controller.activeCasBaseUrl.trim().isNotEmpty
              ? LoginProtocolMode.cas
              : LoginProtocolMode.jwglxt);
      _system = AcademicSystem.fromIdOrAuto(controller.studySystemId);
      _requireSecure =
          controller.activeAcademicBaseUrl.toLowerCase().startsWith('https://');
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _academicUrlCtrl.dispose();
    _casUrlCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _captchaCtrl.dispose();
    _workerUrlCtrl.dispose();
    _workerApiKeyCtrl.dispose();
    _relayUrlCtrl.dispose();
    super.dispose();
  }

  void _goToStep(int next) {
    final clamped = next.clamp(0, _totalSteps - 1);
    if (clamped == _stepIndex) return;
    context.read<AppController>().clearLastError();
    setState(() {
      _stepDirection = clamped > _stepIndex ? 1 : -1;
      _stepIndex = clamped;
      if (clamped > _highestStepReached) {
        _highestStepReached = clamped;
      }
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  Future<void> _finishOnboarding({int? targetTabIndex}) async {
    final controller = context.read<AppController>();
    final int? resolvedTab;
    if (targetTabIndex != null) {
      resolvedTab = targetTabIndex;
    } else if (!controller.isReplayingOnboarding ||
        _authenticatedDuringOnboarding) {
      resolvedTab = CourseLensTabs.schedule;
    } else {
      resolvedTab = null;
    }
    await controller.completeOnboarding(targetTabIndex: resolvedTab);
  }

  void _applyPreset(SchoolPreset preset) {
    final profile = preset.profile;
    setState(() {
      _selectedSchoolName = profile.schoolName;
      _selectedSchoolId = profile.schoolId;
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

  Future<void> _handleOpenPresetPicker() async {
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
        schoolName: _selectedSchoolName,
        schoolId: _selectedSchoolId,
      );

  Future<void> _syncRelayInputIfDirty(AppController controller) async {
    final relayText = _relayUrlCtrl.text.trim();
    if (relayText.isNotEmpty && relayText != controller.relayBaseUrl) {
      await controller.updateRelayBaseUrl(relayText);
    }
  }

  Future<void> _handleSubmitDirectLogin() async {
    final controller = context.read<AppController>();
    final submittedCaptcha = _captchaCtrl.text.trim();
    if (_protocolMode == LoginProtocolMode.cas &&
        _casUrlCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('CAS 统一认证模式下请填写学校 CAS 地址，或切换为「正方原生直连 (jwglxt)」'),
          ),
        );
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
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (ok) {
      setState(() {
        _authenticatedDuringOnboarding = true;
        _showSwitchAccountForm = false;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '连接成功：${controller.identity.name.isEmpty ? controller.accountKey : controller.identity.name}（${controller.schoolName}）',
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

  Future<void> _handleRefreshCaptcha() async {
    final controller = context.read<AppController>();
    _captchaCtrl.clear();
    await _syncRelayInputIfDirty(controller);
    await controller.refreshCaptcha(
      profile: _draftProfile(),
      username: _usernameCtrl.text,
      password: _passwordCtrl.text,
    );
  }

  Future<void> _handleBrowserLogin() async {
    final controller = context.read<AppController>();
    final profile = _draftProfile();
    final initial = (_protocolMode == LoginProtocolMode.cas &&
            profile.casBaseUrl.trim().isNotEmpty)
        ? profile.casBaseUrl.trim()
        : profile.academicBaseUrl.trim();
    if (initial.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('请先填写学校教务地址或选择预设模板')),
        );
      return;
    }
    final hosts = <String>{...profile.allowedHosts};
    for (final raw in <String>[profile.academicBaseUrl, profile.casBaseUrl]) {
      final parsed = Urls.parseUrl(raw.trim());
      if (parsed != null && parsed.host.isNotEmpty) hosts.add(parsed.host);
    }

    await _syncRelayInputIfDirty(controller);
    if (!mounted) return;
    final capture = await openBrowserSessionLogin(
      context,
      initialUrl: initial,
      academicBaseUrl: profile.academicBaseUrl.trim(),
      allowedHosts: hosts.toList(growable: false),
      requireSecure: profile.requireSecure,
    );
    if (capture == null || !mounted) return;

    final ok = await controller.adoptBrowserCapture(
      profile: profile,
      capture: capture,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        _authenticatedDuringOnboarding = true;
        _showSwitchAccountForm = false;
      });
    }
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

  Future<void> _handleSubmitWorkerLogin() async {
    final controller = context.read<AppController>();
    final ok = await controller.loginWithWorkerApiKey(
      workerUrl: _workerUrlCtrl.text,
      apiKey: _workerApiKeyCtrl.text,
      preferredSchoolId: _selectedSchoolId,
      preferredSchoolName: _selectedSchoolName,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final warning = controller.lastError ?? '';
    if (ok) {
      _workerApiKeyCtrl.clear();
      setState(() {
        _authenticatedDuringOnboarding = true;
        _showSwitchAccountForm = false;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            warning.isNotEmpty
                ? warning
                : '已连接 Worker 网关：${controller.identity.name.isEmpty ? controller.accountKey : controller.identity.name}',
          ),
          backgroundColor:
              warning.isNotEmpty ? CourseLensTheme.dangerRed : null,
        ),
      );
    } else if (warning.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(warning),
          backgroundColor: CourseLensTheme.dangerRed,
        ),
      );
    }
  }

  Future<void> _handleProbeWorker() async {
    final controller = context.read<AppController>();
    final status =
        await controller.probeWorkerGatewayHealth(_workerUrlCtrl.text);
    if (!mounted) return;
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

  Future<void> _handleSaveRelay() async {
    final controller = context.read<AppController>();
    await controller.updateRelayBaseUrl(_relayUrlCtrl.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('已保存中继地址：${controller.relayBaseUrl}')),
      );
  }

  Future<void> _handleProbeRelay() async {
    final controller = context.read<AppController>();
    final status = await controller.probeRelayHealth(_relayUrlCtrl.text);
    if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final ai = context.watch<AiController>();
    final shad = context.shad;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final isMacOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final isReplaying = controller.isReplayingOnboarding;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_stepIndex > 0) {
          _goToStep(_stepIndex - 1);
        } else if (isReplaying) {
          unawaited(_finishOnboarding());
        }
      },
      child: Scaffold(
        key: const Key('onboarding-screen'),
        backgroundColor: isGlass ? Colors.transparent : shad.background,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              top: isMacOS ? AppleGlassSidebar.macOSTrafficLightInset : 0.0,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide =
                    constraints.maxWidth > CourseLensMetrics.desktopBreakpoint;
                final horizontalPad = isWide ? 28.0 : 18.0;

                final header = _buildHeader(
                  context,
                  isReplaying: isReplaying,
                  horizontalPad: horizontalPad,
                );
                final stepBody = _buildActiveStepBody();
                final footer = _buildFooter(
                  context,
                  controller: controller,
                  ai: ai,
                  isReplaying: isReplaying,
                  horizontalPad: horizontalPad,
                );

                final contentColumn = Column(
                  mainAxisSize: isWide ? MainAxisSize.min : MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    header,
                    const ShadSeparator(),
                    Flexible(
                      fit: isWide ? FlexFit.loose : FlexFit.tight,
                      child: SingleChildScrollView(
                        controller: _scrollCtrl,
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          20,
                          horizontalPad,
                          20 + MediaQuery.viewInsetsOf(context).bottom,
                        ),
                        child: MotionContentSwitcher(
                          direction: _stepDirection,
                          alignment: Alignment.topCenter,
                          child: KeyedSubtree(
                            key: ValueKey<int>(_stepIndex),
                            child: stepBody,
                          ),
                        ),
                      ),
                    ),
                    const ShadSeparator(),
                    footer,
                  ],
                );

                if (!isWide) {
                  return contentColumn;
                }

                final maxCardHeight =
                    (constraints.maxHeight - 48.0).clamp(440.0, 740.0);
                final cardRadius = BorderRadius.circular(glass.radiusCard + 4);

                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 640,
                        maxHeight: maxCardHeight,
                      ),
                      child: LiquidGlassSurface(
                        variant: LiquidGlassVariant.card,
                        enableBlur: false,
                        enableShader: false,
                        elevationShadow: true,
                        borderRadius: cardRadius,
                        child: contentColumn,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required bool isReplaying,
    required double horizontalPad,
  }) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    final motion = CourseLensMotion.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 14, horizontalPad - 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Image.asset(
                        isDark
                            ? 'assets/brand/brand_mark_dark.png'
                            : 'assets/brand/brand_mark.png',
                        width: 22,
                        height: 22,
                        errorBuilder: (_, _, _) => Icon(
                          LucideIcons.graduationCap,
                          size: 18,
                          color: shad.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'CourseLens',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: shad.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ShadBadge(
                      label: '${_stepIndex + 1} / $_totalSteps',
                      variant: ShadBadgeVariant.outline,
                      compact: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                key: const Key('onboarding-skip-button'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: shad.mutedForeground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                ),
                onPressed: () => unawaited(_finishOnboarding()),
                child: Text(isReplaying ? '关闭引导' : '跳过引导'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              for (var i = 0; i < _totalSteps; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: i <= _highestStepReached || i <= _stepIndex
                        ? () => _goToStep(i)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: AnimatedContainer(
                        duration: motion.isEnabled ? motion.fast : Duration.zero,
                        curve: motion.enterCurve,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: i <= _stepIndex
                              ? glass.primaryInk
                              : glass.fillTertiary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveStepBody() {
    return switch (_stepIndex) {
      0 => const OnboardingWelcomeStep(),
      1 => OnboardingAcademicStep(
          protocolMode: _protocolMode,
          system: _system,
          requireSecure: _requireSecure,
          obscurePassword: _obscurePassword,
          obscureWorkerKey: _obscureWorkerKey,
          showAdvancedOptions: _showAdvancedOptions,
          showSwitchAccountForm: _showSwitchAccountForm,
          academicUrlCtrl: _academicUrlCtrl,
          casUrlCtrl: _casUrlCtrl,
          usernameCtrl: _usernameCtrl,
          passwordCtrl: _passwordCtrl,
          captchaCtrl: _captchaCtrl,
          workerUrlCtrl: _workerUrlCtrl,
          workerApiKeyCtrl: _workerApiKeyCtrl,
          relayUrlCtrl: _relayUrlCtrl,
          onProtocolModeChanged: (mode) {
            if (_protocolMode == mode) return;
            setState(() => _protocolMode = mode);
            context.read<AppController>().clearLastError();
          },
          onSystemChanged: (next) => setState(() => _system = next),
          onRequireSecureChanged: (next) =>
              setState(() => _requireSecure = next),
          onToggleObscurePassword: () =>
              setState(() => _obscurePassword = !_obscurePassword),
          onToggleObscureWorkerKey: () =>
              setState(() => _obscureWorkerKey = !_obscureWorkerKey),
          onToggleAdvancedOptions: () =>
              setState(() => _showAdvancedOptions = !_showAdvancedOptions),
          onToggleSwitchAccountForm: () =>
              setState(() => _showSwitchAccountForm = !_showSwitchAccountForm),
          onFieldChanged: () => setState(() {}),
          onOpenPresetPicker: () => unawaited(_handleOpenPresetPicker()),
          onSubmitDirectLogin: () => unawaited(_handleSubmitDirectLogin()),
          onRefreshCaptcha: () => unawaited(_handleRefreshCaptcha()),
          onBrowserLogin: () => unawaited(_handleBrowserLogin()),
          onSubmitWorkerLogin: () => unawaited(_handleSubmitWorkerLogin()),
          onProbeWorker: () => unawaited(_handleProbeWorker()),
          onProbeRelay: () => unawaited(_handleProbeRelay()),
          onSaveRelay: () => unawaited(_handleSaveRelay()),
        ),
      _ => const OnboardingAiStep(),
    };
  }

  Widget _buildFooter(
    BuildContext context, {
    required AppController controller,
    required AiController ai,
    required bool isReplaying,
    required double horizontalPad,
  }) {
    final isConnected = !controller.isDemoMode;
    final aiConfigured = ai.isConfigured;

    final Widget? leadingAction = _stepIndex > 0
        ? OutlinedButton.icon(
            key: const Key('onboarding-prev-button'),
            onPressed: () => _goToStep(_stepIndex - 1),
            icon: const Icon(LucideIcons.arrowLeft, size: 15),
            label: const Text('上一步'),
          )
        : (isReplaying
            ? null
            : OutlinedButton.icon(
                key: const Key('onboarding-demo-shortcut'),
                onPressed: () => unawaited(_finishOnboarding()),
                icon: const Icon(LucideIcons.flaskConical, size: 15),
                label: const Text('先体验演示'),
              ));

    final List<Widget> trailingActions = switch (_stepIndex) {
      0 => <Widget>[
          FilledButton.icon(
            key: const Key('onboarding-next-button'),
            onPressed: () => _goToStep(1),
            icon: const Icon(LucideIcons.arrowRight, size: 15),
            label: const Text('开始配置'),
          ),
        ],
      1 => isConnected
          ? <Widget>[
              OutlinedButton(
                onPressed: () => unawaited(_finishOnboarding()),
                child: const Text('直接进入'),
              ),
              FilledButton.icon(
                key: const Key('onboarding-next-button'),
                onPressed: () => _goToStep(2),
                icon: const Icon(LucideIcons.arrowRight, size: 15),
                label: const Text('下一步'),
              ),
            ]
          : <Widget>[
              FilledButton.tonalIcon(
                key: const Key('onboarding-continue-demo'),
                onPressed: () => _goToStep(2),
                icon: const Icon(LucideIcons.arrowRight, size: 15),
                label: const Text('暂不登录，体验演示'),
              ),
            ],
      _ => <Widget>[
          if (aiConfigured)
            OutlinedButton.icon(
              key: const Key('onboarding-open-ai-finish'),
              onPressed: () => unawaited(
                _finishOnboarding(targetTabIndex: CourseLensTabs.ai),
              ),
              icon: const Icon(LucideIcons.aperture, size: 15),
              label: const Text('打开 AI 助手'),
            ),
          FilledButton.icon(
            key: const Key('onboarding-finish-button'),
            onPressed: () => unawaited(_finishOnboarding()),
            icon: const Icon(LucideIcons.check, size: 15),
            label: Text(
              isReplaying
                  ? '完成并返回'
                  : (aiConfigured ? '进入 CourseLens' : '跳过并进入 CourseLens'),
            ),
          ),
        ],
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 12, horizontalPad, 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400 &&
              leadingAction != null &&
              trailingActions.length > 1) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: trailingActions,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: leadingAction,
                ),
              ],
            );
          }
          if (leadingAction == null) {
            return Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: trailingActions,
              ),
            );
          }
          return Row(
            children: <Widget>[
              leadingAction,
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (var i = 0; i < trailingActions.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 8),
                          trailingActions[i],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
