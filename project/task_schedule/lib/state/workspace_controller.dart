/// Application-wide state: the open tabs and the active tab.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../model/task_document.dart';
import '../model/task_details.dart';
import '../model/task_node.dart';
import '../services/task_file_service.dart';
import '../services/task_file_protection.dart';
import 'document_session.dart';
import 'workspace_preferences.dart';

/// Outcome of a request that may be cancelled by the user.
enum SaveOutcome { saved, cancelled, failed }

/// Owns every open [DocumentSession] and the file operations that create them.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    this.fileService = const TaskFileService(),
    WorkspacePreferences? preferences,
  }) : preferences = preferences ?? WorkspacePreferences() {
    _startAutoSaveTimer();
  }

  final WorkspacePreferences preferences;
  // Shared by tabs, independent of the system text clipboard and undo history.
  TaskNode? _copiedTask;
  bool get hasCopiedTask => _copiedTask != null;

  void copyTask(String id, {required bool includeSubtasks}) {
    final task = active?.document.locate(id)?.node;
    if (task == null) return;
    _copiedTask = includeSubtasks
        ? task.deepCopy()
        : task.copyWith(collapsed: true, children: []);
    notifyListeners();
  }

  TaskNode? pasteTask(String parentId) {
    final snapshot = _copiedTask;
    if (snapshot == null) return null;
    return editActive(
      'Paste Task',
      (document) => document.pasteTask(parentId, snapshot),
    );
  }

  Timer? _draftTimer;
  Timer? _autoSaveTimer;
  Future<void>? _autoSaveRun;
  int _autoSavePauses = 0;
  bool _disposed = false;
  final _autoSaveErrors = <OpenTaskFile, String>{};

  String? get autoSaveError =>
      preferences.autoSave.enabled ? _autoSaveErrors.values.firstOrNull : null;

  Future<void> configureAutoSave(AutoSaveSettings settings) async {
    final previous = preferences.autoSave;
    if (settings == previous) return;
    await whileAutoSavePaused(() async {
      preferences.autoSave = settings;
      try {
        await preferences.persist(reportError: true);
      } on IOException {
        preferences.autoSave = previous;
        rethrow;
      }
      if (!settings.enabled) _autoSaveErrors.clear();
      if (!_disposed) {
        _startAutoSaveTimer();
        notifyListeners();
      }
    });
  }

  void _startAutoSaveTimer() {
    _autoSaveTimer?.cancel();
    final settings = preferences.autoSave;
    if (settings.enabled) {
      _autoSaveTimer = Timer.periodic(
        Duration(minutes: settings.intervalMinutes),
        (_) {
          if (_autoSavePauses > 0 || _autoSaveRun != null) return;
          _autoSaveRun = _saveDirtyFiles().whenComplete(
            () => _autoSaveRun = null,
          );
        },
      );
    }
  }

  Future<void> _saveDirtyFiles() async {
    final files = {for (final session in _sessions) session.file};
    for (final file in files) {
      if (_disposed || _autoSavePauses > 0) return;
      if (file.path == null ||
          !file.dirty ||
          _pendingSaves.containsKey(file) ||
          !_sessions.any((session) => identical(session.file, file)) ||
          _sessions.any(
            (session) => identical(session.file, file) && session.editing,
          )) {
        continue;
      }
      await _queueSave(file, automatic: true);
    }
  }

  // Finish any write already in progress before offering to discard changes.
  Future<T> whileAutoSavePaused<T>(Future<T> Function() operation) async {
    _autoSavePauses++;
    try {
      final running = _autoSaveRun;
      if (running != null) await running;
      return await operation();
    } finally {
      _autoSavePauses--;
    }
  }

  @override
  void notifyListeners() {
    if (preferences.file != null) {
      _draftTimer?.cancel();
      _draftTimer = Timer(const Duration(milliseconds: 600), _writeDrafts);
    }
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSaveTimer?.cancel();
    _draftTimer?.cancel();
    for (final session in _sessions) {
      session.dispose();
    }
    super.dispose();
  }

  Future<void> _writeDrafts() async {
    final files = {for (final session in _sessions) session.file};
    final next = [
      for (final file in files)
        if (file.dirty) {'path': file.path, 'document': file.root.toJson()},
    ];
    if (next.isEmpty && preferences.currentDrafts.isEmpty) return;
    preferences.currentDrafts = next;
    await preferences.persist();
  }

  Future<void> saveWorkspaceOnExit() async {
    _draftTimer?.cancel();
    preferences.currentDrafts = const [];
    await preferences.saveSession(sessions, active);
  }

  Future<void> recoverDrafts() async {
    Map<String, dynamic>? recovered;
    for (final draft in preferences.recoveryDrafts) {
      try {
        final protected = draft['protectedDocument'];
        final TaskDocument document;
        if (protected is String) {
          document = TaskDocument.parse(
            utf8.decode(unprotectTaskFile(base64Decode(protected))),
          );
        } else if (draft['document'] case final Map<String, dynamic> legacy) {
          document = TaskDocument.fromJson(legacy);
        } else {
          continue;
        }
        // Older versions could leave drafts for several files. Recover one
        // per request and keep the rest available for later.
        importDocument(document);
        recovered = draft;
        break;
      } on FormatException catch (error) {
        lastError = 'A recovery draft could not be opened: ${error.message}';
      }
    }
    if (recovered == null) return;
    _draftTimer?.cancel();
    preferences.recoveryDrafts.remove(recovered);
    await _writeDrafts();
  }

  /// File access used for open/save; replaceable in tests.
  final TaskFileService fileService;

  /// Exposes the change notification so the editing helpers below (written as
  /// extensions for readability) can refresh listeners.
  void refresh() => notifyListeners();

  final List<DocumentSession> _sessions = <DocumentSession>[];
  final _pendingSaves = <OpenTaskFile, Future<SaveOutcome>>{};

  /// Tabs in display order.
  List<DocumentSession> get sessions =>
      List<DocumentSession>.unmodifiable(_sessions);

  int _activeIndex = -1;

  /// The tab the user is looking at, or null when no tab is open.
  DocumentSession? get active {
    if (_activeIndex < 0 || _activeIndex >= _sessions.length) {
      return null;
    }
    return _sessions[_activeIndex];
  }

  /// Index of the active tab, or -1.
  int get activeIndex => _activeIndex;

  /// The most recent error message for the UI to show, if any.
  String? lastError;

  /// The caller confirms unsaved changes before replacing the window.
  DocumentSession newDocument({String title = 'Main Task'}) =>
      _replaceFile(OpenTaskFile(TaskDocument.empty(title: title), null));

  DocumentSession importDocument(TaskDocument document) =>
      _replaceFile(OpenTaskFile(document, null, dirty: true));

  DocumentSession _replaceFile(OpenTaskFile file, {bool restoreViews = false}) {
    for (final session in _sessions) {
      session.dispose();
    }
    _sessions.clear();
    _activeIndex = -1;
    _autoSaveErrors.clear();
    if (restoreViews) _restoreViews(file);
    if (_sessions.isEmpty) return _openTask(file, file.root);
    preferences.recordPath(file.path);
    notifyListeners();
    return active!;
  }

  /// Interactive opens reload the root, including when reopening the same path.
  Future<DocumentSession?> openPath(
    String path, {
    Future<bool> Function()? confirmReplace,
    bool restoreViews = false,
  }) => whileAutoSavePaused(() async {
    if (confirmReplace == null && !restoreViews) {
      final existing = _fileAtPath(_normalize(path));
      if (existing != null) return _openTask(existing, existing.root);
    }
    while (!_disposed) {
      if (confirmReplace == null) {
        if (hasUnsavedChanges || active?.editing == true) return null;
      } else if (!await confirmReplace()) {
        return null;
      }
      final previous = active?.file;
      final revision = previous?.revision;
      // Read after saving so reopening the current path sees the latest edits.
      final document = await _loadDocument(path);
      if (_disposed || document == null || !identical(active?.file, previous)) {
        return null;
      }
      if (active?.editing == true || previous?.revision != revision) continue;
      return _replaceFile(
        OpenTaskFile(document, path),
        restoreViews: restoreViews,
      );
    }
    return null;
  });

  Future<TaskDocument?> _loadDocument(String path) async {
    try {
      return await fileService.load(path);
    } on Object catch (error) {
      lastError = 'Could not open "$path": $error';
      notifyListeners();
      return null;
    }
  }

  /// Opens a dependency of the active main task in its own tab.
  DocumentSession? openDependency(String id) {
    final session = active;
    final dependency = session?.document.dependencyById(id);
    if (session == null || dependency == null) {
      return null;
    }
    return _openTask(session.file, dependency);
  }

  DocumentSession showTaskTree(OpenTaskFile file, TaskDocument document) {
    if (!identical(active?.file, file) ||
        !file.root.containsMainTask(document)) {
      throw StateError('Task does not belong to the current file.');
    }
    return _openTask(file, document);
  }

  DocumentSession _openTask(OpenTaskFile file, TaskDocument document) {
    preferences.recordPath(file.path);
    final index = _sessions.indexWhere(
      (session) =>
          identical(session.file, file) &&
          identical(session.document, document),
    );
    if (index != -1) {
      activate(index);
      return _sessions[index];
    }
    final session = DocumentSession.forTask(file: file, document: document);
    _addSession(session);
    return session;
  }

  /// Replaces the workspace with the chosen file after confirming dirty tabs.
  Future<DocumentSession?> openViaDialog({
    required Future<bool> Function() confirmReplace,
  }) async {
    final String? path;
    try {
      path = await fileService.pickOpenPath();
    } on Object catch (error) {
      lastError = 'Could not open the file picker: $error';
      notifyListeners();
      return null;
    }
    if (path == null) {
      return null;
    }

    return openPath(path, confirmReplace: confirmReplace);
  }

  Future<void> restoreLastSession({
    Future<bool> Function()? confirmReplace,
  }) async {
    final saved = preferences.tabs;
    if (saved.isEmpty) return;
    // Older sessions can contain multiple files. Only restore the active one.
    final index = preferences.activeIndex ?? 0;
    final path = saved[index >= 0 && index < saved.length ? index : 0]['path'];
    if (path is! String) return;
    await openPath(path, confirmReplace: confirmReplace, restoreViews: true);
  }

  void _restoreViews(OpenTaskFile file) {
    final path = _normalize(file.path!);
    final seen = <String>{};
    for (final (index, tab) in preferences.tabs.indexed) {
      final treeId = tab['tree'];
      final tabPath = tab['path'];
      if (treeId is! String ||
          tabPath is! String ||
          _normalize(tabPath) != path ||
          !seen.add(treeId)) {
        continue;
      }
      final tree = file.root.findTaskTree(treeId);
      if (tree == null) continue;
      final session = DocumentSession.forTask(file: file, document: tree);
      session.canvasCenter = WorkspacePreferences.readCenter(tab);
      if (tab['zoom'] case final num zoom when zoom.isFinite) {
        session.setZoom(zoom.toDouble());
      }
      _sessions.add(session);
      if (index == preferences.activeIndex || _activeIndex < 0) {
        _activeIndex = _sessions.length - 1;
      }
    }
  }

  /// Saves the entire backing file, regardless of which tab requested it.
  Future<SaveOutcome> save(DocumentSession session) => _queueSave(session.file);

  Future<SaveOutcome> _queueSave(
    OpenTaskFile file, {
    bool automatic = false,
  }) async {
    final pending = _pendingSaves[file];
    final request = pending == null
        ? _save(file, automatic: automatic)
        : pending.then((_) => _save(file, automatic: automatic));
    _pendingSaves[file] = request;
    try {
      return await request;
    } finally {
      if (identical(_pendingSaves[file], request)) {
        _pendingSaves.remove(file);
      }
    }
  }

  /// Saves every dirty session. Returns false when one could not be saved.
  Future<bool> saveAll() async {
    for (final session in List<DocumentSession>.of(_sessions)) {
      if (!session.dirty) {
        continue;
      }
      final outcome = await save(session);
      if (outcome != SaveOutcome.saved) {
        return false;
      }
    }
    return true;
  }

  Future<SaveOutcome> _save(
    OpenTaskFile file, {
    required bool automatic,
  }) async {
    var path = file.path;
    try {
      if (!automatic) path ??= await fileService.pickSavePath();
      if (path == null) {
        return SaveOutcome.cancelled;
      }
      final existing = _fileAtPath(_normalize(path));
      if (existing != null && !identical(existing, file)) {
        throw TaskFileException('This file is already open.');
      }
      final revision = file.revision;
      await fileService.save(path, file.root.copy());
      file.markSaved(path, revision);
      _autoSaveErrors.remove(file);
      if (!_disposed) {
        if (!automatic) preferences.recordPath(path);
        notifyListeners();
      }
      return SaveOutcome.saved;
    } on Object catch (error) {
      final message = 'Could not save "${path ?? 'Untitled'}": $error';
      if (automatic) {
        _autoSaveErrors[file] = 'Auto-save failed. $message';
      } else {
        lastError = message;
      }
      if (!_disposed) notifyListeners();
      return SaveOutcome.failed;
    }
  }

  /// Closes [session] without asking. The caller is responsible for prompting.
  void close(DocumentSession session) {
    if (_removeSession(session)) {
      notifyListeners();
    }
  }

  /// Other tabs keep the shared document alive when this tab closes.
  bool isLastTabForFile(DocumentSession session) => !_sessions.any(
    (other) =>
        !identical(other, session) && identical(other.file, session.file),
  );

  bool _removeSession(DocumentSession session) {
    final index = _sessions.indexOf(session);
    if (index == -1) {
      return false;
    }
    _sessions.removeAt(index);
    if (isLastTabForFile(session)) _autoSaveErrors.remove(session.file);
    session.dispose();
    if (_sessions.isEmpty) {
      _activeIndex = -1;
    } else if (index < _activeIndex) {
      _activeIndex -= 1;
    } else if (_activeIndex >= _sessions.length) {
      _activeIndex = _sessions.length - 1;
    }
    return true;
  }

  /// Makes the tab at [index] active.
  void activate(int index) {
    if (index < 0 || index >= _sessions.length || index == _activeIndex) {
      return;
    }
    _activeIndex = index;
    notifyListeners();
  }

  /// Moves a tab from [from] to [to] (drag and drop on the tab bar).
  void reorderTabs(int from, int to) {
    if (from == to ||
        from < 0 ||
        from >= _sessions.length ||
        to < 0 ||
        to > _sessions.length) {
      return;
    }
    final active = this.active;
    final session = _sessions.removeAt(from);
    final target = to > from ? to - 1 : to;
    _sessions.insert(target, session);
    _activeIndex = _sessions.indexOf(active!);
    notifyListeners();
  }

  /// Whether any tab has unsaved changes.
  bool get hasUnsavedChanges => _sessions.any((session) => session.dirty);

  void _addSession(DocumentSession session) {
    _sessions.add(session);
    _activeIndex = _sessions.length - 1;
    notifyListeners();
  }

  OpenTaskFile? _fileAtPath(String normalized) {
    for (final session in _sessions) {
      final path = session.filePath;
      if (path != null && _normalize(path) == normalized) {
        return session.file;
      }
    }
    return null;
  }

  static String _normalize(String path) {
    final normalized = path.replaceAll('/', '\\');
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }
}

