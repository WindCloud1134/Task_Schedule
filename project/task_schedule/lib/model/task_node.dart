/// Represents one task node: the main task or a subtask at any depth.
///
/// The tree is stored as a plain value object; all mutations happen through
/// [TaskDocument] so that limits, validation and undo are enforced in one
/// place.
library;

import 'dart:math' as math;

import 'task_details.dart';

/// Maximum number of children a single node may have.
const int kMaxChildren = 32;

/// Maximum depth below the main task. The main task is depth 0, so subtasks
/// may occupy depths 1..[kMaxDepth].
const int kMaxDepth = 8;

/// Maximum number of characters a title may hold.
///
/// This is a hard limit enforced by [TaskDocument.rename] and by the inline
/// editor, so files hand-edited on disk are normalised on load as well.
const int kMaxTitleLength = 64;

/// Number of characters after which a title wraps onto a new display line.
///
/// Wrapping is a display concern: the title keeps its real text, and both the
/// layout and the painter split it at this boundary so a box never grows wider
/// than a single line of [kTitleWrapLength] characters.
const int kTitleWrapLength = 32;

enum TaskStatus {
  notStarted,
  inProgress,
  completed,
  failed;

  static TaskStatus? fromJson(Object? value) =>
      values.where((status) => status.name == value).firstOrNull;
}

enum TaskStatusScope {
  taskOnly,
  directChildren,
  allDescendants;

  static TaskStatusScope? fromJson(Object? value) =>
      values.where((scope) => scope.name == value).firstOrNull;
}

enum TaskTimeStatus { upcoming, inWindow, overdue }

enum TaskTimePrecision {
  date(Duration.minutesPerDay),
  hour(Duration.minutesPerHour),
  minute(1);

  const TaskTimePrecision(this.minutes);

  final int minutes;

  static TaskTimePrecision fromJson(Object? value) => switch (value) {
    'date' => date,
    'hour' => hour,
    _ => minute,
  };
}

/// A time window on the recurring, yearless calendar.
class TaskTimeRange {
  const TaskTimeRange({
    this.start,
    this.end,
    this.startPrecision = TaskTimePrecision.minute,
    this.endPrecision = TaskTimePrecision.minute,
  });

  final DateTime? start;
  final DateTime? end;
  final TaskTimePrecision startPrecision;
  final TaskTimePrecision endPrecision;

  bool get isSet => start != null || end != null;

  String? get label {
    final from = start;
    final to = end;
    if (from == null && to == null) {
      return null;
    }
    final left = from == null
        ? TaskNode.emptyStamp
        : TaskNode.formatStamp(from, precision: startPrecision);
    final right = to == null
        ? TaskNode.emptyStamp
        : TaskNode.formatStamp(to, precision: endPrecision);
    return '$left - $right';
  }

  TaskTimeRange withFallback(TaskTimeRange parent) => TaskTimeRange(
    start: start ?? parent.start,
    end: end ?? parent.end,
    startPrecision: start == null ? parent.startPrecision : startPrecision,
    endPrecision: end == null ? parent.endPrecision : endPrecision,
  );

  /// Checks the whole span, including ranges that run from December to January.
  bool contains(TaskTimeRange other) {
    final first = _startMinute;
    final span = (_endMinute - first) % _minutesInYear;
    if (span == _minutesInYear - 1) {
      return true;
    }
    final otherFirst = other._startMinute;
    final offset = (otherFirst - first) % _minutesInYear;
    final otherSpan = (other._endMinute - otherFirst) % _minutesInYear;
    return offset + otherSpan <= span;
  }

  TaskTimeStatus? statusAt(DateTime localTime) {
    if (!isSet) {
      return null;
    }
    final now = _minuteOfYear(localTime);
    final first = _startMinute;
    final last = _endMinute;
    if (last < first) {
      if (now >= first || now <= last) {
        return TaskTimeStatus.inWindow;
      }
      // In the gap between yearly occurrences, use the nearer boundary.
      return first - now <= now - last
          ? TaskTimeStatus.upcoming
          : TaskTimeStatus.overdue;
    }
    if (now < first) {
      return TaskTimeStatus.upcoming;
    }
    if (now > last) {
      return TaskTimeStatus.overdue;
    }
    return TaskTimeStatus.inWindow;
  }

  int get _startMinute =>
      start == null ? 0 : _firstMinute(start!, startPrecision);
  int get _endMinute => end == null
      ? _minutesInYear - 1
      : _firstMinute(end!, endPrecision) + endPrecision.minutes - 1;

