import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';

/// Regression tests for column alignment.
///
/// Each box used to be placed right after its own parent, so two parents of
/// different widths pushed the next column to different x positions and the
/// columns looked ragged. Boxes at the same depth now share a left edge.
///
/// Note: a node only produces a box when it has children, so every node these
/// tests assert on carries at least one child.
double fakeMeasure(String text, double fontSize) =>
    text.length * fontSize * 0.6;

TaskNode node(String id, String title, {List<TaskNode> children = const []}) {
  return TaskNode(id: id, title: title, children: children.toList());
}

/// A node with one leaf child, so it produces a box.
TaskNode branching(String id, String title) {
  return node(id, title, children: [node('$id-leaf', '$id leaf')]);
}

void main() {
  group('Column alignment', () {
    test('boxes at the same depth share a left edge', () {
      // Deliberately uneven widths: the first parent is much wider than the
      // second, which is what used to stagger the next column.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main Task',
          children: [
            node(
              'wide',
              'A much wider parent box than the others',
              children: [branching('w1', 'W1')],
            ),
            branching('narrow', 'N'),
          ],
        ),
        measureText: fakeMeasure,
      );

      expect(
        layout.boxesById['wide']!.rect.left,
        closeTo(layout.boxesById['narrow']!.rect.left, 0.001),
      );
    });

    test('a deeper column starts after the widest box of its depth', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main Task',
          children: [
            node(
              'wide',
              'A wide box with a long title here',
              children: [branching('w1', 'W1')],
            ),
            node('narrow', 'N', children: [branching('n1', 'N1')]),
          ],
        ),
        measureText: fakeMeasure,
      );

      final wide = layout.boxesById['wide']!;
      final narrow = layout.boxesById['narrow']!;
      final childOfNarrow = layout.boxesById['n1']!;
      final childOfWide = layout.boxesById['w1']!;

      expect(wide.rect.width, greaterThan(narrow.rect.width));
      // Both children sit in the same column, right of the widest parent.
      expect(childOfNarrow.rect.left, closeTo(childOfWide.rect.left, 0.001));
      expect(childOfNarrow.rect.left, greaterThanOrEqualTo(wide.rect.right));
    });

    test('columns still line up when depths are uneven', () {
      // One branch is two levels deeper than the other.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'A', children: [branching('a1', 'A1')]),
            branching('b', 'B'),
          ],
        ),
        measureText: fakeMeasure,
      );

      expect(
        layout.boxesById['a']!.rect.left,
        closeTo(layout.boxesById['b']!.rect.left, 0.001),
      );
      expect(
        layout.boxesById['a1']!.rect.left,
        greaterThan(layout.boxesById['a']!.rect.right),
      );
    });

    test('a connector still starts at its own parent edge', () {
      // Columns moved, connectors did not: a narrower parent keeps its own
      // right edge as the run's origin, so the horizontal segment is longer.
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node(
              'wide',
              'A wide parent box here',
              children: [branching('w1', 'W1')],
            ),
            node('n', 'N', children: [branching('n1', 'N1')]),
          ],
        ),
        measureText: fakeMeasure,
      );

      final narrowParent = layout.boxesById['n']!;
      final child = layout.boxesById['n1']!;
      final group = layout.connectors.singleWhere(
        (group) => group.tips.contains(child.rect.centerLeft),
      );

      expect(group.start, narrowParent.rect.centerRight);
      expect(group.trunkX, greaterThan(narrowParent.rect.right));
      expect(group.trunkX, lessThan(child.rect.left));
    });

    test('a parent with many visible children keeps the fixed column gap', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main Task',
          children: [for (var i = 0; i < 6; i++) branching('c$i', 'Child $i')],
        ),
        measureText: fakeMeasure,
      );

      final main = layout.boxesById['main']!;
      final group = layout.connectors.singleWhere(
        (group) => group.start == main.rect.centerRight,
      );
      expect(group.tips, hasLength(6));
      final firstChildLeft = layout.boxesById['c0']!.rect.left;
      expect(firstChildLeft - main.rect.right, closeTo(64, 0.001));
    });
  });
}
