import 'package:material_ui/material_ui.dart';

import 'web_session_bridge.dart';

Future<BrowserLoginCapture?> openBrowserSessionLoginImpl(
  BuildContext context, {
  required String initialUrl,
  required String academicBaseUrl,
  required List<String> allowedHosts,
  required bool requireSecure,
}) {
  return showDialog<BrowserLoginCapture>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Web 端不支持跨域提取浏览器 Cookie'),
      content: const Text(
        '受现代浏览器同源策略（Same-Origin Policy）与 HttpOnly Cookie 隔离限制，'
        '纯前端网页无法读取学校认证站点的登录 Cookie。\n\n'
        '• 如需在 Web 端连接真实教务，请配置无状态 Relay 后使用「统一认证 / 原生学号密码直连」；\n'
        '• 如学校必须扫码、短信或滑块验证，请使用 macOS / Windows / iOS / Android 原生客户端完成内嵌浏览器导入。',
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}