/// Convenience accessors used by the tree editor for the active document.
extension WorkspaceDocumentAccess on WorkspaceController {
  /// The active document, if any.
  TaskDocument? get activeDocument => active?.document;

  /// Runs [action] as one undoable step and refreshes listeners.
  ///
  /// Returns the action's result; a null result means the action was rejected,
  /// so the document is not marked dirty and no history entry is created.
  T? editActive<T>(
    String label,
    T? Function(TaskDocument document) action, {
    TaskDocument? renamedDependency,
    TaskDocument? detailsDependency,
  }) {
    final session = active;
    if (session == null) {
      return null;
    }
    final result = session.document.edit<T>(
      label,
      () => action(session.document),
      renamedDependency: renamedDependency,
      detailsDependency: detailsDependency,
    );
    if (result == null) {
      refresh();
      return null;
    }
    session.ensureSelectionValid();
    session.markDirty();
    refresh();
    return result;
  }

  /// Undoes the last edit in the active document.
  void undoActive() {
    final session = active;
    if (session == null || !session.document.undo()) {
      return;
    }
    session.ensureSelectionValid();
    // Undoing an addition can detach a tree that is visible in another tab.
    // The undo/redo snapshot retains the tree and its own history.
    for (final tab in sessions) {
      if (identical(tab.file, session.file) &&
          !tab.file.root.containsMainTask(tab.document)) {
        _removeSession(tab);
      }
    }
    session.markDirty();
    refresh();
  }

