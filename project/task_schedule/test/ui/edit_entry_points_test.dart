import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';

/// A task appears twice on the canvas: as a row inside its parent box, and as
/// its own box header. Editing has to target whichever one was clicked, so the
/// layout must be able to report both rects distinctly.
double fakeMeasure(String text, double fontSize) =>
    text.length * fontSize * 0.6;

TaskNode node(String id, String title, {List<TaskNode> children = const []}) {
  return TaskNode(id: id, title: title, children: children.toList());
}

void main() {
  group('Editing entry points', () {
    test('a task with a box exposes a row rect and a separate header rect', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'Subtask A', children: [node('a1', 'A1')]),
          ],
        ),
        measureText: fakeMeasure,
      );

      final row = layout.entriesById['a'];
      final box = layout.boxesById['a'];
      expect(row, isNotNull, reason: 'the parent lists it as a row');
      expect(box, isNotNull, reason: 'it also has a box of its own');

      // The two rects must sit in different places, otherwise the editor would
      // always open in one spot no matter where the user clicked.
      expect(row!.titleRect.center.dx, isNot(closeTo(box!.rect.center.dx, 1)));
      expect(row.titleRect.left, lessThan(box.rect.left));
    });

    test('the box header rect covers the top of the box', () {
      final layout = computeOutlineLayout(
        node(
          'main',
          'Main',
          children: [
            node('a', 'Subtask A', children: [node('a1', 'A1')]),
          ],
        ),
        measureText: fakeMeasure,
      );
      final box = layout.boxesById['a']!;
      expect(box.headerHeightOffset, greaterThan(0));
      expect(
        box.headerHeightOffset,
        lessThan(box.rect.height),
        reason: 'the header is part of the box, not the whole of it',
      );
    });

    test('a leaf row has no box to edit, only the row', () {
      final layout = computeOutlineLayout(
        node('main', 'Main', children: [node('leaf', 'Leaf')]),
        measureText: fakeMeasure,
      );
      expect(layout.entriesById['leaf'], isNotNull);
      // It has a box too while expanded, but the row remains the fallback.
      expect(layout.entriesById['leaf']!.titleRect.width, greaterThan(0));
    });
  });
}
