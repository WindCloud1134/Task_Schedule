/// A main task tree and its dependencies in a `.tasks` file.
///
/// The document owns the task tree and undo history. It is plain Dart (no
/// Flutter imports) so that it can be unit tested directly.
library;

import 'dart:collection';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'task_details.dart';
import 'task_node.dart';
import 'undo_history.dart';

/// Raised when an edit would violate a structural limit.
class TaskLimitException implements Exception {
  TaskLimitException(this.message);

  final String message;

  @override
  String toString() => 'TaskLimitException: $message';
}

/// The result of looking a node up by id: the node plus where it lives.
class NodeLocation {
  NodeLocation({
    required this.node,
    required this.parent,
    required this.index,
    required this.depth,
  });

  final TaskNode node;

  /// Parent node, or null when [node] is the main task.
  final TaskNode? parent;

  /// Index among the parent's children, or -1 for the main task.
  final int index;

  /// Depth of [node]. The main task is depth 0.
  final int depth;
}

/// The root task document owns the other main task trees in the file.
class TaskDocument {
  TaskDocument({
    required this.mainTask,
    this.formatVersion = currentFormatVersion,
    Iterable<TaskDocument> dependencies = const <TaskDocument>[],
  }) : _dependencies = List<TaskDocument>.of(dependencies);

  /// Version of the on-disk format this build writes.
  static const int currentFormatVersion = 1;

  static const Uuid _uuid = Uuid();

  /// The root of this task tree.
  TaskNode mainTask;

  final List<TaskDocument> _dependencies;

  /// Main task trees shown on the left of this outline.
  List<TaskDocument> get dependencies => UnmodifiableListView(_dependencies);

  /// Finds a dependency displayed beside this task tree.
  TaskDocument? dependencyById(String id) =>
      _dependencies.where((task) => task.mainTask.id == id).firstOrNull;

  /// Format version this document was loaded from / writes.
  final int formatVersion;

  /// Undo history for this document.
  final _history = UndoHistory<_TaskSnapshot>();

  /// Creates an empty document with a generated main task.
  factory TaskDocument.empty({String title = 'Main Task'}) {
    return TaskDocument(
      mainTask: TaskNode(id: _uuid.v4(), title: title),
    );
  }

  /// Deep-copies this document's task tree without the undo history.
  TaskDocument copy() {
    return TaskDocument(
      mainTask: mainTask.deepCopy(),
      formatVersion: formatVersion,
      dependencies: _dependencies.map((dependency) => dependency.copy()),
    );
  }

  /// Adds a new independent main task tree to this outline's dependencies.
  TaskDocument addDependency({String title = 'New RelTask'}) {
    final dependency = TaskDocument(
      mainTask: TaskNode(id: _uuid.v4(), title: title),
      formatVersion: formatVersion,
    );
    _dependencies.add(dependency);
    return dependency;
  }

  TaskDocument? findTaskTree(String id) {
    if (mainTask.id == id) return this;
    for (final related in _dependencies) {
      final tree = related.findTaskTree(id);
      if (tree != null) return tree;
    }
    return null;
  }

  /// Whether this document includes [task] as a main task tree.
  bool containsMainTask(TaskDocument task) =>
      identical(this, task) ||
      _dependencies.any((dependency) => dependency.containsMainTask(task));

  // ---------------------------------------------------------------------------
  // Lookup
  // ---------------------------------------------------------------------------

  /// Finds a node by id anywhere in the tree.
  NodeLocation? locate(String id) {
    if (mainTask.id == id) {
      return NodeLocation(node: mainTask, parent: null, index: -1, depth: 0);
    }
    return _locateIn(mainTask, id, 1);
  }

  NodeLocation? _locateIn(
    TaskNode parent,
    String id,
    int depth, {
    List<TaskNode>? ancestors,
  }) {
    for (var i = 0; i < parent.children.length; i++) {
      final child = parent.children[i];
      if (child.id == id) {
        ancestors?.add(parent);
        return NodeLocation(
          node: child,
          parent: parent,
          index: i,
          depth: depth,
        );
      }
      final found = _locateIn(child, id, depth + 1, ancestors: ancestors);
      if (found != null) {
        ancestors?.add(parent);
        return found;
      }
    }
    return null;
  }

  /// Depth of a node, or -1 when it is not in this document.
  int depthOf(String id) => locate(id)?.depth ?? -1;

