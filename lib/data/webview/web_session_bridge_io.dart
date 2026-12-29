import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/courselens_core.dart';
import 'web_session_bridge.dart';

/// 内嵌浏览器登录导航安全守卫。
///
/// 规则：
/// 1. 放行 WebView 初始化与子框架常用的 `about:blank`；
/// 2. 拒绝非 `http`/`https` 危险协议（如 `javascript:`、`file:`、`data:`）与含 `userinfo` 的钓鱼链接；
/// 3. `requireSecure` 开启时拒绝任何明文 `http` 降级；
/// 4. 放行命中 [HostPolicy.isAllowed] 的显式白名单主机，以及与白名单/教务入口共享同一可注册高校主域名
///    （如 `jwglxt.qust.edu.cn` 对应的 `qust.edu.cn` 及其子域 `*.qust.edu.cn`）的同校认证跳转，
///    同时严格拦截跨校（如 `other.edu.cn`）及外部不可信域名。
class WebSessionNavigationGuard {
  const WebSessionNavigationGuard._();

  static const Set<String> _twoLabelPublicSuffixes = <String>{
    'edu.cn',
    'ac.cn',
    'gov.cn',
    'org.cn',
    'com.cn',
    'net.cn',
    'mil.cn',
    'edu.hk',
    'org.hk',
    'com.hk',
    'gov.hk',
    'net.hk',
    'edu.mo',
    'gov.mo',
    'org.mo',
    'com.mo',
    'edu.tw',
    'org.tw',
    'com.tw',
    'gov.tw',
    'net.tw',
    'ac.uk',
    'co.uk',
    'org.uk',
    'gov.uk',
    'edu.au',
    'com.au',
    'org.au',
    'gov.au',
    'ac.jp',
    'co.jp',
    'or.jp',
    'go.jp',
    'edu.sg',
    'com.sg',
    'edu.my',
    'com.my',
  };

  static final RegExp _ipv4Literal = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
  static final RegExp _httpAuthoritySplit = RegExp(
    r'^[Hh][Tt][Tt][Pp]://([^/?#]+)(.*)$',
  );

  /// 当学校反代（如 Nginx TLS -> Tomcat:80）在同主机上把 `https://<host>(:443)/...`
  /// 302 跳转到明文 `http://<host>(:80)/...` 时，返回升级后的 `https://<host>/...`；
  /// 若无需升级或主机不一致则返回 `null`。
  static String? sameHostHttpsUpgradeUrl(
    String targetUrl,
    Iterable<String> referenceUrls,
  ) {
    final trimmed = targetUrl.trim();
    final dst = Urls.parseUrl(trimmed);
    if (dst == null || dst.userInfo != null) return null;
    if (dst.scheme.toLowerCase() != 'http' ||
        (dst.hasExplicitPort && dst.port != 80)) {
      return null;
    }

    var matchesHttpsSameHost = false;
    for (final rawRef in referenceUrls) {
      final src = Urls.parseUrl(rawRef.trim());
      if (src == null || src.userInfo != null) continue;
      final isDefaultHttps = src.scheme.toLowerCase() == 'https' &&
          (!src.hasExplicitPort || src.port == 443);
      if (isDefaultHttps && src.host == dst.host) {
        matchesHttpsSameHost = true;
        break;
      }
    }
    if (!matchesHttpsSameHost) return null;

    final match = _httpAuthoritySplit.firstMatch(trimmed);
    if (match == null) return null;
    final rawSuffix = match.group(2) ?? '';
    final normalizedSuffix = rawSuffix.isEmpty
        ? '/'
        : (rawSuffix.startsWith('/') ? rawSuffix : '/$rawSuffix');
    final formattedHost = dst.host.contains(':') ? '[${dst.host}]' : dst.host;
    return 'https://$formattedHost$normalizedSuffix';
  }

  static bool isNavigationAllowed({
    required String targetUrl,
    required List<String> allowedHosts,
    required bool requireSecure,
    String academicBaseUrl = '',
    String initialUrl = '',
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.toLowerCase() == 'about:blank') return true;

    final target = Urls.parseUrl(trimmed);
    if (target == null) return false;
    final scheme = target.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (target.userInfo != null) return false;
    if (requireSecure && scheme != 'https') return false;

    if (allowedHosts.isEmpty) {
      return true;
    }

    if (HostPolicy.isAllowed(trimmed, allowedHosts, requireSecure)) {
      return true;
    }

    final targetRoot = registrableInstitutionalDomain(target.host);
    if (targetRoot == null) return false;

    final trustedRoots = <String>{};
    for (final entry in allowedHosts) {
      final raw = entry.trim();
      if (raw.isEmpty) continue;
      final candidate = raw.contains('://') ? raw : 'https://$raw';
      final parsed = Urls.parseUrl(candidate);
      if (parsed == null) continue;
      final root = registrableInstitutionalDomain(parsed.host);
      if (root != null) trustedRoots.add(root);
    }
    for (final seed in <String>[academicBaseUrl, initialUrl]) {
      final parsed = Urls.parseUrl(seed.trim());
      if (parsed == null) continue;
      final root = registrableInstitutionalDomain(parsed.host);
      if (root != null &&
          (allowedHosts.isEmpty ||
              HostPolicy.isAllowed(seed, allowedHosts, false))) {
        trustedRoots.add(root);
      }
    }

    return trustedRoots.contains(targetRoot);
  }

