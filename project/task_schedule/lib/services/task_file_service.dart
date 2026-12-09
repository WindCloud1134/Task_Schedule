/// Reads and writes `.tasks` documents on disk.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';

import '../model/task_document.dart';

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

  /// Writes [document] to [path] as UTF-8 JSON.
  Future<void> save(String path, TaskDocument document) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(document.toJsonString(), encoding: utf8);
  }

  /// Reads and parses the document stored at [path].
  ///
  /// A damaged file surfaces as a [TaskFileException] carrying the reason, so
  /// the UI can report it instead of failing silently.
  Future<TaskDocument> load(String path) async {
    final String contents;
    try {
      contents = await File(path).readAsString(encoding: utf8);
    } on FileSystemException catch (error) {
      throw TaskFileException('Cannot read "$path": ${error.message}');
    }
    try {
      return TaskDocument.parse(contents);
    } on FormatException catch (error) {
      throw TaskFileException(
        '"$path" is not a valid Task Schedule file: ${error.message}',
      );
    }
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
