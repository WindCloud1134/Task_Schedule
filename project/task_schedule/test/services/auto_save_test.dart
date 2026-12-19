import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/services/task_file_service.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';

class _MemoryFiles extends TaskFileService {
  final writes = <String, TaskDocument>{};
  int writeCount = 0;
  bool fail = false;

  @override
  Future<TaskDocument> load(String path) async => TaskDocument.empty();

  @override
  Future<String?> pickSavePath({String suggestedName = 'Untitled'}) =>
      throw StateError('Auto-save must not open a file picker');

  @override
  Future<void> save(String path, TaskDocument document) async {
    if (fail) throw TaskFileException('Disk is unavailable');
    writeCount++;
    writes[path] = document;
  }
}

void main() {
  testWidgets('saves a shared file once at the selected interval', (
    tester,
  ) async {
    final files = _MemoryFiles();
    final workspace = WorkspaceController(fileService: files);
    addTearDown(workspace.dispose);
    final plan = (await workspace.openPath('plan.tasks'))!;
    final related = workspace.addDependencyToActive()!;
    workspace.openDependency(related.mainTask.id);

    await tester.pump(const Duration(minutes: 5));
    expect(files.writeCount, 0);
    await workspace.configureAutoSave((enabled: true, intervalMinutes: 2));

    await tester.pump(const Duration(minutes: 1, seconds: 59));
    expect(files.writeCount, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(files.writeCount, 1);
    expect(files.writes['plan.tasks']!.dependencies, hasLength(1));
    expect(plan.dirty, isFalse);

    final untitled = workspace.newDocument()..markDirty();
    await tester.pump(const Duration(minutes: 2));
    expect(untitled.dirty, isTrue);
    expect(files.writeCount, 1);
    await workspace.configureAutoSave((enabled: false, intervalMinutes: 2));
  });

  testWidgets('reports failures, retries and stops when disabled', (
    tester,
  ) async {
    final files = _MemoryFiles()..fail = true;
    final workspace = WorkspaceController(fileService: files);
    addTearDown(workspace.dispose);
    final plan = (await workspace.openPath('plan.tasks'))!..markDirty();
    await workspace.configureAutoSave((enabled: true, intervalMinutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(plan.dirty, isTrue);
    expect(workspace.autoSaveError, contains('Disk is unavailable'));

    files.fail = false;
    await tester.pump(const Duration(minutes: 1));
    expect(plan.dirty, isFalse);
    expect(workspace.autoSaveError, isNull);
    await workspace.configureAutoSave((enabled: false, intervalMinutes: 1));
    plan.markDirty();
    await tester.pump(const Duration(minutes: 5));
    expect(files.writeCount, 1);
  });

  testWidgets('sets the auto-save interval from Preferences', (tester) async {
    final workspace = WorkspaceController()..newDocument();
    addTearDown(workspace.dispose);
    await tester.binding.setSurfaceSize(const Size(1100, 750));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: workspace,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preferences…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto-save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Save interval'),
      '0',
    );
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Enter 1 to 1440 minutes.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Save interval'),
      '3',
    );
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(workspace.preferences.autoSave, (enabled: true, intervalMinutes: 3));
    await workspace.configureAutoSave((enabled: false, intervalMinutes: 3));
    await tester.pumpAndSettle();
  });
}