  /// Redoes the last undone edit in the active document.
  void redoActive() {
    final session = active;
    if (session == null || !session.document.redo()) {
      return;
    }
    session.ensureSelectionValid();
    session.markDirty();
    refresh();
  }

  /// Adds a child to [parentId] in the active document.
  TaskNode? addChildToActive(String parentId, {String title = 'New Task'}) {
    return editActive('Add Task', (document) {
      if (!document.canAddChild(parentId)) {
        return null;
      }
      return document.addChild(parentId, title: title);
    });
  }

  /// Adds a RelTask to the active main task's left-hand column.
  TaskDocument? addDependencyToActive({String title = 'New RelTask'}) =>
      editActive(
        'Add RelTask',
        (document) => document.addDependency(title: title),
      );

  /// Deletes [nodeId] and its subtree in the active document.
  bool deleteFromActive(String nodeId) {
    final removed = editActive('Delete Task', (document) {
      return document.remove(nodeId);
    });
    return removed != null;
  }

  /// Renames [nodeId] in the active document.
  bool renameInActive(String nodeId, String title) {
    final changed = editActive('Rename Task', (document) {
      return document.rename(nodeId, title) ? true : null;
    });
    return changed == true;
  }

  bool setDetailsInActive(String id, TaskDetails details) {
    final document = activeDocument;
    final dependency = document?.dependencyById(id);
    final node = dependency?.mainTask ?? document?.locate(id)?.node;
    if (node == null || node.details == details) {
      return false;
    }
    return editActive('Edit Task Details', (_) {
          node.details = details;
          return true;
        }, detailsDependency: dependency) ==
        true;
  }

