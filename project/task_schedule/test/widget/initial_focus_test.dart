import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';
import 'package:task_schedule/ui/tree/zoom_control.dart';

/// Regression tests for initial and requested viewport focus.
///
/// A document is "focused" when its main task box sits in the middle of the
/// visible canvas. Content that fits entirely stays at the origin instead.
void main() {
  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });

  tearDown(() {
    workspace.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, Size size) async {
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

  /// Adds enough depth and siblings to overflow the viewport.
  void growDocument(WorkspaceController workspace) {
    final document = workspace.active!.document;
    final mainId = document.mainTask.id;
    for (var i = 0; i < 24; i++) {
      document.addChild(mainId, title: 'Sibling $i');
    }
    var parentId = mainId;
    for (var depth = 0; depth < 7; depth++) {
      final child = document.addChild(parentId, title: 'Level $depth');
      if (child == null) {
        break;
      }
      document.addChild(child.id, title: 'Leaf $depth');
      parentId = child.id;
    }
  }

  /// The two scroll positions of the outline canvas.
  (ScrollPosition, ScrollPosition) canvasPositions(WidgetTester tester) {
    final positions = <ScrollPosition>[
      for (final element in find.byType(Scrollable).evaluate())
        tester.state<ScrollableState>(find.byWidget(element.widget)).position,
    ];
    final horizontal = positions.firstWhere((p) => p.axis == Axis.horizontal);
    final vertical = positions.firstWhere((p) => p.axis == Axis.vertical);
    return (horizontal, vertical);
  }

  final outline = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
  );
  final canvas = find.byType(OutlineCanvas);

  OutlineLayout layout(WidgetTester tester) =>
      (tester.widget<CustomPaint>(outline).painter! as OutlinePainter).layout;

  Offset screenPoint(WidgetTester tester, Offset point) =>
      tester.renderObject<RenderBox>(outline).localToGlobal(point);

  Future<void> openMenuAt(WidgetTester tester, Offset point) async {
    await tester.tapAt(
      screenPoint(tester, point),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the blank canvas menu offers only Focus for MainTask', (
    tester,
  ) async {
    final session = workspace.active!;
    growDocument(workspace);
    session.setZoom(0.75);
    await pumpApp(tester, const Size(1024, 740));
    final (horizontal, vertical) = canvasPositions(tester);
    horizontal.jumpTo(horizontal.maxScrollExtent);
    vertical.jumpTo(0);
    await tester.pumpAndSettle();

    final canvasRect = tester.getRect(canvas);
    final mainId = session.document.mainTask.id;
    await tester.tapAt(
      canvasRect.topLeft + const Offset(12, 12),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<String>), findsOneWidget);
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();

    final main = layout(tester).boxesById[mainId]!.rect;
    expect(session.zoom, 1.0);
    expect(session.selectedId, mainId);
    expect(session.dirty, isFalse);
    expect(
      (screenPoint(tester, main.center) - canvasRect.center).distance,
      lessThan(1),
    );
  });

  testWidgets('Focus expands a collapsed entry and centres its box at 100%', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final child = document.addChild(
      document.mainTask.id,
      title: 'Focus target',
    )!;
    // Leave most of the normal right-hand scroll margin behind the main box.
    document.addDependency();
    session.setZoom(0.75);
    await pumpApp(tester, const Size(1024, 740));

    expect(layout(tester).boxesById[child.id], isNull);
    await openMenuAt(tester, layout(tester).entriesById[child.id]!.rect.center);
    await tester.tap(find.text('Focus'));
    await tester.pumpAndSettle();

    final box = layout(tester).boxesById[child.id]!.rect;
    expect(session.zoom, 1.0);
    expect(child.collapsed, isFalse);
    expect(document.canUndo, isTrue);
    expect(
      (screenPoint(tester, box.center) - tester.getCenter(canvas)).distance,
      lessThan(1),
    );

    await openMenuAt(tester, box.center);
    expect(find.text('Add Child'), findsOneWidget);
    expect(find.text('Focus'), findsNothing);
  });

  testWidgets('Alt+Left focuses each parent up to the main task', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final root = document.mainTask;
    final parent = document.addChild(root.id)!;
    final child = document.addChild(parent.id)!;
    document.addChild(child.id);
    await pumpApp(tester, const Size(1024, 740));
    session.select(child.id);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();

    Future<void> focusParent() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    for (final task in [parent, root, root]) {
      await focusParent();
      expect(session.selectedId, task.id);
      final box = layout(tester).boxesById[task.id]!.rect;
      expect(
        (screenPoint(tester, box.center) - tester.getCenter(canvas)).distance,
        lessThan(1),
      );
    }
    expect(child.collapsed, isFalse);
  });

  testWidgets('Focus centres a tall visible box when already at 100%', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final child = document.addChild(document.mainTask.id, title: 'Tall task')!;
    for (var index = 0; index < 24; index++) {
      document.addChild(child.id, title: 'Entry $index');
    }
    await pumpApp(tester, const Size(1000, 700));

    await openMenuAt(tester, layout(tester).entriesById[child.id]!.rect.center);
    final box = layout(tester).boxesById[child.id]!.rect;
    final centre = tester.getCenter(canvas);
    final before = (screenPoint(tester, box.center) - centre).distance;
    await tester.tap(find.text('Focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      (screenPoint(tester, box.center) - centre).distance,
      allOf(greaterThan(1), lessThan(before)),
    );
    await tester.pumpAndSettle();

    expect(box.height, greaterThan(tester.getSize(canvas).height));
    expect(session.zoom, 1.0);
    expect(session.dirty, isFalse);
    expect(
      (screenPoint(tester, box.center) - tester.getCenter(canvas)).distance,
      lessThan(1),
    );
  });

  testWidgets('F6 animates position and zoom together from the current view', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final child = document.addChild(document.mainTask.id, title: 'Target')!;
    document.addChild(child.id);
    session.setZoom(0.4);
    session.select(child.id);
    await pumpApp(tester, const Size(1024, 740));

    final target = layout(tester).boxesById[child.id]!.rect.center;
    final centre = tester.getCenter(canvas);
    final start = screenPoint(tester, target);
    final zoomControl = find.byType(ZoomControl);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pump();
    expect((screenPoint(tester, target) - start).distance, lessThan(1));
    await tester.pump(const Duration(milliseconds: 80));

    expect(
      tester.widget<ZoomControl>(zoomControl).zoom,
      allOf(greaterThan(0.4), lessThan(1.0)),
    );
    expect(
      (screenPoint(tester, target) - centre).distance,
      allOf(greaterThan(1), lessThan((start - centre).distance)),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ZoomControl>(zoomControl).zoom, 1.0);
    expect((screenPoint(tester, target) - centre).distance, lessThan(1));
  });

  testWidgets('dragging interrupts Focus at its current position and scale', (
    tester,
  ) async {
    final session = workspace.active!;
    final root = session.document.mainTask;
    final child = session.document.addChild(root.id)!;
    session.document.addChild(child.id);
    session.setZoom(0.6);
    await pumpApp(tester, const Size(1024, 740));

    final state = tester.state<OutlineCanvasState>(canvas);
    state.focusTaskBox(child.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final target = layout(tester).boxesById[child.id]!.rect.center;
    final before = screenPoint(tester, target);
    final scale = tester.widget<ZoomControl>(find.byType(ZoomControl)).zoom;

    const movement = Offset(48, 34);
    await tester.dragFrom(
      tester.getTopLeft(canvas) + const Offset(24, 24),
      movement,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();

    expect(session.zoom, closeTo(scale, 0.0001));
    expect(
      (screenPoint(tester, target) - before - movement).distance,
      lessThan(1),
    );
  });

  testWidgets('Focus respects the system reduce-motion setting', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final session = workspace.active!;
    session.setZoom(0.6);
    final child = session.document.addChild(session.document.mainTask.id)!;
    session.document.addChild(child.id);
    await pumpApp(tester, const Size(1024, 740));

    tester.state<OutlineCanvasState>(canvas).focusTaskBox(child.id);
    await tester.pump();
    final target = layout(tester).boxesById[child.id]!.rect.center;
    expect(tester.widget<ZoomControl>(find.byType(ZoomControl)).zoom, 1.0);
    expect(
      (screenPoint(tester, target) - tester.getCenter(canvas)).distance,
      lessThan(1),
    );
  });

  testWidgets('a document that fits stays scrolled to the origin', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));

    final (horizontal, vertical) = canvasPositions(tester);
    expect(horizontal.maxScrollExtent, 0);
    expect(vertical.maxScrollExtent, 0);
    expect(horizontal.pixels, 0);
    expect(vertical.pixels, 0);
  });

  testWidgets('opening a large document centres the main task', (tester) async {
    growDocument(workspace);
    await pumpApp(tester, const Size(900, 600));

    final (_, vertical) = canvasPositions(tester);
    expect(
      vertical.maxScrollExtent,
      greaterThan(0),
      reason: 'the sample document should overflow vertically',
    );

    // The main task sits at the top-left of the layout, so only the vertical
    // axis can actually move it towards the middle of the viewport.
    expect(vertical.pixels, greaterThan(0));
  });

  testWidgets('a newly opened tab gets its own initial focus', (tester) async {
    await pumpApp(tester, const Size(900, 600));

    // Fill the second document before it becomes visible, the way opening a
    // real file does: the content is already there when the tab appears.
    final second = workspace.newDocument();
    final document = second.document;
    final mainId = document.mainTask.id;
    for (var i = 0; i < 24; i++) {
      document.addChild(mainId, title: 'Sibling $i');
    }
    var parentId = mainId;
    for (var depth = 0; depth < 7; depth++) {
      final child = document.addChild(parentId, title: 'Level $depth');
      if (child == null) {
        break;
      }
      document.addChild(child.id, title: 'Leaf $depth');
      parentId = child.id;
    }
    await tester.pumpAndSettle();

    final (_, vertical) = canvasPositions(tester);
    expect(
      vertical.pixels,
      greaterThan(0),
      reason: 'the second tab should be focused on its main task too',
    );
    expect(second.pendingInitialFocus, isFalse);
  });

  testWidgets('the initial focus is consumed only once', (tester) async {
    growDocument(workspace);
    await pumpApp(tester, const Size(900, 600));

    final session = workspace.active!;
    expect(session.pendingInitialFocus, isFalse);

    // Scrolling away and rebuilding must not snap the view back.
    final (horizontal, _) = canvasPositions(tester);
    horizontal.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(horizontal.pixels, 0);
  });

  group('scrollOffsetToCentre', () {
    const viewport = Size(800, 600);

    test('a target in the middle needs no scrolling', () {
      const target = Rect.fromLTWH(300, 250, 200, 100);
      expect(
        scrollOffsetToCentre(target, viewport, Axis.horizontal),
        closeTo(0, 0.001),
      );
      expect(
        scrollOffsetToCentre(target, viewport, Axis.vertical),
        closeTo(0, 0.001),
      );
    });

    test('a target past the middle scrolls forward by the difference', () {
      // Centre at (900, 700); the viewport centre is (400, 300), so the target
      // is 500 right and 400 down of it.
      const target = Rect.fromLTWH(800, 650, 200, 100);
      expect(
        scrollOffsetToCentre(target, viewport, Axis.horizontal),
        closeTo(500, 0.001),
      );
      expect(
        scrollOffsetToCentre(target, viewport, Axis.vertical),
        closeTo(400, 0.001),
      );
    });

    test('a target before the middle returns a negative offset', () {
      // Centred at (80, 80): the caller clamps this to the scroll minimum.
      const target = Rect.fromLTWH(0, 0, 160, 160);
      expect(
        scrollOffsetToCentre(target, viewport, Axis.horizontal),
        lessThan(0),
      );
      expect(
        scrollOffsetToCentre(target, viewport, Axis.vertical),
        lessThan(0),
      );
    });

    test('a target taller than the viewport aligns to the top', () {
      // A main task with many children is taller than the window. Centring it
      // would scroll its header off the top, so it starts at the viewport top.
      const target = Rect.fromLTWH(80, 80, 200, 900);
      expect(
        scrollOffsetToCentre(target, viewport, Axis.vertical),
        closeTo(80, 0.001),
      );
    });

    test('a target wider than the viewport aligns to the left', () {
      const target = Rect.fromLTWH(200, 100, 1200, 200);
      expect(
        scrollOffsetToCentre(target, viewport, Axis.horizontal),
        closeTo(200, 0.001),
      );
    });
  });
}
