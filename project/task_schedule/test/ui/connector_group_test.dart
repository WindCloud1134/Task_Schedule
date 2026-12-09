import 'dart:ui' show Canvas, Paint, PaintingStyle, Path;

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

TaskNode task(
  String id, {
  bool collapsed = false,
  List<TaskNode> children = const [],
}) => TaskNode(id: id, title: id, collapsed: collapsed, children: children);

double measure(String text, double fontSize) => text.length * fontSize * 0.6;

void main() {
  test('the painter branches from a single trunk to the child box centres', () {
    final layout = computeOutlineLayout(
      task('Main', children: [task('First'), task('Second')]),
      measureText: measure,
    );
    final start = layout.boxesById['Main']!.rect.centerRight;
    final first = layout.boxesById['First']!.rect.centerLeft;
    final second = layout.boxesById['Second']!.rect.centerLeft;
    final x = (start.dx + first.dx) / 2;
    final group = layout.connectors.single;
    expect(group.start, start);
    expect(group.tips, [first, second]);
    expect(group.trunkX, x);

    final painter = OutlinePainter(
      colors: AppThemePreset.indigo.colors,
      layout: layout,
      selectedId: null,
      dragTargetId: null,
      dropBefore: null,
    );
    const radius = 8.0;
    final topJoin = Offset(x, first.dy + radius);
    final bottomJoin = Offset(x, second.dy - radius);
    PaintPatternPredicate branchFrom(Offset join, Offset tip) =>
        (method, args) {
          if (method != #drawPath ||
              (args[1] as Paint).style != PaintingStyle.stroke) {
            return false;
          }
          final contour = (args[0] as Path).computeMetrics().single;
          final from = contour.getTangentForOffset(0)!;
          final to = contour.getTangentForOffset(contour.length)!;
          return (from.position - join).distance < 0.01 &&
              from.vector.dx.abs() < 0.01 &&
              (to.position - tip).distance < 0.01 &&
              to.vector.dy.abs() < 0.01;
        };
    expect(
      (Canvas canvas) => painter.paint(canvas, layout.size),
      paints
        ..line(p1: start, p2: Offset(x, start.dy))
        ..line(p1: topJoin, p2: bottomJoin)
        ..something(branchFrom(topJoin, first))
        ..something(branchFrom(bottomJoin, second)),
    );
  });

  test('collapsed child rows contribute no branches', () {
    final layout = computeOutlineLayout(
      task(
        'Main',
        children: [
          task('Hidden', collapsed: true, children: [task('Grandchild')]),
          task('Visible'),
        ],
      ),
      measureText: measure,
    );

    expect(layout.entriesById, contains('Hidden'));
    expect(layout.connectors.single.tips, [
      layout.boxesById['Visible']!.rect.centerLeft,
    ]);
    layout.boxesById['Visible']!.node.collapsed = true;
    final collapsed = computeOutlineLayout(
      layout.boxesById['Main']!.node,
      measureText: measure,
    );
    expect(collapsed.connectors, isEmpty);
  });

  test('an expanded subtask branches from its own box centre', () {
    final layout = computeOutlineLayout(
      task(
        'Main',
        children: [
          task('Child', children: [task('First'), task('Second')]),
        ],
      ),
      measureText: measure,
    );
    final child = layout.boxesById['Child']!;
    final group = layout.connectors.singleWhere(
      (group) => group.start == child.rect.centerRight,
    );
    expect(group.tips, [
      layout.boxesById['First']!.rect.centerLeft,
      layout.boxesById['Second']!.rect.centerLeft,
    ]);
  });

  test(
    'the dependency and subtask groups leave opposite sides of MainTask',
    () {
      final layout = computeOutlineLayout(
        task('Main', children: [task('Child')]),
        dependencies: [task('Dependency')],
        measureText: measure,
      );
      final main = layout.boxesById['Main']!.rect;
      final dependency = layout.dependencies.single.rect;
      final child = layout.boxesById['Child']!.rect;
      final left = layout.connectors.singleWhere(
        (group) => group.start == main.centerLeft,
      );
      final right = layout.connectors.singleWhere(
        (group) => group.start == main.centerRight,
      );

      expect(left.tips, [dependency.centerRight]);
      expect(right.tips, [child.centerLeft]);
    },
  );
}
