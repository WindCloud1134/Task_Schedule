import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_node.dart';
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

Future<void> pressAlt(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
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

  testWidgets('keyboard-only creation distinguishes a box, sibling and child', (
    tester,
  ) async {
    await pumpShell(tester);
    final session = workspace.active!;
    final root = session.document.mainTask;
    Future<void> name(String title) async {
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), title);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(session.selectedId, root.id);
    await pressAlt(tester, LogicalKeyboardKey.enter);
    expect(root.children, isEmpty);
    await pressControl(tester, LogicalKeyboardKey.enter);
    await name('First');
    await pressControl(tester, LogicalKeyboardKey.enter);
    await name('Second');
    expect(root.children.map((task) => task.title), ['First', 'Second']);
    final branch = root.children.last;
    await pressAlt(tester, LogicalKeyboardKey.enter);
    await name('Nested');
    expect(branch.children.single.title, 'Nested');
    expect(branch.collapsed, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(session.selectedId, branch.id);
    expect(branch.collapsed, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.enter);
    await name('From box');
    expect(branch.children.map((task) => task.title), ['Nested', 'From box']);
    expect(root.children, hasLength(2));
  });

  testWidgets(
    'arrows navigate levels while Ctrl+arrows change expansion in place',
    (tester) async {
      final session = workspace.active!;
      final doc = session.document;
      final branch = doc.addChild(doc.mainTask.id)!;
      final child = doc.addChild(branch.id)!;
      await pumpShell(tester);
      Future<void> key(LogicalKeyboardKey value) async {
        await tester.sendKeyEvent(value);
        await tester.pumpAndSettle();
      }

      await key(LogicalKeyboardKey.home);
      await key(LogicalKeyboardKey.arrowRight);
      expect(session.selectedId, branch.id);
      await pressControl(tester, LogicalKeyboardKey.arrowLeft);
      expect(branch.collapsed, isTrue);
      expect(session.selectedId, branch.id);
      await pressControl(tester, LogicalKeyboardKey.arrowRight);
      expect(branch.collapsed, isFalse);
      expect(session.selectedId, branch.id);
      await pressControl(tester, LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.arrowRight);
      expect(session.selectedId, child.id);
      expect(branch.collapsed, isFalse);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(session.selectedId, branch.id);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(session.selectedId, doc.mainTask.id);
      expect(branch.collapsed, isFalse);
      await key(LogicalKeyboardKey.end);
      expect(session.selectedId, child.id);
      await pressControl(tester, LogicalKeyboardKey.arrowRight);
      expect(child.collapsed, isFalse);
      await pressControl(tester, LogicalKeyboardKey.arrowLeft);
      expect(child.collapsed, isTrue);
    },
  );

  testWidgets(
    'Alt+Left enters the task toolbar and Escape returns to the selection',
    (tester) async {
      final session = workspace.active!;
      final doc = session.document;
      final child = doc.addChild(doc.mainTask.id)!;
      await pumpShell(tester);
      Future<void> key(LogicalKeyboardKey value) async {
        await tester.sendKeyEvent(value);
        await tester.pumpAndSettle();
      }

      bool focused(String label) => tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == label,
            ),
          )
          .focusNode!
          .hasPrimaryFocus;
      await key(LogicalKeyboardKey.home);
      await pressAlt(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused('Websites'), isTrue);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(focused('File Links'), isTrue);
      await key(LogicalKeyboardKey.tab);
      expect(focused('Websites'), isTrue);
      await key(LogicalKeyboardKey.escape);
      expect(session.selectedId, doc.mainTask.id);
      await key(LogicalKeyboardKey.arrowRight);
      expect(session.selectedId, child.id);
      await pressAlt(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused('Websites'), isTrue);
      await key(LogicalKeyboardKey.arrowDown);
      expect(focused('Note'), isTrue);
      await key(LogicalKeyboardKey.enter);
      expect(find.text('Task note'), findsOneWidget);
      await key(LogicalKeyboardKey.escape);
      expect(session.selectedId, child.id);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(session.selectedId, doc.mainTask.id);
    },
  );

  testWidgets('keyboard selection scrolls into view and edits the new row', (
    tester,
  ) async {
    final session = workspace.active!;
    final doc = session.document;
    for (var i = 0; i < 27; i++) {
      doc.addChild(doc.mainTask.id);
    }
    await pumpShell(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(session.selectedId, doc.mainTask.children.last.id);
    expect(find.byTooltip('Note').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.numpadEnter);
    expect(doc.mainTask.children, hasLength(28));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(session.selectedId, doc.mainTask.children.last.id);
    expect(find.byTooltip('Note').hitTestable(), findsOneWidget);
  });

  testWidgets('Ctrl+E accepts arrow selection without a mouse', (tester) async {
    final doc = workspace.activeDocument!;
    final child = doc.addChild(doc.mainTask.id)!
      ..status = TaskStatus.notStarted;
    await pumpShell(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.keyE);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(child.status, TaskStatus.inProgress);
    expect(doc.mainTask.status, isNull);
    expect(workspace.active!.selectedId, child.id);
  });

  testWidgets('the default tab shortcuts work on startup and wrap', (
    tester,
  ) async {
    await pumpShell(tester);
    final first = workspace.active;
    final related = workspace.activeDocument!.addDependency();
    workspace.openDependency(related.mainTask.id);
    await tester.pumpAndSettle();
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
    'copy shortcuts capture a task or its whole subtree across tabs',
    (tester) async {
      final session = workspace.active!;
      final doc = session.document;
      final source = doc.addChild(doc.mainTask.id, title: 'Review')!;
      final child = doc.addChild(source.id, title: 'Check')!;
      doc.addChild(child.id, title: 'Verify');
      source.collapsed = true;
      final target = doc.addChild(doc.mainTask.id)!;
      await pumpShell(tester);
      await pressControl(tester, LogicalKeyboardKey.keyC);
      expect(workspace.hasCopiedTask, isFalse);
      session.select(source.id);
      await pressControl(tester, LogicalKeyboardKey.keyC);
      expect(session.dirty, isFalse);
      expect(doc.canUndo, isFalse);
      session.select(target.id);
      await pressControl(tester, LogicalKeyboardKey.keyV);
      expect(target.children.single.title, 'Review');
      expect(target.children.single.children, isEmpty);
      expect(target.collapsed, isFalse);
      expect(session.selectedId, target.id);
      expect(session.dirty, isTrue);

      session.select(source.id);
      await pressControl(tester, LogicalKeyboardKey.keyC, shift: true);
      workspace.renameInActive(source.id, 'Changed');
      final related = workspace.addDependencyToActive()!;
      final other = workspace.openDependency(related.mainTask.id)!;
      final root = other.document.mainTask;
      other.select(root.id);
      await tester.pumpAndSettle();
      await pressControl(tester, LogicalKeyboardKey.keyV);
      final copy = root.children.single;
      expect(copy.title, 'Review');
      expect(copy.children.single.children.single.title, 'Verify');
      expect(copy.collapsed, isTrue);
      await pressControl(tester, LogicalKeyboardKey.keyZ);
      expect(other.document.mainTask.children, isEmpty);
      await pressControl(tester, LogicalKeyboardKey.keyY);
      expect(other.document.mainTask.children.single.id, copy.id);
      await pressControl(tester, LogicalKeyboardKey.keyV);
      expect(other.document.mainTask.children, hasLength(2));
      expect(other.document.mainTask.children.last.id, isNot(copy.id));
    },
  );

  testWidgets(
    'copy from an entry menu and paste from Edit into another entry',
    (tester) async {
      final doc = workspace.activeDocument!;
      final source = doc.addChild(doc.mainTask.id, title: 'Source')!;
      final target = doc.addChild(doc.mainTask.id, title: 'Target')!;
      await pumpShell(tester);
      final drawing = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
      );
      final layout =
          (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter)
              .layout;
      Offset point(String id) => tester
          .renderObject<RenderBox>(drawing)
          .localToGlobal(layout.entriesById[id]!.rect.center);
      await tester.tapAt(
        point(source.id),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy with Subtasks'), findsOneWidget);
      await tester.tap(find.text('Copy Task Only'));
      await tester.pumpAndSettle();
      await tester.tapAt(point(target.id), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste as Subtask'));
      await tester.pumpAndSettle();
      expect(target.children.single.title, source.title);
      expect(target.children.single.id, isNot(source.id));
    },
  );

  testWidgets('Ctrl+E anchors to the selected box or entry and edits only it', (
    tester,
  ) async {
    final session = workspace.active!;
    final document = session.document;
    final root = document.mainTask;
    final task = document.addChild(root.id)!;
    final leaf = document.addChild(task.id)!;
    leaf.status = TaskStatus.failed;
    session.setZoom(0.85);
    await pumpShell(tester);

    final drawing = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is OutlinePainter,
    );
    final layout =
        (tester.widget<CustomPaint>(drawing).painter! as OutlinePainter).layout;
    Offset screen(Offset point) =>
        tester.renderObject<RenderBox>(drawing).localToGlobal(point);
    Finder option(TaskStatus? status) =>
        find.byKey(ValueKey<TaskStatus?>(status));
    Future<void> open(Offset target, Offset icon) async {
      await tester.tapAt(screen(target), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await pressControl(tester, LogicalKeyboardKey.keyE);
      final first = tester.getRect(option(TaskStatus.notStarted));
      final last = tester.getRect(option(null));
      expect(first.right, lessThan(screen(icon).dx));
      expect(first.right, greaterThan(screen(icon).dx - 30));
      expect((first.top + last.bottom) / 2, closeTo(screen(icon).dy, 0.5));
      expect(find.text('Apply To'), findsNothing);
    }

    await pressControl(tester, LogicalKeyboardKey.keyE);
    expect(option(null), findsNothing);
    final entry = layout.entriesById[task.id]!;
    await open(entry.rect.center, entry.statusRect.center);
    await tester.tap(option(TaskStatus.completed));
    await tester.pumpAndSettle();
    expect(task.status, TaskStatus.completed);
    expect(leaf.status, TaskStatus.failed);
    expect(root.status, isNull);

    final box = layout.boxesById[task.id]!;
    await open(box.titleRect(layout.metrics).center, box.statusRect.center);
    await tester.tap(option(null));
    await tester.pumpAndSettle();
    expect(task.status, isNull);
    expect(leaf.status, TaskStatus.failed);
    expect(session.selectedId, task.id);

    final leafEntry = layout.entriesById[leaf.id]!;
    await open(leafEntry.rect.center, leafEntry.statusRect.center);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(option(null), findsNothing);
    expect(leaf.status, TaskStatus.failed);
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
      await pressControl(tester, LogicalKeyboardKey.keyE);
      expect(find.byKey(const ValueKey<TaskStatus?>(null)), findsNothing);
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
    final original = workspace.active;
    await pressControl(tester, LogicalKeyboardKey.keyN);
    expect(workspace.sessions.single, same(original));
    await pressControl(tester, LogicalKeyboardKey.keyN, shift: true);
    final replacement = workspace.sessions.single;
    expect(replacement, isNot(same(original)));

    await pressControl(tester, LogicalKeyboardKey.comma);
    await tester.tap(find.text('Restore Defaults'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.keyN);
    expect(workspace.sessions.single, isNot(same(replacement)));
  });

  testWidgets('shortcut settings omit menu-only actions by default', (
    tester,
  ) async {
    await pumpShell(tester);
    await pressControl(tester, LogicalKeyboardKey.comma);

    for (final command in [
      AppCommand.exit,
      AppCommand.fitCanvas,
      AppCommand.hideEmptyCounts,
      AppCommand.importExcel,
      AppCommand.importLegacyTask,
      AppCommand.exportSvg,
      AppCommand.exportExcel,
      AppCommand.recentFiles,
      AppCommand.restoreWorkspace,
      AppCommand.recoverDrafts,
      AppCommand.theme,
      AppCommand.taskBoxSpacing,
    ]) {
      expect(find.byKey(ValueKey(command)), findsNothing);
    }
    for (final command in AppCommand.values.where(
      (c) => c.defaults.isNotEmpty,
    )) {
      expect(find.byKey(ValueKey(command)), findsOneWidget);
    }
    expect(find.text('Unassigned'), findsNothing);
  });

  testWidgets('older custom bindings stay editable until cleared and applied', (
    tester,
  ) async {
    const custom = ShortcutBinding.key(LogicalKeyboardKey.f8);
    final shortcuts = ShortcutPreferences(
      bindings: defaultShortcuts()
        ..[AppCommand.exit] = [custom]
        ..[AppCommand.newFile] = [],
    );
    await pumpShell(tester, shortcuts: shortcuts);
    await pressControl(tester, LogicalKeyboardKey.comma);
    final exit = find.byKey(const ValueKey(AppCommand.exit));
    final newFile = find.byKey(const ValueKey(AppCommand.newFile));
    expect(
      find.descendant(of: exit, matching: find.text('F8')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: newFile, matching: find.text('Unassigned')),
      findsOneWidget,
    );
    await tester.tap(newFile);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f8);
    await tester.pumpAndSettle();
    expect(find.textContaining('is assigned to Exit'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final clear = find.byTooltip('Clear Exit');
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(exit, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
    await pressControl(tester, LogicalKeyboardKey.comma);
    expect(exit, findsNothing);
    expect(newFile, findsOneWidget);
    expect(shortcuts.bindings[AppCommand.exit], isEmpty);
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
    final original = workspace.active;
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
    expect(workspace.sessions.single, isNot(same(original)));
  });

  test(
    'older mouse bindings gain Enter shortcuts unless already assigned',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'task_shortcuts_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/shortcuts.json');
      await file.writeAsString(
        jsonEncode({
          'version': 2,
          'addChild': [
            {'mouse': 'left', 'ctrl': true, 'shift': true},
          ],
          'addEntryChild': [
            {'mouse': 'right', 'alt': true},
          ],
          'rename': [
            {'key': LogicalKeyboardKey.enter.keyId, 'alt': true},
          ],
        }),
      );
      final bindings = (await ShortcutPreferences.load(file)).bindings;
      expect(bindings[AppCommand.addChild], const [
        ShortcutBinding.mouse(
          ShortcutMouseButton.left,
          control: true,
          shift: true,
        ),
        ShortcutBinding.key(LogicalKeyboardKey.enter, control: true),
      ]);
      expect(bindings[AppCommand.addEntryChild], const [
        ShortcutBinding.mouse(ShortcutMouseButton.right, alt: true),
      ]);
      expect(bindings[AppCommand.rename], const [
        ShortcutBinding.key(LogicalKeyboardKey.enter, alt: true),
      ]);
    },
  );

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
