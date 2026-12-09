import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/model/task_node.dart';

void main() {
  group('JSON format', () {
    test('reads unversioned files as v1 and rejects unsupported versions', () {
      const main = {'id': 'root', 'title': 'Root'};
      final legacy = TaskDocument.fromJson({'mainTask': main});
      expect(legacy.toJson()['formatVersion'], 1);
      for (final version in [2, 0, '1', 1.0, null]) {
        expect(
          () => TaskDocument.fromJson({
            'formatVersion': version,
            'mainTask': main,
          }),
          throwsFormatException,
        );
      }
    });

    test(
      'saved status scopes apply to later additions at the selected depth',
      () {
        final original = TaskDocument.empty();
        final rootId = original.mainTask.id;
        final all = original.addChild(rootId)!;
        original.setStatus(
          rootId,
          TaskStatus.completed,
          scope: TaskStatusScope.directChildren,
        );
        original.setStatus(
          all.id,
          TaskStatus.inProgress,
          scope: TaskStatusScope.allDescendants,
        );
        original.setStatus(rootId, TaskStatus.failed);
        final reopened = TaskDocument.parse(original.toJsonString());

        final direct = reopened.addChild(rootId)!;
        expect(direct.status, TaskStatus.notStarted);
        expect(reopened.addChild(direct.id)!.status, isNull);
        final nested = reopened.addChild(all.id)!;
        expect(nested.status, TaskStatus.notStarted);
        expect(
          reopened.insertChild(nested.id, 0)!.status,
          TaskStatus.notStarted,
        );
        expect(reopened.mainTask.statusScope, TaskStatusScope.directChildren);
      },
    );

    test(
      'task status round trips and defaults for legacy or unknown values',
      () {
        final document = TaskDocument.empty();
        final child = document.addChild(document.mainTask.id)!;
        expect(child.status, isNull);
        expect(child.toJson(), isNot(contains('status')));
        expect(
          TaskDocument.parse(document.toJsonString())
              .mainTask
              .children
              .single
              .status,
          isNull,
        );
        for (final status in TaskStatus.values) {
          child.status = status;
          final decoded = TaskDocument.parse(document.toJsonString());
          expect(decoded.mainTask.children.single.status, status);
        }
        final unknown = TaskNode.fromJson({
          ...child.toJson(),
          'status': 'other',
        });
        expect(unknown.status, isNull);
      },
    );

    test('task details round trip with the file and through undo and redo', () {
      final document = TaskDocument.empty();
      final child = document.addChild(document.mainTask.id)!;
      final details = TaskDetails(
        note: 'First line\nSecond line',
        noteSpans: [(start: 0, end: 5, marks: 3)],
        websites: ['https://example.com/docs'],
        fileLinks: [r'C:\Plans\Q4 Notes.txt'],
        style: TaskStyle.ocean,
      );
      expect(child.toJson(), isNot(contains('details')));
      document.edit('Edit Task Details', () => child.details = details);
      final decoded = TaskDocument.parse(document.toJsonString());
      expect(decoded.mainTask.children.single.details, details);
      expect(decoded.mainTask.details, TaskDetails.empty);
      expect(document.undo(), isTrue);
      expect(document.mainTask.children.single.details, TaskDetails.empty);
      expect(document.redo(), isTrue);
      expect(document.mainTask.children.single.details, details);
    });

    test('writes the documented shape', () {
      final document = TaskDocument.empty();
      document.mainTask.title = 'My Main Task';
      document.addChild(document.mainTask.id, title: 'SubTask 1');

      final json = document.toJson();
      expect(json.keys, unorderedEquals(<String>['formatVersion', 'mainTask']));
      expect(json['formatVersion'], 1);
      final mainTask = json['mainTask'] as Map<String, dynamic>;
      expect(
        mainTask.keys,
        containsAll(<String>['id', 'title', 'collapsed', 'children']),
      );
    });

    test('round trips the tree and collapsed flags', () {
      final document = TaskDocument.empty();
      final first = document.addChild(document.mainTask.id, title: 'First')!;
      document.addChild(first.id, title: 'Nested');
      final second = document.addChild(document.mainTask.id, title: 'Second')!;
      second.collapsed = true;

      final encoded = document.toJsonString();
      final decoded = TaskDocument.parse(encoded);

      expect(decoded.toJsonString(), encoded);
      expect(decoded.mainTask.children, hasLength(2));
      expect(decoded.mainTask.children[1].collapsed, isTrue);
      expect(decoded.formatVersion, TaskDocument.currentFormatVersion);
    });

    test('ids survive a round trip', () {
      final document = TaskDocument.empty();
      final child = document.addChild(document.mainTask.id, title: 'X')!;
      final decoded = TaskDocument.parse(document.toJsonString());
      expect(decoded.mainTask.id, document.mainTask.id);
      expect(decoded.mainTask.children.single.id, child.id);
    });

    test('parsing garbage throws a FormatException', () {
      expect(() => TaskDocument.parse('not json'), throwsFormatException);
      expect(() => TaskDocument.parse('[]'), throwsFormatException);
      expect(() => TaskDocument.parse('{}'), throwsFormatException);
    });

    test('missing optional fields fall back to defaults', () {
      final document = TaskDocument.parse(
        '{"mainTask": {"id": "a", "title": "T"}}',
      );
      expect(document.mainTask.children, isEmpty);
      expect(document.mainTask.collapsed, isFalse);
      expect(document.formatVersion, TaskDocument.currentFormatVersion);
    });

    test('unknown document fields are ignored and omitted on save', () {
      final document = TaskDocument.parse(
        '{"formatVersion": 1, "mainTask": {"id": "a", "title": "T"}, '
        '"unused": [{"path": "other.tasks", "title": "Other"}]}',
      );

      expect(document.mainTask.title, 'T');
      expect(
        document.toJson().keys,
        unorderedEquals(['formatVersion', 'mainTask']),
      );
    });

    test('an over-long title in a hand-edited file is clamped on load', () {
      final overLong = 'z' * (kMaxTitleLength + 25);
      final document = TaskDocument.parse(
        '{"mainTask": {"id": "a", "title": "$overLong", '
        '"children": [{"id": "b", "title": "$overLong"}]}}',
      );
      expect(document.mainTask.title, 'z' * kMaxTitleLength);
      expect(document.mainTask.children.single.title, 'z' * kMaxTitleLength);
    });

    test('copy is deep and keeps ids', () {
      final document = TaskDocument.empty();
      document.addChild(document.mainTask.id, title: 'Child');
      final copy = document.copy();
      copy.mainTask.children.first.title = 'changed';
      expect(document.mainTask.children.first.title, 'Child');
      expect(copy.mainTask.id, document.mainTask.id);
    });
  });
}
