/// Pure layout computation for the task outline canvas.
///
/// The canvas is laid out like a mind map: every node that has children gets a
/// box, and a node's box hangs to the right of its parent's box, vertically
/// positioned near the entry that represents it inside the parent box.
///
/// Rows inside a box keep a compact, fixed height regardless of how tall their
/// sub-trees are. Sibling sub-trees are then packed vertically by a two-pass
/// "greedy push-down, then pull-up" pass so that they never overlap while
/// staying as close as possible to their entry rows. Because rows stay compact
/// the whole diagram remains tight, which matters when the canvas is zoomed.
///
/// The algorithm is pure Dart so that it can be unit tested without a widget
/// tree; text measurement is injected by the caller.
library;

import 'dart:math' as math;
import 'dart:ui';

import '../../app_language.dart';
import '../../model/task_node.dart';
import '../app_theme.dart';

const double _statusInset = 15;
const double _statusTargetSize = 24;
const double _statusTitleInset = _statusInset + _statusTargetSize / 2;

Rect _statusTarget(Rect frame) => Rect.fromCenter(
  center: frame.topLeft + const Offset(_statusInset, _statusInset),
  width: _statusTargetSize,
  height: _statusTargetSize,
);

/// Metrics the layout uses. The UI passes the same values to its painter.
class OutlineMetrics {
  const OutlineMetrics({
    this.language = AppLanguage.english,
    this.columnGap = AppMetrics.columnGap,
    this.boxMinWidth = 200,
    this.boxWidth,
    this.entryWidth,
    this.headerHeight = 40,
    this.entryHeight = 34,
    this.subLineHeight = 16,
    this.entryGap = 6,
    this.boxPadding = 10,
    this.horizontalPadding = 80,
    this.verticalPadding = 80,
    this.collapseButtonWidth = 24,
    this.collapseButtonSlop = 14,
    this.subtreeGap = AppMetrics.subtreeGap,
    this.titleLineHeight = 20,
    this.entryTitleInset = 28,
    this.titleFontSize = AppMetrics.titleFontSize,
    this.captionFontSize = AppMetrics.captionFontSize,
    this.captionGap = 16,
  });

  final AppLanguage language;
  final double columnGap;
  final double boxMinWidth;
  final double? boxWidth;
  final double? entryWidth;
  final double headerHeight;
  final double entryHeight;

  /// Height of a subtask count or time caption line.
  final double subLineHeight;
  final double entryGap;
  final double boxPadding;
  final double horizontalPadding;
  final double verticalPadding;
  final double collapseButtonWidth;

  /// Extra hit area around the collapse chevron, so the toggle is easy to hit.
  final double collapseButtonSlop;

  /// Minimum vertical gap between two sibling sub-trees.
  final double subtreeGap;

  /// Height of one wrapped line of a title.
  final double titleLineHeight;

  /// Horizontal inset applied to both sides of an entry row's title area.
  ///
  /// Symmetric on purpose: titles are centred, so an asymmetric inset would
  /// shift the text off-centre. The collapse toggle is drawn on top of this
  /// inset rather than reducing the text area.
  final double entryTitleInset;

  /// Font size titles are measured at; must match the painter.
  final double titleFontSize;

  /// Font size of the caption line (subtask count, time window).
  final double captionFontSize;

  /// Minimum space between the caption's left and right halves.
  final double captionGap;
}

/// A measured box in the outline.
class OutlineBox {
  OutlineBox({
    required this.node,
    required this.rect,
    required this.depth,
    required this.effectiveTimeRange,
    required this.titleLines,
    required this.timeLines,
  });

  final TaskNode node;
  final TaskTimeRange effectiveTimeRange;
  final List<String> titleLines;
  final List<String> timeLines;

  /// Absolute position and size of the box, in canvas coordinates.
  final Rect rect;

  /// Depth of the node. The main task is depth 0.
  final int depth;

  /// Rows drawn inside this box, one per direct child.
  final List<OutlineEntry> entries = <OutlineEntry>[];