  /// 提取主机名的可注册机构根域（正确识别 `.edu.cn` 等双标签公共后缀，且拒绝对 IP/localhost 做通配）。
  static String? registrableInstitutionalDomain(String rawHost) {
    var host = rawHost.trim().toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty ||
        host == 'localhost' ||
        host.contains(':') ||
        host.startsWith('[') ||
        _ipv4Literal.hasMatch(host)) {
      return null;
    }

    final labels = host.split('.');
    if (labels.length < 2 || labels.any((l) => l.isEmpty)) {
      return null;
    }

    final lastTwo = '${labels[labels.length - 2]}.${labels.last}';
    if (_twoLabelPublicSuffixes.contains(lastTwo)) {
      if (labels.length < 3) return null;
      return '${labels[labels.length - 3]}.$lastTwo';
    }
    return lastTwo;
  }
}

Future<BrowserLoginCapture?> openBrowserSessionLoginImpl(
  BuildContext context, {
  required String initialUrl,
  required String academicBaseUrl,
  required List<String> allowedHosts,
  required bool requireSecure,
}) {
  return showModalBottomSheet<BrowserLoginCapture>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _NativeBrowserLoginSheet(
      initialUrl: initialUrl,
      academicBaseUrl: academicBaseUrl,
      allowedHosts: allowedHosts,
    ),
  );
}

class _NativeBrowserLoginSheet extends StatefulWidget {
  const _NativeBrowserLoginSheet({
    required this.initialUrl,
    required this.academicBaseUrl,
    required this.allowedHosts,
  });

  final String initialUrl;
  final String academicBaseUrl;
  final List<String> allowedHosts;

  @override
  State<_NativeBrowserLoginSheet> createState() =>
      _NativeBrowserLoginSheetState();
}

class _NativeBrowserLoginSheetState extends State<_NativeBrowserLoginSheet> {
  InAppWebViewController? _controller;
  String _currentUrl = '';
  double _progress = 0;
  String? _blockedWarning;
  bool _extracting = false;

  late final List<String> _allowedHosts = widget.allowedHosts.isNotEmpty
      ? widget.allowedHosts
      : [
          for (final url in [widget.academicBaseUrl, widget.initialUrl])
            if (Uri.tryParse(url) case final uri?
                when uri.isScheme('https') && uri.userInfo.isEmpty)
              uri.origin,
        ];

  bool _allowNavigation(String target) =>
      _allowedHosts.isNotEmpty &&
      WebSessionNavigationGuard.isNavigationAllowed(
        targetUrl: target,
        allowedHosts: _allowedHosts,
        requireSecure: true,
        academicBaseUrl: widget.academicBaseUrl,
        initialUrl: widget.initialUrl,
      );

