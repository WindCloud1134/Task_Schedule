/// Application-wide state: the open tabs and the active tab.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../model/task_document.dart';
import '../model/task_details.dart';
import '../model/task_node.dart';
import '../services/task_file_service.dart';
import 'document_session.dart';
import 'workspace_preferences.dart';

/// Outcome of a request that may be cancelled by the user.
enum SaveOutcome { saved, cancelled, failed }

/// Owns every open [DocumentSession] and the file operations that create them.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    this.fileService = const TaskFileService(),
    WorkspacePreferences? preferences,
  }) : preferences = preferences ?? WorkspacePreferences();

  final WorkspacePreferences preferences;
  Timer? _draftTimer;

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
    final recovered = <Map<String, dynamic>>[];
    for (final draft in preferences.recoveryDrafts) {
      final raw = draft['document'];
      if (raw is! Map<String, dynamic>) continue;
      try {
        final document = TaskDocument.fromJson(raw);
        _openTask(OpenTaskFile(document, null, dirty: true), document);
        recovered.add(draft);
      } on FormatException {
        lastError = 'A recovery draft could not be opened.';
      }
    }
    _draftTimer?.cancel();
    preferences.recoveryDrafts.removeWhere(recovered.contains);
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

  /// Creates an empty tab.
  DocumentSession newDocument() {
    final session = DocumentSession.untitled();
    _addSession(session);
    return session;
  }

  /// Imports a new unsaved document without replacing any existing tab.
  DocumentSession importDocument(TaskDocument document) =>
      _openTask(OpenTaskFile(document, null, dirty: true), document);

  /// Opens the file's root task, reusing its shared state when already open.
  Future<DocumentSession?> openPath(String path) async {
    final normalized = _normalize(path);
    final existing = _fileAtPath(normalized);
    if (existing != null) {
      return _openTask(existing, existing.root);
    }
    final document = await _loadDocument(path);
    if (document == null) {
      return null;
    }
    // An overlapping open may have registered this file while it was read.
    final file = _fileAtPath(normalized) ?? OpenTaskFile(document, path);
    return _openTask(file, file.root);
  }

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

  DocumentSession showTaskTree(OpenTaskFile file, TaskDocument document) =>
      _openTask(file, document);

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

    while (await confirmReplace()) {
      final confirmedRevisions = {
        for (final session in _sessions) session.file: session.file.revision,
      };
      // Read after confirmation so reopening the current file includes any
      // changes the user just chose to save.
      final document = await _loadDocument(path);
      if (document == null) {
        return null;
      }
      if (_sessions.any(
        (session) =>
            session.dirty &&
            confirmedRevisions[session.file] != session.file.revision,
      )) {
        continue;
      }
      for (final session in _sessions) {
        session.dispose();
      }
      _sessions.clear();
      return _openTask(OpenTaskFile(document, path), document);
    }
    return null;
  }

  Future<void> restoreLastSession() async {
    final savedTabs = preferences.tabs;
    DocumentSession? selected;
    for (var index = 0; index < savedTabs.length; index++) {
      final tab = savedTabs[index];
      final path = tab['path'];
      final treeId = tab['tree'];
      if (path is! String || treeId is! String) continue;
      final existing = _fileAtPath(_normalize(path));
      final root = existing?.root ?? await _loadDocument(path);
      if (root == null) continue;
      final tree = root.findTaskTree(treeId);
      if (tree == null) continue;
      final session = showTaskTree(existing ?? OpenTaskFile(root, path), tree);
      session.canvasCenter = WorkspacePreferences.readCenter(tab);
      if (tab['zoom'] case final num zoom when zoom.isFinite) {
        session.setZoom(zoom.toDouble());
      }
      if (index == preferences.activeIndex) selected = session;
    }
    if (selected != null) activate(_sessions.indexOf(selected));
  }

  /// Saves the entire backing file, regardless of which tab requested it.
  Future<SaveOutcome> save(DocumentSession session) async {
    final file = session.file;
    final pending = _pendingSaves[file];
    final request = pending == null
        ? _save(file)
        : pending.then((_) => _save(file));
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

  Future<SaveOutcome> _save(OpenTaskFile file) async {
    var path = file.path;
    try {
      path ??= await fileService.pickSavePath();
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
      preferences.recordPath(path);
      notifyListeners();
      return SaveOutcome.saved;
    } on Object catch (error) {
      lastError = 'Could not save "${path ?? 'Untitled'}": $error';
      notifyListeners();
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
  }) {
    final session = active;
    if (session == null) {
      return null;
    }
    final result = session.document.edit<T>(
      label,
      () => action(session.document),
      renamedDependency: renamedDependency,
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
  TaskNode? addChildToActive(String parentId) {
    return editActive('Add Task', (document) {
      if (!document.canAddChild(parentId)) {
        return null;
      }
      return document.addChild(parentId);
    });
  }

  /// Adds a RelTask to the active main task's left-hand column.
  TaskDocument? addDependencyToActive() =>
      editActive('Add RelTask', (document) => document.addDependency());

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
    final node = activeDocument?.locate(id)?.node;
    if (node == null || node.details == details) {
      return false;
    }
    return editActive('Edit Task Details', (_) {
          node.details = details;
          return true;
        }) ==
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