  String get id => node.id;

  /// Height of the header area reserved for the box title.
  double headerHeightOffset = 0;

  Rect get statusRect => _statusTarget(rect);

  Rect titleRect(OutlineMetrics metrics) {
    final headerHeight = entries.isEmpty ? rect.height : headerHeightOffset;
    final inset = math.max(metrics.boxPadding, _statusTitleInset);
    return Rect.fromLTWH(
      rect.left + inset,
      rect.top,
      rect.width - inset * 2,
      headerHeight - timeLines.length * metrics.subLineHeight,
    );
  }
}

/// One row inside a box, representing one direct child.
class OutlineEntry {
  OutlineEntry({
    required this.node,
    required this.effectiveTimeRange,
    required this.index,
    required this.rect,
    required this.titleRect,
    required this.hasSubLine,
    required this.childBoxId,
    required this.collapsible,
    required this.titleLines,
    required this.timeLines,
    required this.timeOnSeparateLines,
  });

  /// The child node this row represents.
  final TaskNode node;
  final TaskTimeRange effectiveTimeRange;

  /// Index among the parent's children.
  final int index;

  /// Absolute rect of the whole row.
  final Rect rect;

  /// Absolute rect of the title text area (excludes the collapse button).
  final Rect titleRect;
  final List<String> titleLines;
  final List<String> timeLines;
  final bool timeOnSeparateLines;

  int get captionLineCount =>
      hasSubLine ? 1 + (timeOnSeparateLines ? timeLines.length : 0) : 0;

  Rect titleTextRect(
    OutlineMetrics metrics, {
    bool showMetadata = true,
    bool hideEmptyCounts = false,
  }) {
    if (!showMetadata ||
        (hideEmptyCounts && node.children.isEmpty && timeLines.isEmpty)) {
      return titleRect;
    }
    return Rect.fromLTRB(
      titleRect.left,
      titleRect.top,
      titleRect.right,
      titleRect.bottom - captionLineCount * metrics.subLineHeight,
    );
  }

  /// Whether the row reserves space for a caption under its title.
  final bool hasSubLine;

  /// Whether this row shows a collapse chevron.
  ///
  /// Any task that is collapsed is toggleable, even an empty one: clicking the
  /// chevron is how a collapsed empty box is expanded again.
  final bool collapsible;

  /// Id of the box drawn to the right, when this child is expanded.
  final String? childBoxId;

  String get id => node.id;

  Rect get statusRect => _statusTarget(rect);

  /// Whether this entry has a visible box to its right.
  bool get hasChildBox => childBoxId != null;

  /// The collapse button is only shown for rows with children.
  ///
  /// The returned rect is the *hit* area, which is deliberately larger than the
  /// chevron itself: the glyph is 24px and sits flush against the row's right
  /// edge, so a slightly-off click would otherwise land on the title and select
  /// the row instead of toggling it.
  Rect? collapseButtonRect(OutlineMetrics metrics) {
    if (!collapsible) {
      return null;
    }
    final hitWidth = metrics.collapseButtonWidth + metrics.collapseButtonSlop;
    return Rect.fromLTWH(
      rect.right - hitWidth - 4,
      rect.top,
      hitWidth,
      rect.height,
    );
  }
}

/// The title-only preview of a dependency in the left-hand column.
class OutlineDependency {
  const OutlineDependency(this.node, this.rect, this.titleLines);

  final TaskNode node;
  final Rect rect;
  final List<String> titleLines;

  Rect get statusRect => _statusTarget(rect);

  Rect titleRect(OutlineMetrics metrics, {bool showCount = true}) =>
      Rect.fromLTRB(
        rect.left + math.max(metrics.boxPadding, _statusTitleInset),
        showCount ? rect.top + metrics.boxPadding : rect.top,
        rect.right - math.max(metrics.boxPadding, _statusTitleInset),
        showCount ? countRect(metrics).top : rect.bottom,
      );

