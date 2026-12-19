import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/app_theme.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

/// Regression tests for the inline title editor's keyboard handling.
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
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mouse selection copies part of the inline title', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    final task = session.document.mainTask..title = 'Preparation';
    session.select(task.id, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    final editable = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    Offset at(int offset) => editable.localToGlobal(
      editable.getLocalRectForCaret(TextPosition(offset: offset)).center,
    );
    final drag = await tester.startGesture(
      at(0),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(at(4));
    await drag.up();
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(field).controller!;
    expect(controller.selection.textInside(controller.text), 'Prep');

    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    Future<void> copy() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await copy();
    expect(clipboard, 'Prep');
    expect(field, findsOneWidget);
    expect(workspace.hasCopiedTask, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await copy();
    expect(clipboard, 'Prep');
    expect(field, findsNothing);
    expect(workspace.hasCopiedTask, isTrue);
    expect(session.dirty, isFalse);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('Esc cancels an inline rename and keeps the old title', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    final mainId = session.document.mainTask.id;
    session.select(mainId, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(field, findsOneWidget, reason: 'inline editor should be open');

    await tester.enterText(field, 'TEMPORARY');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(
      find.byType(TextField),
      findsNothing,
      reason: 'editor should close on Esc',
    );
    expect(session.document.mainTask.title, 'Main Task');
    expect(
      session.document.canUndo,
      isFalse,
      reason: 'a cancelled rename must not enter the undo history',
    );
  });

  testWidgets('Enter commits an inline rename', (tester) async {
    await pumpApp(tester);
    final session = workspace.active!;
    final mainId = session.document.mainTask.id;
    session.select(mainId, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    await tester.enterText(field, 'Renamed by test');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(session.document.mainTask.title, 'Renamed by test');
  });

  testWidgets('Enter allows the input method to finish composing first', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    const composition = TextEditingValue(
      text: 'Preparation',
      selection: TextSelection.collapsed(offset: 11),
      composing: TextRange(start: 0, end: 11),
    );
    tester.testTextInput.updateEditingValue(composition);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(session.document.mainTask.title, 'Main Task');

    tester.testTextInput.updateEditingValue(
      composition.copyWith(composing: TextRange.empty),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(session.document.mainTask.title, 'Preparation');
  });

  testWidgets('clicking outside commits the edit', (tester) async {
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id, edit: true);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Committed');
    await tester.pumpAndSettle();
    // Tap an empty part of the canvas. The main task is centred, so the middle
    // of the canvas is now covered by the box; pick the bottom-right corner.
    final canvasRect = tester.getRect(find.byType(OutlineCanvas));
    await tester.tapAt(canvasRect.bottomRight - const Offset(12, 12));
    await tester.pumpAndSettle();

    expect(session.document.mainTask.title, 'Committed');
  });

  testWidgets('the inline editor caps titles at kMaxTitleLength', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    await tester.enterText(field, 'x' * (kMaxTitleLength + 40));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(session.document.mainTask.title.length, kMaxTitleLength);
  });

  testWidgets('the inline editor uses a contrasting fill without a border', (
    tester,
  ) async {
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id, edit: true);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(field, findsOneWidget);

    final material = tester.widget<Material>(
      find.ancestor(of: field, matching: find.byType(Material)).first,
    );
    expect(material.color, AppThemePreset.indigo.colors.selectedFill);

    final decoration = tester.widget<TextField>(field).decoration!;
    expect(decoration.filled, isFalse);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side, BorderSide.none);
  });

  testWidgets('the editor matches the painted title style', (tester) async {
    // Entering edit mode must not change size or weight, otherwise the text
    // visibly jumps as the field replaces the painted title.
    await pumpApp(tester);
    final session = workspace.active!;
    session.select(session.document.mainTask.id, edit: true);
    await tester.pumpAndSettle();

    final style = tester.widget<TextField>(find.byType(TextField)).style!;
    expect(style.fontSize, AppMetrics.titleFontSize);
    expect(style.fontFamily, AppTypography.family);
    expect(style.color, AppThemePreset.indigo.colors.entryText);
    expect(
      style.fontWeight,
      FontWeight.w600,
      reason: 'a box header is painted bold',
    );
  });

  testWidgets('the editable title stays centred in the painted title area', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final child = document.addChild(document.mainTask.id, title: 'Child')!;
    await pumpApp(tester);
    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    final layout =
        (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter).layout;
    final renderBox = tester.renderObject<RenderBox>(drawing);
    final titleAreas = {
      document.mainTask.id: layout.boxes.first.titleRect(layout.metrics),
      child.id: layout.entriesById[child.id]!.titleRect,
    };

    for (final MapEntry(key: id, value: area) in titleAreas.entries) {
      final expectedCenter = renderBox.localToGlobal(area.center).dy;
      session.select(id, edit: true);
      await tester.pumpAndSettle();

      final editable = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      final caret = editable.getLocalRectForCaret(
        const TextPosition(offset: 0),
      );
      expect(
        editable.localToGlobal(caret.center).dy,
        closeTo(expectedCenter, 2),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a title can be reopened by double-click after each rename', (
    tester,
  ) async {
    await pumpApp(tester);
    final document = workspace.active!.document;
    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    final field = find.byType(TextField);
    for (final title in ['Preparation schedule', 'Updated title']) {
      final layout =
          (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter)
              .layout;
      final center = tester
          .renderObject<RenderBox>(drawing)
          .localToGlobal(layout.boxes.first.titleRect(layout.metrics).center);
      await tester.tapAt(center, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      await tester.enterText(field, title);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(document.mainTask.title, title);
    }
  });

  testWidgets(
    'Home reveals a tall box title below the fixed toolbar for editing',
    (tester) async {
      final session = workspace.active!;
      final document = session.document;
      final main = document.mainTask;
      for (var i = 0; i < 24; i++) {
        document.addChild(main.id);
      }
      await pumpApp(tester);
      session.select(main.id, edit: true);
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.enterText(field, 'Renamed tall task');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(field, findsNothing);

      final drawing = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      final layout =
          (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter)
              .layout;
      final renderBox = tester.renderObject<RenderBox>(drawing);
      final viewport = tester.getRect(find.byType(OutlineCanvas));
      final vertical = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .map((state) => state.position)
          .firstWhere((position) => position.axis == Axis.vertical);
      final box = layout.boxes.first;
      final shift = renderBox.localToGlobal(box.rect.topLeft).dy - viewport.top;
      vertical.jumpTo(vertical.pixels + shift);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      final point = renderBox.localToGlobal(
        box.titleRect(layout.metrics).center,
      );
      expect(
        point.dy,
        greaterThan(tester.getRect(find.byTooltip('Note')).bottom),
      );
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    },
  );
}
