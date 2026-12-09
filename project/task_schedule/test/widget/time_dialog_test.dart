import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/ui/dialogs/time_range_dialog.dart';

/// Tests for the task time dialog.
///
/// New ranges default to the current time. The time dropdowns can be cleared.
void main() {
  /// Opens the dialog for [node] on a bare host page.
  Future<void> open(
    WidgetTester tester,
    TaskNode node, {
    String? Function(TaskTimeRange range)? validate,
    ValueChanged<TaskTimeRange?>? onResult,
  }) async {
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('en')],
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    final result = showTimeRangeDialog(
      hostContext,
      node: node,
      validate: validate,
    );
    if (onResult != null) {
      result.then(onResult);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('offers a date button and hour/minute dropdowns per end', (
    tester,
  ) async {
    final node = TaskNode(id: 'a', title: 'A');
    await open(tester, node);

    expect(find.text('Start'), findsOneWidget);
    expect(find.text('End'), findsOneWidget);
    // Two ends, each with an hour and a minute dropdown; the date button shows
    // the current date since nothing is set yet.
    expect(find.byType(DropdownButtonFormField<int>), findsNWidgets(4));
  });

  testWidgets('both ends default to the same local system time', (
    tester,
  ) async {
    final node = TaskNode(id: 'a', title: 'A');
    TaskTimeRange? result;
    final before = DateTime.now();
    await open(tester, node, onResult: (range) => result = range);
    final after = DateTime.now();

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    DateTime stamp(DateTime time) =>
        DateTime(2000, time.month, time.day, time.hour, time.minute);
    expect(result?.start, anyOf(stamp(before), stamp(after)));
    expect(result?.end, result?.start);
    expect(result?.startPrecision, TaskTimePrecision.minute);
    expect(result?.endPrecision, TaskTimePrecision.minute);
  });

  testWidgets(
    'adding an unset end defaults its clock and preserves the start',
    (tester) async {
      final start = DateTime(2000, 11, 14, 22, 8);
      final node = TaskNode(id: 'a', title: 'A')..start = start;
      TaskTimeRange? result;
      await open(tester, node, onResult: (range) => result = range);

      expect(find.text('11/14'), findsOneWidget);
      final before = DateTime.now();
      await tester.tap(find.text('Pick date'));
      await tester.pumpAndSettle();
      final after = DateTime.now();
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('OK'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(result?.start, start);
      expect(result?.endPrecision, TaskTimePrecision.minute);
      expect((
        result?.end?.hour,
        result?.end?.minute,
      ), anyOf((before.hour, before.minute), (after.hour, after.minute)));
    },
  );

  testWidgets('reopening a date-only range keeps both time fields unset', (
    tester,
  ) async {
    final date = DateTime(2000, 11, 28);
    final node = TaskNode(
      id: 'a',
      title: 'A',
      start: date,
      end: date,
      startPrecision: TaskTimePrecision.date,
      endPrecision: TaskTimePrecision.date,
    );
    TaskTimeRange? result;
    await open(tester, node, onResult: (range) => result = range);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing, reason: 'dialog closed');
    expect(result?.startPrecision, TaskTimePrecision.date);
    expect(result?.endPrecision, TaskTimePrecision.date);
    expect(result?.start, date);
    expect(result?.end, date);
  });

  testWidgets('clearing the minute retains the hour and the unset end', (
    tester,
  ) async {
    final node = TaskNode(
      id: 'a',
      title: 'A',
      start: DateTime(2000, 11, 14, 9, 5),
    );
    TaskTimeRange? result;
    await open(tester, node, onResult: (range) => result = range);

    final minutes = find.byType(DropdownButtonFormField<int>).at(1);
    await tester.tap(minutes);
    await tester.pumpAndSettle();
    final menu = find.byType(Scrollable);
    final unset = find.descendant(of: menu, matching: find.text('mm –'));
    await tester.scrollUntilVisible(unset, -150, scrollable: menu);
    await tester.tap(unset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(result?.start, DateTime(2000, 11, 14, 9));
    expect(result?.startPrecision, TaskTimePrecision.hour);
    expect(result?.end, isNull);
  });

  testWidgets('an out-of-range time keeps the dialog open for correction', (
    tester,
  ) async {
    final parent = TaskNode(
      id: 'parent',
      title: 'Parent',
      start: DateTime(2000, 11, 28, 9),
      end: DateTime(2000, 11, 28, 17),
    );
    final document = TaskDocument(mainTask: parent);
    final child = document.addChild(parent.id)!
      ..start = DateTime(2000, 11, 28, 10)
      ..end = DateTime(2000, 11, 28, 18);
    await open(
      tester,
      child,
      validate: (range) => document.timeRangeError(child.id, range),
    );

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('11/28 09:00 - 11/28 17:00'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear end'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Clear asks for both ends to be dropped', (tester) async {
    final node = TaskNode(id: 'a', title: 'A')
      ..start = DateTime(2000, 11, 14, 22, 8);
    await open(tester, node);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Cancel produces no result', (tester) async {
    final node = TaskNode(id: 'a', title: 'A');
    await open(tester, node);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
  });
}
