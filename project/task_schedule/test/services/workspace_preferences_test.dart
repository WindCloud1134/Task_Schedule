import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/services/task_file_service.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/state/workspace_preferences.dart';

void main() {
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
    final restored = WorkspaceController(preferences: preferences);
    addTearDown(restored.dispose);
    await restored.restoreLastSession();

    expect(preferences.recent, [path]);
    expect(restored.sessions, hasLength(2));
    expect(restored.active!.displayName, 'Parallel');
    expect(restored.active!.zoom, 0.5);
    expect(restored.active!.canvasCenter, const Offset(120, 73));
  });

  test('recovers a crash draft as an unsaved copy', () async {
    final directory = await Directory.systemTemp.createTemp('schedule-test');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/workspace.json');
    final preferences = WorkspacePreferences(file);
    preferences.currentDrafts = [
      {'path': 'original.tasks', 'document': TaskDocument.empty().toJson()},
    ];
    await preferences.persist();

    final restored = WorkspaceController(
      preferences: await WorkspacePreferences.load(file),
    );
    addTearDown(restored.dispose);
    await restored.recoverDrafts();

    expect(restored.active!.dirty, isTrue);
    expect(restored.active!.filePath, isNull);
    expect(restored.preferences.recoveryDrafts, isEmpty);
  });
}
