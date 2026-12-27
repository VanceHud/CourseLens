import 'ics_exporter_stub.dart'
    if (dart.library.io) 'ics_exporter_io.dart'
    if (dart.library.js_interop) 'ics_exporter_web.dart';

/// 五端统一的 `.ics` 日历导出器：
/// - Web：生成 Blob 并触发浏览器本地下载；
/// - macOS / Windows：调用系统原生保存对话框写入磁盘；
/// - iOS / Android：调起系统原生分享面板（可一键导入系统日历或发送文件）。
Future<String?> exportIcsFile({
  required String icsContent,
  String suggestedFileName = 'courselens_schedule.ics',
}) =>
    exportIcsFileImpl(
      icsContent: icsContent,
      suggestedFileName: suggestedFileName,
    );