  Rect countRect(OutlineMetrics metrics) => Rect.fromLTWH(
    rect.left + metrics.boxPadding,
    rect.bottom - metrics.boxPadding / 2 - metrics.subLineHeight,
    rect.width - metrics.boxPadding * 2,
    metrics.subLineHeight,
  );
}

/// Lines leaving one box at a single point and branching to adjacent boxes.
class OutlineConnectorGroup {
  const OutlineConnectorGroup(this.start, this.tips);

  final Offset start;

  /// Arrow tips in top-to-bottom order on a common column edge.
  final List<Offset> tips;

  double get trunkX => (start.dx + tips.first.dx) / 2;
}

/// The full layout of one task tree and its dependency previews.
class OutlineLayout {
  OutlineLayout({
    required this.boxes,
    required this.size,
    required this.boxesById,
    required this.entriesById,
    required this.metrics,
    required this.connectors,
    this.dependencies = const <OutlineDependency>[],
  });

  /// Boxes in painting order (parents before children).
  final List<OutlineBox> boxes;

  /// Bounds of all boxes, anchored at the origin.
  final Size size;

  final Map<String, OutlineBox> boxesById;

  final Map<String, OutlineEntry> entriesById;

  final OutlineMetrics metrics;

  final List<OutlineDependency> dependencies;

  final List<OutlineConnectorGroup> connectors;

  bool get isEmpty => boxes.isEmpty;

  /// Boxes in the order the user sees them: depth first, top to bottom.
  List<OutlineBox> get orderedBoxes {
    final ordered = List<OutlineBox>.of(boxes);
    ordered.sort((a, b) {
      final byDepth = a.depth.compareTo(b.depth);
      if (byDepth != 0) {
        return byDepth;
      }
      return a.rect.top.compareTo(b.rect.top);
    });
    return ordered;
  }
}

/// Measures the width of [text] at [fontSize].
typedef TextWidthMeasurer = double Function(String text, double fontSize);

/// Laid-out geometry of one node's sub-tree, in sub-tree-local coordinates.
///
/// Coordinates are relative to the sub-tree's top; the node's own box starts at
/// [boxTop] and every child sub-tree starts at its entry in [childTops].
class _SubtreeGeometry {
  _SubtreeGeometry({
    required this.width,
    required this.boxTop,
    required this.boxHeight,
    required this.subtreeHeight,
    required this.headerHeight,
    required this.titleLines,
    required this.timeLines,
    required this.rows,
    required this.rowCenters,
    required this.childGeometries,
    required this.childTops,
  });

  final double width;
  final double boxTop;
  final double boxHeight;

  /// Total vertical extent of the box plus every descendant box.
  final double subtreeHeight;

  final double headerHeight;
  final List<String> titleLines;
  final List<String> timeLines;
  final List<_RowContent> rows;

  /// Vertical centre of each entry row, relative to the sub-tree top.
  final List<double> rowCenters;

  /// Geometry of each entry's child sub-tree, or null when that entry has no
  /// visible box.
  final List<_SubtreeGeometry?> childGeometries;

  /// Top of each child sub-tree, relative to this sub-tree's top.
  final List<double> childTops;

  /// Offset of the box's vertical centre from the sub-tree top.
  double get boxCenterOffset => boxTop + boxHeight / 2;
}

typedef _RowContent = ({
  List<String> titleLines,
  List<String> timeLines,
  bool timeOnSeparateLines,
  double height,
});

double _titleHeight(List<String> lines, OutlineMetrics metrics) =>
    math.max(1, lines.length) * metrics.titleLineHeight;

/// Retains the normal title line breaks and adds breaks to fit the available width.
List<String> _wrapLines(
  List<String> lines,
  double width,
  double size,
  TextWidthMeasurer measureText,
) {
  final wrapped = <String>[];
  for (final line in lines) {
    var remaining = line;
    while (measureText(remaining, size) > width && remaining.runes.length > 1) {
      final runes = remaining.runes.toList();
      var split = runes.length - 1;
      while (split > 1 &&
          measureText(String.fromCharCodes(runes.take(split)), size) > width) {
        split--;
      }
      final space = runes.lastIndexOf(32, split);
      if (space > 0) {
        split = space;
      }
      wrapped.add(String.fromCharCodes(runes.take(split)).trimRight());
      remaining = String.fromCharCodes(runes.skip(split)).trimLeft();
    }
    if (remaining.isNotEmpty) {
      wrapped.add(remaining);
    }
  }
  return wrapped;
}