  bool _allowResource(String url, String? method) {
    if (url.toLowerCase().startsWith('data:')) return true;
    if (method == 'GET' || method == 'HEAD') return _allowNavigation(url);
    // Android does not call shouldOverrideUrlLoading for POST.
    return HostPolicy.isAllowed(url, _allowedHosts, true);
  }

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
  }

  Future<void> _finishAndImport() async {
    if (_extracting) return;
    setState(() => _extracting = true);
    try {
      final manager = CookieManager.instance();
      final seedUrls = <String>[
        widget.academicBaseUrl,
        widget.initialUrl,
        if (_currentUrl.isNotEmpty &&
            _currentUrl.trim().toLowerCase() != 'about:blank')
          _currentUrl,
      ];
      final candidateUrls = <String>{};
      for (final rawUrl in seedUrls) {
        if (!_allowNavigation(rawUrl)) continue;
        final parsed = Urls.parseUrl(rawUrl);
        if (parsed == null) continue;
        candidateUrls.add(Urls.resolve(rawUrl, '/'));
        candidateUrls.add(rawUrl);
      }
      final collected = <String, StoredCookie>{};
      for (final rawUrl in candidateUrls) {
        final parsed = Urls.parseUrl(rawUrl);
        if (parsed == null) continue;
        final webCookies = await manager.getCookies(
          url: WebUri(rawUrl),
          webViewController: _controller,
        );
        for (final c in webCookies) {
          final rawDomain = (c.domain ?? parsed.host).trim();
          final cleanDomain = rawDomain.startsWith('.')
              ? rawDomain.substring(1).toLowerCase()
              : rawDomain.toLowerCase();
          final hostOnly = !rawDomain.startsWith('.');
          final stored = StoredCookie(
            name: c.name,
            value: c.value?.toString() ?? '',
            domain: cleanDomain.isEmpty ? parsed.host : cleanDomain,
            path: (c.path == null || c.path!.isEmpty) ? '/' : c.path!,
            secure: c.isSecure ?? (parsed.scheme == 'https'),
            httpOnly: c.isHttpOnly ?? false,
            expiresAtEpochSeconds:
                c.expiresDate == null ? null : (c.expiresDate! ~/ 1000),
            hostOnly: hostOnly,
          );
          collected['${stored.domain}|${stored.path}|${stored.name}'] = stored;
        }
      }
      if (!mounted) return;
      final resolvedFinalUrl = (_currentUrl.isEmpty ||
              _currentUrl.trim().toLowerCase() == 'about:blank')
          ? widget.academicBaseUrl
          : _currentUrl;
      Navigator.of(context).pop(
        BrowserLoginCapture(
          finalUrl: resolvedFinalUrl,
          cookies: collected.values.toList(growable: false),
        ),
      );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _blockedWarning = '读取浏览器会话失败：$error');
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_allowNavigation(widget.initialUrl)) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('内嵌浏览器登录需要学校白名单内的 HTTPS 地址。'),
      );
    }
    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('学校浏览器登录', style: theme.textTheme.titleMedium),
                      Text(
                        _currentUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _extracting ? null : _finishAndImport,
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text('我已登录，导入会话'),
                ),
              ],
            ),
          ),
          if (_progress < 1.0) LinearProgressIndicator(value: _progress),
          if (_blockedWarning != null)
            MaterialBanner(
              content: Text(_blockedWarning!),
              leading: Icon(
                Icons.shield_outlined,
                color: theme.colorScheme.error,
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => setState(() => _blockedWarning = null),
                  child: const Text('忽略'),
                ),
              ],
            ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                useShouldOverrideUrlLoading: true,
                useShouldInterceptRequest: true,
                mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                allowFileAccess: false,
                allowContentAccess: false,
                javaScriptCanOpenWindowsAutomatically: false,
                sharedCookiesEnabled: true,
              ),
              onWebViewCreated: (controller) => _controller = controller,
              shouldInterceptRequest: (_, request) async {
                if (_allowResource(request.url.toString(), request.method)) {
                  return null;
                }
                return WebResourceResponse(
                  statusCode: 403,
                  reasonPhrase: 'Forbidden',
                  contentType: 'text/plain',
                  data: Uint8List(0),
                );
              },
              onLoadStart: (controller, url) async {
                if (url != null && mounted) {
                  if (!_allowNavigation(url.toString())) {
                    await controller.stopLoading();
                    if (mounted) {
                      setState(() => _blockedWarning = '已阻止非可信页面载入');
                    }
                    return;
                  }
                  setState(() => _currentUrl = url.toString());
                }
              },
              onLoadStop: (_, url) {
                if (url != null &&
                    mounted &&
                    _allowNavigation(url.toString())) {
                  setState(() => _currentUrl = url.toString());
                }
              },
              onProgressChanged: (_, progress) {
                if (mounted) setState(() => _progress = progress / 100.0);
              },
              shouldOverrideUrlLoading: (_, action) async {
                final target = action.request.url?.toString() ?? '';
                final upgraded =
                    WebSessionNavigationGuard.sameHostHttpsUpgradeUrl(
                  target,
                  <String>[
                    _currentUrl,
                    widget.academicBaseUrl,
                    widget.initialUrl,
                  ],
                );
                if (upgraded != null && _allowNavigation(upgraded)) {
                  if (action.isForMainFrame != false) {
                    unawaited(
                      _controller?.loadUrl(
                        urlRequest: URLRequest(url: WebUri(upgraded)),
                      ),
                    );
                  }
                  return NavigationActionPolicy.CANCEL;
                }
                if (!_allowNavigation(target)) {
                  if (mounted) {
                    setState(() => _blockedWarning = '已拦截跳出学校白名单的链接');
                  }
                  return NavigationActionPolicy.CANCEL;
                }
                return NavigationActionPolicy.ALLOW;
              },
            ),
          ),
        ],
      ),
    );
  }
}
