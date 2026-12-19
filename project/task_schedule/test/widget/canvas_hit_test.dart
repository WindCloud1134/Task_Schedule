import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/task_status_style.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';
import 'package:task_schedule/ui/tree/task_status_summary.dart';

/// Hit testing must keep working now that a drawing smaller than the viewport
/// is offset by leading padding to centre it.
void main() {
  late WorkspaceController workspace;
  final unsetIcon = find.byWidgetPredicate(
    (widget) => widget is TaskStatusIcon && widget.status == null,
  );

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

  testWidgets('Ctrl+F opens a folded task in its RelTask tab', (tester) async {
    final root = workspace.activeDocument!;
    final related = root.addDependency(title: 'Planning');
    final parent = related.addChild(related.mainTask.id)!;
    final child = related.addChild(parent.id)!;
    child.title = 'Project & review';
    parent.collapsed = true;
    await pumpApp(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'project &');
    await tester.pumpAndSettle();
    await tester.tap(find.text(child.title));
    await tester.pumpAndSettle();

    expect(workspace.activeDocument, same(related));
    expect(parent.collapsed, isFalse);
    expect(workspace.active?.selectedId, child.id);
  });

  testWidgets('status count lists matching tasks', (tester) async {
    final document = workspace.activeDocument!;
    final child = document.addChild(document.mainTask.id)!
      ..title = 'Ready for review'
      ..status = TaskStatus.inProgress;
    await pumpApp(tester);
    await tester.tap(find.byTooltip('In Progress'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(child.title));
    await tester.pumpAndSettle();
    expect(workspace.active?.selectedId, child.id);
  });

  testWidgets('clicking the centred main task selects it on release', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    expect(session.selectedId, isNull);

    // The main task box is centred, so the canvas centre is over the box.
    final canvasRect = tester.getRect(find.byType(OutlineCanvas));
    await tester.tapAt(canvasRect.center, kind: PointerDeviceKind.mouse);

    expect(
      session.selectedId,
      session.document.mainTask.id,
      reason: 'the centred box must still be hit-testable',
    );
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('double-clicking the centred box opens the editor', (
    tester,
  ) async {
    await pumpApp(tester);
    final canvasRect = tester.getRect(find.byType(OutlineCanvas));

    await tester.tapAt(canvasRect.center, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(canvasRect.center, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(
      find.byType(TextField),
      findsOneWidget,
      reason: 'the centred box must still be editable',
    );
  });

  testWidgets('a collapsed task status can be set and undone from the canvas', (
    tester,
  ) async {
    final document = workspace.activeDocument!;
    document.mainTask.status = TaskStatus.notStarted;
    final child = document.addChild(document.mainTask.id)!
      ..status = TaskStatus.notStarted;
    document.addChild(child.id)!.status = TaskStatus.failed;
    document.addChild(child.id, title: 'Unassigned leaf');
    child.collapsed = true;
    expect(child.collapsed, isTrue);
    await pumpApp(tester);
    final summary = find.byType(TaskStatusSummary);
    String count(String status) {
      final badge = find.descendant(
        of: summary,
        matching: find.byTooltip(status),
      );
      return tester
          .widget<Text>(find.descendant(of: badge, matching: find.byType(Text)))
          .data!;
    }

    expect(count('Not Started'), '2');
    expect(count('Failed'), '1');
    expect(count('No Status'), '1');
    expect(find.descendant(of: summary, matching: unsetIcon), findsOneWidget);
    expect(find.byTooltip('Fit to Canvas'), findsNothing);
    await tester.tap(find.byTooltip('No Status'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: unsetIcon), findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.byType(ListTile)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Unassigned leaf')),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    OutlinePainter painter() =>
        tester.widget<CustomPaint>(drawing).painter! as OutlinePainter;
    final entry = painter().layout.entriesById[child.id]!;
    final renderBox = tester.renderObject<RenderBox>(drawing);
    await tester.tapAt(
      renderBox.localToGlobal(entry.rect.center),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('Set Status…'), findsOneWidget);
    expect(find.text('Insert Before'), findsNothing);
    expect(find.text('Insert After'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final anchor = renderBox.localToGlobal(entry.statusRect.center);
    await tester.tapAt(
      anchor + const Offset(3, 4),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final options = find.byWidgetPredicate(
      (widget) => widget is InkWell && widget.key is ValueKey<TaskStatus?>,
    );
    expect(options, findsNWidgets(5));
    expect(
      find.descendant(of: options, matching: find.byType(TaskStatusIcon)),
      findsNWidgets(5),
    );
    expect(
      find.descendant(of: options, matching: find.byType(Text)),
      findsNothing,
    );
    Finder statusOption(TaskStatus? status) =>
        find.byKey(ValueKey<TaskStatus?>(status));
    final firstOption = tester.getRect(statusOption(TaskStatus.notStarted));
    final lastOption = tester.getRect(statusOption(null));
    expect(
      find.descendant(of: statusOption(null), matching: unsetIcon),
      findsOneWidget,
    );
    expect(firstOption.right, lessThan(anchor.dx));
    expect((firstOption.top + lastOption.bottom) / 2, closeTo(anchor.dy, 0.5));
    await tester.tap(statusOption(TaskStatus.completed));
    await tester.pumpAndSettle();
    expect(document.locate(child.id)!.node.status, TaskStatus.completed);
    expect(count('Not Started'), '1');
    expect(count('Completed'), '1');
    expect(
      painter().layout.entriesById[child.id]!.node.status,
      TaskStatus.completed,
    );

    workspace.undoActive();
    await tester.pumpAndSettle();
    expect(count('Not Started'), '2');
    expect(count('Completed'), '0');
    expect(
      painter().layout.entriesById[child.id]!.node.status,
      TaskStatus.notStarted,
    );
    workspace.redoActive();
    await tester.pumpAndSettle();
    expect(
      painter().layout.entriesById[child.id]!.node.status,
      TaskStatus.completed,
    );

    final mainId = document.mainTask.id;
    await tester.tapAt(
      renderBox.localToGlobal(
        painter().layout.boxesById[mainId]!.statusRect.center,
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(statusOption(TaskStatus.inProgress));
    await tester.pumpAndSettle();
    expect(document.mainTask.status, TaskStatus.inProgress);
    expect(document.locate(child.id)!.node.status, TaskStatus.completed);

    await tester.tapAt(anchor, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(statusOption(null), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(document.locate(child.id)!.node.status, TaskStatus.completed);
    await tester.tapAt(anchor, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(statusOption(null));
    await tester.pumpAndSettle();
    expect(document.locate(child.id)!.node.status, isNull);
    expect(count('No Status'), '2');
    expect(count('Completed'), '0');
    expect(document.mainTask.status, TaskStatus.inProgress);
  });

  testWidgets('right-click applies and clears statuses by subtree scope', (
    tester,
  ) async {
    final document = workspace.activeDocument!;
    final task = document.addChild(document.mainTask.id)!;
    final child = document.addChild(task.id)!;
    final grandchild = document.addChild(child.id)!;
    task.collapsed = true;
    await pumpApp(tester);

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    Future<void> openStatus() async {
      final painter =
          tester.widget<CustomPaint>(drawing).painter! as OutlinePainter;
      final entry = painter.layout.entriesById[task.id]!;
      await tester.tapAt(
        tester
            .renderObject<RenderBox>(drawing)
            .localToGlobal(entry.rect.center),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set Status…'));
      await tester.pumpAndSettle();
    }

    Future<void> choose<T>(String text) async {
      await tester.tap(find.byType(DropdownButtonFormField<T>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    Future<void> apply() async {
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
    }

    await openStatus();
    expect(find.text('No Status'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DropdownButtonFormField<int>),
        matching: unsetIcon,
      ),
      findsOneWidget,
    );
    await choose<int>('Completed');
    await choose<TaskStatusScope>('This Task and Direct Subtasks');
    await tester.tap(find.text('Follow Task Time'));
    await tester.pumpAndSettle();
    await apply();
    expect(task.status, TaskStatus.completed);
    expect(child.status, TaskStatus.completed);
    expect(task.statusFollowsTime, isTrue);
    expect(child.statusFollowsTime, isTrue);
    expect(grandchild.statusFollowsTime, isFalse);
    expect(grandchild.status, isNull);
    final added = workspace.addChildToActive(task.id)!;
    await tester.pumpAndSettle();
    expect(added.status, TaskStatus.notStarted);
    final notStarted = find.byTooltip('Not Started');
    expect(
      find.descendant(of: notStarted, matching: find.text('1')),
      findsOneWidget,
    );

    await openStatus();
    await choose<TaskStatusScope>('This Task and All Descendants');
    await apply();
    expect(grandchild.status, TaskStatus.completed);
    final newChild = workspace.addChildToActive(task.id)!;
    final newGrandchild = workspace.addChildToActive(child.id)!;
    await tester.pumpAndSettle();
    expect(newChild.status, TaskStatus.completed);
    expect(newGrandchild.status, TaskStatus.completed);

    await openStatus();
    await choose<int>('No Status');
    await choose<TaskStatusScope>('This Task and All Descendants');
    await tester.tap(find.text('Follow Task Time'));
    await tester.pumpAndSettle();
    await apply();
    expect([
      task.status,
      child.status,
      grandchild.status,
    ], everyElement(isNull));

    workspace.undoActive();
    await tester.pumpAndSettle();
    for (final node in [task, child, grandchild]) {
      expect(document.locate(node.id)!.node.status, TaskStatus.completed);
    }
  });

  testWidgets('linked status counts update for folded descendants', (
    tester,
  ) async {
    final document = workspace.activeDocument!;
    final root = document.mainTask
      ..start = DateTime(2000, 12, 3, 9)
      ..end = DateTime(2000, 12, 3, 10);
    final parent = document.addChild(root.id)!;
    document.addChild(parent.id)!.statusFollowsTime = true;
    parent.collapsed = true;
    final clock = ValueNotifier(DateTime(2026, 12, 3, 8, 59));
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TaskStatusSummary(document: document, taskTime: clock),
      ),
    );
    void expectCount(String label, String count) {
      expect(
        find.descendant(of: find.byTooltip(label), matching: find.text(count)),
        findsOneWidget,
      );
    }

    expectCount('Not Started', '1');
    expectCount('No Status', '2');
    clock.value = DateTime(2026, 12, 3, 9);
    await tester.pump();
    expectCount('Not Started', '0');
    expectCount('In Progress', '1');
    clock.value = DateTime(2026, 12, 3, 10, 1);
    await tester.pump();
    expectCount('In Progress', '0');
    expectCount('Failed', '1');
  });

  testWidgets('clicking empty canvas clears the selection on release', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id);
    await tester.pumpAndSettle();

    final canvasRect = tester.getRect(find.byType(OutlineCanvas));
    // Keep clear of the zoom control in the bottom-right corner.
    await tester.tapAt(
      canvasRect.bottomLeft + const Offset(30, -30),
      kind: PointerDeviceKind.mouse,
    );

    expect(session.selectedId, isNull);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('rapid clicks on different task targets only select them', (
    tester,
  ) async {
    final session = workspace.active!;
    final main = session.document.mainTask;
    final child = session.document.addChild(main.id)!;
    await pumpApp(tester);

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    final painter =
        tester.widget<CustomPaint>(drawing).painter! as OutlinePainter;
    final box = tester.renderObject<RenderBox>(drawing);
    final header =
        painter.layout.boxesById[main.id]!.rect.topCenter + const Offset(0, 20);
    final entry = painter.layout.entriesById[child.id]!.rect.center;
    expect((header - entry).distance, lessThan(kDoubleTapSlop));

    await tester.tapAt(
      box.localToGlobal(header),
      kind: PointerDeviceKind.mouse,
    );
    expect(session.selectedId, main.id);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(box.localToGlobal(entry), kind: PointerDeviceKind.mouse);
    expect(session.selectedId, child.id);
    expect(session.editing, isFalse);
    await tester.pump(kDoubleTapTimeout);
  });

  testWidgets('double-click opens or activates a dependency tab', (
    tester,
  ) async {
    await pumpApp(tester);
    final root = workspace.active!;
    root.setZoom(1.15);
    await tester.pumpAndSettle();

    final canvas = find.byType(OutlineCanvas);
    await tester.tapAt(
      tester.getCenter(canvas),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add RelTask'));
    await tester.pumpAndSettle();

    final outline = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    OutlinePainter currentPainter() =>
        tester.widget<CustomPaint>(outline).painter! as OutlinePainter;
    final painter = currentPainter();
    final preview = painter.layout.dependencies.single;
    final main = painter.layout.boxes.first;
    expect(preview.rect.right, lessThan(main.rect.left));
    expect(preview.rect.center.dy, closeTo(main.rect.center.dy, 0.01));

    Offset previewCentre() => tester
        .renderObject<RenderBox>(outline)
        .localToGlobal(currentPainter().layout.dependencies.single.rect.center);

    Future<void> doubleClickAt(Offset point) async {
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    Future<void> openPreview() async {
      await tester.tapAt(
        previewCentre(),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open RelTask'));
      await tester.pumpAndSettle();
    }

    final editor = find.byType(TextField);
    await doubleClickAt(previewCentre());
    final dependency = workspace.active!;
    expect(workspace.sessions, [root, dependency]);
    expect(dependency.document.mainTask.id, preview.node.id);
    expect(editor, findsNothing);
    expect(currentPainter().layout.boxes.first.id, preview.node.id);

    final headerCentre = tester
        .renderObject<RenderBox>(outline)
        .localToGlobal(currentPainter().layout.boxes.first.rect.center);
    await doubleClickAt(headerCentre);
    await tester.enterText(editor, 'Preparation');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(root.document.dependencies.single.mainTask.title, 'Preparation');

    workspace.activate(0);
    await tester.pumpAndSettle();
    await doubleClickAt(previewCentre());
    expect(workspace.active, same(dependency));
    expect(workspace.sessions, hasLength(2));
    expect(editor, findsNothing);

    workspace.activate(0);
    await tester.pumpAndSettle();
    await openPreview();
    expect(workspace.active, same(dependency));
    expect(workspace.sessions, hasLength(2));
  });
}
