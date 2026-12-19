import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/services/task_file_protection.dart';
import 'package:task_schedule/services/task_file_service.dart';
import 'package:task_schedule/state/workspace_controller.dart';

/// Writes and reads real files so the on-disk format is exercised end to end.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('task_schedule_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'save compresses the document and a copied file opens unchanged',
    () async {
      final service = const TaskFileService();
      final document = TaskDocument.empty();
      document.mainTask.title = 'My Main Task';
      final child = document.addChild(document.mainTask.id, title: 'Child')!;
      document.addChild(child.id, title: 'Grandchild');

      final path = '${tempDir.path}${Platform.pathSeparator}sample.tasks';
      await service.save(path, document);

      final raw = await File(path).readAsBytes();
      expect(raw[7], 2);
      expect(
        utf8.decode(raw, allowMalformed: true),
        isNot(contains('My Main Task')),
      );

      final copied = await File(path).copy('${tempDir.path}/copy.tasks');
      final loaded = await service.load(copied.path);
      expect(loaded.toJsonString(), document.toJsonString());
      expect(
        utf8.decode(zlib.decode(raw.sublist(40))),
        document.toJsonString(),
      );
    },
  );

  test(
    'opening a modified, truncated, or extended file reports an error',
    () async {
      final service = const TaskFileService();
      final path = '${tempDir.path}/damaged.tasks';
      final file = File(path);
      await service.save(path, TaskDocument.empty());
      final raw = await file.readAsBytes();
      final modified = raw.toList()..[raw.length - 1] ^= 1;
      for (final bytes in [
        raw.toList()..[7] ^= 1,
        raw.toList()..[8] ^= 1,
        modified,
        raw.sublist(0, raw.length - 1),
        [...raw, 0],
      ]) {
        await file.writeAsBytes(bytes);
        final workspace = WorkspaceController(fileService: service);
        addTearDown(workspace.dispose);
        expect(await workspace.openPath(path), isNull);
        expect(workspace.sessions, isEmpty);
        expect(workspace.lastError, contains('integrity check failed'));
      }
    },
  );

  test('saving a legacy DPAPI file converts it to version 2', () async {
    final service = const TaskFileService();
    final document = TaskDocument.empty();
    final file = File('${tempDir.path}/local.tasks');
    await file.writeAsBytes(
      protectTaskFile(utf8.encode(document.toJsonString())),
    );
    expect((await file.readAsBytes())[7], 1);
    final loaded = await service.load(file.path);
    await service.save(file.path, loaded);
    expect((await file.readAsBytes())[7], 2);
    expect(
      (await service.load(file.path)).toJsonString(),
      document.toJsonString(),
    );
  }, skip: !Platform.isWindows);

  test(
    'legacy plaintext requires explicit import and can be resaved',
    () async {
      final service = const TaskFileService();
      final document = TaskDocument.empty();
      final file = File('${tempDir.path}/legacy.tasks');
      final legacy = document.toJsonString();
      await file.writeAsString(legacy);
      final workspace = WorkspaceController(fileService: service);
      addTearDown(workspace.dispose);
      expect(await workspace.openPath(file.path), isNull);
      expect(workspace.lastError, contains('Legacy Task File'));
      final imported = await service.loadLegacy(file.path);
      expect(imported.toJsonString(), legacy);
      final saved = '${tempDir.path}/migrated.tasks';
      await service.save(saved, imported);
      expect((await service.load(saved)).toJsonString(), legacy);
      expect(await file.readAsString(), legacy);
    },
  );

  test('opening the same file twice focuses one tab', () async {
    final service = const TaskFileService();
    final path = '${tempDir.path}${Platform.pathSeparator}dup.tasks';
    await service.save(path, TaskDocument.empty());

    final workspace = WorkspaceController(fileService: service);
    final first = await workspace.openPath(path);
    final second = await workspace.openPath(path);

    expect(first, isNotNull);
    expect(identical(first, second), isTrue);
    expect(workspace.sessions, hasLength(1));
  });

  test('saving from a dependency tab writes every tree to one file', () async {
    final service = const TaskFileService();
    final path = '${tempDir.path}${Platform.pathSeparator}project.tasks';
    final workspace = WorkspaceController(fileService: service);
    addTearDown(workspace.dispose);
    final root = workspace.newDocument()..filePath = path;
    workspace.addChildToActive(root.document.mainTask.id);
    final dependency = workspace.addDependencyToActive()!;
    final depTab = workspace.openDependency(dependency.mainTask.id)!;
    workspace.renameInActive(dependency.mainTask.id, 'Preparation');
    workspace.addChildToActive(dependency.mainTask.id);
    workspace.addDependencyToActive();

    expect(depTab.filePath, path);
    expect(depTab.displayName, 'Preparation');
    expect(root.dirty, isTrue);
    expect(workspace.isLastTabForFile(root), isFalse);
    expect(await workspace.save(depTab), SaveOutcome.saved);
    expect(root.dirty, isFalse);
    expect(depTab.dirty, isFalse);

    final loaded = await service.load(path);
    expect(loaded.mainTask.children, hasLength(1));
    final savedDep = loaded.dependencies.single;
    expect(savedDep.mainTask.id, dependency.mainTask.id);
    expect(savedDep.mainTask.title, 'Preparation');
    expect(savedDep.mainTask.children, hasLength(1));
    expect(savedDep.dependencies, hasLength(1));

    workspace.close(root);
    workspace.renameInActive(dependency.mainTask.id, 'Updated Preparation');
    final reopened = (await workspace.openPath(path))!;
    expect(reopened.file, same(depTab.file));
    expect(
      reopened.document.dependencies.single.mainTask.title,
      'Updated Preparation',
    );
  });

  test('undoing a dependency addition closes its tab and redo restores it', () {
    final workspace = WorkspaceController();
    addTearDown(workspace.dispose);
    final root = workspace.newDocument();
    final dependency = workspace.addDependencyToActive()!;
    final id = dependency.mainTask.id;
    workspace.openDependency(id);
    workspace.renameInActive(id, 'Preparation');
    workspace.activate(0);

    workspace.undoActive();
    expect(root.document.dependencies, isEmpty);
    expect(workspace.sessions, [root]);

    workspace.redoActive();
    final reopened = workspace.openDependency(id)!;
    expect(reopened.displayName, 'Preparation');
    expect(reopened.document.canUndo, isTrue);
    workspace.undoActive();
    expect(reopened.displayName, 'New RelTask');
    expect(root.document.dependencies, hasLength(1));
  });

  test('preview rename and dependency tree edits undo independently', () {
    final workspace = WorkspaceController();
    addTearDown(workspace.dispose);
    workspace.newDocument();
    final dependency = workspace.addDependencyToActive()!;
    final id = dependency.mainTask.id;
    workspace.openDependency(id);
    workspace.addChildToActive(id);

    workspace.activate(0);
    workspace.renameDependencyInActive(id, 'Preparation');
    workspace.undoActive();
    expect(dependency.mainTask.title, 'New RelTask');
    expect(dependency.mainTask.children, hasLength(1));
    workspace.redoActive();
    expect(dependency.mainTask.title, 'Preparation');

    workspace.activate(1);
    workspace.undoActive();
    expect(dependency.mainTask.title, 'Preparation');
    expect(dependency.mainTask.children, isEmpty);
  });

  test('RelTask preview details undo separately from its own tree edits', () {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    final related = workspace.addDependencyToActive()!;
    final id = related.mainTask.id;
    workspace.openDependency(id);
    workspace.addChildToActive(id);
    workspace.activate(0);
    final details = TaskDetails(note: 'Edited in preview');
    expect(workspace.setDetailsInActive(id, details), isTrue);
    expect(related.mainTask.details, details);
    workspace.undoActive();
    expect(related.mainTask.details, TaskDetails.empty);
    expect(related.mainTask.children, hasLength(1));
    workspace.redoActive();
    expect(related.mainTask.details, details);
    workspace.activate(1);
    workspace.undoActive();
    expect(related.mainTask.children, isEmpty);
    expect(related.mainTask.details, details);
    const website = 'https://example.com/plan';
    workspace.setDetailsInActive(id, details.copyWith(websites: [website]));
    workspace.activate(0);
    workspace.undoActive();
    expect(related.mainTask.details.note, isEmpty);
    expect(related.mainTask.details.websites, [website]);
    workspace.activate(1);
    workspace.undoActive();
    expect(related.mainTask.details, TaskDetails.empty);
    workspace.activate(0);
    workspace.redoActive();
    expect(related.mainTask.details, details);
  });

  test('saving updates the tab name and clears the dirty flag', () async {
    final service = const TaskFileService();
    final path = '${tempDir.path}${Platform.pathSeparator}named.tasks';
    final workspace = WorkspaceController(fileService: service);
    final session = workspace.newDocument();
    session.filePath = path;
    workspace.addChildToActive(session.document.mainTask.id);
    expect(session.dirty, isTrue);

    final outcome = await workspace.save(session);

    expect(outcome, SaveOutcome.saved);
    expect(session.dirty, isFalse);
    expect(session.filePath, path);
    expect(session.displayName, 'named');
    expect(File(path).existsSync(), isTrue);
  });

  test('a malformed file raises a readable error', () async {
    final path = '${tempDir.path}${Platform.pathSeparator}broken.tasks';
    await File(path).writeAsString('{"mainTask": ');
    final workspace = WorkspaceController();

    final session = await workspace.openPath(path);

    expect(session, isNull);
    expect(workspace.lastError, contains('not a valid Task Schedule file'));
  });

  test('a missing file reports an error instead of throwing', () async {
    final workspace = WorkspaceController();
    final missing = '${tempDir.path}${Platform.pathSeparator}nope.tasks';

    final session = await workspace.openPath(missing);

    expect(session, isNull);
    expect(workspace.lastError, isNotNull);
    expect(workspace.sessions, isEmpty);
  });
}
