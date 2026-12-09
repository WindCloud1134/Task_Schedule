import 'dart:io';

File? preferenceFileForCurrentUser(String name) {
  final appData =
      Platform.environment['APPDATA'] ?? Platform.environment['LOCALAPPDATA'];
  return appData == null || appData.isEmpty
      ? null
      : File('$appData/Task Schedule/$name');
}

Future<void> writePreferenceFile(File file, String content) async {
  await file.parent.create(recursive: true);
  final temporary = File('${file.path}.tmp');
  await temporary.writeAsString(content, flush: true);
  await temporary.rename(file.path);
}
