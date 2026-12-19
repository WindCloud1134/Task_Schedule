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
  Rect expectTopToolbar(WidgetTester tester) {
    final canvas = tester.getRect(find.byType(OutlineCanvas));
    final buttons = [
      for (final label in ['Websites', 'Note', 'Style', 'File Links'])
        tester.getRect(find.byTooltip(label).hitTestable()),
    ];
    for (var i = 1; i < buttons.length; i++) {
      expect(buttons[i].left, greaterThanOrEqualTo(buttons[i - 1].right));
      expect(buttons[i].center.dy, closeTo(buttons.first.center.dy, 0.01));
    }
    final bounds = buttons.first.expandToInclude(buttons.last);
    expect(bounds.center.dx, closeTo(canvas.center.dx, 0.01));
    expect(bounds.center.dy, closeTo(canvas.top + 35, 0.01));
    return bounds;
  }

  testWidgets(
    'hover badges preview content without selecting or modifying the task',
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
      expect(find.byTooltip('Remove website'), findsOneWidget);
      expect(find.text('Add Website'), findsNothing);
      expect(find.byTooltip('Edit website'), findsNothing);

      await closePreview();
      await tester.tap(filesBadge);
      await tester.pumpAndSettle();
      expect(find.text('missing-file.txt'), findsOneWidget);
      expect(find.text('Add Files'), findsNothing);
      expect(find.byTooltip('Remove file link'), findsOneWidget);
      await tester.tap(find.byTooltip('Open file or folder'));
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
      expect(find.byTooltip('Note'), findsNothing);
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

      await mouse.down(expandedEntry.center);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(session.selectedId, expanded.id);
      expect(find.byTooltip('Note'), findsOneWidget);
      for (final point in [expandedEntry.center, expandedBox.center]) {
        await mouse.moveTo(point);
        await tester.pumpAndSettle();
        for (final badge in [websitesBadge, noteBadge, filesBadge]) {
          expect(badge, findsNothing);
        }
      }
      await mouse.moveTo(collapsedEntry.center);
      await tester.pumpAndSettle();
      expect(noteBadge.hitTestable(), findsOneWidget);
      expect(tester.getRect(noteBadge).right, lessThan(collapsedEntry.left));
      await mouse.moveTo(expandedEntry.center);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(noteBadge, findsOneWidget);
      expect(find.byTooltip('Note'), findsNothing);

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
      await tester.tap(find.text('Edit').hitTestable());
      await tester.pumpAndSettle();
      final editor = find.byType(TextField);
      expect(
        tester.widget<TextField>(editor).controller!.text,
        'Collapsed note',
      );
      await tester.enterText(editor, 'Edited from preview');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(session.dirty, isTrue);
      expect(session.selectedId, isNull);
      expect(collapsed.details.note, 'Edited from preview');
      expect(collapsed.collapsed, isTrue);
      expect(root.details.note, 'Parent note');
      workspace.undoActive();
      await tester.pumpAndSettle();
      await mouse.moveTo(collapsedEntry.center);
      await tester.pumpAndSettle();
      await tester.tap(noteBadge);
      await tester.pumpAndSettle();
      expect(find.text('Collapsed note', findRichText: true), findsOneWidget);
      await mouse.removePointer();
    },
  );

  for (final websites in [true, false]) {
    final label = websites ? 'Websites' : 'File Links';
    testWidgets(
      '$label preview confirms each removal and opens the link manager',
      (tester) async {
        final workspace = WorkspaceController()..newDocument();
        addTearDown(workspace.dispose);
        final session = workspace.active!;
        final root = session.document.mainTask;
        final links = websites
            ? ['https://example.com/one', 'https://example.com/two']
            : [r'C:\Plans\file.txt', r'C:\Plans\Folder'];
        root.details = TaskDetails(
          note: 'Keep this',
          websites: websites ? links : [],
          fileLinks: websites ? [] : links,
        );
        List<String> current() => websites
            ? session.document.mainTask.details.websites
            : session.document.mainTask.details.fileLinks;
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: workspace,
            child: const MaterialApp(home: AppShell()),
          ),
        );
        await tester.pumpAndSettle();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        final center = tester.getCenter(find.byType(OutlineCanvas));
        Future<void> tap(Finder finder) async {
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await mouse.moveTo(center);
        await tester.pumpAndSettle();
        final badge = find.byTooltip('Preview $label');
        await tap(badge);
        final remove = find.byTooltip(
          websites ? 'Remove website' : 'Remove file link',
        );
        expect(remove, findsNWidgets(2));
        await tap(remove.last);
        expect(
          find.text(websites ? 'Remove website?' : 'Remove file link?'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(links.last),
          ),
          findsOneWidget,
        );
        await tap(find.text('Cancel'));
        expect(current(), links);
        expect(session.dirty, isFalse);
        expect(session.document.canUndo, isFalse);
        await tap(remove.last);
        await tap(find.text('Remove'));
        expect(current(), [links.first]);
        expect(remove, findsOneWidget);
        expect(find.text(links.last), findsNothing);
        await tap(find.widgetWithText(TextButton, 'Add'));
        expect(
          find.text(websites ? 'Add Website' : 'Add Files'),
          findsOneWidget,
        );
        if (!websites) expect(find.text('Add Folder'), findsOneWidget);
        expect(find.byTooltip('Remove link'), findsOneWidget);
        await tap(find.text('Cancel'));
        await tap(remove);
        await tap(find.text('Remove'));
        expect(current(), isEmpty);
        expect(find.byTooltip('Close preview'), findsNothing);
        expect(session.selectedId, isNull);
        expect(session.dirty, isTrue);
        await mouse.moveTo(center);
        await tester.pumpAndSettle();
        expect(badge, findsNothing);
        workspace.undoActive();
        await tester.pumpAndSettle();
        expect(current(), [links.first]);
        expect(badge, findsOneWidget);
        workspace.undoActive();
        await tester.pumpAndSettle();
        expect(current(), links);
        expect(session.document.mainTask.details.note, 'Keep this');
        await tap(badge);
        await tap(find.widgetWithText(TextButton, 'Add'));
        if (websites) {
          await tap(find.text('Add Website'));
          await tester.enterText(
            find.byType(TextFormField),
            'example.com/three',
          );
          await tap(find.widgetWithText(FilledButton, 'Add'));
        } else {
          const picker = MethodChannel('plugins.flutter.io/file_selector');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(picker, (call) async {
            expect(call.method, 'getDirectoryPath');
            return r'C:\New folder';
          });
          addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
          await tap(find.text('Add Folder'));
        }
        await tap(find.text('Save'));
        expect(current(), [
          ...links,
          websites ? 'https://example.com/three' : r'C:\New folder',
        ]);
        expect(find.byTooltip('Close preview'), findsNothing);
        await mouse.removePointer();
      },
    );
  }

  testWidgets('the pinned toolbar follows the active tab selection', (
    tester,
  ) async {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    final session = workspace.active!;
    final root = session.document.mainTask;
    for (var i = 0; i < 30; i++) {
      session.document.addChild(root.id);
    }
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Note'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(session.selectedId, root.children.last.id);
    final toolbar = expectTopToolbar(tester);
    final scroll = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((state) => state.position)
        .firstWhere((position) => position.axis == Axis.vertical);
    expect(scroll.pixels, greaterThan(0));
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(expectTopToolbar(tester), toolbar);
    final related = workspace.addDependencyToActive()!;
    workspace.openDependency(related.mainTask.id);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Note'), findsNothing);
    workspace.activate(0);
    await tester.pumpAndSettle();
    expect(expectTopToolbar(tester), toolbar);
    session.select(null);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Note'), findsNothing);
  });

  testWidgets(
    'a collapsed entry edits its own details from the toolbar at different zooms',
    (tester) async {
      final workspace = WorkspaceController()..newDocument();
      addTearDown(workspace.dispose);
      final session = workspace.active!;
      final document = session.document;
      final entry = document.addChild(document.mainTask.id, title: 'Review')!;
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
      Rect entryRect() {
        final layout =
            (tester.widget<CustomPaint>(painting).painter! as OutlinePainter)
                .layout;
        final rect = layout.entriesById[entry.id]!.rect;
        final drawing = tester.renderObject<RenderBox>(painting);
        return Rect.fromPoints(
          drawing.localToGlobal(rect.topLeft),
          drawing.localToGlobal(rect.bottomRight),
        );
      }

      await tester.tapAt(entryRect().center, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      for (final zoom in [1.0, 0.75, 1.5]) {
        session.setZoom(zoom);
        await tester.pumpAndSettle();
        expectTopToolbar(tester);
      }
      await tester.tap(find.byTooltip('Note'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Notes for review');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(entry.details.note, 'Notes for review');
      expect(entry.collapsed, isTrue);
      expect(document.mainTask.details, TaskDetails.empty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byTooltip('Note'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Note'), findsOneWidget);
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
    const folder = r'C:\Plans\Shared materials';
    messenger.setMockMethodCallHandler(picker, (call) async {
      if (call.method == 'getDirectoryPath') return folder;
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

    final entry = layout.entriesById[branch.id]!.rect;
    await click(screen(entry.center));
    final entryToolbar = expectTopToolbar(tester);
    final box = layout.boxesById[branch.id]!.rect;
    await click(screen(box.topCenter + const Offset(0, 16)));
    expect(session.selectedId, branch.id);
    expect(expectTopToolbar(tester), entryToolbar);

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
    await tapLabel('Add Folder');
    await tapLabel('Add Folder');
    expect(find.text(folder), findsOneWidget);
    await tapLabel('Save');
    expect(branch.details.fileLinks, [file, folder]);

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