  /// Whether [parentId] can accept one more child.
  bool canAddChild(String parentId) {
    final location = locate(parentId);
    if (location == null) {
      return false;
    }
    return location.node.children.length < kMaxChildren &&
        location.depth < kMaxDepth;
  }

  /// Whether a node at [depth] may be duplicated deeper by [height] levels.
  bool canSupportHeight(int depth, int height) => depth + height <= kMaxDepth;

  // ---------------------------------------------------------------------------
  // Mutations
  // ---------------------------------------------------------------------------

  /// Runs [action] as a single undoable step named [label].
  ///
  /// The snapshot is only kept when [action] returns a non-null value, so a
  /// rejected edit leaves no history entry. Returns whatever [action] returns.
  T? edit<T>(
    String label,
    T? Function() action, {
    TaskDocument? renamedDependency,
    TaskDocument? detailsDependency,
  }) {
    final before = _snapshot(renamedDependency, detailsDependency);
    final result = action();
    if (result == null) {
      return null;
    }
    before.restoreMainTitle = before.mainTask.title != mainTask.title;
    final original =
        before.dependencyDetails?.details ?? before.mainTask.details;
    final updated = (detailsDependency ?? this).mainTask.details;
    if (original != updated) {
      before.detailChanges = (before: original, after: updated);
    }
    _history.record(label, before);
    return result;
  }

  /// Adds a child to [parentId]. Returns the new node, or null when the limit
  /// is reached.
  TaskNode? addChild(String parentId, {String title = 'New Task'}) =>
      _insertChild(parentId, title: title);

  /// Inserts a child into [parentId] at [index].
  TaskNode? insertChild(
    String parentId,
    int index, {
    String title = 'New Task',
  }) => _insertChild(parentId, title: title, index: index);

  TaskNode? _insertChild(String parentId, {required String title, int? index}) {
    final ancestors = <TaskNode>[];
    final location = parentId == mainTask.id
        ? locate(parentId)
        : _locateIn(mainTask, parentId, 1, ancestors: ancestors);
    if (location == null ||
        location.depth >= kMaxDepth ||
        location.node.children.length >= kMaxChildren) {
      return null;
    }
    final parent = location.node;
    final source = parent.statusScope != null
        ? parent
        : ancestors
              .where((ancestor) => ancestor.statusScope != null)
              .firstOrNull;
    final showsStatus = switch (source?.statusScope) {
      TaskStatusScope.directChildren => identical(source, parent),
      TaskStatusScope.allDescendants => true,
      _ => false,
    };
    final node = TaskNode(
      id: _uuid.v4(),
      title: title,
      collapsed: true,
      status: switch (source?.statusScope) {
        TaskStatusScope.allDescendants => source?.status,
        _ when showsStatus => TaskStatus.notStarted,
        _ => null,
      },
      statusFollowsTime: showsStatus && source!.statusFollowsTime,
    );
    final count = parent.children.length;
    parent.children.insert(index?.clamp(0, count) ?? count, node);
    parent.collapsed = false;
    return node;
  }

  /// Removes [id] and its whole subtree. The main task cannot be removed.
  ///
  /// Returns the removed node, or null when nothing was removed.
  TaskNode? remove(String id) {
    final location = locate(id);
    if (location == null || location.parent == null) {
      return null;
    }
    return location.parent!.children.removeAt(location.index);
  }

  /// Moves the child at [fromIndex] of [parentId] to [toIndex].
  bool reorderChild(String parentId, int fromIndex, int toIndex) {
    final location = locate(parentId);
    if (location == null) {
      return false;
    }
    final children = location.node.children;
    if (fromIndex < 0 || fromIndex >= children.length) {
      return false;
    }
    final target = toIndex.clamp(0, children.length - 1);
    if (fromIndex == target) {
      return false;
    }
    final node = children.removeAt(fromIndex);
    children.insert(target, node);
    return true;
  }

  /// Whether the task and its subtree fit inside the destination parent.
  bool canMoveTask(String id, String parentId) {
    final source = locate(id);
    if (source == null || source.parent == null || id == parentId) {
      return false;
    }
    if (source.parent!.id == parentId) {
      return true;
    }
    final ancestors = <TaskNode>[];
    final parent = parentId == mainTask.id
        ? locate(parentId)
        : _locateIn(mainTask, parentId, 1, ancestors: ancestors);
    return parent != null &&
        !ancestors.any((ancestor) => ancestor.id == id) &&
        _insertionError(parent, ancestors, source.node) == null;
  }

