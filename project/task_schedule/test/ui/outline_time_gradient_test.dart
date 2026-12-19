import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/state/document_session.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/task_status_style.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a timed box inherits its missing limit through untimed parents', () {
    final grandchild = TaskNode(
      id: 'grandchild',
      title: 'Grandchild',
      start: DateTime(2000, 11, 28, 9),
    );
    final layout = computeOutlineLayout(
      TaskNode(
        id: 'main',
        title: 'Main',
        end: DateTime(2000, 11, 28, 17),
        children: [
          TaskNode(id: 'child', title: 'Child', children: [grandchild]),
        ],
      ),
      measureText: (text, size) => text.length * size * 0.6,
    );

    final box = layout.boxesById[grandchild.id]!;
    final afterParentEnds = DateTime(2026, 11, 28, 18);
    expect(
      box.effectiveTimeRange.statusAt(afterParentEnds),
      TaskTimeStatus.overdue,
    );
    expect(grandchild.end, isNull);
  });

  test('time colors fade from the inside edges of task boxes', () async {
    final main = TaskNode(
      id: 'main',
      title: 'Main',
      start: DateTime(2000, 11, 28, 10),
      children: [
        TaskNode(id: 'active', title: 'Active', start: DateTime(2000, 11, 28)),
        TaskNode(id: 'untimed', title: 'Untimed'),
        TaskNode(
          id: 'progress',
          title: 'Progress',
          status: TaskStatus.inProgress,
        ),
        TaskNode(
          id: 'linked',
          title: 'Linked',
          start: DateTime(2000, 11, 27),
          end: DateTime(2000, 11, 28, 8),
          statusFollowsTime: true,
        ),
      ],
    );
    final dependency = TaskNode(
      id: 'dependency',
      title: 'Dependency',
      end: DateTime(2000, 11, 27),
    );
    final layout = computeOutlineLayout(
      main,
      dependencies: [dependency],
      measureText: (text, size) => text.length * size * 0.6,
    );
    final colors = AppThemePreset.indigo.colors;
    final clock = ValueNotifier(DateTime(2026, 11, 28, 9));
    addTearDown(clock.dispose);
    Future<Color Function(Offset)> render(String selectedId) async {
      final painter = OutlinePainter(
        colors: colors,
        layout: layout,
        selectedId: selectedId,
        taskTime: clock,
        dragTargetId: null,
        dropBefore: null,
      );
      final recorder = PictureRecorder();
      painter.paint(Canvas(recorder), layout.size);
      final picture = recorder.endRecording();
      addTearDown(picture.dispose);
      final image = await picture.toImage(
        layout.size.width.ceil(),
        layout.size.height.ceil(),
      );
      addTearDown(image.dispose);
      final pixels = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
      return (point) {
        final index = (point.dy.floor() * image.width + point.dx.floor()) * 4;
        return Color.fromARGB(
          pixels.getUint8(index + 3),
          pixels.getUint8(index),
          pixels.getUint8(index + 1),
          pixels.getUint8(index + 2),
        );
      };
    }

    final at = await render(main.id);
    double difference(Color a, Color b) =>
        (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();

    void expectTint(Rect box, Color fill, Color tint) {
      final edge = at(box.topLeft + const Offset(26, 2));
      final inner = at(box.topLeft + const Offset(26, 22));
      final blended = Color.alphaBlend(tint.withValues(alpha: 0.5), fill);
      expect(difference(edge, blended), lessThan(0.16));
      expect(difference(edge, fill), greaterThan(0.1));
      expect(difference(inner, fill), lessThan(0.03));
    }

    final mainRect = layout.boxesById[main.id]!.rect;
    expectTint(mainRect, colors.mainTaskFill, colors.taskUpcoming);
    expectTint(
      layout.boxesById['active']!.rect,
      colors.subTaskFill,
      colors.taskInWindow,
    );
    expectTint(
      layout.dependencies.single.rect,
      colors.depTaskFill,
      colors.taskOverdue,
    );
    final untimed = layout.boxesById['untimed']!.rect;
    final unsetBox = layout.boxesById['untimed']!.statusRect.center;
    final unsetEntry = layout.entriesById['untimed']!.statusRect.center;
    for (var dx = -8; dx <= 8; dx++) {
      expect(at(unsetBox + Offset(dx.toDouble(), 0)), colors.subTaskFill);
      expect(at(unsetEntry + Offset(dx.toDouble(), 0)), colors.entryFill);
    }
    expect(at(untimed.topLeft + const Offset(26, 2)), colors.subTaskFill);
    expect(at(untimed.topLeft + const Offset(34, 10)), colors.subTaskFill);
    final linked = layout.boxesById['linked']!;
    expect(at(linked.rect.topLeft + const Offset(26, 2)), colors.subTaskFill);
    expect(
      at(linked.statusRect.center + const Offset(0, 4)),
      TaskStatus.failed.iconColor,
    );
    final progress = layout.boxesById['progress']!;
    final progressEntry = layout.entriesById['progress']!;
    expect(
      progressEntry.statusRect.center - progressEntry.rect.topLeft,
      progress.statusRect.center - progress.rect.topLeft,
    );
    final iconColor = TaskStatus.inProgress.iconColor;
    expect(
      at(progress.rect.topLeft + const Offset(34, 10)),
      colors.subTaskFill,
    );
    expect(at(progress.statusRect.center + const Offset(3, 2)), iconColor);
    expect(at(progressEntry.statusRect.center + const Offset(3, 2)), iconColor);
    expect(
      difference(at(progress.statusRect.center), Colors.white),
      lessThan(0.12),
    );
    expect(
      difference(at(progressEntry.statusRect.center), Colors.white),
      lessThan(0.12),
    );
    final atWithEntrySelected = await render('progress');
    final belowMain = mainRect.bottomLeft + const Offset(26, 3);
    expect(at(belowMain).a, greaterThan(atWithEntrySelected(belowMain).a));
    final belowEntry = progressEntry.rect.bottomCenter + const Offset(0, 3);
    final entryShadow = atWithEntrySelected(belowEntry);
    expect(
      entryShadow.computeLuminance(),
      lessThan(at(belowEntry).computeLuminance()),
    );
  });

  testWidgets('the canvas refreshes timed boxes without relaying out', (
    tester,
  ) async {
    final session = DocumentSession.untitled();
    addTearDown(session.dispose);
    final node = session.document.mainTask;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OutlineCanvas(
            session: session,
            mouseShortcut: (_) => null,
            onMouseShortcut: (_, _) {},
          ),
        ),
      ),
    );

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    OutlinePainter painter() =>
        tester.widget<CustomPaint>(drawing).painter! as OutlinePainter;

    node.start = DateTime(2000, 11, 28, 9);
    session.markDirty();
    await tester.pump();
    final before = painter();
    final clock = before.taskTime!;
    var refreshes = 0;
    clock.addListener(() => ++refreshes);
    await tester.pump(const Duration(minutes: 1));
    expect(refreshes, greaterThan(0));
    expect(painter(), same(before));

    node.start = null;
    session.markDirty();
    await tester.pump();
    final afterClear = refreshes;
    await tester.pump(const Duration(minutes: 1));
    expect(refreshes, afterClear);
  });
}