  /// Renames a dependency from its preview, recording the edit in this tab.
  void renameDependencyInActive(String id, String title) {
    final dependency = activeDocument?.dependencyById(id);
    if (dependency == null) {
      return;
    }
    editActive(
      'Rename RelTask',
      (_) => dependency.rename(id, title) ? true : null,
      renamedDependency: dependency,
    );
  }

  /// Sets the progress status of [nodeId] in the active document.
  bool setStatusInActive(
    String nodeId,
    TaskStatus? status, {
    TaskStatusScope? scope,
    bool? followTime,
  }) {
    return editActive(
          'Set Task Status',
          (document) =>
              document.setStatus(
                nodeId,
                status,
                scope: scope,
                followTime: followTime,
              )
              ? true
              : null,
        ) ==
        true;
  }

  /// Sets the time window of [nodeId] in the active document.
  bool setTimeInActive(
    String nodeId, {
    DateTime? start,
    DateTime? end,
    TaskTimePrecision startPrecision = TaskTimePrecision.minute,
    TaskTimePrecision endPrecision = TaskTimePrecision.minute,
    bool clearStart = false,
    bool clearEnd = false,
  }) {
    final changed = editActive(
      'Set Task Time',
      (document) =>
          document.setTime(
            nodeId,
            start: start,
            end: end,
            startPrecision: startPrecision,
            endPrecision: endPrecision,
            clearStart: clearStart,
            clearEnd: clearEnd,
          )
          ? true
          : null,
    );
    return changed == true;
  }

  /// Sets the collapsed state of [nodeId].
  bool setCollapsedInActive(String nodeId, bool collapsed) {
    final changed = editActive(
      collapsed ? 'Collapse Task' : 'Expand Task',
      (document) => document.setCollapsed(nodeId, collapsed) ? true : null,
    );
    return changed == true;
  }

  /// Moves [nodeId] to an insertion slot in [parentId] (drag and drop).
  bool moveChildToIndexInActive(String parentId, String nodeId, int newIndex) {
    final changed = editActive(
      'Move Task',
      (document) => document.moveTask(nodeId, parentId, newIndex) ? true : null,
    );
    return changed == true;
  }
}
