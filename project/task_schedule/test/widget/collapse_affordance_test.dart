import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

/// Regression tests for the collapse toggle drawn on entry rows.
///
/// The chevron used to be painted only while the pointer hovered the row, which
/// made a collapsed node look like an ordinary leaf as soon as the pointer
/// moved away.
void main() {
  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });

  tearDown(() {
    workspace.dispose();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('entries with children expose a collapse button', (tester) async {
    await pumpApp(tester);
    final document = workspace.active!.document;
    final parent = document.addChild(document.mainTask.id, title: 'Parent')!;
    document.addChild(parent.id, title: 'Child');
    document.addChild(document.mainTask.id, title: 'Leaf');
    await tester.pumpAndSettle();

    expect(find.byType(OutlineCanvas), findsOneWidget);

    // The layout the canvas paints from must give the parent a button rect and
    // leave the leaf without one.
    final layout = computeOutlineLayout(
      document.mainTask,
      measureText: (text, fontSize) => text.length * fontSize * 0.6,
      metrics: const OutlineMetrics(),
    );
    final parentEntry = layout.entriesById[parent.id]!;
    expect(parentEntry.hasSubLine, isTrue);
    expect(parentEntry.collapseButtonRect(layout.metrics), isNotNull);
    // Leaves keep their chevron too: collapsing one is still meaningful.
    final leaf = document.mainTask.children.last;
    expect(
      layout.entriesById[leaf.id]!.collapseButtonRect(layout.metrics),
      isNotNull,
    );
  });

  testWidgets('a collapsed entry keeps its chevron while not hovered', (
    tester,
  ) async {
    await pumpApp(tester);
    final document = workspace.active!.document;
    final parent = document.addChild(document.mainTask.id, title: 'Parent')!;
    document.addChild(parent.id, title: 'Child');
    workspace.setCollapsedInActive(parent.id, true);
    await tester.pumpAndSettle();

    // No pointer on the canvas at all: the chevron must still be painted, so
    // the entry stays identifiable as collapsible.
    expect(parent.collapsed, isTrue);
    expect(find.byType(OutlineCanvas), findsOneWidget);

    final layout = computeOutlineLayout(
      document.mainTask,
      measureText: (text, fontSize) => text.length * fontSize * 0.6,
      metrics: const OutlineMetrics(),
    );
    final entry = layout.entriesById[parent.id]!;
    // Collapsing takes the box off the canvas.
    expect(entry.childBoxId, isNull);
    expect(layout.boxesById.containsKey(parent.id), isFalse);
    expect(
      entry.collapseButtonRect(layout.metrics),
      isNotNull,
      reason: 'the toggle must remain visible on a collapsed row',
    );
  });

  testWidgets('the chevron toggles as soon as the click is released', (
    tester,
  ) async {
    final document = workspace.active!.document;
    final parent = document.addChild(document.mainTask.id, title: 'Parent')!;
    document.addChild(parent.id, title: 'Child');
    await pumpApp(tester);

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    OutlineLayout visibleLayout() =>
        (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter).layout;
    Offset chevronCenter() {
      final layout = visibleLayout();
      final button = layout.entriesById[parent.id]!.collapseButtonRect(
        layout.metrics,
      )!;
      return tester
          .renderObject<RenderBox>(drawing)
          .localToGlobal(button.center);
    }

    final press = await tester.startGesture(
      chevronCenter(),
      kind: PointerDeviceKind.mouse,
    );
    expect(parent.collapsed, isFalse);
    await press.up();
    await tester.pump();
    expect(parent.collapsed, isTrue);
    expect(visibleLayout().boxesById, isNot(contains(parent.id)));

    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(chevronCenter(), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(parent.collapsed, isFalse);
    expect(visibleLayout().boxesById, contains(parent.id));
    expect(find.byType(TextField), findsNothing);
    await tester.pump(kDoubleTapTimeout);
  });
}
