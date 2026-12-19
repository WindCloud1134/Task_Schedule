import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/model/task_node.dart';

TaskDocument _documentWithChildren(int count) {
  final document = TaskDocument.empty();
  for (var i = 0; i < count; i++) {
    document.addChild(document.mainTask.id, title: 'Task $i');
  }
  return document;
}

/// Builds a chain of [depth] nested children below the main task.
TaskDocument _documentWithChain(int depth) {
  final document = TaskDocument.empty();
  var parentId = document.mainTask.id;
  for (var level = 1; level <= depth; level++) {
    final node = document.addChild(parentId, title: 'Level $level');
    parentId = node!.id;
  }
  return document;
}

void main() {
  test('pasted subtrees retain settings and have independent identities', () {
    final doc = TaskDocument.empty();
    final source = doc.addChild(doc.mainTask.id, title: 'Review')!
      ..status = TaskStatus.inProgress
      ..statusScope = TaskStatusScope.allDescendants
      ..statusFollowsTime = true
      ..start = DateTime(2000, 3, 1)
      ..startPrecision = TaskTimePrecision.date
      ..details = TaskDetails(
        note: 'Checklist',
        owner: 'Alex',
        fileLinks: ['work'],
      );
    final child = doc.addChild(source.id, title: 'QA')!;
    source.collapsed = true;
    final target = doc.addChild(doc.mainTask.id)!;
    final first = doc.pasteTask(target.id, source);
    final second = doc.pasteTask(target.id, source);
    expect(target.collapsed, isFalse);
    expect(target.children, [first, second]);
    expect(first.collapsed, isTrue);
    expect(first.status, source.status);
    expect(first.statusScope, source.statusScope);
    expect(first.statusFollowsTime, isTrue);
    expect(first.start, source.start);
    expect(first.startPrecision, TaskTimePrecision.date);
    expect(first.details.toJson(), source.details.toJson());
    expect({
      for (final task in [source, first, second]) ...[
        task.id,
        task.children.single.id,
      ],
    }, hasLength(6));
    first.children.single.title = 'Changed';
    expect(child.title, 'QA');
    expect(second.children.single.title, 'QA');
  });

  test(
    'paste checks capacity, full depth and inherited time before inserting',
    () {
      final source = _documentWithChain(1).mainTask;
      final full = _documentWithChildren(kMaxChildren);
      final deep = _documentWithChain(kMaxDepth - 1);
      var target = deep.mainTask;
      while (target.children.isNotEmpty) {
        target = target.children.single;
      }
      final timed = _documentWithChain(1);
      timed.mainTask.start = DateTime(2000, 2, 1);
      source.children.single.start = DateTime(2000, 1, 2);
      for (final (doc, parent) in [
        (full, full.mainTask),
        (deep, target),
        (timed, timed.mainTask.children.single),
      ]) {
        final before = doc.mainTask.toJson();
        expect(
          () => doc.edit('Paste Task', () => doc.pasteTask(parent.id, source)),
          throwsA(isA<TaskLimitException>()),
        );
        expect(doc.mainTask.toJson(), before);
        expect(doc.canUndo, isFalse);
      }
    },
  );

  test(
    'moving rejects descendant destinations and incompatible time ranges',
    () {
      final document = TaskDocument.empty();
      final root = document.mainTask;
      final source = document.addChild(root.id)!;
      final descendant = document.addChild(source.id)!;
      descendant.start = DateTime(2000, 1, 5);
      final destination = document.addChild(root.id)!;
      destination.start = DateTime(2000, 1, 10);

      expect(document.moveTask(source.id, descendant.id, 0), isFalse);
      expect(document.moveTask(source.id, destination.id, 0), isFalse);
      expect(root.children, [source, destination]);
      expect(source.children, [descendant]);
      expect(destination.children, isEmpty);
    },
  );
  group('TaskDocument limits', () {
    test('allows 32 children and rejects the 33rd', () {
      final document = _documentWithChildren(kMaxChildren);
      expect(document.mainTask.children, hasLength(kMaxChildren));
      expect(document.canAddChild(document.mainTask.id), isFalse);
      expect(document.addChild(document.mainTask.id), isNull);
      expect(document.mainTask.children, hasLength(kMaxChildren));
    });

    test('allows depth 8 but not depth 9', () {
      final document = _documentWithChain(kMaxDepth);
      var node = document.mainTask;
      for (var level = 1; level <= kMaxDepth; level++) {
        expect(node.children, hasLength(1));
        node = node.children.first;
      }
      expect(document.depthOf(node.id), kMaxDepth);
      expect(document.addChild(node.id), isNull);
      expect(document.canAddChild(node.id), isFalse);
    });

    test('main task is depth 0', () {
      final document = TaskDocument.empty();
      expect(document.depthOf(document.mainTask.id), 0);
    });
  });

  group('TaskDocument editing', () {
    test('insertChild places the node at the requested index', () {
      final document = _documentWithChildren(2);
      document.insertChild(document.mainTask.id, 1, title: 'Middle');
      expect(document.mainTask.children.map((child) => child.title), <String>[
        'Task 0',
        'Middle',
        'Task 1',
      ]);
    });

    test('insertChild clamps out-of-range indexes', () {
      final document = _documentWithChildren(1);
      document.insertChild(document.mainTask.id, 99, title: 'Last');
      expect(document.mainTask.children.last.title, 'Last');
    });

    test('remove deletes the whole subtree', () {
      final document = _documentWithChain(3);
      final firstChild = document.mainTask.children.first;
      final removed = document.remove(firstChild.id);
      expect(removed, isNotNull);
      expect(removed!.subtreeSize, 3);
      expect(document.mainTask.children, isEmpty);
      expect(document.locate(firstChild.id), isNull);
    });

    test('main task cannot be removed', () {
      final document = TaskDocument.empty();
      expect(document.remove(document.mainTask.id), isNull);
    });

    test('rename rejects empty titles', () {
      final document = TaskDocument.empty();
      expect(document.rename(document.mainTask.id, '   '), isFalse);
      expect(document.rename(document.mainTask.id, 'Renamed'), isTrue);
      expect(document.mainTask.title, 'Renamed');
    });

    test('rename clamps titles to kMaxTitleLength', () {
      final document = TaskDocument.empty();
      expect(
        document.rename(document.mainTask.id, 'x' * (kMaxTitleLength + 50)),
        isTrue,
      );
      expect(document.mainTask.title, 'x' * kMaxTitleLength);
    });

    test('a title of exactly kMaxTitleLength is kept intact', () {
      final document = TaskDocument.empty();
      final title = 'y' * kMaxTitleLength;
      expect(document.rename(document.mainTask.id, title), isTrue);
      expect(document.mainTask.title, title);
    });

    test('reorderChild moves a sibling', () {
      final document = _documentWithChildren(3);
      expect(document.reorderChild(document.mainTask.id, 0, 2), isTrue);
      expect(document.mainTask.children.map((child) => child.title), <String>[
        'Task 1',
        'Task 2',
        'Task 0',
      ]);
    });

    test('setCollapsed ignores the main task', () {
      final document = _documentWithChildren(1);
      expect(document.setCollapsed(document.mainTask.id, true), isFalse);
      final child = document.mainTask.children.first;
      // New children start collapsed, so expand first to get a real change.
      expect(child.collapsed, isTrue);
      expect(document.setCollapsed(child.id, false), isTrue);
      expect(child.collapsed, isFalse);
    });

    test('a newly added task starts collapsed', () {
      // Collapsed so its box stays hidden until content is added; the row
      // carries the chevron that expands it.
      final document = _documentWithChildren(2);
      for (final child in document.mainTask.children) {
        expect(child.collapsed, isTrue);
        expect(child.children, isEmpty);
      }
    });

    test('a new task is collapsed until its first child arrives', () {
      // End-to-end shape of the intended behaviour: create a child (collapsed,
      // box hidden), add a grandchild (the middle task expands so the new row
      // shows).
      final document = _documentWithChildren(1);
      final child = document.mainTask.children.first;
      expect(child.collapsed, isTrue);
      expect(child.children, isEmpty);

      document.addChild(child.id, title: 'Grandchild');

      expect(
        child.collapsed,
        isFalse,
        reason: 'adding content reveals the task',
      );
      expect(child.children, hasLength(1));
    });

    test('adding a child expands its parent', () {
      // The new child must be visible straight away; leaving the parent
      // collapsed would hide the thing the user just created.
      final document = _documentWithChildren(1);
      final parent = document.mainTask.children.first;
      // Collapse it first so the expand-on-add is observable.
      document.setCollapsed(parent.id, true);
      expect(parent.collapsed, isTrue);

      document.addChild(parent.id, title: 'Nested');

      expect(
        parent.collapsed,
        isFalse,
        reason: 'the parent opens so the new child shows',
      );
      expect(parent.children, hasLength(1));
      expect(
        parent.children.first.collapsed,
        isTrue,
        reason: 'the new child is empty, so its box stays hidden',
      );
    });

    test('inserting a child expands its parent', () {
      final document = _documentWithChildren(1);
      final parent = document.mainTask.children.first;
      document.setCollapsed(parent.id, true);
      expect(parent.collapsed, isTrue);

      document.insertChild(parent.id, 0, title: 'Nested');

      expect(parent.collapsed, isFalse);
      expect(parent.children.first.title, 'Nested');
    });

    test('the main task is already expanded and stays that way', () {
      final document = TaskDocument.empty();
      expect(document.mainTask.collapsed, isFalse);
      document.addChild(document.mainTask.id);
      expect(document.mainTask.collapsed, isFalse);
    });
  });

  group('Undo history', () {
    test('undo restores the previous tree and redo re-applies', () {
      final document = _documentWithChildren(2);
      final before = document.mainTask.children.map((c) => c.title).toList();

      final created = document.edit(
        'Add',
        () => document.addChild(document.mainTask.id, title: 'Extra'),
      );
      expect(created, isNotNull);
      expect(document.mainTask.children, hasLength(3));

      expect(document.canUndo, isTrue);
      expect(document.undo(), isTrue);
      expect(document.mainTask.children.map((c) => c.title), before);

      expect(document.canRedo, isTrue);
      expect(document.redo(), isTrue);
      expect(document.mainTask.children, hasLength(3));
    });

    test('a rejected edit creates no history entry', () {
      final document = _documentWithChildren(kMaxChildren);
      final result = document.edit(
        'Add',
        () => document.addChild(document.mainTask.id),
      );
      expect(result, isNull);
      expect(document.canUndo, isFalse);
    });

    test('history is capped at its max depth', () {
      final document = TaskDocument.empty();
      for (var i = 0; i < 120; i++) {
        document.edit(
          'Rename',
          () => document.rename(document.mainTask.id, 'Title $i') ? true : null,
        );
      }
      var undoCount = 0;
      while (document.undo()) {
        undoCount++;
      }
      expect(undoCount, 100);
    });

    test('undo of a delete restores the subtree', () {
      final document = _documentWithChain(3);
      final child = document.mainTask.children.first;
      document.edit('Delete', () => document.remove(child.id));
      expect(document.mainTask.children, isEmpty);
      document.undo();
      expect(document.mainTask.children, hasLength(1));
      expect(document.mainTask.children.first.subtreeSize, 3);
    });
  });

  group('Title wrapping', () {
    test('a short title is a single line', () {
      final node = TaskNode(id: 'a', title: 'Short');
      expect(node.titleLines, <String>['Short']);
    });

    test('titles wrap every kTitleWrapLength characters', () {
      final title = 'abcdefghij' * 7; // 70 chars, but capped below
      final node = TaskNode(id: 'a', title: title);
      final lines = node.titleLines;
      expect(lines.length, greaterThan(1));
      for (final line in lines.take(lines.length - 1)) {
        expect(line.length, kTitleWrapLength);
      }
      expect(lines.join(), title);
    });

    test('a title of exactly the wrap length stays on one line', () {
      final node = TaskNode(id: 'a', title: 'x' * kTitleWrapLength);
      expect(node.titleLines, hasLength(1));
    });

    test('an empty title produces no lines', () {
      expect(TaskNode.splitTitleLines(''), isEmpty);
    });

    test('the widest line drives box width, not the whole title', () {
      final node = TaskNode(id: 'a', title: 'x' * kMaxTitleLength);
      expect(node.widestTitleLine.length, kTitleWrapLength);
    });
  });
}
