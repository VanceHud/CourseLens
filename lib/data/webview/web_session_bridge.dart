import 'package:material_ui/material_ui.dart';

import '../../core/port/http.dart';
import 'web_session_bridge_stub.dart'
    if (dart.library.io) 'web_session_bridge_io.dart'
    if (dart.library.js_interop) 'web_session_bridge_web.dart';

/// 内嵌浏览器完成 SSO / 人机验证后的会话提取结果。
class BrowserLoginCapture {
  const BrowserLoginCapture({
    required this.finalUrl,
    required this.cookies,
  });

  final String finalUrl;
  final List<StoredCookie> cookies;
}

/// 打开内嵌学校登录浏览器（Android / iOS / macOS / Windows），
/// 在用户完成统一认证、滑块或扫码后提取同域 Cookie 并移交 `AcademicClient.adoptBrowserSession`。
///
/// Web 端因浏览器同源策略无法跨域读取学校站点 `HttpOnly` Cookie，会展示透明说明引导。
Future<BrowserLoginCapture?> openBrowserSessionLogin(
  BuildContext context, {
  required String initialUrl,
  required String academicBaseUrl,
  required List<String> allowedHosts,
  required bool requireSecure,
}) =>
    openBrowserSessionLoginImpl(
      context,
      initialUrl: initialUrl,
      academicBaseUrl: academicBaseUrl,
      allowedHosts: allowedHosts,
      requireSecure: requireSecure,
    );