  /// Appends an independent copy. A rejected paste leaves the tree untouched.
  TaskNode pasteTask(String parentId, TaskNode snapshot) {
    final ancestors = <TaskNode>[];
    final parent = parentId == mainTask.id
        ? locate(parentId)
        : _locateIn(mainTask, parentId, 1, ancestors: ancestors);
    if (parent == null) {
      throw TaskLimitException('Select a destination task.');
    }
    final error = _insertionError(parent, ancestors, snapshot);
    if (error != null) throw TaskLimitException(error);

    TaskNode duplicate(TaskNode task) => task.copyWith(
      id: _uuid.v4(),
      children: task.children.map(duplicate).toList(),
    );
    final copy = duplicate(snapshot);
    parent.node.children.add(copy);
    parent.node.collapsed = false;
    return copy;
  }

  String? _insertionError(
    NodeLocation parent,
    List<TaskNode> ancestors,
    TaskNode subtree,
  ) {
    if (parent.node.children.length >= kMaxChildren) {
      return 'A task can have at most $kMaxChildren direct subtasks.';
    }
    if (!canSupportHeight(parent.depth + 1, subtree.subtreeHeight)) {
      return 'This would exceed the limit of $kMaxDepth subtask levels.';
    }

    var limit = const TaskTimeRange();
    for (final ancestor in ancestors.reversed) {
      limit = ancestor.timeRange.withFallback(limit);
    }
    limit = parent.node.timeRange.withFallback(limit);

    bool fits(TaskNode node, TaskTimeRange parentRange) {
      final range = node.timeRange.withFallback(parentRange);
      return parentRange.contains(range) &&
          node.children.every((child) => fits(child, range));
    }

    return fits(subtree, limit)
        ? null
        : 'The task or one of its subtasks falls outside the destination time range.';
  }

  /// Moves a subtree to an insertion slot in the destination's current list.
  bool moveTask(String id, String parentId, int index) {
    if (!canMoveTask(id, parentId)) {
      return false;
    }
    final source = locate(id)!;
    final destination = locate(parentId)!.node;
    final slot = index.clamp(0, destination.children.length);
    if (identical(source.parent, destination)) {
      return reorderChild(
        parentId,
        source.index,
        slot > source.index ? slot - 1 : slot,
      );
    }
    source.parent!.children.removeAt(source.index);
    destination.children.insert(slot, source.node);
    destination.collapsed = false;
    return true;
  }

  /// Renames [id]. Empty titles are rejected, and titles longer than
  /// [kMaxTitleLength] are clamped rather than refused so that a paste cannot
  /// silently discard the whole edit.
  bool rename(String id, String title) {
    var trimmed = title.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (trimmed.length > kMaxTitleLength) {
      trimmed = trimmed.substring(0, kMaxTitleLength);
    }
    final location = locate(id);
    if (location == null) {
      return false;
    }
    if (location.node.title == trimmed) {
      return false;
    }
    location.node.title = trimmed;
    return true;
  }

  /// Sets the progress status of [id]. Returns true when it changed.
  bool setStatus(
    String id,
    TaskStatus? status, {
    TaskStatusScope? scope,
    bool? followTime,
  }) {
    final node = locate(id)?.node;
    if (node == null) {
      return false;
    }
    final clearStatus = status == null && followTime != true;
    final savedScope = clearStatus ? TaskStatusScope.taskOnly : scope;
    var changed = scope != null && node.statusScope != savedScope;
    if (scope != null) {
      node.statusScope = savedScope;
    }
    void update(TaskNode task, {required bool includeChildren}) {
      if (task.status != status) {
        task.status = status;
        changed = true;
      }
      final linked =
          followTime ?? (clearStatus ? false : task.statusFollowsTime);
      if (task.statusFollowsTime != linked) {
        task.statusFollowsTime = linked;
        changed = true;
      }
      if (includeChildren) {
        for (final child in task.children) {
          if (clearStatus && child.statusScope != null) {
            child.statusScope = null;
            changed = true;
          }
          update(
            child,
            includeChildren: scope == TaskStatusScope.allDescendants,
          );
        }
      }
    }

    update(
      node,
      includeChildren:
          scope == TaskStatusScope.directChildren ||
          scope == TaskStatusScope.allDescendants,
    );
    return changed;
  }

