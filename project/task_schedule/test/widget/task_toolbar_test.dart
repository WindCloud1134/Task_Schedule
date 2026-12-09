import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

void main() {
  testWidgets(
    'hover badges open read-only previews without selecting the task',
    (tester) async {
      final workspace = WorkspaceController()..newDocument();
      addTearDown(workspace.dispose);
      final session = workspace.active!;
      final root = session.document.mainTask;
      root.details = TaskDetails(
        note: 'Review this',
        noteSpans: [(start: 0, end: 6, marks: NoteMark.bold.bit)],
        websites: ['https://example.com/reference'],
        fileLinks: ['missing-file.txt'],
        style: TaskStyle.forest,
      );
      final child = session.document.addChild(root.id, title: 'Empty Task')!;
      session.document.setCollapsed(child.id, false);
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: workspace,
          child: const MaterialApp(home: AppShell()),
        ),
      );
      await tester.pumpAndSettle();

      final drawing = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      final layout =
          (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter)
              .layout;
      Offset screen(Offset point) =>
          tester.renderObject<RenderBox>(drawing).localToGlobal(point);
      final box = layout.boxesById[root.id]!.rect;
      final boxPoint = screen(box.topLeft + const Offset(14, 16));
      final noteBadge = find.byTooltip('Preview Note');
      final webBadge = find.byTooltip('Preview Websites');
      final filesBadge = find.byTooltip('Preview File Links');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      expect(noteBadge, findsNothing);
      await mouse.moveTo(boxPoint);
      await tester.pump();
      for (final badge in [webBadge, noteBadge, filesBadge]) {
        expect(badge, findsOneWidget);
        expect(tester.getRect(badge).right, lessThan(screen(box.topLeft).dx));
      }
      expect(
        tester.getTopLeft(webBadge).dy,
        closeTo(screen(box.topLeft).dy + 10, 0.01),
      );
      expect(
        tester.getRect(webBadge).bottom,
        closeTo(tester.getRect(noteBadge).top, 0.01),
      );
      expect(
        tester.getRect(noteBadge).bottom,
        closeTo(tester.getRect(filesBadge).top, 0.01),
      );
      final noteButton = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Preview Note',
      );
      expect(
        tester.widget<IconButton>(noteButton).color,
        AppThemePreset.forest.colors.selection,
      );

      final notePoint = tester.getCenter(noteBadge);
      await mouse.moveTo(
        tester.getRect(noteBadge).centerRight + const Offset(2, 0),
      );
      await tester.pump();
      await mouse.moveTo(notePoint);
      await tester.pump();
      await mouse.down(notePoint);
      await mouse.up();
      await tester.pumpAndSettle();
      final readOnly = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(readOnly.textSpan!.toPlainText(), 'Review this');
      expect(
        (readOnly.textSpan!.children!.first as TextSpan).style!.fontWeight,
        FontWeight.bold,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Save'), findsNothing);

      Future<void> closePreview() async {
        await tester.tap(find.byTooltip('Close preview'));
        await tester.pumpAndSettle();
        await mouse.moveTo(boxPoint);
        await tester.pump();
      }

      await closePreview();
      await tester.tap(webBadge);
      await tester.pumpAndSettle();
      expect(find.text('https://example.com/reference'), findsOneWidget);
      expect(find.byTooltip('Open website'), findsOneWidget);
      expect(find.text('Add Website'), findsNothing);
      expect(find.byTooltip('Edit website'), findsNothing);

      await closePreview();
      await tester.tap(filesBadge);
      await tester.pumpAndSettle();
      expect(find.text('missing-file.txt'), findsOneWidget);
      expect(find.text('Add Files'), findsNothing);
      expect(find.byTooltip('Remove link'), findsNothing);
      await tester.tap(find.byTooltip('Open file'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open missing-file.txt'), findsOneWidget);

      await closePreview();
      await mouse.moveTo(screen(layout.boxesById[child.id]!.rect.center));
      await tester.pump();
      expect(noteBadge, findsNothing);
      expect(webBadge, findsNothing);
      expect(filesBadge, findsNothing);
      expect(session.selectedId, isNull);
      expect(session.dirty, isFalse);
      await mouse.removePointer();
    },
  );

  testWidgets(
    'hover previews follow the entry for expanded and collapsed tasks',
    (tester) async {
      final workspace = WorkspaceController()..newDocument();
      addTearDown(workspace.dispose);
      final session = workspace.active!;
      final root = session.document.mainTask;
      root.details = TaskDetails(note: 'Parent note');
      final expanded = session.document.addChild(root.id, title: 'Expanded')!
        ..details = TaskDetails(
          note: 'Expanded note',
          websites: ['https://example.com/child'],
          fileLinks: ['child.txt'],
        );
      session.document.setCollapsed(expanded.id, false);
      final collapsed = session.document.addChild(root.id, title: 'Collapsed')!
        ..details = TaskDetails(note: 'Collapsed note');

      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: workspace,
          child: const MaterialApp(home: AppShell()),
        ),
      );
      await tester.pumpAndSettle();

      final drawing = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      final layout =
          (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter)
              .layout;
      final renderBox = tester.renderObject<RenderBox>(drawing);
      Rect screen(Rect rect) => Rect.fromPoints(
        renderBox.localToGlobal(rect.topLeft),
        renderBox.localToGlobal(rect.bottomRight),
      );
      final expandedEntry = screen(layout.entriesById[expanded.id]!.rect);
      final expandedBox = screen(layout.boxesById[expanded.id]!.rect);
      final collapsedEntry = screen(layout.entriesById[collapsed.id]!.rect);
      expect(layout.boxesById, isNot(contains(collapsed.id)));

      final noteBadge = find.byTooltip('Preview Note');
      final websitesBadge = find.byTooltip('Preview Websites');
      final filesBadge = find.byTooltip('Preview File Links');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(expandedBox.center);
      await tester.pump();
      expect(
        tester.getRect(noteBadge).right,
        closeTo(expandedBox.left - 5, 0.01),
      );

      await mouse.moveTo(expandedEntry.center);
      await tester.pump();
      for (final badge in [websitesBadge, noteBadge, filesBadge]) {
        expect(
          tester.getRect(badge).right,
          closeTo(expandedEntry.left - 5, 0.01),
        );
      }
      expect(
        tester.getCenter(noteBadge).dy,
        closeTo(expandedEntry.center.dy, 0.01),
      );

      await mouse.moveTo(collapsedEntry.topCenter + const Offset(0, 4));
      await tester.pump();
      expect(websitesBadge, findsNothing);
      expect(filesBadge, findsNothing);
      final point = tester.getCenter(noteBadge);
      expect(point.dy, closeTo(collapsedEntry.center.dy, 0.01));
      await mouse.moveTo(Offset(point.dx, collapsedEntry.top + 4));
      await tester.pump();
      expect(noteBadge, findsOneWidget);
      await mouse.moveTo(point);
      await tester.pump();
      await mouse.down(point);
      await mouse.up();
      await tester.pumpAndSettle();

      expect(find.text('Collapsed note', findRichText: true), findsOneWidget);
      expect(find.text('Parent note', findRichText: true), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(session.selectedId, isNull);
      expect(session.dirty, isFalse);
      await mouse.removePointer();
    },
  );

  testWidgets('a selected box exposes and saves all four task tools', (
    tester,
  ) async {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    final session = workspace.active!;
    final document = session.document;
    final branch = document.addChild(document.mainTask.id, title: 'Prepare')!;
    document.addChild(branch.id, title: 'Draft');
    const picker = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const file = r'C:\Plans\Draft.txt';
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'openFile');
      expect(call.arguments['multiple'], true);
      return <String>[file];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();

    final painting = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    final layout =
        (tester.widget<CustomPaint>(painting).painter! as OutlinePainter)
            .layout;
    Offset screen(Offset point) =>
        tester.renderObject<RenderBox>(painting).localToGlobal(point);
    Future<void> click(Offset point) async {
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
    }

    Future<void> tapLabel(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> openTool(String label) async {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }

    await click(screen(layout.entriesById[branch.id]!.rect.center));
    expect(find.byTooltip('Note'), findsNothing);
    final box = layout.boxesById[branch.id]!.rect;
    await click(screen(box.topCenter + const Offset(0, 16)));
    expect(session.selectedId, branch.id);
    for (final label in ['Websites', 'Note', 'Style', 'File Links']) {
      expect(find.byTooltip(label), findsOneWidget);
    }

    await openTool('Note');
    final dialog = find.byType(AlertDialog);
    final noteField = find.descendant(
      of: dialog,
      matching: find.byType(TextField),
    );
    expect(
      (tester.getCenter(dialog) - tester.getCenter(find.byType(Scaffold)))
          .distance,
      lessThan(1),
    );
    await tester.enterText(noteField, 'Line one\nLine two');
    final note = tester.widget<TextField>(noteField).controller!;
    note.selection = const TextSelection(baseOffset: 0, extentOffset: 8);
    await tester.pump();
    for (final label in ['Bold', 'Italic', 'Underline']) {
      await tester.tap(find.byTooltip(label));
      await tester.pump();
    }
    note.selection = TextSelection(
      baseOffset: 0,
      extentOffset: note.text.length,
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Bulleted List'));
    await tester.pump();
    expect(note.text, '• Line one\n• Line two');
    await tester.tap(find.byTooltip('Numbered List'));
    await tester.pump();
    expect(note.text, '1. Line one\n2. Line two');
    await tapLabel('Save');
    expect(branch.details.note, '1. Line one\n2. Line two');
    expect(branch.details.noteSpans, [(start: 3, end: 11, marks: 7)]);

    await openTool('Websites');
    await tapLabel('Add Website');
    await tester.enterText(find.byType(TextFormField), 'javascript:alert(1)');
    await tapLabel('Add');
    expect(find.text('Enter an HTTP or HTTPS address.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'example.com/plan');
    await tapLabel('Add');
    expect(find.text('https://example.com/plan'), findsOneWidget);
    await tapLabel('Save');
    expect(branch.details.websites, ['https://example.com/plan']);

    await openTool('File Links');
    await tapLabel('Add Files');
    expect(find.text(file), findsOneWidget);
    await tapLabel('Save');
    expect(branch.details.fileLinks, [file]);

    await openTool('Style');
    await tapLabel('Forest');
    await tapLabel('Apply');
    expect(branch.details.style, TaskStyle.forest);
    expect(document.mainTask.details, TaskDetails.empty);
    expect(session.dirty, isTrue);

    await click(
      tester.getTopLeft(find.byType(OutlineCanvas)) + const Offset(20, 20),
    );
    expect(find.byTooltip('Note'), findsNothing);
  });
}