  static int _firstMinute(DateTime value, TaskTimePrecision precision) {
    final minute = _minuteOfYear(value);
    return minute - minute % precision.minutes;
  }

  static const _minutesInYear = 366 * Duration.minutesPerDay;
  static final _referenceYear = DateTime.utc(2000);

  static int _minuteOfYear(DateTime value) => DateTime.utc(
    2000,
    value.month,
    value.day,
    value.hour,
    value.minute,
  ).difference(_referenceYear).inMinutes;
}

/// A single task node.
class TaskNode {
  TaskNode({
    required this.id,
    required this.title,
    this.collapsed = false,
    this.status,
    this.statusScope,
    this.statusFollowsTime = false,
    this.start,
    this.end,
    this.startPrecision = TaskTimePrecision.minute,
    this.endPrecision = TaskTimePrecision.minute,
    this.details = TaskDetails.empty,
    List<TaskNode>? children,
  }) : children = children ?? <TaskNode>[];

  /// Stable UUID v4 identifier.
  final String id;

  /// Displayed title.
  String title;

  /// Whether the subtree below this node is collapsed in the outline.
  ///
  /// The node itself still shows up in its parent; only its descendants are
  /// hidden.
  bool collapsed;

  /// Manually set progress through this task.
  TaskStatus? status;

  /// Explicit scope for initializing the status of tasks added below this node.
  TaskStatusScope? statusScope;
  bool statusFollowsTime;

  bool get hasStatus => status != null || statusFollowsTime;

  TaskStatus? effectiveStatusAt(
    DateTime now, {
    TaskTimeRange? effectiveTimeRange,
  }) {
    final manual = status;
    if (!statusFollowsTime ||
        manual == TaskStatus.completed ||
        manual == TaskStatus.failed) {
      return manual;
    }
    return switch ((effectiveTimeRange ?? timeRange).statusAt(now)) {
      TaskTimeStatus.overdue => TaskStatus.failed,
      TaskTimeStatus.inWindow => TaskStatus.inProgress,
      TaskTimeStatus.upcoming ||
      null => manual == TaskStatus.inProgress ? manual : TaskStatus.notStarted,
    };
  }

  /// Start of this task's time window, or null when not set.
  ///
  /// Only month, day, hour and minute are meaningful. Storage uses the
  /// leap year 2000 and drops seconds.
  DateTime? start;

  /// End of this task's time window, or null when not set.
  DateTime? end;

  TaskTimePrecision startPrecision;
  TaskTimePrecision endPrecision;

  TaskDetails details;

  /// Child nodes in display order.
  final List<TaskNode> children;

  /// Formats the parts that were selected in the time editor.
  static String formatStamp(
    DateTime value, {
    TaskTimePrecision precision = TaskTimePrecision.minute,
  }) {
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${value.month}/${value.day}';
    return switch (precision) {
      TaskTimePrecision.date => date,
      TaskTimePrecision.hour => '$date ${two(value.hour)}:--',
      TaskTimePrecision.minute =>
        '$date ${two(value.hour)}:${two(value.minute)}',
    };
  }

  /// Placeholder used for an end that has not been set.
  static const String emptyStamp = '--/-- --:--';

  TaskTimeRange get timeRange => TaskTimeRange(
    start: start,
    end: end,
    startPrecision: startPrecision,
    endPrecision: endPrecision,
  );

  /// The time window as displayed, or null when neither end is set.
  ///
  /// The separator is always present so a half-filled window still says which
  /// end is which: a start with no end reads `11/14 22:08 - --/-- --:--`, not
  /// a bare timestamp that could be either.
  String? get timeRangeLabel => timeRange.label;

  /// Compares month, day, hour and minute against the local calendar time.
  TaskTimeStatus? timeStatusAt(DateTime localTime) =>
      timeRange.statusAt(localTime);

  /// Deep-copies the current children unless a replacement list is supplied.
  TaskNode copyWith({
    String? id,
    String? title,
    bool? collapsed,
    List<TaskNode>? children,
    DateTime? start,
    DateTime? end,
  }) {
    return TaskNode(
      id: id ?? this.id,
      title: title ?? this.title,
      collapsed: collapsed ?? this.collapsed,
      status: status,
      statusScope: statusScope,
      statusFollowsTime: statusFollowsTime,
      start: start ?? this.start,
      end: end ?? this.end,
      startPrecision: start == null ? startPrecision : TaskTimePrecision.minute,
      endPrecision: end == null ? endPrecision : TaskTimePrecision.minute,
      details: details,
      children:
          children ?? this.children.map((child) => child.deepCopy()).toList(),
    );
  }