  /// Sets the time window of [id]. Returns true when it changed.
  ///
  /// Passing null for either end clears it. The year and seconds are dropped:
  /// only the date and the time units selected by the precision are kept.
  bool setTime(
    String id, {
    DateTime? start,
    DateTime? end,
    TaskTimePrecision startPrecision = TaskTimePrecision.minute,
    TaskTimePrecision endPrecision = TaskTimePrecision.minute,
    required bool clearStart,
    required bool clearEnd,
  }) {
    final location = locate(id);
    if (location == null) {
      return false;
    }
    DateTime? trim(DateTime? value, TaskTimePrecision precision) =>
        value == null
        ? null
        : DateTime(
            2000,
            value.month,
            value.day,
            precision == TaskTimePrecision.date ? 0 : value.hour,
            precision == TaskTimePrecision.minute ? value.minute : 0,
          );
    final nextStart = clearStart ? null : trim(start, startPrecision);
    final nextEnd = clearEnd ? null : trim(end, endPrecision);
    final node = location.node;
    if (node.start == nextStart &&
        node.end == nextEnd &&
        (nextStart == null || node.startPrecision == startPrecision) &&
        (nextEnd == null || node.endPrecision == endPrecision)) {
      return false;
    }
    final proposed = TaskTimeRange(
      start: nextStart,
      end: nextEnd,
      startPrecision: startPrecision,
      endPrecision: endPrecision,
    );
    if (timeRangeError(id, proposed) != null) {
      return false;
    }
    node.start = nextStart;
    node.end = nextEnd;
    node.startPrecision = nextStart == null
        ? TaskTimePrecision.minute
        : startPrecision;
    node.endPrecision = nextEnd == null
        ? TaskTimePrecision.minute
        : endPrecision;
    return true;
  }

  /// Explains why an edit would put a task outside one of its ancestors.
  String? timeRangeError(String id, TaskTimeRange proposed) {
    if (!proposed.isSet) {
      return null;
    }
    final ancestors = <TaskNode>[];
    final node = mainTask.id == id
        ? mainTask
        : _locateIn(mainTask, id, 1, ancestors: ancestors)?.node;
    if (node == null) {
      return null;
    }

    var inherited = const TaskTimeRange();
    final limits = <(TaskNode, TaskTimeRange)>[];
    for (final ancestor in ancestors.reversed) {
      final range = ancestor.timeRange;
      if (range.isSet) {
        inherited = range.withFallback(inherited);
        limits.add((ancestor, inherited));
      }
    }
    final effective = proposed.withFallback(inherited);
    for (final (ancestor, limit) in limits.reversed) {
      if (!limit.contains(effective)) {
        return 'The time range must fit within “${ancestor.title}” '
            '(${limit.label}).';
      }
    }

    TaskNode? outsideRange(TaskNode parent, TaskTimeRange parentRange) {
      for (final child in parent.children) {
        final range = child.timeRange.withFallback(parentRange);
        if (!effective.contains(range)) {
          return child;
        }
        final outside = outsideRange(child, range);
        if (outside != null) {
          return outside;
        }
      }
      return null;
    }

    final outside = outsideRange(node, effective);
    if (outside != null) {
      return 'The time range must include the scheduled time for '
          '“${outside.title}” (${outside.timeRangeLabel}).';
    }
    return null;
  }

  /// Sets the collapsed flag of [id]. Returns true when it changed.
  bool setCollapsed(String id, bool collapsed) {
    final location = locate(id);
    if (location == null || location.parent == null) {
      return false;
    }
    if (location.node.collapsed == collapsed) {
      return false;
    }
    location.node.collapsed = collapsed;
    return true;
  }

  // ---------------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------------

  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;

  /// Restores the previous snapshot. Returns true when something was undone.
  bool undo() {
    final restore = _history.undo(_matchingSnapshot);
    if (restore == null) {
      return false;
    }
    _restore(restore);
    return true;
  }

  /// Re-applies the next snapshot. Returns true when something was redone.
  bool redo() {
    final restore = _history.redo(_matchingSnapshot);
    if (restore == null) {
      return false;
    }
    _restore(restore);
    return true;
  }

  _TaskSnapshot _matchingSnapshot(_TaskSnapshot previous) =>
      _snapshot(
          previous.dependencyTitle?.task,
          previous.dependencyDetails?.task,
        )
        ..restoreMainTitle = previous.restoreMainTitle
        ..detailChanges = previous.detailChanges;

