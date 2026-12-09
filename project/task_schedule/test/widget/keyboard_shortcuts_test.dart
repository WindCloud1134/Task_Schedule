import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/shortcut_preferences.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

Future<void> pressControl(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.sendKeyEvent(key);
  if (shift) {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> clickControl(
  WidgetTester tester,
  Offset position, {
  int buttons = kPrimaryMouseButton,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.tapAt(position, kind: PointerDeviceKind.mouse, buttons: buttons);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });
  tearDown(() => workspace.dispose());

  Future<void> pumpShell(
    WidgetTester tester, {
    ShortcutPreferences? shortcuts,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: MaterialApp(home: AppShell(shortcutPreferences: shortcuts)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the default tab shortcuts work on startup and wrap', (
    tester,
  ) async {
    await pumpShell(tester);
    final first = workspace.active;
    await pressControl(tester, LogicalKeyboardKey.keyN);
    final second = workspace.active;
    expect(workspace.sessions, [first, second]);
    await pressControl(tester, LogicalKeyboardKey.pageDown);
    expect(workspace.active, same(first));
    await pressControl(tester, LogicalKeyboardKey.tab, shift: true);
    expect(workspace.active, same(second));
    await pressControl(tester, LogicalKeyboardKey.keyW);
    expect(workspace.sessions, [first]);
  });

  testWidgets(
    'task shortcuts preserve input editing and undo or redo committed edits',
    (tester) async {
      await pumpShell(tester);
      final document = workspace.active!.document;
      await clickControl(tester, tester.getCenter(find.byType(OutlineCanvas)));
      final title = find.byType(TextField);
      expect(title, findsOneWidget);

      await tester.enterText(title, 'First task');
      await pressControl(tester, LogicalKeyboardKey.keyN);
      expect(workspace.sessions, hasLength(1));
      expect(title, findsOneWidget);
      await pressControl(tester, LogicalKeyboardKey.backspace);
      expect(document.mainTask.children, hasLength(1));
      expect(title, findsOneWidget);
      await tester.enterText(title, 'First task');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(document.mainTask.children.single.title, 'First task');

      await pressControl(tester, LogicalKeyboardKey.keyZ);
      expect(document.mainTask.children.single.title, 'New Task');
      await pressControl(tester, LogicalKeyboardKey.keyZ, shift: true);
      expect(document.mainTask.children.single.title, 'First task');

      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      workspace.active!.setZoom(1.5);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(workspace.active!.zoom, 1.0);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(document.mainTask.children, hasLength(1));
      await pressControl(tester, LogicalKeyboardKey.delete);
      expect(document.mainTask.children, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(document.mainTask.children, hasLength(1));
      await pressControl(tester, LogicalKeyboardKey.backspace);
      expect(document.mainTask.children, isEmpty);
    },
  );

  testWidgets(
    'Ctrl and Alt clicks target the enclosing task and the entry respectively',
    (tester) async {
      final session = workspace.active!;
      final document = session.document;
      final main = document.mainTask;
      final child = document.addChild(main.id, title: 'Clicked task')!;
      session.select(main.id);
      session.setZoom(0.85);
      await pumpShell(tester);
      final outline = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      OutlinePainter painter() =>
          tester.widget<CustomPaint>(outline).painter! as OutlinePainter;
      Offset screenPoint(Offset point) =>
          tester.renderObject<RenderBox>(outline).localToGlobal(point);
      Offset entryPoint(String id) =>
          screenPoint(painter().layout.entriesById[id]!.rect.center);
      Offset headerPoint(String id) {
        final box = painter().layout.boxesById[id]!;
        return screenPoint(
          Offset(box.rect.center.dx, box.rect.top + box.headerHeightOffset / 2),
        );
      }

      final position = entryPoint(child.id);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final drag = await tester.startGesture(
        position,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(40, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(main.children, [child]);
      expect(child.children, isEmpty);

      final click = await tester.startGesture(
        position,
        kind: PointerDeviceKind.mouse,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await click.up();
      await tester.pumpAndSettle();

      expect(main.children, hasLength(2));
      expect(main.children.first, same(child));
      expect(child.children, isEmpty);
      expect(session.selectedId, main.children.last.id);
      expect(find.byType(TextField), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.tapAt(entryPoint(child.id), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(main.children, hasLength(2));
      final nested = child.children.single;
      expect(session.selectedId, nested.id);
      expect(find.byType(TextField), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      await clickControl(tester, entryPoint(nested.id));
      expect(main.children, hasLength(2));
      expect(child.children, hasLength(2));
      expect(child.children.first, same(nested));
      expect(nested.children, isEmpty);
      expect(session.selectedId, child.children.last.id);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.tapAt(headerPoint(child.id), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(child.children, hasLength(2));

      for (final point in [
        entryPoint(child.id),
        headerPoint(child.id),
        tester.getTopLeft(find.byType(OutlineCanvas)) + const Offset(12, 12),
      ]) {
        await clickControl(tester, point, buttons: kSecondaryMouseButton);
        expect(document.dependencies, isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      await clickControl(
        tester,
        headerPoint(main.id),
        buttons: kSecondaryMouseButton,
      );
      expect(document.dependencies, hasLength(1));
      expect(find.byType(PopupMenuItem<String>), findsNothing);
    },
  );

  testWidgets('Ctrl-click opens a RelTask and reuses its existing tab', (
    tester,
  ) async {
    final root = workspace.active!;
    final dependency = root.document.addDependency(title: 'Preparation');
    root.setZoom(0.85);
    await pumpShell(tester);

    Offset previewCenter() {
      final outline = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      final painter =
          tester.widget<CustomPaint>(outline).painter! as OutlinePainter;
      return tester
          .renderObject<RenderBox>(outline)
          .localToGlobal(painter.layout.dependencies.single.rect.center);
    }

    await tester.tapAt(previewCenter(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(workspace.sessions, [root]);

    await clickControl(tester, previewCenter());
    final opened = workspace.active!;
    expect(opened.document, same(dependency));
    expect(workspace.sessions, [root, opened]);
    expect(find.text('Preparation'), findsOneWidget);

    workspace.activate(0);
    await tester.pumpAndSettle();
    await clickControl(tester, previewCenter());
    expect(workspace.active, same(opened));
    expect(workspace.sessions, [root, opened]);
    expect(root.document.mainTask.children, isEmpty);
    expect(dependency.mainTask.children, isEmpty);
    expect(opened.dirty, isFalse);
  });

  testWidgets('closing a dirty tab with a shortcut asks before discarding', (
    tester,
  ) async {
    await pumpShell(tester);
    final session = workspace.active!;
    workspace.renameInActive(session.document.mainTask.id, 'Edited');
    await tester.pumpAndSettle();

    await pressControl(tester, LogicalKeyboardKey.keyW);
    expect(find.text('Unsaved changes'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(workspace.active, same(session));
    expect(session.dirty, isTrue);
  });

  testWidgets('Settings rejects a conflict and replaces the active shortcut', (
    tester,
  ) async {
    await pumpShell(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppCommand.shortcuts.label));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey(AppCommand.newFile)));
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.keyO);
    expect(find.textContaining('is assigned to Open'), findsOneWidget);

    await pressControl(tester, LogicalKeyboardKey.keyN, shift: true);
    expect(find.text('Ctrl+Shift+N'), findsOneWidget);
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(2), '280');
    await tester.tap(find.text('Keyboard Shortcuts'));
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+Shift+N'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlineCanvas>(find.byType(OutlineCanvas))
          .layoutSettings
          .boxWidth,
      280,
    );
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+Shift+N'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.keyN);
    expect(workspace.sessions, hasLength(1));
    await pressControl(tester, LogicalKeyboardKey.keyN, shift: true);
    expect(workspace.sessions, hasLength(2));

    await pressControl(tester, LogicalKeyboardKey.comma);
    await tester.tap(find.text('Restore Defaults'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.keyN);
    expect(workspace.sessions, hasLength(3));
  });

  testWidgets(
    'the shortcut table keeps its headings visible and clears a row',
    (tester) async {
      await pumpShell(tester);
      await pressControl(tester, LogicalKeyboardKey.comma);

      for (final heading in ['Action', 'Shortcut', 'Clear']) {
        expect(find.text(heading), findsOneWidget);
      }
      final shortcut = find.byKey(const ValueKey(AppCommand.newFile));
      final heading = find.text('Shortcut');
      final headingPosition = tester.getTopLeft(heading);
      final rowPosition = tester.getTopLeft(shortcut);
      final rows = find.ancestor(
        of: shortcut,
        matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(rows, const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading), headingPosition);
      expect(tester.getTopLeft(shortcut).dy, lessThan(rowPosition.dy));

      await tester.drag(rows, const Offset(0, 250));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear New'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: shortcut, matching: find.text('Unassigned')),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      await pressControl(tester, LogicalKeyboardKey.keyN);
      expect(workspace.sessions, hasLength(1));
    },
  );

  testWidgets('Settings records mouse shortcuts and checks for conflicts', (
    tester,
  ) async {
    await pumpShell(tester);
    await pressControl(tester, LogicalKeyboardKey.comma);
    await tester.tap(find.byKey(const ValueKey(AppCommand.newFile)));
    await tester.pumpAndSettle();
    final capture = find.textContaining('hold Ctrl or Alt and click here');

    await clickControl(tester, tester.getCenter(capture));
    expect(
      find.text('Ctrl+Left Click is assigned to Add Child.'),
      findsOneWidget,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tapAt(
      tester.getCenter(capture),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(
      find.text('Alt+Left Click is assigned to Add Child to Subtask Entry.'),
      findsOneWidget,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tapAt(
      tester.getCenter(capture),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.text('Alt+Right Click'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tapAt(
      tester.getCenter(find.byType(OutlineCanvas)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(workspace.sessions, hasLength(2));
  });

  test('saved bindings and unassigned commands survive a reload', () async {
    final directory = await Directory.systemTemp.createTemp('task_shortcuts_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/shortcuts.json');
    final preferences = await ShortcutPreferences.load(file);
    const replacement = ShortcutBinding.mouse(
      ShortcutMouseButton.right,
      control: true,
      shift: true,
    );
    final bindings = defaultShortcuts()
      ..[AppCommand.newFile] = [replacement]
      ..[AppCommand.closeTab] = [];
    await preferences.save(bindings);

    final reloaded = await ShortcutPreferences.load(file);
    expect(reloaded.bindings[AppCommand.newFile], [replacement]);
    expect(reloaded.bindings[AppCommand.closeTab], isEmpty);
    expect(
      reloaded.bindings[AppCommand.addEntryChild],
      AppCommand.addEntryChild.defaults,
    );
    await reloaded.save(defaultShortcuts());
    expect(
      (await ShortcutPreferences.load(file)).bindings[AppCommand.newFile],
      AppCommand.newFile.defaults,
    );
  });

  test(
    'saved old defaults migrate while a customized task shortcut is kept',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'task_shortcuts_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/shortcuts.json');
      await file.writeAsString(
        jsonEncode({
          'addChild': [
            {'key': LogicalKeyboardKey.enter.keyId, 'ctrl': true},
          ],
          'addDependency': [
            {'key': LogicalKeyboardKey.f5.keyId},
          ],
          'deleteSelected': [
            {'key': LogicalKeyboardKey.delete.keyId},
          ],
        }),
      );
      final preferences = await ShortcutPreferences.load(file);
      expect(
        preferences.bindings[AppCommand.addChild],
        AppCommand.addChild.defaults,
      );
      expect(
        preferences.bindings[AppCommand.deleteSelected],
        AppCommand.deleteSelected.defaults,
      );
      expect(preferences.bindings[AppCommand.addDependency], const [
        ShortcutBinding.key(LogicalKeyboardKey.f5),
      ]);
    },
  );
}
