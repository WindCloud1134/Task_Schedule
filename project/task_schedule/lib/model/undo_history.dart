/// Undo/redo stack over a document.
///
/// Each caller decides which state belongs in its snapshots.
library;

/// Records snapshots and returns them on undo/redo.
class UndoHistory<T> {
  UndoHistory({this.maxDepth = 100});

  /// Maximum number of undo steps retained.
  final int maxDepth;

  final List<_Snapshot<T>> _undo = <_Snapshot<T>>[];
  final List<_Snapshot<T>> _redo = <_Snapshot<T>>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// The label of the next undoable action, if any.
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.label;

  /// The label of the next redoable action, if any.
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.label;

  /// Records [before] as the state to return to when undoing an action named
  /// [label]. Clears the redo stack.
  void record(String label, T before) {
    _undo.add(_Snapshot(label, before));
    if (_undo.length > maxDepth) {
      _undo.removeAt(0);
    }
    _redo.clear();
  }

  /// Pops the most recent snapshot and returns it so the caller can restore it.
  ///
  /// [captureCurrent] takes the matching snapshot for redo.
  T? undo(T Function(T previous) captureCurrent) {
    if (_undo.isEmpty) {
      return null;
    }
    final snapshot = _undo.removeLast();
    _redo.add(_Snapshot(snapshot.label, captureCurrent(snapshot.state)));
    if (_redo.length > maxDepth) {
      _redo.removeAt(0);
    }
    return snapshot.state;
  }

  /// Pops the most recent redo snapshot and returns it.
  T? redo(T Function(T next) captureCurrent) {
    if (_redo.isEmpty) {
      return null;
    }
    final snapshot = _redo.removeLast();
    _undo.add(_Snapshot(snapshot.label, captureCurrent(snapshot.state)));
    if (_undo.length > maxDepth) {
      _undo.removeAt(0);
    }
    return snapshot.state;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}

class _Snapshot<T> {
  _Snapshot(this.label, this.state);

  final String label;
  final T state;
}