  /// Returns a deep copy that preserves ids.
  TaskNode deepCopy() => copyWith();

  /// Depth of the deepest descendant below this node (0 when it is a leaf).
  int get subtreeHeight {
    var height = 0;
    for (final child in children) {
      final childHeight = child.subtreeHeight + 1;
      if (childHeight > height) {
        height = childHeight;
      }
    }
    return height;
  }

  /// Number of nodes in the subtree rooted at this node, including itself.
  int get subtreeSize {
    var count = 1;
    for (final child in children) {
      count += child.subtreeSize;
    }
    return count;
  }

  /// The title split into the display lines it is drawn as.
  ///
  /// Lines break at a word boundary where possible and fall back to a hard cut
  /// every [kTitleWrapLength] characters for unbroken text (long identifiers,
  /// CJK runs without spaces). No line ever exceeds [kTitleWrapLength]
  /// characters.
  List<String> get titleLines => splitTitleLines(title);

  /// Splits [title] into display lines of at most [kTitleWrapLength] characters.
  static List<String> splitTitleLines(String title) {
    if (title.isEmpty) {
      return const <String>[];
    }
    if (title.length <= kTitleWrapLength) {
      return <String>[title];
    }
    final lines = <String>[];
    var start = 0;
    while (start < title.length) {
      var end = math.min(start + kTitleWrapLength, title.length);
      if (end < title.length) {
        // Prefer breaking after the last space inside the window so words stay
        // whole; fall back to the hard boundary when there is no space.
        final lastSpace = title.lastIndexOf(' ', end - 1);
        if (lastSpace > start) {
          end = lastSpace + 1;
        }
      }
      lines.add(title.substring(start, end));
      start = end;
    }
    return lines;
  }

  /// Widest display line of the title, used for measuring box width.
  String get widestTitleLine {
    var widest = '';
    for (final line in titleLines) {
      if (line.length > widest.length) {
        widest = line;
      }
    }
    return widest;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'collapsed': collapsed,
      if (status case final status?) 'status': status.name,
      if (statusScope case final scope?) 'statusScope': scope.name,
      if (statusFollowsTime) 'statusFollowsTime': true,
      // Written only when set, so files without times stay unchanged.
      if (start != null) 'start': start!.toIso8601String(),
      if (end != null) 'end': end!.toIso8601String(),
      if (start != null && startPrecision != TaskTimePrecision.minute)
        'startPrecision': startPrecision.name,
      if (end != null && endPrecision != TaskTimePrecision.minute)
        'endPrecision': endPrecision.name,
      if (!details.isEmpty) 'details': details.toJson(),
      'children': children.map((child) => child.toJson()).toList(),
    };
  }

  static TaskNode fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'];
    final children = <TaskNode>[];
    if (rawChildren is List) {
      for (final rawChild in rawChildren) {
        if (rawChild is Map<String, dynamic>) {
          children.add(TaskNode.fromJson(rawChild));
        } else if (rawChild is Map) {
          children.add(TaskNode.fromJson(Map<String, dynamic>.from(rawChild)));
        }
      }
    }
    final title = json['title'] as String? ?? '';
    return TaskNode(
      id: json['id'] as String,
      // Hand-edited files may carry titles over the limit; clamp on load so
      // the invariant holds for everything the UI touches.
      title: title.length > kMaxTitleLength
          ? title.substring(0, kMaxTitleLength)
          : title,
      collapsed: json['collapsed'] as bool? ?? false,
      status: TaskStatus.fromJson(json['status']),
      statusScope: TaskStatusScope.fromJson(json['statusScope']),
      statusFollowsTime: json['statusFollowsTime'] == true,
      start: _readStamp(json['start']),
      end: _readStamp(json['end']),
      startPrecision: TaskTimePrecision.fromJson(json['startPrecision']),
      endPrecision: TaskTimePrecision.fromJson(json['endPrecision']),
      details: TaskDetails.fromJson(json['details']),
      children: children,
    );
  }

  /// Parses a stored timestamp, ignoring anything unreadable so one bad field
  /// cannot make a whole file fail to open.
  static DateTime? _readStamp(Object? raw) {
    if (raw is! String || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw);
  }
}
