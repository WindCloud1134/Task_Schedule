/// An open file and the view state of each tab displaying one of its trees.
library;

import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../model/task_document.dart';

/// State shared by every tab backed by the same file.
class OpenTaskFile {
  OpenTaskFile(this.root, this.path, {bool dirty = false})
    : _revision = dirty ? 1 : 0;

  final TaskDocument root;
  String? path;
  int _revision;
  int _savedRevision = 0;

  int get revision => _revision;
  bool get dirty => _revision != _savedRevision;

  void markDirty() => _revision++;

  void markSaved(String path, int revision) {
    this.path = path;
    _savedRevision = revision;
  }
}

/// A single main task tree shown in its own tab.
class DocumentSession extends ChangeNotifier {
  DocumentSession({
    required this.document,
    String? filePath,
    bool dirty = false,
  }) : file = OpenTaskFile(document, filePath, dirty: dirty);

  DocumentSession.forTask({required this.file, required this.document});

  /// Creates a session for a brand new, never-saved document.
  factory DocumentSession.untitled() {
    return DocumentSession(document: TaskDocument.empty(), dirty: false);
  }

  /// Smallest zoom level the canvas allows.
  static const double minZoom = 0.2;

  /// Largest zoom level the canvas allows.
  static const double maxZoom = 4.0;

  /// Multiplicative step for one zoom action.
  ///
  /// Shared by the Ctrl+wheel gesture, the View menu and the on-canvas control
  /// so every entry point moves by the same amount.
  static const double zoomStep = 1.1;

  /// Zoom applied to the whole outline, 1.0 being 100%.
  ///
  /// Kept per session so each tab remembers its own zoom, the way Xmind does.
  /// It is view state only and never written to the file.
  double zoom = 1.0;
  Offset? canvasCenter;

  final OpenTaskFile file;
  final TaskDocument document;

  /// Absolute path of the backing file, or null for an unsaved document.
  String? get filePath => file.path;
  set filePath(String? path) => file.path = path;

  /// Whether the document has changes that are not on disk.
  bool get dirty => file.dirty;

  /// Id of the selected node, or null when nothing is selected.
  String? selectedId;

  /// Whether the selected node's title is being edited.
  bool editing = false;

  /// Whether this document still needs its initial "focus" (scroll so the main
  /// task sits at the centre of the viewport).
  ///
  /// Lives on the session rather than on the canvas state so every newly opened
  /// document gets focused once, even though a single [OutlineCanvas] state is
  /// reused while switching between tabs.
  bool pendingInitialFocus = true;

  /// Marks the initial focus as done. Returns true when this call was the one
  /// that consumed it, so callers can avoid scrolling twice.
  bool consumeInitialFocus() {
    if (!pendingInitialFocus) {
      return false;
    }
    pendingInitialFocus = false;
    return true;
  }

  /// Id of the node whose descendants axis is collapsed, if any.
  String? get selectedNodeId => selectedId;

  /// File name used for saving and for the native window title.
  String get fileDisplayName {
    final path = filePath;
    if (path == null) {
      return 'Untitled';
    }
    final slash = path.lastIndexOf(RegExp(r'[\\/]'));
    final name = slash == -1 ? path : path.substring(slash + 1);
    return name.endsWith('.tasks')
        ? name.substring(0, name.length - '.tasks'.length)
        : name;
  }

  /// A dependency tab is named after the task it displays.
  String get displayName => identical(document, file.root)
      ? fileDisplayName
      : document.mainTask.title;

  /// Tab label including the dirty marker.
  String get tabLabel => dirty ? '$displayName *' : displayName;

  /// Marks the document as modified after an edit.
  void markDirty() {
    file.markDirty();
    notifyListeners();
  }

  /// Sets the zoom level, clamped to [minZoom]..[maxZoom].
  ///
  /// Returns true when the level actually changed, so callers can skip work
  /// (and avoid notifying listeners for a no-op).
  bool setZoom(double value) {
    final clamped = value.clamp(minZoom, maxZoom);
    if ((clamped - zoom).abs() < 0.0001) {
      return false;
    }
    zoom = clamped;
    notifyListeners();
    return true;
  }

  /// Selects [id], optionally starting title editing.
  void select(String? id, {bool edit = false}) {
    if (selectedId == id && editing == edit) {
      return;
    }
    selectedId = id;
    editing = edit;
    notifyListeners();
  }

  /// Leaves title editing mode without changing the selection.
  void stopEditing() {
    if (!editing) {
      return;
    }
    editing = false;
    notifyListeners();
  }

  /// Whether the selected node exists in the current tree (undo can remove it).
  void ensureSelectionValid() {
    final id = selectedId;
    if (id == null) {
      return;
    }
    if (document.locate(id) == null) {
      selectedId = null;
      editing = false;
    }
  }
}
