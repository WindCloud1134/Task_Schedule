import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/model/task_node.dart';

/// A task can carry a start and end time. Only month, day, hour and minute
/// matter, and the pair is shown as `11/14 22:08 - 11/15 22:08`.
void main() {
  test('time-linked status advances and respects manual terminal states', () {
    final task = TaskNode(
      id: 'a',
      title: 'A',
      start: DateTime(2000, 12, 3, 9),
      end: DateTime(2000, 12, 3, 10),
      statusFollowsTime: true,
    );
    final before = DateTime(2026, 12, 3, 8, 59);
    final start = DateTime(2026, 12, 3, 9);
    final end = DateTime(2026, 12, 3, 10);
    final late = DateTime(2026, 12, 3, 10, 1);
    expect(task.effectiveStatusAt(before), TaskStatus.notStarted);
    expect(task.effectiveStatusAt(start), TaskStatus.inProgress);
    expect(task.effectiveStatusAt(end), TaskStatus.inProgress);
    expect(task.effectiveStatusAt(late), TaskStatus.failed);

    task.status = TaskStatus.inProgress;
    expect(task.effectiveStatusAt(before), TaskStatus.inProgress);
    expect(task.effectiveStatusAt(late), TaskStatus.failed);

    task.status = TaskStatus.completed;
    expect(task.effectiveStatusAt(late), TaskStatus.completed);
    task.status = TaskStatus.failed;
    expect(task.effectiveStatusAt(start), TaskStatus.failed);
    final reopened = TaskNode.fromJson(task.toJson());
    expect(reopened.statusFollowsTime, isTrue);
    expect(reopened.effectiveStatusAt(start), TaskStatus.failed);
  });

  group('Time formatting', () {
    test('formats month/day and hour/minute with zero padding', () {
      expect(
        TaskNode.formatStamp(DateTime(2000, 11, 14, 22, 8)),
        '11/14 22:08',
      );
      expect(TaskNode.formatStamp(DateTime(2000, 1, 5, 9, 5)), '1/5 09:05');
    });

    test('a window prints start and end joined by a dash', () {
      final node = TaskNode(id: 'a', title: 'A')
        ..start = DateTime(2000, 11, 14, 22, 8)
        ..end = DateTime(2000, 11, 15, 22, 8);
      expect(node.timeRangeLabel, '11/14 22:08 - 11/15 22:08');
    });

    test('a half-filled window keeps the separator', () {
      // The dash stays so the reader can tell which end is missing.
      final onlyStart = TaskNode(id: 'a', title: 'A')
        ..start = DateTime(2000, 11, 14, 22, 8);
      expect(onlyStart.timeRangeLabel, '11/14 22:08 - --/-- --:--');

      final onlyEnd = TaskNode(id: 'b', title: 'B')
        ..end = DateTime(2000, 11, 15, 9, 0);
      expect(onlyEnd.timeRangeLabel, '--/-- --:-- - 11/15 09:00');
    });

    test('no times means no label', () {
      expect(TaskNode(id: 'a', title: 'A').timeRangeLabel, isNull);
    });
  });

  group('Task time status', () {
    test('matches local calendar minutes and includes both endpoints', () {
      final node = TaskNode(
        id: 'a',
        title: 'A',
        start: DateTime(2000, 11, 28, 9),
        end: DateTime(2000, 11, 28, 10),
      );

      expect(
        node.timeStatusAt(DateTime(2026, 11, 28, 8, 59)),
        TaskTimeStatus.upcoming,
      );
      expect(
        node.timeStatusAt(DateTime(2026, 11, 28, 9)),
        TaskTimeStatus.inWindow,
      );
      expect(
        node.timeStatusAt(DateTime(2026, 11, 28, 10, 0, 59)),
        TaskTimeStatus.inWindow,
      );
      expect(
        node.timeStatusAt(DateTime(2026, 11, 28, 10, 1)),
        TaskTimeStatus.overdue,
      );
    });

    test('supports an open start or end and omits status without times', () {
      final node = TaskNode(id: 'a', title: 'A');
      final now = DateTime(2026, 11, 28, 9);
      expect(node.timeStatusAt(now), isNull);

      node.start = DateTime(2000, 11, 28, 10);
      expect(node.timeStatusAt(now), TaskTimeStatus.upcoming);
      expect(node.timeStatusAt(DateTime(2026, 12, 1)), TaskTimeStatus.inWindow);

      node.start = null;
      node.end = DateTime(2000, 11, 28, 8);
      expect(node.timeStatusAt(now), TaskTimeStatus.overdue);
      expect(node.timeStatusAt(DateTime(2026, 11, 1)), TaskTimeStatus.inWindow);
    });

    test('handles the year boundary and keeps February 29 distinct', () {
      final node = TaskNode(
        id: 'a',
        title: 'A',
        start: DateTime(2000, 12, 30),
        end: DateTime(2000, 1, 2),
      );

      expect(
        node.timeStatusAt(DateTime(2026, 12, 29)),
        TaskTimeStatus.upcoming,
      );
      expect(
        node.timeStatusAt(DateTime(2026, 12, 31)),
        TaskTimeStatus.inWindow,
      );
      expect(node.timeStatusAt(DateTime(2027, 1, 1)), TaskTimeStatus.inWindow);
      expect(node.timeStatusAt(DateTime(2027, 1, 3)), TaskTimeStatus.overdue);

      node.start = DateTime(2000, 2, 29);
      node.end = DateTime(2000, 2, 29);
      expect(node.timeStatusAt(DateTime(2026, 2, 28)), TaskTimeStatus.upcoming);
      expect(node.timeStatusAt(DateTime(2026, 3, 1)), TaskTimeStatus.overdue);
    });
  });

  group('Optional time units', () {
    test(
      'a coarse start and end use the first and last minute of each unit',
      () {
        final range = TaskTimeRange(
          start: DateTime(2000, 11, 28),
          end: DateTime(2000, 11, 29, 10),
          startPrecision: TaskTimePrecision.date,
          endPrecision: TaskTimePrecision.hour,
        );
        expect(range.label, '11/28 - 11/29 10:--');
        expect(range.statusAt(DateTime(2026, 11, 28)), TaskTimeStatus.inWindow);
        expect(
          range.statusAt(DateTime(2026, 11, 29, 10, 59)),
          TaskTimeStatus.inWindow,
        );
        expect(
          range.statusAt(DateTime(2026, 11, 29, 11)),
          TaskTimeStatus.overdue,
        );
      },
    );

    test('checking a child range uses the full date or hour it selects', () {
      final document = TaskDocument.empty();
      final parent = document.mainTask;
      final child = document.addChild(parent.id)!;
      final date = DateTime(2000, 11, 28);
      final morning = DateTime(2000, 11, 28, 9);
      final evening = DateTime(2000, 11, 28, 17, 30);
      expect(
        document.setTime(
          parent.id,
          start: date,
          end: date,
          startPrecision: TaskTimePrecision.date,
          endPrecision: TaskTimePrecision.date,
          clearStart: false,
          clearEnd: false,
        ),
        isTrue,
      );
      expect(
        document.setTime(
          child.id,
          start: morning,
          end: evening,
          clearStart: false,
          clearEnd: false,
        ),
        isTrue,
      );

      expect(
        document.timeRangeError(
          parent.id,
          TaskTimeRange(
            start: morning,
            end: DateTime(2000, 11, 28, 17),
            startPrecision: TaskTimePrecision.hour,
            endPrecision: TaskTimePrecision.hour,
          ),
        ),
        isNull,
      );
      expect(
        document.setTime(
          parent.id,
          start: morning,
          end: evening,
          clearStart: false,
          clearEnd: false,
        ),
        isTrue,
      );
      expect(
        document.timeRangeError(
          child.id,
          TaskTimeRange(
            start: morning,
            end: evening,
            endPrecision: TaskTimePrecision.hour,
          ),
        ),
        isNotNull,
      );
    });

    test('precision-only edits survive serialization and undo', () {
      final document = TaskDocument.empty();
      final id = document.mainTask.id;
      final date = DateTime(2000, 11, 28);
      bool save(TaskTimePrecision precision) => document.setTime(
        id,
        start: date,
        end: date,
        startPrecision: precision,
        endPrecision: precision,
        clearStart: false,
        clearEnd: false,
      );

      expect(save(TaskTimePrecision.minute), isTrue);
      expect(document.mainTask.toJson(), isNot(contains('endPrecision')));
      final changed = document.edit(
        'Set Task Time',
        () => save(TaskTimePrecision.date),
      );
      expect(changed, isTrue);
      final restored = TaskDocument.fromJson(document.toJson());
      expect(restored.mainTask.timeRangeLabel, '11/28 - 11/28');
      expect(restored.mainTask.endPrecision, TaskTimePrecision.date);
      expect(
        restored.mainTask.timeStatusAt(DateTime(2026, 11, 28, 23, 59)),
        TaskTimeStatus.inWindow,
      );
      expect(document.undo(), isTrue);
      expect(document.mainTask.timeRangeLabel, '11/28 00:00 - 11/28 00:00');
      expect(document.redo(), isTrue);
      expect(document.mainTask.timeRangeLabel, '11/28 - 11/28');
    });
  });

  group('Time range constraints', () {
    late TaskDocument document;
    late TaskNode parent;
    late TaskNode child;

    setUp(() {
      document = TaskDocument.empty();
      parent = document.mainTask;
      child = document.addChild(parent.id, title: 'Child')!;
    });

    bool setRange(TaskNode node, DateTime? start, DateTime? end) =>
        document.setTime(
          node.id,
          start: start,
          end: end,
          clearStart: start == null,
          clearEnd: end == null,
        );

    DateTime at(int hour) => DateTime(2000, 11, 28, hour);

    test('accepts equal boundaries and rejects either end outside', () {
      expect(setRange(parent, at(9), at(17)), isTrue);
      expect(setRange(child, at(9), at(17)), isTrue);
      expect(setRange(child, at(8), at(16)), isFalse);
      expect(setRange(child, at(10), at(18)), isFalse);
      expect(child.start, at(9));
      expect(child.end, at(17));
    });

    test('enforces set bounds through an untimed parent', () {
      final grandchild = document.addChild(child.id)!;
      expect(setRange(parent, at(9), null), isTrue);
      expect(setRange(grandchild, null, at(8)), isFalse);
      expect(setRange(grandchild, null, at(11)), isTrue);
      expect(grandchild.start, isNull);
      expect(child.timeRangeLabel, isNull);
    });

    test('rejects shortening the parent around an existing descendant', () {
      final grandchild = document.addChild(child.id, title: 'Grandchild')!;
      expect(setRange(parent, at(9), at(17)), isTrue);
      expect(setRange(grandchild, at(10), at(16)), isTrue);

      final message = document.timeRangeError(
        parent.id,
        TaskTimeRange(start: at(11), end: at(17)),
      );
      expect(message, contains('Grandchild'));
      expect(setRange(parent, at(11), at(17)), isFalse);
      expect(parent.start, at(9));
      expect(grandchild.start, at(10));
      expect(setRange(parent, at(10), at(16)), isTrue);
      expect(setRange(parent, null, null), isTrue);
      expect(grandchild.end, at(16));
    });

    test('checks the entire range across the year boundary', () {
      final december = DateTime(2000, 12, 30);
      final january = DateTime(2000, 1, 3);
      expect(setRange(parent, december, january), isTrue);
      expect(
        setRange(child, DateTime(2000, 12, 31), DateTime(2000, 1, 1)),
        isTrue,
      );
      expect(setRange(child, january, december), isFalse);
      expect(setRange(child, DateTime(2000, 1, 2), null), isTrue);
      expect(setRange(child, DateTime(2000, 1, 4), null), isFalse);
    });
  });

  group('Storing times', () {
    test('setTime keeps month, day, hour and minute only', () {
      final document = TaskDocument.empty();
      final id = document.mainTask.id;
      final changed = document.setTime(
        id,
        start: DateTime(2026, 11, 14, 22, 8, 45),
        end: DateTime(2026, 11, 15, 22, 8),
        clearStart: false,
        clearEnd: false,
      );
      expect(changed, isTrue);
      expect(document.mainTask.start, DateTime(2000, 11, 14, 22, 8));
      expect(document.mainTask.end, DateTime(2000, 11, 15, 22, 8));
    });

    test('clearing both ends removes them', () {
      final document = TaskDocument.empty();
      final id = document.mainTask.id;
      document.setTime(
        id,
        start: DateTime(2026, 11, 14, 22, 8),
        end: DateTime(2026, 11, 15, 22, 8),
        clearStart: false,
        clearEnd: false,
      );
      expect(document.mainTask.start, isNotNull);

      document.setTime(id, clearStart: true, clearEnd: true);

      expect(document.mainTask.start, isNull);
      expect(document.mainTask.end, isNull);
    });

    test('setting the same value twice reports no change', () {
      final document = TaskDocument.empty();
      final id = document.mainTask.id;
      final at = DateTime(2000, 11, 14, 22, 8);
      expect(
        document.setTime(id, start: at, clearStart: false, clearEnd: true),
        isTrue,
      );
      expect(
        document.setTime(id, start: at, clearStart: false, clearEnd: true),
        isFalse,
      );
    });
  });

  group('Serialization', () {
    test('times survive a round trip', () {
      final document = TaskDocument.empty();
      final id = document.mainTask.id;
      document.setTime(
        id,
        start: DateTime(2026, 11, 14, 22, 8),
        end: DateTime(2026, 11, 15, 22, 8),
        clearStart: false,
        clearEnd: false,
      );

      final restored = TaskDocument.parse(document.toJsonString());

      expect(restored.mainTask.start, DateTime(2000, 11, 14, 22, 8));
      expect(restored.mainTask.end, DateTime(2000, 11, 15, 22, 8));
      expect(restored.mainTask.timeRangeLabel, '11/14 22:08 - 11/15 22:08');
    });

    test('a task with no times writes no time keys', () {
      final document = TaskDocument.empty();
      final json = document.toJson()['mainTask'] as Map<String, dynamic>;
      expect(json.containsKey('start'), isFalse);
      expect(json.containsKey('end'), isFalse);
    });

    test('unreadable timestamps are ignored rather than failing the load', () {
      final document = TaskDocument.parse(
        '{"mainTask": {"id": "a", "title": "T", '
        '"start": "not-a-date", "end": "2000-11-15T22:08:00.000"}}',
      );
      expect(document.mainTask.start, isNull);
      expect(document.mainTask.end, DateTime(2000, 11, 15, 22, 8));
    });
  });
}
