import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';

Future<String?> exportIcsFileImpl({
  required String icsContent,
  required String suggestedFileName,
}) async {
  final bytes = Uint8List.fromList(utf8.encode(icsContent));

  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final saveLocation = await getSaveLocation(
      suggestedName: suggestedFileName,
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'iCalendar 日历文件 (.ics)',
          extensions: <String>['ics'],
          mimeTypes: <String>['text/calendar'],
        ),
      ],
    );
    if (saveLocation == null) return null;
    final file = File(saveLocation.path);
    await file.writeAsBytes(bytes, flush: true);
    return saveLocation.path;
  }

  final xfile = XFile.fromData(
    bytes,
    mimeType: 'text/calendar',
    name: suggestedFileName,
  );
  final result = await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[xfile],
      fileNameOverrides: <String>[suggestedFileName],
      subject: 'CourseLens 学期课表',
    ),
  );
  return result.status == ShareResultStatus.dismissed
      ? null
      : suggestedFileName;
}
