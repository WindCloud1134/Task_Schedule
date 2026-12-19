import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/document_session.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';
import 'package:task_schedule/ui/tree/zoom_control.dart';

/// Regression tests for Ctrl+wheel zoom.
void main() {
  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });

  tearDown(() {
    workspace.dispose();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Sends one Ctrl+wheel notch at the centre of the canvas.
  Future<void> ctrlWheel(WidgetTester tester, {required bool up}) async {
    final canvasRect = tester.getRect(find.byType(OutlineCanvas));
    final centre = canvasRect.center;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(centre);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      pointer.scroll(Offset(0, up ? -100.0 : 100.0)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  group('Zoom level', () {
    test('a new session starts at 100%', () {
      expect(workspace.active!.zoom, 1.0);
    });

    test('setZoom clamps to the allowed range', () {
      final session = workspace.active!;
      session.setZoom(10);
      expect(session.zoom, DocumentSession.maxZoom);
      session.setZoom(0.01);
      expect(session.zoom, DocumentSession.minZoom);
    });

    test('setZoom reports whether anything changed', () {
      final session = workspace.active!;
      expect(session.setZoom(2.0), isTrue);
      expect(session.setZoom(2.0), isFalse);
    });

    test('each session keeps its own zoom', () {
      final first = workspace.active!;
      first.setZoom(2.0);
      final related = workspace.addDependencyToActive()!;
      final second = workspace.openDependency(related.mainTask.id)!;
      expect(second.zoom, 1.0);
      expect(first.zoom, 2.0);
    });
  });

  group('Ctrl+wheel', () {
    testWidgets('wheel up zooms in', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      expect(session.zoom, 1.0);

      await ctrlWheel(tester, up: true);

      expect(
        session.zoom,
        greaterThan(1.0),
        reason: 'Ctrl+wheel up should zoom in',
      );
    });

    testWidgets('wheel down zooms out', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await ctrlWheel(tester, up: false);

      expect(
        session.zoom,
        lessThan(1.0),
        reason: 'Ctrl+wheel down should zoom out',
      );
    });

    testWidgets('repeated notches accumulate', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await ctrlWheel(tester, up: true);
      final afterOne = session.zoom;
      await ctrlWheel(tester, up: true);

      expect(session.zoom, greaterThan(afterOne));
    });

    testWidgets(
      'rapid partial notches animate around the pointer after scrolling',
      (tester) async {
        final session = workspace.active!;
        final document = session.document;
        final root = document.mainTask.id;
        for (var index = 0; index < 20; index++) {
          document.addChild(root, title: 'Sibling $index');
        }
        var parent = root;
        for (var depth = 0; depth < 6; depth++) {
          parent = document.addChild(parent, title: 'Level $depth')!.id;
        }
        await pumpApp(tester);

        final canvas = find.byType(OutlineCanvas);
        final scrollables = find.descendant(
          of: canvas,
          matching: find.byType(Scrollable),
        );
        for (final state in tester.stateList<ScrollableState>(scrollables)) {
          expect(state.position.maxScrollExtent, greaterThan(0));
          state.position.jumpTo(state.position.maxScrollExtent * 0.4);
        }
        await tester.pumpAndSettle();
        final drawing = find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
        );
        final focal = tester.getCenter(canvas) + const Offset(-140, 90);
        final anchor = tester
            .renderObject<RenderBox>(drawing)
            .globalToLocal(focal);
        final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(focal);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

        final expected = math.pow(DocumentSession.zoomStep, 1.5);
        expect(session.zoom, closeTo(expected, 0.0001));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 42));
        final inFlight = tester
            .widget<ZoomControl>(find.byType(ZoomControl))
            .zoom;
        expect(inFlight, allOf(greaterThan(1.0), lessThan(expected)));
        expect(
          (tester.renderObject<RenderBox>(drawing).localToGlobal(anchor) -
                  focal)
              .distance,
          lessThan(1),
        );

        final movedPointer = focal + const Offset(125, -80);
        final movedAnchor = tester
            .renderObject<RenderBox>(drawing)
            .globalToLocal(movedPointer);
        pointer.hover(movedPointer);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        final finalZoom = DocumentSession.zoomStep * DocumentSession.zoomStep;
        expect(session.zoom, closeTo(finalZoom, 0.0001));

        await tester.pumpAndSettle();
        expect(
          tester.widget<ZoomControl>(find.byType(ZoomControl)).zoom,
          closeTo(finalZoom, 0.0001),
        );
        expect(
          (tester.renderObject<RenderBox>(drawing).localToGlobal(movedAnchor) -
                  movedPointer)
              .distance,
          lessThan(1),
        );
      },
    );

    testWidgets('the zoom level never leaves its bounds', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      for (var i = 0; i < 40; i++) {
        await ctrlWheel(tester, up: true);
      }
      expect(session.zoom, lessThanOrEqualTo(DocumentSession.maxZoom));

      for (var i = 0; i < 80; i++) {
        await ctrlWheel(tester, up: false);
      }
      expect(session.zoom, greaterThanOrEqualTo(DocumentSession.minZoom));
    });

    testWidgets('Ctrl+0 restores 100%', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      session.setZoom(2.5);
      await tester.pumpAndSettle();

      // The shortcut is handled by the canvas focus node, so give it focus the
      // way a click would.
      final canvasRect = tester.getRect(find.byType(OutlineCanvas));
      // Avoid the bottom-right corner: the zoom control sits there.
      await tester.tapAt(canvasRect.bottomLeft + const Offset(30, -30));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(session.zoom, 1.0);
    });
  });

  group('Hit testing follows the zoom', () {
    testWidgets('clicking the box still selects it after zooming', (
      tester,
    ) async {
      await pumpApp(tester);
      final session = workspace.active!;
      session.setZoom(2.0);
      await tester.pumpAndSettle();

      final canvasRect = tester.getRect(find.byType(OutlineCanvas));
      await tester.tapAt(canvasRect.center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(
        session.selectedId,
        session.document.mainTask.id,
        reason: 'hit testing must divide out the zoom',
      );
    });

    testWidgets('clicking the box still selects it when zoomed out', (
      tester,
    ) async {
      await pumpApp(tester);
      final session = workspace.active!;
      session.setZoom(0.5);
      await tester.pumpAndSettle();

      final canvasRect = tester.getRect(find.byType(OutlineCanvas));
      await tester.tapAt(canvasRect.center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(session.selectedId, session.document.mainTask.id);
    });
  });
}