  _TaskSnapshot _snapshot(
    TaskDocument? renamedDependency,
    TaskDocument? detailsDependency,
  ) => _TaskSnapshot(
    mainTask.deepCopy(),
    List<TaskDocument>.of(_dependencies),
    renamedDependency == null
        ? null
        : (task: renamedDependency, title: renamedDependency.mainTask.title),
    detailsDependency == null
        ? null
        : (
            task: detailsDependency,
            details: detailsDependency.mainTask.details,
          ),
  );

  void _restore(_TaskSnapshot state) {
    if (!state.restoreMainTitle) {
      // This title may have been edited from the parent tree's preview.
      state.mainTask.title = mainTask.title;
    }
    final dependencyDetails = state.dependencyDetails;
    state.mainTask.details = dependencyDetails == null
        ? state.restoreDetails(mainTask.details, state.mainTask.details)
        : mainTask.details;
    mainTask = state.mainTask;
    // Preserve the other trees' edits and histories when this tab is undone.
    _dependencies
      ..clear()
      ..addAll(state.dependencies);
    final dependencyTitle = state.dependencyTitle;
    if (dependencyTitle != null) {
      dependencyTitle.task.mainTask.title = dependencyTitle.title;
    }
    if (dependencyDetails != null) {
      final node = dependencyDetails.task.mainTask;
      node.details = state.restoreDetails(
        node.details,
        dependencyDetails.details,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Serialization
  // ---------------------------------------------------------------------------

  Map<String, dynamic> toJson() {
    return <String, dynamic>{'formatVersion': formatVersion, ..._treeToJson()};
  }

  Map<String, dynamic> _treeToJson() {
    return <String, dynamic>{
      'mainTask': mainTask.toJson(),
      if (_dependencies.isNotEmpty)
        'dependencies': <Map<String, dynamic>>[
          for (final dependency in _dependencies) dependency._treeToJson(),
        ],
    };
  }

  /// Pretty-printed JSON as written to disk (trailing newline included).
  String toJsonString() =>
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  static TaskDocument fromJson(Map<String, dynamic> json) {
    // The earliest files did not record a version and use the v1 schema.
    final version = json.containsKey('formatVersion')
        ? json['formatVersion']
        : 1;
    return switch (version) {
      int v when v == 1 => _treeFromJson(json, 1),
      int() => throw FormatException(
        'Unsupported .tasks format version: $version.',
      ),
      _ => throw const FormatException('"formatVersion" must be an integer.'),
    };
  }

  static TaskDocument _treeFromJson(
    Map<String, dynamic> json,
    int formatVersion,
  ) {
    final rawMain = json['mainTask'];
    if (rawMain is! Map) {
      throw const FormatException('Missing "mainTask" object');
    }
    final rawDependencies = json['dependencies'];
    final dependencies = <TaskDocument>[];
    if (rawDependencies != null) {
      if (rawDependencies is! List) {
        throw const FormatException('"dependencies" must be an array');
      }
      for (final dependency in rawDependencies) {
        if (dependency is! Map<String, dynamic>) {
          throw const FormatException('Each dependency must be an object');
        }
        dependencies.add(_treeFromJson(dependency, formatVersion));
      }
    }
    return TaskDocument(
      mainTask: TaskNode.fromJson(Map<String, dynamic>.from(rawMain)),
      formatVersion: formatVersion,
      dependencies: dependencies,
    );
  }

  /// Parses a `.tasks` file's contents.
  static TaskDocument parse(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) {
      throw const FormatException('Root of a .tasks file must be an object');
    }
    return fromJson(Map<String, dynamic>.from(decoded));
  }
}

class _TaskSnapshot {
  _TaskSnapshot(
    this.mainTask,
    this.dependencies,
    this.dependencyTitle,
    this.dependencyDetails,
  );

  final TaskNode mainTask;
  final List<TaskDocument> dependencies;
  bool restoreMainTitle = false;
  ({TaskDetails before, TaskDetails after})? detailChanges;

  // A RelTask can also be edited through its parent's preview. Restore only
  // the fields changed by this step, keeping later edits to other fields.
  TaskDetails restoreDetails(TaskDetails current, TaskDetails saved) {
    final changes = detailChanges;
    if (changes == null) return current;
    return current.restoreChangedFields(saved, changes.before, changes.after);
  }

  // A preview rename changes only this title in the dependency tree.
  final ({TaskDocument task, String title})? dependencyTitle;
  final ({TaskDocument task, TaskDetails details})? dependencyDetails;
}
