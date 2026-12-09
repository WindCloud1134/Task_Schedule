import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tabs/tab_strip.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

/// Regression tests for the outline scroll views.
///
/// The canvas nests a vertical and a horizontal scroll view. The scroll bars
/// must hug the window edges and stay hidden while everything fits, otherwise
/// a stray bar appears between the canvas and the tab strip.
void main() {
  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });

  tearDown(() {
    workspace.dispose();
  });

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<ScrollPosition> positions(WidgetTester tester) {
    return <ScrollPosition>[
      for (final element in find.byType(Scrollable).evaluate())
        tester.state<ScrollableState>(find.byWidget(element.widget)).position,
    ];
  }

  final canvas = find.byType(OutlineCanvas);
  final painting = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
  );

  OutlineLayout layout(WidgetTester tester) =>
      (tester.widget<CustomPaint>(painting).painter as OutlinePainter).layout;

  Offset screenPoint(WidgetTester tester, Offset point) =>
      tester.renderObject<RenderBox>(painting).localToGlobal(point);

  /// Fills the document so the outline is wider and taller than the window.
  void growDocument(WorkspaceController workspace) {
    final document = workspace.active!.document;
    final mainId = document.mainTask.id;
    for (var i = 0; i < 20; i++) {
      document.addChild(mainId, title: 'Kid $i');
    }
    // Titles wrap at kTitleWrapLength, so width comes from the tree depth
    // rather than from one very long name.
    var parentId = mainId;
    for (var depth = 0; depth < 6; depth++) {
      final child = document.addChild(parentId, title: 'Level $depth');
      if (child == null) {
        break;
      }
      document.addChild(child.id, title: 'Leaf $depth');
      parentId = child.id;
    }
  }

  testWidgets('a small document shows no scroll extent', (tester) async {
    await pumpAt(tester, const Size(1200, 800));

    final canvasPositions = positions(tester)
        .where((p) => p.viewportDimension > 0);
    expect(canvasPositions, isNotEmpty);
    for (final position in canvasPositions) {
      expect(
        position.maxScrollExtent,
        0,
        reason: 'a small document should not be scrollable',
      );
    }
  });

  testWidgets('overflowing content is scrollable on both axes', (tester) async {
    growDocument(workspace);
    await pumpAt(tester, const Size(900, 600));

    final horizontal = positions(tester)
        .where((p) => p.axis == Axis.horizontal)
        .toList();
    final vertical = positions(tester)
        .where((p) => p.axis == Axis.vertical)
        .toList();

    expect(
      horizontal.any((p) => p.maxScrollExtent > 0),
      isTrue,
      reason: 'a long title should make the canvas scroll horizontally',
    );
    expect(
      vertical.any((p) => p.maxScrollExtent > 0),
      isTrue,
      reason: 'many rows should make the canvas scroll vertically',
    );
  });

  testWidgets('growing a subtask box preserves the MainTask position', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final mainId = document.mainTask.id;
    final branch = document.addChild(mainId, title: 'Branch')!;
    for (var index = 0; index < 7; index++) {
      document.addChild(branch.id, title: 'Entry $index');
    }
    session.setZoom(0.85);
    await pumpAt(tester, const Size(1024, 640));

    Offset mainPosition() =>
        screenPoint(tester, layout(tester).boxesById[mainId]!.rect.topLeft);
    final before = mainPosition();
    for (var index = 0; index < 4; index++) {
      workspace.addChildToActive(branch.id);
      await tester.pump();
      expect((mainPosition() - before).distance, lessThan(1));
    }

    workspace.undoActive();
    await tester.pump();
    expect((mainPosition() - before).distance, lessThan(1));
  });

  testWidgets('adding an offscreen subtask keeps its parent entry in place', (
    tester,
  ) async {
    final document = workspace.active!.document;
    final mainId = document.mainTask.id;
    final branch = document.addChild(mainId, title: 'Branch')!;
    for (var index = 0; index < 14; index++) {
      document.addChild(branch.id, title: 'Entry $index');
    }
    await pumpAt(tester, const Size(1024, 740));

    Offset parentPosition() => screenPoint(
      tester,
      layout(tester).entriesById[branch.id]!.rect.topLeft,
    );
    final before = parentPosition();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tapAt(
      screenPoint(tester, layout(tester).entriesById[branch.id]!.rect.center),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(parentPosition().dy, closeTo(before.dy, 0.5));
    expect(branch.children, hasLength(15));
    expect(workspace.active!.selectedId, branch.children.last.id);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('growing a nested branch keeps the source entry at the same y', (
    tester,
  ) async {
    final document = workspace.active!.document;
    final branch = document.addChild(document.mainTask.id, title: 'Branch')!;
    final source = document.addChild(branch.id, title: 'Source')!;
    document.addChild(source.id, title: 'First');
    final sibling = document.addChild(branch.id, title: 'Sibling')!;
    document.addChild(sibling.id, title: 'Other');
    await pumpAt(tester, const Size(1400, 900));

    double sourceY() => screenPoint(
      tester,
      layout(tester).entriesById[source.id]!.rect.topLeft,
    ).dy;
    final before = sourceY();
    tester.state<OutlineCanvasState>(canvas).addChild(source.id);
    await tester.pumpAndSettle();
    expect(sourceY(), closeTo(before, 0.5));
    expect(source.children, hasLength(2));
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('hover updates the drawing without rebuilding the canvas', (
    tester,
  ) async {
    final document = workspace.active!.document;
    final entry = document.addChild(document.mainTask.id)!;
    await pumpAt(tester, const Size(1200, 800));

    final painter =
        tester.widget<CustomPaint>(painting).painter as OutlinePainter;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      screenPoint(tester, painter.layout.entriesById[entry.id]!.rect.center),
    );
    await tester.pump();
    expect(tester.widget<CustomPaint>(painting).painter, same(painter));
    expect(painter.hoveredId, entry.id);

    await mouse.moveTo(tester.getTopLeft(canvas) + const Offset(25, 25));
    await tester.pump();
    expect(tester.widget<CustomPaint>(painting).painter, same(painter));
    expect(painter.hoveredId, isNull);
    await mouse.removePointer();
  });

  testWidgets('a mouse drag on blank canvas pans even when the drawing fits', (
    tester,
  ) async {
    final session = workspace.active!;
    final id = session.document.mainTask.id;
    session.setZoom(0.75);
    await pumpAt(tester, const Size(1200, 800));

    final centre = layout(tester).boxesById[id]!.rect.center;
    final before = screenPoint(tester, centre);
    const travel = Offset(130, -95);
    await tester.dragFrom(
      tester.getTopLeft(canvas) + const Offset(60, 120),
      travel,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();

    final after = screenPoint(tester, centre);
    expect((after - before - travel).distance, lessThan(1));
    expect(session.zoom, 0.75);
    expect(session.dirty, isFalse);

    await tester.tapAt(after, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.selectedId, id);
  });

  testWidgets('Windows shows the grabbing cursor only while panning', (
    tester,
  ) async {
    var registrations = 0;
    String? activeCursor;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.mouseCursor, (
      call,
    ) async {
      switch (call.method) {
        case 'createCustomCursor/windows':
          final name = call.arguments['name'] as String;
          final size = call.arguments['width'] as int;
          final bitmap = call.arguments['buffer'] as Uint8List;
          expect(bitmap, hasLength(size * size * 4));
          registrations++;
          return name;
        case 'setCustomCursor/windows':
          activeCursor = call.arguments['name'] as String;
        case 'activateSystemCursor':
          activeCursor = call.arguments['kind'] as String;
      }
      return null;
    });
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(SystemChannels.mouseCursor, null),
    );

    await pumpAt(tester, const Size(1200, 800));
    final blank = tester.getTopLeft(canvas) + const Offset(60, 120);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: blank);
    await tester.pumpAndSettle();
    expect(activeCursor, 'basic');

    await mouse.down(blank);
    await tester.pumpAndSettle();
    expect(activeCursor, 'basic');
    expect(registrations, 0);

    await mouse.moveBy(const Offset(60, 50));
    await tester.pumpAndSettle();
    expect(activeCursor, contains('canvasGrabbing.'));

    await mouse.up();
    await tester.pumpAndSettle();
    expect(activeCursor, 'basic');

    await mouse.down(blank);
    await mouse.moveBy(const Offset(60, 50));
    await tester.pumpAndSettle();
    expect(activeCursor, contains('canvasGrabbing.'));
    await mouse.cancel();
    await tester.pumpAndSettle();
    expect(activeCursor, 'basic');
    expect(registrations, 1);
    await mouse.removePointer();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('dragging an entry still reorders siblings', (tester) async {
    final document = workspace.active!.document;
    final root = document.mainTask;
    final first = document.addChild(root.id, title: 'First')!;
    final second = document.addChild(root.id, title: 'Second')!;
    await pumpAt(tester, const Size(1200, 800));

    final drawing = layout(tester);
    final source = drawing.entriesById[first.id]!.rect;
    final target = drawing.entriesById[second.id]!.rect;
    final gesture = await tester.startGesture(
      screenPoint(tester, source.center),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(
      screenPoint(tester, Offset(target.center.dx, target.bottom - 5)),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(root.children, [second, first]);
    expect(positions(tester).every((position) => position.pixels == 0), isTrue);
  });

  testWidgets(
    'holding an entry grabs it and moves its subtree to another box',
    (tester) async {
      final document = workspace.active!.document;
      final root = document.mainTask;
      final from = document.addChild(root.id, title: 'From')!;
      final to = document.addChild(root.id, title: 'To')!;
      final moved = document.addChild(from.id, title: 'Moved')!;
      final descendant = document.addChild(moved.id, title: 'Descendant')!;
      moved.collapsed = true;
      final existing = document.addChild(to.id, title: 'Existing')!;
      await pumpAt(tester, const Size(1200, 800));

      final drawing = layout(tester);
      final source = drawing.entriesById[moved.id]!.rect;
      final grabPoint = source.center + const Offset(-9, -4);
      final screenGrab = screenPoint(tester, grabPoint);
      final gesture = await tester.startGesture(
        screenGrab,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kLongPressTimeout);
      OutlinePainter painter() =>
          tester.widget<CustomPaint>(painting).painter! as OutlinePainter;
      expect(painter().grabbedEntryId, moved.id);
      expect(layout(tester).entriesById[moved.id], isNull);
      expect(
        layout(tester).boxesById[from.id]!.rect.height,
        lessThan(drawing.boxesById[from.id]!.rect.height),
      );
      Offset screenPreview() =>
          screenPoint(tester, grabPoint + painter().grabbedEntryOffset!.value);
      expect((screenPreview() - screenGrab).distance, lessThan(0.5));
      expect(painter().dropPlaceholderRect, isNull);

      final target = layout(tester).entriesById[existing.id]!.rect;
      final dropPoint = Offset(target.center.dx, target.top + 8);
      final screenDrop = screenPoint(tester, dropPoint);
      await gesture.moveTo(screenDrop);
      await tester.pump();
      expect((screenPreview() - screenDrop).distance, lessThan(0.5));
      expect(painter().dragTargetId, existing.id);
      expect(painter().dropBefore, isTrue);
      final placeholder = painter().dropPlaceholderRect!;
      expect(placeholder.bottom, target.top);
      expect(placeholder.width, target.width);
      expect(placeholder.overlaps(source), isFalse);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(painter().grabbedEntryId, isNull);
      expect(painter().dropPlaceholderRect, isNull);
      expect(from.children, isEmpty);
      expect(to.children, [moved, existing]);
      expect(moved.children, [descendant]);

      workspace.undoActive();
      await tester.pumpAndSettle();
      expect(document.locate(moved.id)!.parent!.id, from.id);
      workspace.redoActive();
      await tester.pumpAndSettle();
      expect(document.locate(moved.id)!.parent!.id, to.id);
    },
  );

  testWidgets(
    'repeated mouse drags stop at fixed edges and can reverse immediately',
    (tester) async {
      await pumpAt(tester, const Size(1200, 800));
      final id = workspace.active!.document.mainTask.id;
      final centre = layout(tester).boxesById[id]!.rect.center;
      final viewport = tester.getRect(canvas);
      final start = screenPoint(tester, centre);
      final margin = Offset(viewport.width / 4, viewport.height / 4);
      final blank = viewport.topLeft + const Offset(25, 25);
      const beyondEdge = Offset(1600, 1500);

      void expectDisplacement(Offset displacement) {
        expect(
          (screenPoint(tester, centre) - start - displacement).distance,
          lessThan(1),
        );
      }

      await tester.dragFrom(blank, beyondEdge, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expectDisplacement(margin);

      final gesture = await tester.startGesture(
        blank,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(beyondEdge);
      await tester.pumpAndSettle();
      expectDisplacement(margin);

      const reverse = Offset(-60, -50);
      await gesture.moveBy(reverse);
      await tester.pumpAndSettle();
      expectDisplacement(margin + reverse);

      await gesture.moveBy(-beyondEdge * 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expectDisplacement(-margin);
    },
  );

  testWidgets('the canvas fills the space above the tab strip', (tester) async {
    // The nested scroll views reserve the space of their content box. If that
    // box is smaller than the viewport, the horizontal Scrollbar is painted
    // below the visible area and looks like a stray strip at the bottom.
    await pumpAt(tester, const Size(1200, 800));

    final canvasRect = tester.getRect(find.byType(OutlineCanvas));
    final tabStripRect = tester.getRect(find.byType(TabStrip));
    expect(
      canvasRect.bottom,
      closeTo(tabStripRect.top, 1),
      reason: 'the canvas should butt against the tab strip',
    );
  });
}
