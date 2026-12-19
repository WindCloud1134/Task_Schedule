/// Reads and writes `.tasks` documents on disk.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../model/task_document.dart';
import 'task_file_protection.dart';

/// File type filter for `.tasks` documents.
const XTypeGroup kTasksTypeGroup = XTypeGroup(
  label: 'Task Schedule',
  extensions: <String>['tasks'],
);

/// Extension used for document files.
const String kTasksExtension = '.tasks';

/// Raised when a `.tasks` file cannot be read or parsed.
class TaskFileException implements Exception {
  TaskFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Serializes a document to disk.
class TaskFileService {
  const TaskFileService();

  /// Encodes [document] as portable binary data before writing it to disk.
  Future<void> save(String path, TaskDocument document) async {
    final encoded = encodeTaskFile(utf8.encode(document.toJsonString()));
    final destination = await FileSystemEntity.isLink(path)
        ? await File(path).resolveSymbolicLinks()
        : path;
    final file = File(destination).absolute;
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.task-schedule-save-');
    final temporary = File('${staging.path}${Platform.pathSeparator}document');
    try {
      await temporary.writeAsBytes(encoded, flush: true);
      await temporary.rename(file.path);
    } finally {
      try {
        if (await temporary.exists()) await temporary.delete();
        await staging.delete();
      } on FileSystemException {
        // A cleanup failure does not change the outcome of the file write.
      }
    }
  }

  /// Reads and parses the document stored at [path].
  ///
  /// A damaged file surfaces as a [TaskFileException] carrying the reason, so
  /// the UI can report it instead of failing silently.
  Future<TaskDocument> load(String path) async {
    final bytes = await _read(path);
    try {
      if (_looksLikeLegacyJson(bytes)) {
        throw const FormatException(
          'File integrity check unavailable for plaintext. To migrate an old '
          'file, use File > Import > Legacy Task File.',
        );
      }
      return TaskDocument.parse(utf8.decode(decodeTaskFile(bytes)));
    } on FormatException catch (error) {
      throw TaskFileException(
        '"$path" is not a valid Task Schedule file: ${error.message}',
      );
    }
  }

  /// Loads an old unprotected JSON document for explicit migration.
  Future<TaskDocument> loadLegacy(String path) async {
    final bytes = await _read(path);
    try {
      return TaskDocument.parse(utf8.decode(bytes));
    } on FormatException catch (error) {
      throw TaskFileException(
        '"$path" is not a valid legacy task file: ${error.message}',
      );
    }
  }

  Future<Uint8List> _read(String path) async {
    try {
      return await File(path).readAsBytes();
    } on FileSystemException catch (error) {
      throw TaskFileException('Cannot read "$path": ${error.message}');
    }
  }

  bool _looksLikeLegacyJson(Uint8List bytes) {
    var offset =
        bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? 3
        : 0;
    while (offset < bytes.length &&
        (bytes[offset] == 0x20 ||
            (bytes[offset] >= 9 && bytes[offset] <= 13))) {
      offset++;
    }
    return offset < bytes.length && bytes[offset] == 0x7B;
  }

  /// Shows the system open dialog. Returns null when the user cancels.
  Future<String?> pickOpenPath() async {
    final file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[kTasksTypeGroup],
    );
    return file?.path;
  }

  /// Shows the system save dialog. Returns null when the user cancels.
  Future<String?> pickSavePath({String suggestedName = 'Untitled'}) async {
    final location = await getSaveLocation(
      acceptedTypeGroups: const <XTypeGroup>[kTasksTypeGroup],
      suggestedName: '$suggestedName$kTasksExtension',
    );
    if (location == null) {
      return null;
    }
    final path = location.path;
    if (path.toLowerCase().endsWith(kTasksExtension)) {
      return path;
    }
    return '$path$kTasksExtension';
  }
}
