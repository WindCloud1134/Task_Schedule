import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';

/// Deterministic text measurement: one unit of width per character.
double fakeMeasure(String text, double fontSize) =>
    text.length * fontSize * 0.6;

TaskNode node(String id, String title, {List<TaskNode> children = const []}) {
  return TaskNode(id: id, title: title, children: children.toList());
}

void main() {
  group('OutlineLayout', () {
    test(
      'fixed widths wrap titles and reserve separate time caption lines',
      () {
        final title = 'W' * 58;
        final child = node('child', title)
          ..start = DateTime(2000, 11, 14, 22, 8)
          ..end = DateTime(2000, 11, 15, 22, 8);
        final root = node('root', title, children: [child]);
        final layout = computeOutlineLayout(
          root,
          metrics: const OutlineMetrics(boxWidth: 180, entryWidth: 150),
          measureText: fakeMeasure,
          dependencies: [node('dep', title)],
        );
        final box = layout.boxesById[root.id]!;
        final entry = layout.entriesById[child.id]!;
        expect(box.rect.width, 180);
        expect(entry.rect.width, 150);
        expect(layout.dependencies.single.rect.width, 180);
        for (final lines in [
          box.titleLines,
          entry.titleLines,
          layout.dependencies.single.titleLines,
        ]) {
          expect(lines.length, greaterThan(root.titleLines.length));
          expect(lines.join(), title);
        }
        expect(entry.timeOnSeparateLines, isTrue);
        expect(entry.timeLines.join(' '), child.timeRangeLabel);
        expect(entry.captionLineCount, 1 + entry.timeLines.length);
        for (final line in entry.titleLines) {
          expect(
            fakeMeasure(line, layout.metrics.titleFontSize),
            lessThanOrEqualTo(entry.titleRect.width),
          );
        }
      },
    );

    test('a leaf-only main task gets one box sized to its header', () {
      final layout = computeOutlineLayout(
        node('main', 'Main'),
        measureText: fakeMeasure,
      );
      expect(layout.boxes, hasLength(1));
      const metrics = OutlineMetrics();
      expect(
        layout.boxes.single.rect.height,
        metrics.headerHeight + metrics.boxPadding * 2,
      );
    });

    test('RelTask previews use the same dimensions as task headers', () {
      for (final metrics in [
        const OutlineMetrics(),
        const OutlineMetrics(boxWidth: 180),
      ]) {
        final related = node(
          'rel',
          'Related Task',
          children: [node('child', 'Child')],
        );
        final long = node('long', 'W' * kMaxTitleLength);
        final layout = computeOutlineLayout(
          node('main', 'Main'),
          metrics: metrics,
          measureText: fakeMeasure,
          dependencies: [related, long],
        );
        final normal = layout.boxes.single.rect;
        final shortPreview = layout.dependencies.first.rect;
        expect(shortPreview.width, closeTo(normal.width, 0.001));
        expect(shortPreview.height, closeTo(normal.height, 0.001));
        final longTask = computeOutlineLayout(
          long,
          metrics: metrics,
          measureText: fakeMeasure,
        );
        final preview = layout.dependencies.last;
        final longBox = longTask.boxes.single.rect;
        expect(preview.rect.width, closeTo(longBox.width, 0.001));
        expect(preview.rect.height, closeTo(longBox.height, 0.001));
        expect(preview.rect.right, closeTo(shortPreview.right, 0.001));
        expect(
          preview.titleRect(metrics).height,
          greaterThanOrEqualTo(
            preview.titleLines.length * metrics.titleLineHeight,
          ),
        );
      }
    });

    test(
      'dependency previews form a centred column clear of the task tree',
      () {
        final layout = computeOutlineLayout(
          node('main', 'Main', children: [node('child', 'Child')]),
          measureText: fakeMeasure,
          dependencies: [
            node('first', 'First'),
            node(
              'second',
              'W' * kMaxTitleLength,
              children: [
                node('a', 'A', children: [node('nested', 'Nested')]),
              ],
            ),
            node('third', 'Third'),
          ],
        );
        final main = layout.boxesById['main']!.rect;
        final previews = layout.dependencies;
        final column = previews.first.rect.expandToInclude(previews.last.rect);

        expect(previews.map((preview) => preview.node.id), [
          'first',
          'second',
          'third',
        ]);
        expect(
          main.left - column.right,
          closeTo(layout.metrics.columnGap, 0.001),
        );
        expect(column.center.dy, closeTo(main.center.dy, 0.001));
        expect(column.top, greaterThanOrEqualTo(0));
        expect(column.bottom, lessThanOrEqualTo(layout.size.height));
        expect(
          previews.map((preview) => directSubtaskCountLabel(preview.node)),
          ['0 subtasks', '1 subtask', '0 subtasks'],
        );
        for (final preview in previews) {
          final countRect = preview.countRect(layout.metrics);
          expect(countRect.left, preview.rect.left + layout.metrics.boxPadding);
          expect(countRect.top, preview.titleRect(layout.metrics).bottom);
        }
        for (var i = 1; i < previews.length; i++) {
          expect(
            previews[i].rect.top - previews[i - 1].rect.bottom,
            closeTo(layout.metrics.subtreeGap, 0.001),
          );
        }
        expect(previews[1].rect.height, greaterThan(previews[0].rect.height));
        expect(layout.boxesById.keys, unorderedEquals(['main', 'child']));
      },
    );

    test('a box grows with its number of children', () {
      final one = computeOutlineLayout(
        node('main', 'Main', children: [node('a', 'A')]),
        measureText: fakeMeasure,
      );
      final three = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [node('a', 'A'), node('b', 'B'), node('c', 'C')],
        ),
        measureText: fakeMeasure,
      );
      const metrics = OutlineMetrics();
      // Every row carries the caption line, so each child adds the same height.
      final step =
          metrics.entryHeight + metrics.subLineHeight + metrics.entryGap;
      expect(
        three.boxes.first.rect.height - one.boxes.first.rect.height,
        closeTo(step * 2, 0.001),
      );
    });

    test('children with children produce a box to the right', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
            node('b', 'B'),
          ],
        ),
        measureText: fakeMeasure,
      );
      // Every task has a box, leaf or not.
      expect(layout.boxesById.keys, containsAll(<String>['main', 'a', 'b']));
      final parent = layout.boxesById['main']!;
      final child = layout.boxesById['a']!;
      expect(child.rect.left, greaterThan(parent.rect.right));
      expect(layout.boxesById['b']!.entries, isEmpty);
    });

    test('the child group is centred on the parent box', () {
      // The whole column of child boxes balances around the parent instead of
      // starting at its top and hanging downwards.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
            node('b', 'B', children: [node('b1', 'B1')]),
            node('c', 'C'),
          ],
        ),
        measureText: fakeMeasure,
      );
      final parent = layout.boxesById['main']!;

      // The group is every child box at this depth, leaves included.
      var groupTop = double.infinity;
      var groupBottom = double.negativeInfinity;
      for (final id in <String>['a', 'b', 'c']) {
        final rect = layout.boxesById[id]!.rect;
        if (rect.top < groupTop) groupTop = rect.top;
        if (rect.bottom > groupBottom) groupBottom = rect.bottom;
      }
      expect(
        (groupTop + groupBottom) / 2,
        closeTo(parent.rect.center.dy, 0.5),
        reason: 'the child column must be vertically centred on the parent',
      );
    });

    test('entries with children reserve space for the collapse button', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      final entry = layout.entriesById['a']!;
      expect(entry.hasSubLine, isTrue);
      expect(entry.titleRect.width, lessThan(entry.rect.width));
      final button = entry.collapseButtonRect(layout.metrics);
      expect(button, isNotNull);
      expect(entry.rect.right - button!.right, closeTo(4, 0.001));
      // The toggle overlays the right inset instead of shrinking the text
      // area, so on both sides of the title the gap is the same.
      expect(
        entry.titleRect.left - entry.rect.left,
        closeTo(entry.rect.right - entry.titleRect.right, 0.001),
      );
    });

    test('titles leave a symmetric gap on both sides of the row', () {
      // Centred titles only look aligned when the inset is the same on both
      // sides; an asymmetric inset is what made rows with children look
      // shifted next to leaf rows.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'Has children', children: [node('a1', 'A1')]),
            node('b', 'Leaf'),
          ],
        ),
        measureText: fakeMeasure,
      );

      for (final id in <String>['a', 'b']) {
        final entry = layout.entriesById[id]!;
        final leftGap = entry.titleRect.left - entry.rect.left;
        final rightGap = entry.rect.right - entry.titleRect.right;
        expect(leftGap, closeTo(rightGap, 0.001), reason: 'entry $id');
        expect(leftGap, greaterThan(0));
      }
    });

    test('every entry exposes a collapse button', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('a', 'A')]),
        measureText: fakeMeasure,
      );
      final entry = layout.entriesById['a']!;
      expect(
        entry.hasSubLine,
        isTrue,
        reason: 'even a childless task shows "0 subtasks"',
      );
      expect(
        entry.collapseButtonRect(layout.metrics),
        isNotNull,
        reason: 'a leaf can still be collapsed, so it keeps its chevron',
      );
      expect(entry.collapsible, isTrue);
    });

    test('deeper levels are placed further right than shallower ones', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node(
              'a',
              'A',
              children: [
                node('a1', 'A1', children: [node('a11', 'A11')]),
              ],
            ),
          ],
        ),
        measureText: fakeMeasure,
      );
      expect(layout.boxesById['main']!.depth, 0);
      expect(layout.boxesById['a']!.depth, 1);
      expect(layout.boxesById['a1']!.depth, 2);
      expect(
        layout.boxesById['main']!.rect.right,
        lessThan(layout.boxesById['a']!.rect.left),
      );
      expect(
        layout.boxesById['a']!.rect.right,
        lessThan(layout.boxesById['a1']!.rect.left),
      );
    });

    test('the drawing is normalised to the padding origin', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('a', 'A')]),
        measureText: fakeMeasure,
      );
      var minX = double.infinity;
      var minY = double.infinity;
      for (final box in layout.boxes) {
        if (box.rect.left < minX) minX = box.rect.left;
        if (box.rect.top < minY) minY = box.rect.top;
      }
      expect(minX, closeTo(layout.metrics.horizontalPadding, 0.001));
      expect(minY, closeTo(layout.metrics.verticalPadding, 0.001));
    });

    test('the layout size contains every box', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
            node('b', 'B', children: [node('b1', 'B1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      for (final box in layout.boxes) {
        expect(box.rect.right, lessThanOrEqualTo(layout.size.width));
        expect(box.rect.bottom, lessThanOrEqualTo(layout.size.height));
        expect(box.rect.left, greaterThanOrEqualTo(0));
        expect(box.rect.top, greaterThanOrEqualTo(0));
      }
    });

    test('box width grows with long titles and stays above the minimum', () {
      final short = computeOutlineLayout(
        node('main', 'M'),
        measureText: fakeMeasure,
      );
      final long = computeOutlineLayout(
        node(
          'main',
          'M',
          children: [
            node('a', 'A very long title that needs a lot of room indeed'),
          ],
        ),
        measureText: fakeMeasure,
      );
      expect(short.boxes.first.rect.width, OutlineMetrics().boxMinWidth);
      expect(
        long.boxes.first.rect.width,
        greaterThan(short.boxes.first.rect.width),
      );
    });

    test('collapsing a leaf hides its box too', () {
      // Collapsing always removes the box, children or not. The row in the
      // parent keeps a chevron, so the task can be expanded again.
      final leaf = node('leaf', 'Leaf');
      leaf.collapsed = true;
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [leaf]),
        measureText: fakeMeasure,
      );
      expect(layout.boxesById.containsKey('leaf'), isFalse);
      final entry = layout.entriesById['leaf']!;
      expect(entry.childBoxId, isNull);
      expect(entry.collapseButtonRect(layout.metrics), isNotNull);
    });

    test('an expanded leaf shows its box', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('leaf', 'Leaf')]),
        measureText: fakeMeasure,
      );
      final box = layout.boxesById['leaf'];
      expect(box, isNotNull);
      expect(box!.entries, isEmpty);
      expect(layout.entriesById['leaf']!.childBoxId, 'leaf');
    });

    test('a collapsed node hides its box and its subtree', () {
      // Collapsing removes the box from the canvas; only the row in the parent
      // remains, and its chevron points right.
      final child = node('a', 'A', children: [node('a1', 'A1')]);
      child.collapsed = true;
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [child]),
        measureText: fakeMeasure,
      );
      expect(layout.boxesById.containsKey('a'), isFalse);
      expect(layout.boxesById.containsKey('a1'), isFalse);
      expect(layout.entriesById['a']!.hasSubLine, isTrue);
      expect(layout.entriesById['a']!.childBoxId, isNull);
    });

    test('a leaf task still gets its own empty box', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('leaf', 'Leaf')]),
        measureText: fakeMeasure,
      );
      final leafBox = layout.boxesById['leaf'];
      expect(
        leafBox,
        isNotNull,
        reason: 'an entry always references a task, and a task has a box',
      );
      expect(leafBox!.entries, isEmpty);
      expect(layout.entriesById['leaf']!.childBoxId, 'leaf');
    });

    test('sibling sub-trees never overlap vertically', () {
      // Two adjacent entries that both have children: their boxes are taller
      // than the rows, so centring them naively used to make them overlap.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
            node('b', 'B', children: [node('b1', 'B1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      final a = layout.boxesById['a']!;
      final b = layout.boxesById['b']!;
      expect(a.rect.bottom, lessThanOrEqualTo(b.rect.top + 0.001));
    });

    test('boxes never overlap across a deep sibling chain', () {
      // Mirrors the reported bug: a chain of single-child sub-trees, each with
      // a several-entry sibling, at increasing depth.
      TaskNode chain(int depth, String prefix) {
        if (depth == 0) {
          return node('$prefix-leaf', '$prefix leaf');
        }
        return node(
          '$prefix-$depth',
          'Task $prefix $depth',
          children: [
            chain(depth - 1, prefix),
            node('$prefix-x$depth', 'Side $prefix $depth'),
            node('$prefix-y$depth', 'Side2 $prefix $depth'),
          ],
        );
      }

      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [chain(3, 'A'), chain(3, 'B'), chain(3, 'C')],
        ),
        measureText: fakeMeasure,
      );

      final rects = layout.boxes.map((box) => box.rect).toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          final overlap = rects[i].intersect(rects[j]);
          final overlapsProperly =
              overlap.width > 0.001 && overlap.height > 0.001;
          expect(
            overlapsProperly,
            isFalse,
            reason:
                'boxes ${layout.boxes[i].id} and ${layout.boxes[j].id} '
                'overlap: ${rects[i]} vs ${rects[j]}',
          );
        }
      }
    });

    test('row heights stay compact regardless of sub-tree size', () {
      // Compact rows are what keeps the diagram tight when zoomed out.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1'), node('a2', 'A2')]),
            node('b', 'B'),
          ],
        ),
        measureText: fakeMeasure,
      );
      const metrics = OutlineMetrics();
      final withChildren = layout.entriesById['a']!;
      final leaf = layout.entriesById['b']!;
      expect(
        withChildren.rect.height,
        metrics.entryHeight + metrics.subLineHeight,
      );
      expect(
        leaf.rect.height,
        metrics.entryHeight + metrics.subLineHeight,
        reason: 'leaves show the caption too',
      );
      // The gap between consecutive rows is the plain entry gap, not a band.
      expect(
        leaf.rect.top - withChildren.rect.bottom,
        closeTo(metrics.entryGap, 0.001),
      );
    });

    test('a taller child column pushes the parent down, not up', () {
      // The parent is centred against its children, so a child that is much
      // taller than the parent extends above *and* below it.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node(
              'a',
              'A',
              children: [
                node('a1', 'A1'),
                node('a2', 'A2'),
                node('a3', 'A3'),
                node('a4', 'A4'),
              ],
            ),
          ],
        ),
        measureText: fakeMeasure,
      );
      final parent = layout.boxesById['main']!;
      final child = layout.boxesById['a']!;
      expect(child.rect.top, lessThan(parent.rect.top));
      expect(child.rect.bottom, greaterThan(parent.rect.bottom));
      expect(child.rect.center.dy, closeTo(parent.rect.center.dy, 0.5));
    });

    test('a crowded sibling pushes the box down but keeps a gap', () {
      // Two adjacent entries that both have children cannot both be centred on
      // their rows; the second one moves down, leaving a visible gap.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [node('a1', 'A1')]),
            node('b', 'B', children: [node('b1', 'B1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      final a = layout.boxesById['a']!;
      final b = layout.boxesById['b']!;
      final gap = b.rect.top - a.rect.bottom;
      expect(gap, closeTo(layout.metrics.subtreeGap, 0.001));
      // The entry rows themselves are unaffected and stay compact.
      final entryB = layout.entriesById['b']!;
      expect(
        entryB.rect.top,
        greaterThan(layout.entriesById['a']!.rect.bottom),
      );
    });

    test('a box taller than the group fits without pushing the next up', () {
      // The backward pass may not pull a child above its ideal row.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node(
              'a',
              'A',
              children: [node('a1', 'A1'), node('a2', 'A2'), node('a3', 'A3')],
            ),
            node('b', 'B', children: [node('b1', 'B1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      final a = layout.boxesById['a']!;
      final b = layout.boxesById['b']!;
      expect(b.rect.top, greaterThan(a.rect.bottom));
      expect(
        b.rect.top - a.rect.bottom,
        greaterThanOrEqualTo(layout.metrics.subtreeGap - 0.001),
      );
    });

    test('produces no rects with negative size', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('a', 'A')]),
        measureText: fakeMeasure,
      );
      for (final box in layout.boxes) {
        expect(box.rect.width, greaterThan(0));
        expect(box.rect.height, greaterThan(0));
      }
      expect(layout.size, isNot(const Size(0, 0)));
    });
  });

  test('the collapse hit area is comfortably larger than the glyph', () {
    // A 24px target flush against the row edge is easy to miss; the hit rect
    // spans the row height and adds slop to the left.
    final layout = computeOutlineLayout(
      node(
        'main',
        'Main',
        children: [
          node('a', 'A', children: [node('a1', 'A1')]),
        ],
      ),
      measureText: fakeMeasure,
    );
    final entry = layout.entriesById['a']!;
    final hit = entry.collapseButtonRect(layout.metrics)!;

    expect(hit.height, closeTo(entry.rect.height, 0.001));
    expect(
      hit.width,
      greaterThan(layout.metrics.collapseButtonWidth),
      reason: 'the hit area should extend past the 24px glyph',
    );
    // It stays inside the row.
    expect(hit.right, lessThanOrEqualTo(entry.rect.right));
    expect(hit.left, greaterThan(entry.rect.left));
  });

  test('entry titles use the full row when there is no visible caption', () {
    final dated = node('dated', 'Dated')..start = DateTime(2026, 12, 10);
    final layout = computeOutlineLayout(
      node(
        'main',
        'Main',
        children: [
          node('leaf', 'Leaf'),
          dated,
          node('parent', 'Parent', children: [node('child', 'Child')]),
        ],
      ),
      measureText: fakeMeasure,
    );
    final entry = layout.entriesById['leaf']!;
    const metrics = OutlineMetrics();
    expect(entry.hasSubLine, isTrue);
    expect(
      entry.rect.height,
      closeTo(
        math.max(metrics.entryHeight, metrics.titleLineHeight + 8) +
            metrics.subLineHeight,
        0.001,
      ),
    );
    expect(
      entry.titleTextRect(metrics).center.dy,
      lessThan(entry.rect.center.dy),
    );
    expect(
      entry.titleTextRect(metrics, hideEmptyCounts: true).center.dy,
      entry.rect.center.dy,
    );
    for (final id in ['dated', 'parent']) {
      final withCaption = layout.entriesById[id]!;
      expect(
        withCaption.titleTextRect(metrics, hideEmptyCounts: true),
        withCaption.titleTextRect(metrics),
      );
      expect(
        withCaption.titleTextRect(metrics, showMetadata: false).center.dy,
        withCaption.rect.center.dy,
      );
    }
  });

  group('Title wrapping in layout', () {
    test('long Chinese titles wrap within the automatic box-width limit', () {
      final title = '中文任务标题' * 10;
      double measure(String text, double size) => text.runes.fold(
        0.0,
        (width, rune) => width + (rune > 127 ? size : size * 0.6),
      );
      final layout = computeOutlineLayout(
        node('main', title, children: [node('child', title)]),
        dependencies: [node('dependency', title)],
        measureText: measure,
      );
      final main = layout.boxes.first;
      final child = layout.entriesById['child']!;
      final dependency = layout.dependencies.single;
      expect(main.rect.width, 360);
      expect(dependency.rect.width, 360);
      for (final (lines, area) in [
        (main.titleLines, main.titleRect(layout.metrics)),
        (child.titleLines, child.titleTextRect(layout.metrics)),
        (dependency.titleLines, dependency.titleRect(layout.metrics)),
      ]) {
        expect(lines.length, greaterThan(2));
        expect(lines.join(), title);
        for (final line in lines) {
          expect(
            measure(line, layout.metrics.titleFontSize),
            lessThanOrEqualTo(area.width),
          );
        }
      }
    });

    test('a long title grows the box taller, not wider', () {
      final short = computeOutlineLayout(
        node('main', 'M' * 10),
        measureText: fakeMeasure,
      );
      final long = computeOutlineLayout(
        node('main', 'M' * 64),
        measureText: fakeMeasure,
      );
      const metrics = OutlineMetrics();
      // Width is driven by one wrapped line (32 chars), not by 64. The layout
      // adds a fixed slack on top of the measured text, so compare against the
      // one-line width of the same text.
      final oneLineWidth = computeOutlineLayout(
        node('main', 'M' * kTitleWrapLength),
        measureText: fakeMeasure,
      ).boxes.single.rect.width;
      expect(long.boxes.single.rect.width, closeTo(oneLineWidth, 0.001));
      expect(long.boxes.single.rect.width, lessThan(fakeMeasure('M' * 64, 14)));
      // The header reserves two lines of title.
      expect(
        long.boxes.single.headerHeightOffset,
        greaterThanOrEqualTo(metrics.titleLineHeight * 2),
      );
      expect(
        long.boxes.single.rect.height,
        greaterThan(short.boxes.single.rect.height),
      );
    });

    test('a wrapped entry row becomes taller than a plain one', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('a', 'A' * 64), node('b', 'B')]),
        measureText: fakeMeasure,
      );
      const metrics = OutlineMetrics();
      expect(
        layout.entriesById['a']!.rect.height,
        greaterThan(layout.entriesById['b']!.rect.height),
      );
      expect(
        layout.entriesById['a']!.rect.height,
        greaterThanOrEqualTo(metrics.titleLineHeight * 2),
      );
    });

    test('wrapped rows never overlap their neighbours', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [node('a', 'A' * 64), node('b', 'B' * 64), node('c', 'C')],
        ),
        measureText: fakeMeasure,
      );
      final a = layout.entriesById['a']!.rect;
      final b = layout.entriesById['b']!.rect;
      final c = layout.entriesById['c']!.rect;
      expect(a.bottom, lessThanOrEqualTo(b.top + 0.001));
      expect(b.bottom, lessThanOrEqualTo(c.top + 0.001));
    });

    test('every wrapped line fits inside its title rect', () {
      // Guards the ellipsis bug: if the box were narrower than the widest
      // measured line, the painter would clip it.
      final titles = <String>[
        'Subtask with a much longer title that should wrap onto two lines',
        'M' * 64,
        'A short one',
        'Word boundary stress test with several words in it here',
      ];
      final layout = computeOutlineLayout(
        node(
          'main',
          titles.first,
          children: [
            for (var i = 0; i < titles.length; i++)
              node('c$i', titles[i], children: [node('g$i', 'Leaf')]),
          ],
        ),
        measureText: fakeMeasure,
      );

      for (final box in layout.boxes) {
        final headerArea =
            box.rect.width -
            box.headerHeightOffset * 0 -
            layout.metrics.boxPadding * 2;
        for (final line in box.node.titleLines) {
          expect(
            fakeMeasure(line, 14),
            lessThanOrEqualTo(headerArea + 0.001),
            reason: 'header line "$line" does not fit in box ${box.id}',
          );
        }
      }

      for (final entry in layout.entriesById.values) {
        for (final line in entry.node.titleLines) {
          expect(
            fakeMeasure(line, 14),
            lessThanOrEqualTo(entry.titleRect.width + 0.001),
            reason: 'entry line "$line" does not fit in ${entry.id}',
          );
        }
      }
    });
  });
}