/// Width the caption line needs for [child].
///
/// The subtask count sits on the left, with the time on the right.
double _captionWidthFor(
  TaskNode child,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
) {
  final range = child.timeRangeLabel;
  final leftWidth = measureText(
    directSubtaskCountLabel(child, metrics.language),
    metrics.captionFontSize,
  );
  if (range == null) {
    return leftWidth;
  }
  final rightWidth = measureText(range, metrics.captionFontSize);
  return leftWidth + rightWidth + metrics.captionGap;
}

String directSubtaskCountLabel(
  TaskNode task, [
  AppLanguage language = AppLanguage.english,
]) {
  return language.subtaskCount(task.children.length);
}

double _measureTitleWidth(
  TaskNode task,
  double fontSize,
  TextWidthMeasurer measureText,
) => task.titleLines.fold<double>(
  0,
  (widest, line) => math.max(widest, measureText(line, fontSize)),
);

double _boxWidthFor(
  TaskNode node,
  List<TaskNode> children,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
  TextWidthMeasurer measureBoldText,
) {
  // Work backwards from the rects `place` actually builds, so a measured line
  // always fits its title area. Getting these constants wrong is what causes a
  // wrapped line to be clipped with an ellipsis.
  //
  //   header title rect width reserves space for the status icon on each side
  //   entry  title rect width = boxWidth - boxPadding * 2 - titleInset * 2
  //
  // Titles are centred, so both sides of a row get the same inset. The collapse
  // toggle is drawn over the right inset instead of shrinking the text area;
  // otherwise rows with children would centre their text further left than
  // leaf rows and the column would look ragged.
  //
  // textSlack absorbs sub-pixel differences between the measured advance width
  // and what the painter draws.
  const double textSlack = 4;
  final inner = metrics.boxPadding * 2;
  final maxAutoWidth = math.max(
    metrics.boxMinWidth,
    AppMetrics.boxAutoMaxWidth,
  );
  var widest =
      _measureTitleWidth(node, metrics.titleFontSize, measureBoldText) +
      math.max(metrics.boxPadding, _statusTitleInset) * 2 +
      textSlack;

  // The box header also shows the node's own time window, left-aligned on a
  // caption line under the title.
  final ownRange = node.timeRangeLabel;
  if (ownRange != null) {
    widest = math.max(
      widest,
      measureText(ownRange, metrics.captionFontSize) + inner + textSlack,
    );
  }
  if (metrics.entryWidth case final entryWidth? when children.isNotEmpty) {
    return math.max(
      clampDouble(widest, metrics.boxMinWidth, maxAutoWidth),
      entryWidth + inner,
    );
  }
  for (final child in children) {
    widest = math.max(
      widest,
      _measureTitleWidth(child, metrics.titleFontSize, measureText) +
          inner +
          metrics.entryTitleInset * 2 +
          textSlack,
    );

    final caption = _captionWidthFor(child, metrics, measureText);
    widest = math.max(widest, caption + inner + metrics.boxPadding + textSlack);
  }
  return clampDouble(widest, metrics.boxMinWidth, maxAutoWidth);
}

_RowContent _measureRow(
  TaskNode node,
  double width,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
) {
  final title = _wrapLines(
    node.titleLines,
    width - metrics.entryTitleInset * 2 - 4,
    metrics.titleFontSize,
    measureText,
  );
  final range = node.timeRangeLabel;
  final captionWidth = width - metrics.boxPadding - 4;
  final separate =
      range != null &&
      _captionWidthFor(node, metrics, measureText) > captionWidth;
  final time = range == null
      ? const <String>[]
      : separate
      ? _wrapLines([range], captionWidth, metrics.captionFontSize, measureText)
      : [range];
  return (
    titleLines: title,
    timeLines: time,
    timeOnSeparateLines: separate,
    height:
        math.max(metrics.entryHeight, _titleHeight(title, metrics) + 8) +
        (1 + (separate ? time.length : 0)) * metrics.subLineHeight,
  );
}

