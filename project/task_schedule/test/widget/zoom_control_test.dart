import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/document_session.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/zoom_control.dart';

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

  group('Appearance', () {
    testWidgets('sits in the bottom-right corner of the canvas', (
      tester,
    ) async {
      await pumpApp(tester);

      final control = tester.getRect(find.byType(ZoomControl));
      final canvas = tester.getRect(find.byType(Scaffold));
      expect(control.right, lessThan(canvas.right));
      expect(control.bottom, lessThan(canvas.bottom));
      // Closer to the right/bottom edges than to the left/top ones.
      expect(canvas.right - control.right, lessThan(80));
      expect(canvas.bottom - control.bottom, lessThan(120));
    });

    testWidgets('shows the current zoom percentage', (tester) async {
      await pumpApp(tester);
      expect(find.text('100%'), findsOneWidget);

      workspace.active!.setZoom(1.5);
      await tester.pumpAndSettle();
      expect(find.text('150%'), findsOneWidget);
    });
  });

  testWidgets('has no background fill', (tester) async {
    await pumpApp(tester);

    final capsule = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(ZoomControl),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = capsule.decoration as BoxDecoration;
    expect(
      decoration.color,
      isNull,
      reason: 'a solid fill would hide the drawing behind the control',
    );
    expect(decoration.border, isNotNull);
  });

  testWidgets('stays visible as the pointer moves in and out', (tester) async {
    await pumpApp(tester);
    final control = find.byType(ZoomControl);
    final fades = find.descendant(
      of: control,
      matching: find.byWidgetPredicate(
        (widget) => widget is AnimatedOpacity || widget is Opacity,
      ),
    );
    expect(fades, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(control));
    await tester.pump(const Duration(milliseconds: 700));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    expect(fades, findsNothing);
    expect(find.text('100%'), findsOneWidget);
  });

  group('Buttons', () {
    testWidgets('the plus button zooms in', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      expect(session.zoom, 1.0);

      await tester.tap(
        find.descendant(
          of: find.byType(ZoomControl),
          matching: find.byIcon(Icons.add),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 42));
      final inFlight = tester
          .widget<ZoomControl>(find.byType(ZoomControl))
          .zoom;
      expect(
        inFlight,
        allOf(greaterThan(1.0), lessThan(DocumentSession.zoomStep)),
      );
      await tester.pumpAndSettle();

      expect(session.zoom, closeTo(DocumentSession.zoomStep, 0.0001));
    });

    testWidgets('the minus button zooms out', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await tester.tap(
        find.descendant(
          of: find.byType(ZoomControl),
          matching: find.byIcon(Icons.remove),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.zoom, lessThan(1.0));
    });

    testWidgets('zoom respects the system reduce-motion setting', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(tester);

      final control = find.byType(ZoomControl);
      await tester.tap(
        find.descendant(of: control, matching: find.byIcon(Icons.add)),
      );
      await tester.pump();

      expect(
        tester.widget<ZoomControl>(control).zoom,
        closeTo(DocumentSession.zoomStep, 0.0001),
      );
    });

    testWidgets('the buttons stop at the zoom limits', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      session.setZoom(DocumentSession.maxZoom);
      await tester.pumpAndSettle();

      final plus = tester.widget<InkWell>(
        find.ancestor(
          of: find.descendant(
            of: find.byType(ZoomControl),
            matching: find.byIcon(Icons.add),
          ),
          matching: find.byType(InkWell),
        ),
      );
      expect(plus.onTap, isNull, reason: 'zoom in is disabled at max zoom');
    });
  });

  group('Editable percentage', () {
    Future<void> typePercent(WidgetTester tester, String value) async {
      await tester.tap(
        find
                .descendant(
                  of: find.byType(ZoomControl),
                  matching: find.byType(TextField),
                )
                .evaluate()
                .isEmpty
            ? find.text('100%')
            : find.byType(TextField),
      );
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(ZoomControl),
        matching: find.byType(TextField),
      );
      expect(field, findsOneWidget, reason: 'clicking opens the input');
      await tester.enterText(field, value);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('clicking the percentage opens an input', (tester) async {
      await pumpApp(tester);
      expect(find.text('100%'), findsOneWidget);

      await tester.tap(find.text('100%'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(ZoomControl),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
    });

    testWidgets('typing a value sets the zoom', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await typePercent(tester, '150');

      expect(session.zoom, closeTo(1.5, 0.0001));
    });

    testWidgets('a value above the maximum clamps to the maximum', (
      tester,
    ) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await typePercent(tester, '999');

      expect(session.zoom, DocumentSession.maxZoom);
    });

    testWidgets('a value below the minimum clamps to the minimum', (
      tester,
    ) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await typePercent(tester, '1');

      expect(session.zoom, DocumentSession.minZoom);
    });

    testWidgets('the field shows the new value after committing', (
      tester,
    ) async {
      await pumpApp(tester);

      await typePercent(tester, '250');

      expect(find.text('250%'), findsOneWidget);
    });
  });
}
