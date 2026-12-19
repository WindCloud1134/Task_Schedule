import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/services/task_file_service.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/state/workspace_preferences.dart';

void main() {
  test('persists auto-save settings with a valid interval', () async {
    final directory = await Directory.systemTemp.createTemp('schedule-test');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/workspace.json');
    final defaults = await WorkspacePreferences.load(file);
    expect(defaults.autoSave, WorkspacePreferences.autoSaveDefaults);

    defaults.autoSave = (enabled: true, intervalMinutes: 12);
    await defaults.persist();
    expect((await WorkspacePreferences.load(file)).autoSave, defaults.autoSave);
  });

  test(
    'hides empty subtask counts by default and remembers opting in',
    () async {
      final directory = await Directory.systemTemp.createTemp('schedule-test');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/workspace.json');
      expect(WorkspacePreferences().hideEmptyCounts, isTrue);

      await file.writeAsString('{"hideEmptyCounts":false}');
      final preferences = await WorkspacePreferences.load(file);
      expect(preferences.hideEmptyCounts, isTrue);

      preferences.hideEmptyCounts = false;
      await preferences.persist();
      expect((await WorkspacePreferences.load(file)).hideEmptyCounts, isFalse);
    },
  );

  test('restores saved tabs, the active RelTask, and its view', () async {
    final directory = await Directory.systemTemp.createTemp('schedule-test');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/workspace.json');
    final path = '${directory.path}/plan.tasks';
    final plan = TaskDocument.empty();
    final related = plan.addDependency(title: 'Parallel');
    await const TaskFileService().save(path, plan);
    final workspace = WorkspaceController(
      preferences: WorkspacePreferences(file),
    );
    addTearDown(workspace.dispose);

    await workspace.openPath(path);
    workspace.openDependency(related.mainTask.id)!
      ..setZoom(0.5)
      ..canvasCenter = const Offset(120, 73);
    await workspace.saveWorkspaceOnExit();

    final preferences = await WorkspacePreferences.load(file);
    // Old versions could save views from unrelated files in one session.
    preferences.tabs.add({'path': 'other.tasks', 'tree': plan.mainTask.id});
    final restored = WorkspaceController(preferences: preferences);
    addTearDown(restored.dispose);
    await restored.restoreLastSession();

    expect(preferences.recent, [path]);
    expect(restored.sessions, hasLength(2));
    expect(restored.lastError, isNull);
    expect(restored.sessions.first.file, same(restored.active!.file));
    expect(restored.active!.displayName, 'Parallel');
    expect(restored.active!.zoom, 0.5);
    expect(restored.active!.canvasCenter, const Offset(120, 73));
  });

  test('older multi-file drafts remain recoverable one at a time', () async {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    for (final title in ['One', 'Two']) {
      final doc = TaskDocument.empty()..mainTask.title = title;
      workspace.preferences.recoveryDrafts.add({'document': doc.toJson()});
    }
    await workspace.recoverDrafts();
    expect(workspace.sessions.single.document.mainTask.title, 'One');
    expect(workspace.preferences.recoveryDrafts, hasLength(1));
    workspace.close(workspace.active!);
    await workspace.recoverDrafts();
    expect(workspace.sessions.single.document.mainTask.title, 'Two');
    expect(workspace.preferences.recoveryDrafts, isEmpty);
  });

  test('recovers a crash draft as an unsaved copy', () async {
    final directory = await Directory.systemTemp.createTemp('schedule-test');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/workspace.json');
    final preferences = WorkspacePreferences(file);
    final draft = TaskDocument.empty();
    draft.mainTask.title = 'Unpublished recovery title';
    preferences.currentDrafts = [
      {'path': 'original.tasks', 'document': draft.toJson()},
    ];
    await preferences.persist();
    final saved = await file.readAsString();
    expect(saved, contains('"protectedDocument"'));
    expect(saved, isNot(contains(draft.mainTask.title)));

    final restored = WorkspaceController(
      preferences: await WorkspacePreferences.load(file),
    );
    addTearDown(restored.dispose);
    await restored.recoverDrafts();

    expect(restored.active!.dirty, isTrue);
    expect(restored.active!.document.mainTask.title, draft.mainTask.title);
    expect(restored.active!.filePath, isNull);
    expect(restored.preferences.recoveryDrafts, isEmpty);
  });
}