double _entryWidth(double boxWidth, OutlineMetrics metrics) {
  final inner = boxWidth - metrics.boxPadding * 2;
  return math.min(metrics.entryWidth ?? inner, inner);
}

/// Measures the sub-tree rooted at [node].
///
/// Rows keep their compact height. Child sub-trees are positioned in two
/// passes so they stay near their row without ever overlapping:
///
/// 1. Forward pass: every child is placed at its ideal row-aligned position, or
///    pushed down just enough to clear the previous one.
/// 2. Backward pass: each child is pulled back up as far as the next sibling
///    allows, which closes the gaps the forward pass left behind.
List<TaskNode> _layoutChildren(TaskNode node, String? excludedEntryId) {
  if (excludedEntryId == null) {
    return node.children;
  }
  return node.children.where((child) => child.id != excludedEntryId).toList();
}

typedef _BoxHeader = ({
  double width,
  double height,
  List<String> title,
  List<String> time,
});

_BoxHeader _measureBoxHeader(
  TaskNode node,
  List<TaskNode> children,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
  TextWidthMeasurer measureBoldText,
) {
  final width =
      metrics.boxWidth ??
      _boxWidthFor(node, children, metrics, measureText, measureBoldText);
  final title = _wrapLines(
    node.titleLines,
    width - math.max(metrics.boxPadding, _statusTitleInset) * 2 - 4,
    metrics.titleFontSize,
    measureBoldText,
  );
  final ownRange = node.timeRangeLabel;
  final time = ownRange == null
      ? const <String>[]
      : _wrapLines(
          [ownRange],
          width - metrics.boxPadding * 2 - 4,
          metrics.captionFontSize,
          measureText,
        );
  final headerHeight = math.max(
    metrics.headerHeight,
    _titleHeight(title, metrics) + 12 + time.length * metrics.subLineHeight,
  );
  return (width: width, height: headerHeight, title: title, time: time);
}

