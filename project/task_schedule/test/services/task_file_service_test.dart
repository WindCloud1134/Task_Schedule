import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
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

  test('save writes UTF-8 JSON that load reads back unchanged', () async {
    final service = const TaskFileService();
    final document = TaskDocument.empty();
    document.mainTask.title = 'My Main Task';
    final child = document.addChild(document.mainTask.id, title: 'Child')!;
    document.addChild(child.id, title: 'Grandchild');

    final path = '${tempDir.path}${Platform.pathSeparator}sample.tasks';
    await service.save(path, document);

    final raw = await File(path).readAsString(encoding: utf8);
    expect(raw.endsWith('\n'), isTrue, reason: 'trailing newline expected');
    expect(raw.contains('"formatVersion": 1'), isTrue);
    expect(raw.contains('"title": "My Main Task"'), isTrue);
    // JSON must be valid and re-parsable.
    expect(() => jsonDecode(raw), returnsNormally);

    final loaded = await service.load(path);
    expect(loaded.toJsonString(), document.toJsonString());
  });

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
