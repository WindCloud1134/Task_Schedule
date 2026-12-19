import 'dart:io';

import 'package:win32/win32.dart';

import '../model/task_details.dart';

/// Opens a website, file, or folder in Windows.
Future<bool> openTaskLink(String link, {required bool website}) async {
  if (!Platform.isWindows || link.contains('\u0000')) {
    return false;
  }
  final String target;
  var isFolder = false;
  if (website) {
    final url = TaskDetails.parseWebsite(link);
    if (url == null) {
      return false;
    }
    target = url.toString();
  } else {
    final file = File(link);
    if (!file.isAbsolute) return false;
    final type = await FileSystemEntity.type(file.path);
    isFolder = type == FileSystemEntityType.directory;
    if (!isFolder && type != FileSystemEntityType.file) return false;
    target = file.path;
  }

  final pointer = target.toPcwstr();
  final verb = isFolder ? 'explore'.toPcwstr() : null;
  try {
    return ShellExecute(
          null,
          verb,
          pointer,
          null,
          null,
          SW_SHOWNORMAL,
        ).address >
        32;
  } finally {
    if (verb != null) free(verb);
    free(pointer);
  }
}