_SubtreeGeometry _measureSubtree(
  TaskNode node,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
  TextWidthMeasurer measureBoldText,
  String? excludedEntryId,
) {
  final children = _layoutChildren(node, excludedEntryId);
  final header = _measureBoxHeader(
    node,
    children,
    metrics,
    measureText,
    measureBoldText,
  );
  final (:width, height: headerHeight, :title, :time) = header;
  // A collapsed box keeps its frame but drops its contents, so it measures like
  // a leaf: header plus padding, no rows.
  if (children.isEmpty || node.collapsed) {
    final height = headerHeight + metrics.boxPadding * 2;
    return _SubtreeGeometry(
      width: width,
      boxTop: 0,
      boxHeight: height,
      subtreeHeight: height,
      headerHeight: headerHeight,
      titleLines: title,
      timeLines: time,
      rows: const [],
      rowCenters: const [],
      childGeometries: const [],
      childTops: const [],
    );
  }

  final entryWidth = _entryWidth(width, metrics);
  final rows = [
    for (final child in children)
      _measureRow(child, entryWidth, metrics, measureText),
  ];

  // Rows are laid out relative to the box top, which is temporarily 0.
  final localRowCenters = <double>[];
  var cursor = headerHeight + metrics.boxPadding;
  for (var i = 0; i < children.length; i++) {
    localRowCenters.add(cursor + rows[i].height / 2);
    cursor += rows[i].height + metrics.entryGap;
  }
  final boxHeight = cursor - metrics.entryGap + metrics.boxPadding;

  // A collapsed task takes its box, and everything below it, off the canvas —
  // whether or not it has children. Only the row in the parent remains, with
  // the chevron pointing right; that row is what expands it again.
  final childGeometries = <_SubtreeGeometry?>[];
  for (final child in children) {
    childGeometries.add(
      child.collapsed
          ? null
          : _measureSubtree(
              child,
              metrics,
              measureText,
              measureBoldText,
              excludedEntryId,
            ),
    );
  }

  // Pass 1: place each child near its row, pushing down to avoid overlaps.
  final childTops = List<double>.filled(children.length, 0);
  var forwardCursor = double.negativeInfinity;
  for (var i = 0; i < children.length; i++) {
    final geometry = childGeometries[i];
    if (geometry == null) {
      continue;
    }
    final idealTop = localRowCenters[i] - geometry.boxCenterOffset;
    final top = math.max(idealTop, forwardCursor);
    childTops[i] = top;
    forwardCursor = top + geometry.subtreeHeight + metrics.subtreeGap;
  }

  // Pass 2: pull children back up towards their ideal position, bounded by the
  // next sibling. This keeps the group tight without ever overlapping.
  var nextTop = double.infinity;
  for (var i = children.length - 1; i >= 0; i--) {
    final geometry = childGeometries[i];
    if (geometry == null) {
      continue;
    }
    final limit = nextTop - metrics.subtreeGap - geometry.subtreeHeight;
    if (limit < childTops[i]) {
      childTops[i] = limit;
    }
    nextTop = childTops[i];
  }

  // Centre the whole group of child boxes on this box, rather than letting the
  // group start at the first row and grow downwards. Without this the parent
  // always sits at the top of its children: a tall child column hangs below a
  // short parent instead of balancing around it.
  //
  // No visible child means nothing to centre, so the box keeps its own extent.
  var childTopBound = double.infinity;
  var childBottomBound = double.negativeInfinity;
  for (var i = 0; i < children.length; i++) {
    final geometry = childGeometries[i];
    if (geometry == null) {
      continue;
    }
    childTopBound = math.min(childTopBound, childTops[i]);
    childBottomBound = math.max(
      childBottomBound,
      childTops[i] + geometry.subtreeHeight,
    );
  }
  if (childTopBound.isFinite && childBottomBound.isFinite) {
    // Shift every child so the group's centre matches the box's centre.
    final groupCentre = (childTopBound + childBottomBound) / 2;
    final shift = boxHeight / 2 - groupCentre;
    for (var i = 0; i < childTops.length; i++) {
      if (childGeometries[i] != null) {
        childTops[i] += shift;
      }
    }
    childTopBound += shift;
    childBottomBound += shift;
  }

  // The child sub-trees may extend above or below the parent box; the sub-tree
  // extent is the union of both.
  final topBound = math.min(0.0, childTopBound);
  final bottomBound = math.max(boxHeight, childBottomBound);

  return _SubtreeGeometry(
    width: width,
    boxTop: -topBound,
    boxHeight: boxHeight,
    subtreeHeight: bottomBound - topBound,
    headerHeight: headerHeight,
    titleLines: title,
    timeLines: time,
    rows: rows,
    rowCenters: <double>[
      for (final center in localRowCenters) center - topBound,
    ],
    childGeometries: childGeometries,
    childTops: <double>[for (final top in childTops) top - topBound],
  );
}

/// Computes where each depth's left edge sits.
///
/// Depth 0 starts at the origin. Every deeper column starts after the widest
/// box of the previous depth plus the fixed connector gap.
List<double> _columnLefts(
  _SubtreeGeometry rootGeometry,
  OutlineMetrics metrics,
) {
  final widths = <double>[];
  void measure(_SubtreeGeometry geometry, int depth) {
    if (depth == widths.length) {
      widths.add(geometry.width);
    } else {
      widths[depth] = math.max(widths[depth], geometry.width);
    }
    for (final child in geometry.childGeometries) {
      if (child != null) {
        measure(child, depth + 1);
      }
    }
  }

  measure(rootGeometry, 0);
  final lefts = <double>[0];
  for (var depth = 1; depth < widths.length; depth++) {
    lefts.add(lefts.last + widths[depth - 1] + metrics.columnGap);
  }
  return lefts;
}

