import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import '../services/task_file_protection.dart';
import '../services/user_preferences.dart';
import 'document_session.dart';

typedef AutoSaveSettings = ({bool enabled, int intervalMinutes});

class WorkspacePreferences {
  static const autoSaveDefaults = (enabled: false, intervalMinutes: 5);
  static const maxAutoSaveMinutes = 1440;
  WorkspacePreferences([this.file]);

  final File? file;
  final recent = <String>[];
  final tabs = <Map<String, dynamic>>[];
  int? activeIndex;
  final recoveryDrafts = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> currentDrafts = const [];
  bool hideEmptyCounts = true;
  AutoSaveSettings autoSave = autoSaveDefaults;
  Future<void> _pending = Future<void>.value();

  static Future<WorkspacePreferences> open() async {
    final file = preferenceFileForCurrentUser('workspace.json');
    return file == null ? WorkspacePreferences() : load(file);
  }

  static Future<WorkspacePreferences> load(File file) async {
    final preferences = WorkspacePreferences(file);
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        // Older builds persisted their show-by-default value on every write.
        preferences.hideEmptyCounts = data['showEmptySubtaskCounts'] != true;
        if (data['autoSave'] case final Map settings) {
          final interval = settings['intervalMinutes'];
          preferences.autoSave = (
            enabled: settings['enabled'] == true,
            intervalMinutes:
                interval is int &&
                    interval >= 1 &&
                    interval <= maxAutoSaveMinutes
                ? interval
                : autoSaveDefaults.intervalMinutes,
          );
        }
        if (data['drafts'] case final List drafts) {
          preferences.recoveryDrafts.addAll(
            drafts.whereType<Map<String, dynamic>>(),
          );
        }
        if (data['recent'] case final List recent) {
          preferences.recent.addAll(recent.whereType<String>().take(12));
        }
        if (data['tabs'] case final List tabs) {
          preferences.tabs.addAll(tabs.whereType<Map<String, dynamic>>());
        }
        if (data['activeIndex'] case final int index) {
          preferences.activeIndex = index;
        }
      }
    } on IOException {
      // An absent or inaccessible file leaves the defaults in place.
    } on FormatException {
      // Ignore malformed preferences.
    }
    return preferences;
  }

  void recordPath(String? path) {
    if (path == null || recent.firstOrNull == path) return;
    recent.removeWhere((item) => item.toLowerCase() == path.toLowerCase());
    recent.insert(0, path);
    if (recent.length > 12) recent.removeRange(12, recent.length);
    persist();
  }

  Future<void> saveSession(
    List<DocumentSession> sessions,
    DocumentSession? active,
  ) {
    tabs.clear();
    activeIndex = null;
    for (final session in sessions) {
      final path = session.filePath;
      if (path == null) continue;
      if (identical(session, active)) activeIndex = tabs.length;
      final center = session.canvasCenter;
      tabs.add({
        'path': path,
        'tree': session.document.mainTask.id,
        'zoom': session.zoom,
        if (center != null) 'x': center.dx,
        if (center != null) 'y': center.dy,
      });
    }
    return persist();
  }

  static Offset? readCenter(Map<String, dynamic> tab) {
    final x = tab['x'];
    final y = tab['y'];
    return x is num && x.isFinite && y is num && y.isFinite
        ? Offset(x.toDouble(), y.toDouble())
        : null;
  }

  Future<void> persist({bool reportError = false}) {
    final target = file;
    if (target == null) return Future.value();
    final write = _pending.then((_) {
      final drafts = [...recoveryDrafts, ...currentDrafts].map((draft) {
        final document = draft['document'];
        if (document is! Map<String, dynamic>) return draft;
        try {
          return {
            'path': draft['path'],
            'protectedDocument': base64Encode(
              protectTaskFile(utf8.encode(jsonEncode(document))),
            ),
          };
        } on FormatException catch (error) {
          throw FileSystemException(error.message, target.path);
        }
      }).toList();
      final data = jsonEncode({
        'recent': recent,
        'tabs': tabs,
        'activeIndex': activeIndex,
        'showEmptySubtaskCounts': !hideEmptyCounts,
        'autoSave': {
          'enabled': autoSave.enabled,
          'intervalMinutes': autoSave.intervalMinutes,
        },
        'drafts': drafts,
      });
      return writePreferenceFile(target, data);
    });
    _pending = write.onError<IOException>((_, _) {});
    return reportError ? write : _pending;
  }
}
