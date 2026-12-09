import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/layout_preferences.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

void main() {
  test('spacing is bounded when loaded or saved', () async {
    final dir = await Directory.systemTemp.createTemp('task-schedule-layout-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/layout.json');
    await file.writeAsString('{"horizontal": 0, "vertical": 999}');
    final preferences = await LayoutPreferences.load(file);
    addTearDown(preferences.dispose);
    expect(preferences.settings, (
      horizontal: 32.0,
      vertical: 144.0,
      boxWidth: null,
      entryWidth: null,
    ));

    await preferences.save((
      horizontal: 999,
      vertical: 12,
      boxWidth: 900,
      entryWidth: 100,
    ));
    final reloaded = await LayoutPreferences.load(file);
    addTearDown(reloaded.dispose);
    expect(reloaded.settings, (
      horizontal: 192.0,
      vertical: 12.0,
      boxWidth: 800.0,
      entryWidth: 150.0,
    ));
  });

  testWidgets('settings apply bounded spacing to the current task map', (
    tester,
  ) async {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    final session = workspace.active!;
    final document = session.document;
    final root = document.mainTask;
    final first = document.addChild(root.id, title: 'First')!;
    final second = document.addChild(root.id, title: 'Second')!;
    document.setCollapsed(first.id, false);
    document.setCollapsed(second.id, false);
    document.addDependency();
    document.addDependency();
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
    OutlinePainter painter() =>
        tester.widget<CustomPaint>(drawing).painter! as OutlinePainter;
    expect(painter().layout.metrics.columnGap, 64);
    expect(painter().layout.metrics.subtreeGap, 50);

    Future<void> openSpacing() async {
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preferences…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
    }

    await openSpacing();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '31');
    await tester.enterText(fields.at(1), '145');
    await tester.enterText(fields.at(2), '801');
    await tester.enterText(fields.at(3), '149');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number from 32 to 192.'), findsOneWidget);
    expect(find.text('Enter a whole number from 12 to 144.'), findsOneWidget);
    expect(find.text('Enter a whole number from 180 to 800.'), findsOneWidget);
    expect(find.text('Enter a whole number from 150 to 780.'), findsOneWidget);
    expect(painter().layout.metrics.columnGap, 64);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('64'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.textContaining('Enter a whole number'), findsNothing);

    await tester.enterText(fields.at(0), '32');
    await tester.enterText(fields.at(1), '144');
    await tester.enterText(fields.at(2), '240');
    await tester.enterText(fields.at(3), '230');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(
      find.text('Leave 20 px for padding inside the box.'),
      findsOneWidget,
    );

    await tester.enterText(fields.at(3), '150');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    final layout = painter().layout;
    final mainBox = layout.boxesById[root.id]!.rect;
    final firstBox = layout.boxesById[first.id]!.rect;
    final secondBox = layout.boxesById[second.id]!.rect;
    expect(mainBox.width, 240);
    expect(firstBox.width, 240);
    expect(layout.entriesById[first.id]!.rect.width, 150);
    expect(layout.entriesById[first.id]!.rect.center.dx, mainBox.center.dx);
    expect(firstBox.left - mainBox.right, closeTo(32, 0.01));
    expect(secondBox.top - firstBox.bottom, closeTo(144, 0.01));
    final previews = layout.dependencies;
    expect(previews.first.rect.width, 240);
    expect(mainBox.left - previews.first.rect.right, closeTo(32, 0.01));
    expect(
      previews.last.rect.top - previews.first.rect.bottom,
      closeTo(144, 0.01),
    );
    expect(workspace.active, same(session));
    expect(session.dirty, isFalse);

    await openSpacing();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(painter().layout.metrics.columnGap, 32);
    expect(painter().layout.metrics.subtreeGap, 144);
    expect(painter().layout.metrics.boxWidth, 240);
    expect(painter().layout.metrics.entryWidth, 150);

    await openSpacing();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(painter().layout.metrics.columnGap, 64);
    expect(painter().layout.metrics.subtreeGap, 50);
    expect(painter().layout.metrics.boxWidth, isNull);
    expect(painter().layout.metrics.entryWidth, isNull);

    await openSpacing();
    await tester.tap(find.text('Compact'));
    await tester.pumpAndSettle();
    expect(find.text('48'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(painter().layout.metrics.columnGap, 48);
    expect(painter().layout.metrics.subtreeGap, 24);

    await openSpacing();
    await tester.tap(find.text('Spacious'));
    await tester.pumpAndSettle();
    expect(find.text('96'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(painter().layout.metrics.columnGap, 96);
    expect(painter().layout.metrics.subtreeGap, 80);
  });
}
