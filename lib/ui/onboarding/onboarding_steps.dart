import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../ai/ai_quick_setup_sheet.dart';
import '../apple/apple_glass.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../settings/login_shared.dart';
import '../settings/settings_components.dart';
import '../shadcn/shadcn.dart';
import '../state/ai_controller.dart';
import '../state/app_controller.dart';

class _OnboardingFeatureItem {
  const _OnboardingFeatureItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

/// 初始引导第 1 步：极简建筑感欢迎视图、核心能力清列与纯本地隐私注脚。
class OnboardingWelcomeStep extends StatelessWidget {
  const OnboardingWelcomeStep({super.key});

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final glass = context.liquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    const features = <_OnboardingFeatureItem>[
      _OnboardingFeatureItem(
        icon: LucideIcons.calendar,
        title: '课表与日历同步',
        description: '周次推算、自定义课程、.ics 导出与本地课前提醒',
      ),
      _OnboardingFeatureItem(
        icon: LucideIcons.graduationCap,
        title: '成绩、考期与方案',
        description: 'GPA 统计、分项明细、考场座位与培养方案进度',
      ),
      _OnboardingFeatureItem(
        icon: LucideIcons.layers,
        title: '选课、空教室与队列',
        description: '已选名单、多条件空教室检索与二次确认防误触',
      ),
      _OnboardingFeatureItem(
        icon: LucideIcons.aperture,
        title: '自带密钥 AI 助手',
        description: '直连 OpenAI 兼容端点，结合课表与培养方案辅助决策',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(7),
              decoration: ShapeDecoration(
                color: glass.cardTint,
                shape: CourseLensTheme.adaptiveRoundedShape(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(
                    color: glass.hairlineBorder.withValues(
                      alpha: isDark ? 0.16 : 0.10,
                    ),
                    width: glass.borderWidth,
                  ),
                ),
                shadows: !isDark
                    ? <BoxShadow>[
                        BoxShadow(
                          color: glass.shadowColor,
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: CourseLensTheme.adaptiveClipRounded(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  isDark
                      ? 'assets/brand/brand_mark_dark.png'
                      : 'assets/brand/brand_mark.png',
                  width: 40,
                  height: 40,
                  errorBuilder: (_, _, _) => Icon(
                    LucideIcons.graduationCap,
                    size: 24,
                    color: shad.foreground,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '欢迎使用 CourseLens',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      height: 1.15,
                      color: shad.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '安静、克制、全平台一致的本地高校教务工作台。',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: shad.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // 单一清透列表：以 0.5pt 发丝线与克制单色线性图标取代 2×2 彩色方格模板。
        Container(
          decoration: ShapeDecoration(
            color: glass.fillTertiary.withValues(alpha: isDark ? 0.42 : 0.35),
            shape: CourseLensTheme.adaptiveRoundedShape(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < features.length; i++) ...<Widget>[
                if (i > 0) const ShadSeparator(indent: 52),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        features[i].icon,
                        size: 18,
                        color: shad.foreground.withValues(
                          alpha: isDark ? 0.86 : 0.78,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              features[i].title,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: shad.foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              features[i].description,
                              style: TextStyle(
                                fontSize: 12.2,
                                height: 1.4,
                                color: shad.mutedForeground,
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
        ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: Icon(
                  LucideIcons.shieldCheck,
                  size: 15,
                  color: shad.mutedForeground,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '纯客户端运行 · 凭据零上传',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: shad.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kIsWeb
                          ? '无中心化账号服务器。Web 端凭据仅驻留当前标签页内存，不写入浏览器 localStorage。'
                          : '无中心化账号服务器。口令与会话仅存于系统安全存储（Keychain / Keystore / DPAPI），写操作均需确认。',
                      style: TextStyle(
                        fontSize: 11.8,
                        height: 1.48,
                        color: shad.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 初始引导第 2 步：教务接入分流与内嵌轻量登录表单（高校中立，按需套用预设模板）。
class OnboardingAcademicStep extends StatelessWidget {
  const OnboardingAcademicStep({
    super.key,
    required this.protocolMode,
    required this.system,
    required this.requireSecure,
    required this.obscurePassword,
    required this.obscureWorkerKey,
    required this.showAdvancedOptions,
    required this.showSwitchAccountForm,
    required this.academicUrlCtrl,
    required this.casUrlCtrl,
    required this.usernameCtrl,
    required this.passwordCtrl,
    required this.captchaCtrl,
    required this.workerUrlCtrl,
    required this.workerApiKeyCtrl,
    required this.relayUrlCtrl,
    required this.onProtocolModeChanged,
    required this.onSystemChanged,
    required this.onRequireSecureChanged,
    required this.onToggleObscurePassword,
    required this.onToggleObscureWorkerKey,
    required this.onToggleAdvancedOptions,
    required this.onToggleSwitchAccountForm,
    required this.onFieldChanged,
    required this.onOpenPresetPicker,
    required this.onSubmitDirectLogin,
    required this.onRefreshCaptcha,
    required this.onBrowserLogin,
    required this.onSubmitWorkerLogin,
    required this.onProbeWorker,
    required this.onProbeRelay,
    required this.onSaveRelay,
  });

  final LoginProtocolMode protocolMode;
  final AcademicSystem system;
  final bool requireSecure;
  final bool obscurePassword;
  final bool obscureWorkerKey;
  final bool showAdvancedOptions;
  final bool showSwitchAccountForm;

  final TextEditingController academicUrlCtrl;
  final TextEditingController casUrlCtrl;
  final TextEditingController usernameCtrl;
  final TextEditingController passwordCtrl;
  final TextEditingController captchaCtrl;
  final TextEditingController workerUrlCtrl;
  final TextEditingController workerApiKeyCtrl;
  final TextEditingController relayUrlCtrl;

  final ValueChanged<LoginProtocolMode> onProtocolModeChanged;
  final ValueChanged<AcademicSystem> onSystemChanged;
  final ValueChanged<bool> onRequireSecureChanged;
  final VoidCallback onToggleObscurePassword;
  final VoidCallback onToggleObscureWorkerKey;
  final VoidCallback onToggleAdvancedOptions;
  final VoidCallback onToggleSwitchAccountForm;
  final VoidCallback onFieldChanged;
  final VoidCallback onOpenPresetPicker;
  final VoidCallback onSubmitDirectLogin;
  final VoidCallback onRefreshCaptcha;
  final VoidCallback onBrowserLogin;
  final VoidCallback onSubmitWorkerLogin;
  final VoidCallback onProbeWorker;
  final VoidCallback onProbeRelay;
  final VoidCallback onSaveRelay;

  bool get _hasPlainTextHttpUrl {
    final a = academicUrlCtrl.text.trim().toLowerCase();
    final c = protocolMode == LoginProtocolMode.cas
        ? casUrlCtrl.text.trim().toLowerCase()
        : '';
    return a.startsWith('http://') || c.startsWith('http://');
  }

  bool get _canSubmitDirectLogin =>
      academicUrlCtrl.text.trim().isNotEmpty &&
      usernameCtrl.text.trim().isNotEmpty &&
      passwordCtrl.text.isNotEmpty;

  bool _canSubmitWorkerLogin(AppController controller) =>
      workerUrlCtrl.text.trim().isNotEmpty &&
      (workerApiKeyCtrl.text.trim().isNotEmpty ||
          controller.hasSavedKeyHintForUrl(workerUrlCtrl.text));

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;
    final glass = context.liquidGlass;
    final isConnected = !controller.isDemoMode;
    final showForm = !isConnected || showSwitchAccountForm;

    final connectedIdentity = <String>[
      if (controller.schoolName.trim().isNotEmpty) controller.schoolName.trim(),
      if (controller.identity.name.trim().isNotEmpty)
        controller.identity.name.trim(),
      if (controller.accountKey.trim().isNotEmpty) controller.accountKey.trim(),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '连接高校教务',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.45,
                      color: shad.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '支持新/旧正方与强智教务，或先跳过直接使用内置离线演示数据体验全部功能。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: shad.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            if (showForm) ...<Widget>[
              const SizedBox(width: 8),
              Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(
                  isGlass ? 999 : ShadMetrics.radiusSm,
                ),
                child: InkWell(
                  key: const Key('onboarding-preset-picker'),
                  borderRadius: BorderRadius.circular(
                    isGlass ? 999 : ShadMetrics.radiusSm,
                  ),
                  onTap: onOpenPresetPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isGlass ? glass.accentTint : shad.secondary,
                      borderRadius: BorderRadius.circular(
                        isGlass ? 999 : ShadMetrics.radiusSm,
                      ),
                      border: isGlass
                          ? null
                          : Border.all(
                              color: shad.border,
                              width: ShadMetrics.borderWidth,
                            ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.school,
                          size: 13.5,
                          color: isGlass ? glass.accent : shad.foreground,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '选择预设模板',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isGlass ? glass.accent : shad.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (controller.isBusy) ...<Widget>[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 2,
              color: isGlass ? glass.accent : shad.primary,
              backgroundColor: isGlass ? glass.accentTint : shad.muted,
            ),
          ),
        ],
        if (isConnected) ...<Widget>[
          const SizedBox(height: 14),
          Container(
            key: const Key('onboarding-connected-banner'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cl.successSubtle,
              borderRadius: BorderRadius.circular(
                isGlass ? glass.radiusControl + 2 : ShadMetrics.radiusLg,
              ),
              border: Border.all(
                color: cl.success.withValues(alpha: 0.28),
                width: ShadMetrics.borderWidth,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Icon(
                  LucideIcons.circleCheck,
                  size: 18,
                  color: cl.successOnSubtle,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '已连接真实教务',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: cl.successOnSubtle,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        connectedIdentity.isEmpty
                            ? controller.activeAcademicBaseUrl
                            : connectedIdentity,
                        style: TextStyle(
                          fontSize: 12,
                          color: cl.successOnSubtle.withValues(alpha: 0.9),
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: cl.successOnSubtle,
                  ),
                  onPressed: onToggleSwitchAccountForm,
                  child: Text(showSwitchAccountForm ? '收起表单' : '切换账号'),
                ),
              ],
            ),
          ),
        ],
        if (showForm) ...<Widget>[
          const SizedBox(height: 16),
          SettingsProtocolBar<LoginProtocolMode>(
            selected: protocolMode,
            onChanged: onProtocolModeChanged,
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
          const SizedBox(height: 14),
          if (protocolMode == LoginProtocolMode.worker)
            _buildWorkerForm(context, controller)
          else
            _buildDirectOrCasForm(context, controller),
        ],
      ],
    );
  }

  Widget _buildDirectOrCasForm(
    BuildContext context,
    AppController controller,
  ) {
    final shad = context.shad;
    final cl = context.clColors;
    final captcha = controller.pendingCaptcha;
    final inlineError = controller.lastError;
    final relayHealth = controller.lastRelayHealth;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const Key('onboarding-academic-url-field'),
          controller: academicUrlCtrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '教务系统根地址',
            hintText: 'https://jwglxt.example.edu.cn/jwglxt',
            prefixIcon: Icon(LucideIcons.globe, size: 15.5),
          ),
          onChanged: (_) => onFieldChanged(),
        ),
        MotionExpandable(
          expanded: protocolMode == LoginProtocolMode.cas,
          child: protocolMode == LoginProtocolMode.cas
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    key: const Key('onboarding-cas-url-field'),
                    controller: casUrlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'CAS 统一认证地址',
                      hintText: 'https://cas.example.edu.cn',
                      prefixIcon: Icon(LucideIcons.shield, size: 15.5),
                    ),
                    onChanged: (_) => onFieldChanged(),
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
              key: const Key('onboarding-username-field'),
              controller: usernameCtrl,
              decoration: const InputDecoration(
                labelText: '学号 / 工号',
                prefixIcon: Icon(LucideIcons.user, size: 15.5),
              ),
              onChanged: (_) => onFieldChanged(),
            );
            final passwordField = TextField(
              key: const Key('onboarding-password-field'),
              controller: passwordCtrl,
              obscureText: obscurePassword,
              decoration: InputDecoration(
                labelText: '登录密码',
                prefixIcon: const Icon(LucideIcons.lock, size: 15.5),
                suffixIcon: IconButton(
                  onPressed: onToggleObscurePassword,
                  icon: Icon(
                    obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 16,
                  ),
                ),
              ),
              onChanged: (_) => onFieldChanged(),
              onSubmitted: (_) {
                if (_canSubmitDirectLogin && !controller.isBusy) {
                  onSubmitDirectLogin();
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
        if (kIsWeb) ...<Widget>[
          const SizedBox(height: 10),
          InfoBanner(
            tone: InfoBannerTone.info,
            icon: LucideIcons.globe,
            message:
                'Web 浏览器直连高校教务需经无状态中继跨越 CORS（当前：${controller.relayBaseUrl}），可在下方「高级选项」中修改与测通，或改用「Worker API Key 托管」。',
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            key: const Key('onboarding-advanced-toggle'),
            borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
            onTap: onToggleAdvancedOptions,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    showAdvancedOptions
                        ? LucideIcons.chevronDown
                        : LucideIcons.chevronRight,
                    size: 14,
                    color: shad.mutedForeground,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    kIsWeb ? '高级选项（教务类型 · HTTPS · Web 中继）' : '高级选项（教务类型 · 仅 HTTPS）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: shad.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        MotionExpandable(
          expanded: showAdvancedOptions,
          child: showAdvancedOptions
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stack = constraints.maxWidth <
                              CourseLensMetrics.narrowBreakpoint;
                          final systemDropdown =
                              StyledDropdownField<AcademicSystem>(
                            value: system,
                            labelText: '教务系统类型',
                            items: <DropdownMenuItem<AcademicSystem>>[
                              for (final item in academicSystemDropdownOrder)
                                DropdownMenuItem(
                                  value: item,
                                  child: Text(
                                    academicSystemLabel(item),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) =>
                                onSystemChanged(v ?? AcademicSystem.AUTO),
                          );
                          final httpsChip = FilterChip(
                            label: const Text('仅允许 HTTPS 安全传输'),
                            selected: requireSecure,
                            onSelected: onRequireSecureChanged,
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
                              const SizedBox(width: 10),
                              httpsChip,
                            ],
                          );
                        },
                      ),
                      if (kIsWeb) ...<Widget>[
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('onboarding-relay-url-field'),
                          controller: relayUrlCtrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Web 无状态中继地址',
                            hintText: 'http://127.0.0.1:8787',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            FilledButton.tonal(
                              onPressed: onSaveRelay,
                              child: const Text('保存中继地址'),
                            ),
                            OutlinedButton.icon(
                              onPressed: controller.isProbingRelay
                                  ? null
                                  : onProbeRelay,
                              icon: controller.isProbingRelay
                                  ? const SizedBox(
                                      width: 13,
                                      height: 13,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                      ),
                                    )
                                  : const Icon(LucideIcons.cloud, size: 14.5),
                              label: const Text('测试中继连通性'),
                            ),
                          ],
                        ),
                        if (relayHealth != null) ...<Widget>[
                          const SizedBox(height: 8),
                          InfoBanner(
                            tone: relayHealth.ok
                                ? InfoBannerTone.success
                                : InfoBannerTone.danger,
                            message: relayHealth.message,
                          ),
                        ],
                      ],
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (captcha != null) ...<Widget>[
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              InkWell(
                borderRadius: BorderRadius.circular(CourseLensMetrics.radiusXs),
                onTap: controller.isBusy ? null : onRefreshCaptcha,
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
                onPressed: controller.isBusy ? null : onRefreshCaptcha,
                icon: const Icon(LucideIcons.refreshCw, size: 16),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  key: const Key('onboarding-captcha-field'),
                  controller: captchaCtrl,
                  decoration: const InputDecoration(labelText: '请输入图片验证码'),
                ),
              ),
            ],
          ),
        ],
        if (inlineError != null && inlineError.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          InfoBanner(
            tone: InfoBannerTone.danger,
            message: inlineError,
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            FilledButton.icon(
              key: const Key('onboarding-login-submit'),
              onPressed: (controller.isBusy || !_canSubmitDirectLogin)
                  ? null
                  : onSubmitDirectLogin,
              icon: const Icon(LucideIcons.keyRound, size: 15),
              label: const Text('登录并连接'),
            ),
            if (!kIsWeb)
              OutlinedButton.icon(
                key: const Key('onboarding-browser-login'),
                onPressed: controller.isBusy ? null : onBrowserLogin,
                icon: const Icon(LucideIcons.globe, size: 15),
                label: const Text('内嵌浏览器 SSO / 扫码接管'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildWorkerForm(BuildContext context, AppController controller) {
    final workerHealth = controller.lastWorkerHealth;
    final inlineError = controller.lastError;
    final matchedSaved = controller.savedGatewayForUrl(workerUrlCtrl.text);
    final hasSavedKey = matchedSaved?.keyHint.isNotEmpty == true;
    final canConnect = _canSubmitWorkerLogin(controller);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const Key('onboarding-worker-url-field'),
          controller: workerUrlCtrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '有状态 Worker 网关地址',
            hintText: 'https://courselens-session.example.workers.dev',
            prefixIcon: Icon(LucideIcons.cloud, size: 15.5),
          ),
          onChanged: (_) => onFieldChanged(),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('onboarding-worker-key-field'),
          controller: workerApiKeyCtrl,
          obscureText: obscureWorkerKey,
          decoration: InputDecoration(
            labelText: 'Worker API Key',
            hintText: hasSavedKey
                ? '已保存密钥 ${matchedSaved!.keyHint}（留空可直接重连）'
                : '对应 Worker Secret 中的 COURSELENS_API_KEY',
            prefixIcon: const Icon(LucideIcons.keyRound, size: 15.5),
            suffixIcon: IconButton(
              onPressed: onToggleObscureWorkerKey,
              icon: Icon(
                obscureWorkerKey ? LucideIcons.eye : LucideIcons.eyeOff,
                size: 16,
              ),
            ),
          ),
          onChanged: (_) => onFieldChanged(),
          onSubmitted: (_) {
            if (canConnect && !controller.isBusy) {
              onSubmitWorkerLogin();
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
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            FilledButton.icon(
              key: const Key('onboarding-worker-submit'),
              onPressed: (controller.isBusy || !canConnect)
                  ? null
                  : onSubmitWorkerLogin,
              icon: const Icon(LucideIcons.keyRound, size: 15),
              label: const Text('通过 API Key 连接'),
            ),
            OutlinedButton.icon(
              onPressed: (controller.isBusy ||
                      controller.isProbingWorker ||
                      workerUrlCtrl.text.trim().isEmpty)
                  ? null
                  : onProbeWorker,
              icon: controller.isProbingWorker
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.cloud, size: 15),
              label: const Text('测试 Worker 网关'),
            ),
          ],
        ),
      ],
    );
  }
}

/// 初始引导第 3 步：可选 BYOK AI 教务助手引导配置与就绪状态摘要。
class OnboardingAiStep extends StatelessWidget {
  const OnboardingAiStep({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final ai = context.watch<AiController>();
    final shad = context.shad;
    final cl = context.clColors;
    final glass = context.liquidGlass;
    final activeProfile = ai.activeProfile;
    final configured = ai.isConfigured && activeProfile != null;

    const highlights = <(IconData, String)>[
      (LucideIcons.calendarClock, '整理今日/明日排课、自习空档与考期倒计时'),
      (LucideIcons.layers, '对照培养方案学分缺口与当前课表，筛出无冲突班次'),
      (LucideIcons.trendingUp, '按真实学分推演目标 GPA，写操作均须二次确认'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '可选：配置 AI 教务助手',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.45,
            color: shad.foreground,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '自带密钥（BYOK）直连 OpenAI 兼容端点；跳过也不影响其他教务功能。',
          style: TextStyle(
            fontSize: 12.8,
            height: 1.48,
            color: shad.mutedForeground,
          ),
        ),
        const SizedBox(height: 16),
        if (configured)
          Container(
            key: const Key('onboarding-ai-configured-card'),
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: cl.successSubtle,
              shape: CourseLensTheme.adaptiveRoundedShape(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Row(
              children: <Widget>[
                SettingsIconBadge(
                  icon: LucideIcons.aperture,
                  size: 34,
                  iconSize: 16,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'AI 助手已就绪 · ${activeProfile.displayTitle}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: cl.successOnSubtle,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${activeProfile.model} · ${activeProfile.baseUrl}'
                        '${activeProfile.keyHint.isNotEmpty ? " · ${activeProfile.keyHint}" : ""}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cl.successOnSubtle.withValues(alpha: 0.88),
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () => showAiQuickSetupSheet(
                    context,
                    editingProfile: activeProfile,
                  ),
                  child: const Text('编辑'),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(15),
            decoration: ShapeDecoration(
              color: glass.fillTertiary
                  .withValues(alpha: glass.isDark ? 0.50 : 0.40),
              shape: CourseLensTheme.adaptiveRoundedShape(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '选择模型服务商快速接入',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: shad.foreground,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: <Widget>[
                    for (final preset in AiProviderPresets.all)
                      LiquidGlassChoicePill(
                        key: Key('onboarding-ai-preset-${preset.id}'),
                        compact: true,
                        icon: LucideIcons.cpu,
                        label: preset.name,
                        selected: false,
                        onTap: () => showAiQuickSetupSheet(
                          context,
                          initialPresetId: preset.id,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const Key('onboarding-ai-setup-button'),
                    onPressed: () => showAiQuickSetupSheet(context),
                    icon: const Icon(LucideIcons.aperture, size: 15),
                    label: const Text('立即配置 AI 模型'),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        PaperGroup(
          subtle: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (var i = 0; i < highlights.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(
                        highlights[i].$1,
                        size: 14.5,
                        color: shad.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        highlights[i].$2,
                        style: TextStyle(
                          fontSize: 12.2,
                          height: 1.4,
                          color: shad.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: ShadSeparator(),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    LucideIcons.shield,
                    size: 14,
                    color: shad.mutedForeground,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '隐私最小化默认开启：不发送姓名学号，API Key 与教务会话隔离存储。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: shad.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            StatusPill(
              icon: app.isDemoMode
                  ? LucideIcons.flaskConical
                  : LucideIcons.circleCheck,
              label: app.isDemoMode
                  ? '数据源：离线演示模式'
                  : '数据源：${app.schoolName.trim().isEmpty ? '已连接教务' : app.schoolName}',
              color: app.isDemoMode
                  ? CourseLensTheme.warningAmber
                  : CourseLensTheme.successGreen,
            ),
            StatusPill(
              icon: LucideIcons.aperture,
              label: configured
                  ? 'AI 助手：${activeProfile.model}'
                  : 'AI 助手：稍后配置',
              color: configured ? CourseLensTheme.successGreen : cl.neutral,
            ),
          ],
        ),
      ],
    );
  }
}
