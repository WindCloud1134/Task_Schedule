import 'dart:io';

import 'package:win32/win32.dart';

import '../model/task_details.dart';

/// Opens a selected link using its registered Windows application.
Future<bool> openTaskLink(String link, {required bool website}) async {
  if (!Platform.isWindows || link.contains('\u0000')) {
    return false;
  }
  final String target;
  if (website) {
    final url = TaskDetails.parseWebsite(link);
    if (url == null) {
      return false;
    }
    target = url.toString();
  } else {
    final file = File(link);
    if (!file.isAbsolute || !await file.exists()) {
      return false;
    }
    target = file.path;
  }

  final pointer = target.toPcwstr();
  try {
    return ShellExecute(
          null,
          null,
          pointer,
          null,
          null,
          SW_SHOWNORMAL,
        ).address >
        32;
  } finally {
    free(pointer);
  }
}
