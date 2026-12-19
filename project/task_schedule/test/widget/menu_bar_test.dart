import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tabs/tab_strip.dart';

/// Tests for the menu bar and its commands.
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
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceController>.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the menu whose label is [label] and settles.
  Future<void> openMenu(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
  }

  testWidgets('the bars meet the window edges and tabs have inset spacing', (
    tester,
  ) async {
    await pumpApp(tester);
    final window = tester.getRect(find.byType(Scaffold));
    final menu = tester.getRect(find.byType(MenuBar));
    final tabs = tester.getRect(find.byType(TabStrip));
    final firstTab = tester.getRect(find.byType(Draggable<int>).first);

    expect(menu.topLeft, window.topLeft);
    expect(menu.right, window.right);
    expect(tabs.bottomLeft, window.bottomLeft);
    expect(tabs.right, window.right);
    expect(firstTab.left - tabs.left, 8);
    expect(tabs.bottom - firstTab.bottom, closeTo(4.5, 0.1));
  });

  group('Menu bar structure', () {
    testWidgets('shows Theme alongside the other top-level items', (
      tester,
    ) async {
      await pumpApp(tester);
      for (final label in <String>[
        'File',
        'Edit',
        'View',
        'Theme',
        'Settings',
        'Help',
      ]) {
        expect(
          find.text(label),
          findsOneWidget,
          reason: '$label menu should be present',
        );
      }
    });

    testWidgets('File groups interchange formats in submenus', (tester) async {
      await pumpApp(tester);
      await openMenu(tester, 'File');
      expect(find.text('Import'), findsOneWidget);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('SVG…'), findsNothing);

      await openMenu(tester, 'Export');
      expect(find.text('SVG…'), findsOneWidget);
      expect(find.text('Excel…'), findsOneWidget);
      await openMenu(tester, 'Import');
      expect(find.text('SVG…'), findsNothing);
      expect(find.text('Excel…'), findsOneWidget);
    });

    testWidgets('Edit opens with undo, redo and delete', (tester) async {
      await pumpApp(tester);
      await openMenu(tester, 'Edit');

      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('Redo'), findsOneWidget);
      expect(find.text('Delete Task'), findsOneWidget);
      expect(find.text('Copy Title'), findsNothing);
    });

    testWidgets('View opens with the zoom commands', (tester) async {
      await pumpApp(tester);
      await openMenu(tester, 'View');

      expect(find.text('Zoom In'), findsOneWidget);
      expect(find.text('Zoom Out'), findsOneWidget);
      expect(find.text('Actual Size'), findsOneWidget);
      expect(find.text('Zoom: 100%'), findsOneWidget);
    });

    testWidgets('Settings exposes Preferences and Help has About', (
      tester,
    ) async {
      await pumpApp(tester);

      await openMenu(tester, 'Settings');
      expect(find.text('Preferences…'), findsOneWidget);
      expect(find.text('Theme…'), findsNothing);
      expect(find.text('Layout Preferences'), findsNothing);

      await tester.tap(find.text('Settings').first);
      await tester.pumpAndSettle();
      await openMenu(tester, 'Help');
      expect(find.text('About Task Schedule'), findsOneWidget);
    });
  });

  group('View menu actions', () {
    testWidgets('Zoom In raises the zoom level', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      expect(session.zoom, 1.0);

      await openMenu(tester, 'View');
      await tester.tap(find.text('Zoom In'));
      await tester.pumpAndSettle();

      expect(session.zoom, greaterThan(1.0));
    });

    testWidgets('Zoom Out lowers the zoom level', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;

      await openMenu(tester, 'View');
      await tester.tap(find.text('Zoom Out'));
      await tester.pumpAndSettle();

      expect(session.zoom, lessThan(1.0));
    });

    testWidgets('Actual Size returns to 100%', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      session.setZoom(2.0);
      await tester.pumpAndSettle();

      await openMenu(tester, 'View');
      // "Actual Size" stays enabled while the zoom is not 100%, so the menu
      // entry is clickable. Tap by label; the enclosing MenuItemButton handles
      // the press.
      await tester.tap(find.text('Actual Size'), warnIfMissed: true);
      // Flush the menu action before asserting.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(session.zoom, 1.0);
    });

    testWidgets('the zoom percentage reflects the current level', (
      tester,
    ) async {
      await pumpApp(tester);
      workspace.active!.setZoom(1.5);
      await tester.pumpAndSettle();

      await openMenu(tester, 'View');
      expect(find.text('Zoom: 150%'), findsOneWidget);
    });
  });

  group('Edit menu actions', () {
    testWidgets('Undo is disabled until there is history', (tester) async {
      await pumpApp(tester);
      await openMenu(tester, 'Edit');

      final undo = tester.widget<MenuItemButton>(
        find.ancestor(
          of: find.text('Undo'),
          matching: find.byType(MenuItemButton),
        ),
      );
      expect(undo.onPressed, isNull);
    });

    testWidgets('Undo reverts the last edit once enabled', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      final mainId = session.document.mainTask.id;
      workspace.renameInActive(mainId, 'Renamed');
      await tester.pumpAndSettle();
      expect(session.document.mainTask.title, 'Renamed');

      await openMenu(tester, 'Edit');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(session.document.mainTask.title, 'Main Task');
    });

    testWidgets('Delete Task is disabled without a selection', (tester) async {
      await pumpApp(tester);
      await openMenu(tester, 'Edit');

      final delete = tester.widget<MenuItemButton>(
        find.ancestor(
          of: find.text('Delete Task'),
          matching: find.byType(MenuItemButton),
        ),
      );
      expect(delete.onPressed, isNull);
    });

    testWidgets('Delete Task removes the selected node', (tester) async {
      await pumpApp(tester);
      final session = workspace.active!;
      final created = workspace.addChildToActive(session.document.mainTask.id)!;
      session.select(created.id);
      await tester.pumpAndSettle();
      expect(session.document.mainTask.children, hasLength(1));

      await openMenu(tester, 'Edit');
      await tester.tap(find.text('Delete Task'));
      await tester.pumpAndSettle();

      expect(session.document.mainTask.children, isEmpty);
    });
  });
}