/// Computes the outline layout for [root].
OutlineLayout computeOutlineLayout(
  TaskNode root, {
  required TextWidthMeasurer measureText,
  TextWidthMeasurer? measureBoldText,
  OutlineMetrics metrics = const OutlineMetrics(),
  Iterable<TaskNode> dependencies = const <TaskNode>[],
  String? excludedEntryId,
}) {
  final boxes = <OutlineBox>[];
  final measureHeader = measureBoldText ?? measureText;
  final rootGeometry = _measureSubtree(
    root,
    metrics,
    measureText,
    measureHeader,
    excludedEntryId,
  );

  // Every box at the same depth starts at the same x so the columns line up.
  // Without this each child column is placed after its own parent, and since
  // sibling parents differ in width the next column starts at a different x
  // for each of them.
  final columnLeft = _columnLefts(rootGeometry, metrics);

  void place(
    TaskNode node,
    _SubtreeGeometry geometry,
    Offset subtreeTopLeft,
    int depth,
    TaskTimeRange parentTimeRange,
  ) {
    final rect = Rect.fromLTWH(
      subtreeTopLeft.dx,
      subtreeTopLeft.dy + geometry.boxTop,
      geometry.width,
      geometry.boxHeight,
    );
    final timeRange = node.timeRange.withFallback(parentTimeRange);
    final box = OutlineBox(
      node: node,
      rect: rect,
      depth: depth,
      effectiveTimeRange: timeRange,
      titleLines: geometry.titleLines,
      timeLines: geometry.timeLines,
    );
    box.headerHeightOffset = geometry.headerHeight;
    boxes.add(box);

    final rowWidth = _entryWidth(rect.width, metrics);
    final rowLeft = rect.center.dx - rowWidth / 2;
    final children = _layoutChildren(node, excludedEntryId);

    for (var i = 0; i < geometry.rows.length; i++) {
      final child = children[i];
      final row = geometry.rows[i];
      final rowHeight = row.height;
      final centerY = subtreeTopLeft.dy + geometry.rowCenters[i];
      final rowRect = Rect.fromLTWH(
        rowLeft,
        centerY - rowHeight / 2,
        rowWidth,
        rowHeight,
      );

      // Symmetric inset on both sides so centred text stays centred. The
      // collapse toggle is painted over the right inset, not carved out of the
      // text area, otherwise rows with children would look offset next to leaf
      // rows in the same box.
      final titleRect = Rect.fromLTWH(
        rowLeft + metrics.entryTitleInset,
        rowRect.top,
        rowWidth - metrics.entryTitleInset * 2,
        rowHeight,
      );

      final childGeometry = geometry.childGeometries[i];

      box.entries.add(
        OutlineEntry(
          node: child,
          effectiveTimeRange: child.timeRange.withFallback(timeRange),
          index: excludedEntryId == null ? i : node.children.indexOf(child),
          rect: rowRect,
          titleRect: titleRect,
          titleLines: row.titleLines,
          timeLines: row.timeLines,
          timeOnSeparateLines: row.timeOnSeparateLines,
          hasSubLine: true,
          // Every task can be collapsed or expanded through its chevron.
          collapsible: true,
          childBoxId: childGeometry == null ? null : child.id,
        ),
      );

      if (childGeometry != null) {
        place(
          child,
          childGeometry,
          Offset(
            columnLeft[depth + 1],
            subtreeTopLeft.dy + geometry.childTops[i],
          ),
          depth + 1,
          timeRange,
        );
      }
    }
  }

  place(root, rootGeometry, Offset.zero, 0, const TaskTimeRange());

  final dependencyBoxes = _placeDependencies(
    dependencies,
    boxes.first.rect,
    metrics,
    measureText,
    measureHeader,
  );

  // Normalise the drawing so it starts at the padding offset.
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = -double.infinity;
  var maxY = -double.infinity;
  final bounds = <Rect>[
    for (final box in boxes) box.rect,
    for (final box in dependencyBoxes) box.rect,
  ];
  for (final rect in bounds) {
    minX = math.min(minX, rect.left);
    minY = math.min(minY, rect.top);
    maxX = math.max(maxX, rect.right);
    maxY = math.max(maxY, rect.bottom);
  }
  final shift = Offset(
    metrics.horizontalPadding - minX,
    metrics.verticalPadding - minY,
  );

  final shiftedBoxes = <OutlineBox>[];
  final boxesById = <String, OutlineBox>{};
  final entriesById = <String, OutlineEntry>{};

  for (final box in boxes) {
    final shifted = OutlineBox(
      node: box.node,
      rect: box.rect.shift(shift),
      depth: box.depth,
      effectiveTimeRange: box.effectiveTimeRange,
      titleLines: box.titleLines,
      timeLines: box.timeLines,
    );
    shifted.headerHeightOffset = box.headerHeightOffset;
    shiftedBoxes.add(shifted);
    boxesById[shifted.id] = shifted;
  }

  for (final box in boxes) {
    final moved = boxesById[box.id]!;
    for (final entry in box.entries) {
      final movedEntry = OutlineEntry(
        node: entry.node,
        effectiveTimeRange: entry.effectiveTimeRange,
        index: entry.index,
        rect: entry.rect.shift(shift),
        titleRect: entry.titleRect.shift(shift),
        titleLines: entry.titleLines,
        timeLines: entry.timeLines,
        timeOnSeparateLines: entry.timeOnSeparateLines,
        hasSubLine: entry.hasSubLine,
        collapsible: entry.collapsible,
        childBoxId: entry.childBoxId,
      );
      moved.entries.add(movedEntry);
      entriesById[movedEntry.id] = movedEntry;
    }
  }

  final shiftedDependencies = <OutlineDependency>[
    for (final box in dependencyBoxes)
      OutlineDependency(box.node, box.rect.shift(shift), box.titleLines),
  ];
  final connectors = <OutlineConnectorGroup>[
    if (shiftedDependencies.isNotEmpty)
      OutlineConnectorGroup(shiftedBoxes.first.rect.centerLeft, <Offset>[
        for (final box in shiftedDependencies) box.rect.centerRight,
      ]),
  ];
  for (final box in shiftedBoxes) {
    final tips = <Offset>[
      for (final entry in box.entries)
        if (entry.hasChildBox) boxesById[entry.childBoxId]!.rect.centerLeft,
    ];
    if (tips.isNotEmpty) {
      connectors.add(OutlineConnectorGroup(box.rect.centerRight, tips));
    }
  }

  return OutlineLayout(
    boxes: shiftedBoxes,
    size: Size(
      maxX - minX + metrics.horizontalPadding * 2,
      maxY - minY + metrics.verticalPadding * 2,
    ),
    boxesById: boxesById,
    entriesById: entriesById,
    metrics: metrics,
    dependencies: shiftedDependencies,
    connectors: connectors,
  );
}

List<OutlineDependency> _placeDependencies(
  Iterable<TaskNode> nodes,
  Rect mainRect,
  OutlineMetrics metrics,
  TextWidthMeasurer measureText,
  TextWidthMeasurer measureBoldText,
) {
  final boxes = <OutlineDependency>[];
  final right = mainRect.left - metrics.columnGap;
  var top = 0.0;
  for (final node in nodes) {
    final header = _measureBoxHeader(
      node,
      const [],
      metrics,
      measureText,
      measureBoldText,
    );
    final height = header.height + metrics.boxPadding * 2;
    final rect = Rect.fromLTWH(right - header.width, top, header.width, height);
    boxes.add(OutlineDependency(node, rect, header.title));
    top += height + metrics.subtreeGap;
  }
  final offsetY = mainRect.center.dy - (top - metrics.subtreeGap) / 2;
  return [
    for (final box in boxes)
      OutlineDependency(
        box.node,
        box.rect.translate(0, offsetY),
        box.titleLines,
      ),
  ];
}
