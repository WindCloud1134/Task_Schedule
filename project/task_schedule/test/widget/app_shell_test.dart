import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/services/task_export.dart';
import 'package:task_schedule/services/task_file_service.dart';
import 'package:task_schedule/state/workspace_controller.dart';
import 'package:task_schedule/ui/shell/app_shell.dart';
import 'package:task_schedule/ui/shell/file_drop_area.dart';

Widget _app(WorkspaceController workspace, {Future<void> Function()? onExit}) {
  return ChangeNotifierProvider<WorkspaceController>.value(
    value: workspace,
    child: MaterialApp(home: AppShell(onExit: onExit)),
  );
}

Future<void> _requestWindowClose(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'window_manager',
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('onEvent', {'eventName': 'close'}),
    ),
    null,
  );
  await tester.pumpAndSettle();
}

class _MemoryFileService extends TaskFileService {
  final documents = <String, TaskDocument>{};
  String? openPath;
  String? path;
  TaskDocument? saved;
  bool failSave = false;

  @override
  Future<String?> pickOpenPath() async => openPath;

  @override
  Future<TaskDocument> load(String path) async {
    final document = documents[path];
    if (document == null) {
      throw TaskFileException('Test file could not be read.');
    }
    return document.copy();
  }

  @override
  Future<String?> pickSavePath({String suggestedName = 'Untitled'}) async =>
      path;

  @override
  Future<void> save(String path, TaskDocument document) async {
    if (failSave) throw TaskFileException('Write failed');
    saved = document;
    documents[path] = document;
  }
}

void main() {
  Future<void> drag(
    WidgetTester tester,
    String method,
    Offset point, [
    List<String> paths = const [],
  ]) async {
    final pixel = point * tester.view.devicePixelRatio;
    final reply = await tester.binding.defaultBinaryMessenger
        .handlePlatformMessage(
          'task_schedule/file_drop',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(
              method,
              method == 'leave'
                  ? null
                  : [pixel.dx.round(), pixel.dy.round(), paths],
            ),
          ),
          null,
        );
    const StandardMethodCodec().decodeEnvelope(reply!);
  }

  testWidgets('only the content area accepts drops, including with no tabs', (
    tester,
  ) async {
    final service = _MemoryFileService()
      ..documents['plan.tasks'] = TaskDocument.empty();
    final workspace = WorkspaceController(fileService: service);
    addTearDown(workspace.dispose);
    await tester.pumpWidget(_app(workspace));
    await tester.pumpAndSettle();
    final area = tester.getRect(find.byType(FileDropArea));
    final hint = find.text('Drop one file here');
    for (final point in [
      area.topCenter - const Offset(0, 3),
      area.bottomCenter + const Offset(0, 3),
    ]) {
      await drag(tester, 'hover', area.center);
      await tester.pump();
      expect(hint, findsOneWidget);
      await drag(tester, 'drop', point, ['plan.tasks']);
      await tester.pumpAndSettle();
      expect(hint, findsNothing);
      expect(workspace.sessions, isEmpty);
    }
    await drag(tester, 'hover', area.center);
    await tester.pump();
    await drag(tester, 'leave', Offset.zero);
    await tester.pump();
    expect(hint, findsNothing);
    await drag(tester, 'drop', area.center, ['plan.tasks']);
    await tester.pumpAndSettle();
    expect(workspace.sessions.single.filePath, 'plan.tasks');
  });

  testWidgets(
    'a task file and then an Excel plan each replace the complete window',
    (tester) async {
      final workspace = WorkspaceController()..newDocument();
      addTearDown(workspace.dispose);
      final related = workspace.activeDocument!.addDependency();
      workspace.openDependency(related.mainTask.id);
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();
      final center = tester.getCenter(find.byType(FileDropArea));
      final folder = Directory.systemTemp.createTempSync('task-drop-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final tasks = '${folder.path}/项目 1.TASKS';
      final excel = '${folder.path}/计划.XLSX';
      final plan = TaskDocument.empty()..mainTask.title = 'From Excel';
      await tester.runAsync(() async {
        await workspace.fileService.save(tasks, TaskDocument.empty());
        await File(excel).writeAsBytes(encodeTaskExcel(plan));
        await drag(tester, 'drop', center, [tasks]);
      });
      await tester.pumpAndSettle();
      expect(workspace.sessions.single.filePath, tasks);
      expect(workspace.active!.dirty, isFalse);
      await tester.runAsync(() => drag(tester, 'drop', center, [excel]));
      await tester.pumpAndSettle();
      expect(workspace.sessions, hasLength(1));
      expect(workspace.active!.filePath, isNull);
      expect(workspace.active!.dirty, isTrue);
      expect(workspace.activeDocument!.mainTask.title, 'From Excel');
    },
  );

  testWidgets(
    'a multi-file drop is rejected without replacing the current file',
    (tester) async {
      final service = _MemoryFileService()
        ..documents['ok.tasks'] = TaskDocument.empty();
      final workspace = WorkspaceController(fileService: service);
      final original = workspace.newDocument()..markDirty();
      addTearDown(workspace.dispose);
      await tester.pumpWidget(_app(workspace));
      final center = tester.getCenter(find.byType(FileDropArea));
      final result = drag(tester, 'drop', center, [
        'bad.tasks',
        'file.txt',
        'ok.tasks',
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Open one file at a time'), findsOneWidget);
      expect(workspace.sessions.single, same(original));
      expect(original.dirty, isTrue);
      await drag(tester, 'hover', center);
      await tester.pump();
      expect(find.text('Drop one file here'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await result;
      expect(workspace.lastError, isNull);
    },
  );

  late WorkspaceController workspace;

  setUp(() {
    workspace = WorkspaceController()..newDocument();
  });

  group('Application exit', () {
    testWidgets('native close prompts once for a dirty file shared by tabs', (
      tester,
    ) async {
      final dependency = workspace.addDependencyToActive()!;
      workspace.openDependency(dependency.mainTask.id);
      var exits = 0;
      await tester.pumpWidget(
        _app(
          workspace,
          onExit: () async {
            exits++;
          },
        ),
      );
      await tester.pumpAndSettle();

      await _requestWindowClose(tester);
      await _requestWindowClose(tester);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(exits, 0);
      expect(workspace.sessions, hasLength(2));
      expect(workspace.hasUnsavedChanges, isTrue);

      await _requestWindowClose(tester);
      await tester.tap(find.text("Don't Save"));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsNothing);
      expect(exits, 1);
    });

    testWidgets('native close checks a title that is still being edited', (
      tester,
    ) async {
      final session = workspace.active!;
      var exits = 0;
      await tester.pumpWidget(
        _app(
          workspace,
          onExit: () async {
            exits++;
          },
        ),
      );
      await tester.pumpAndSettle();
      session.select(session.document.mainTask.id, edit: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'New title');
      expect(session.dirty, isFalse);

      await _requestWindowClose(tester);
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(session.document.mainTask.title, 'New title');
      expect(exits, 0);
    });

    testWidgets(
      'menu Exit stays open after Save As is cancelled and saves on retry',
      (tester) async {
        final files = _MemoryFileService();
        final savingWorkspace = WorkspaceController(fileService: files)
          ..newDocument();
        addTearDown(savingWorkspace.dispose);
        final session = savingWorkspace.active!;
        savingWorkspace.renameInActive(session.document.mainTask.id, 'Edited');
        var exits = 0;
        await tester.pumpWidget(
          _app(
            savingWorkspace,
            onExit: () async {
              exits++;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('File'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();
        expect(find.text('Unsaved changes'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(exits, 0);
        expect(session.dirty, isTrue);

        files.path = 'saved.tasks';
        await _requestWindowClose(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(exits, 1);
        expect(files.saved?.mainTask.title, 'Edited');
        expect(session.dirty, isFalse);
      },
    );
  });

  group('Open a file', () {
    const targetPath = 'target.tasks';
    late _MemoryFileService files;
    late WorkspaceController opening;

    setUp(() {
      files = _MemoryFileService()
        ..openPath = targetPath
        ..documents[targetPath] = (TaskDocument.empty()
          ..mainTask.title = 'Loaded root');
      opening = WorkspaceController(fileService: files)..newDocument();
      addTearDown(opening.dispose);
    });

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('File'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open…'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'dropping a file commits the edit, prompts once and replaces only on success',
      (tester) async {
        final related = opening.addDependencyToActive()!;
        final tab = opening.openDependency(related.mainTask.id)!;
        final original = opening.sessions;
        await tester.pumpWidget(_app(opening));
        await tester.pumpAndSettle();
        tab.select(related.mainTask.id, edit: true);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Keep my changes');
        final center = tester.getCenter(find.byType(FileDropArea));
        Future<void> choose(String action) async {
          final result = drag(tester, 'drop', center, [targetPath]);
          await tester.pumpAndSettle();
          expect(find.text('Unsaved changes'), findsOneWidget);
          await tester.tap(find.text(action));
          await tester.pumpAndSettle();
          if (files.failSave) {
            expect(find.textContaining('Write failed'), findsOneWidget);
            await tester.tap(find.text('OK'));
            await tester.pumpAndSettle();
          }
          await result;
        }

        await choose('Cancel');
        expect(opening.sessions, original);
        expect(opening.active, same(tab));
        expect(tab.document.mainTask.title, 'Keep my changes');
        files.path = 'edited.tasks';
        files.failSave = true;
        await choose('Save');
        expect(opening.sessions, original);
        expect(tab.dirty, isTrue);
        files.failSave = false;
        await choose('Save');
        expect(
          files.saved!.dependencies.single.mainTask.title,
          'Keep my changes',
        );
        expect(opening.sessions.single.filePath, targetPath);
        expect(opening.activeDocument!.mainTask.title, 'Loaded root');
      },
    );

    testWidgets('Explorer activation replaces the window after confirmation', (
      tester,
    ) async {
      final requests = StreamController<List<String>>();
      addTearDown(requests.close);
      opening.active!.markDirty();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: opening,
          child: MaterialApp(home: AppShell(openRequests: requests.stream)),
        ),
      );
      requests.add([targetPath]);
      await tester.pumpAndSettle();
      await tester.tap(find.text("Don't Save"));
      await tester.pumpAndSettle();
      expect(opening.sessions.single.filePath, targetPath);
    });

    testWidgets(
      'prompts once for a shared dirty file before replacing all tabs',
      (tester) async {
        final dependency = opening.addDependencyToActive()!;
        opening.openDependency(dependency.mainTask.id);
        final original = opening.sessions;
        await tester.pumpWidget(_app(opening));
        await tester.pumpAndSettle();

        await open(tester);
        expect(find.text('Unsaved changes'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(opening.sessions, original);
        expect(opening.hasUnsavedChanges, isTrue);

        await open(tester);
        await tester.tap(find.text("Don't Save"));
        await tester.pumpAndSettle();
        expect(find.text('Unsaved changes'), findsNothing);
        expect(opening.sessions.single.filePath, targetPath);
        expect(opening.active?.document.mainTask.title, 'Loaded root');
      },
    );

    testWidgets('reopening a file loads the edits just saved to it', (
      tester,
    ) async {
      final original = opening.active!..filePath = targetPath;
      opening.renameInActive(original.document.mainTask.id, 'Save before open');
      await tester.pumpWidget(_app(opening));
      await tester.pumpAndSettle();

      await open(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(opening.sessions.single, isNot(same(original)));
      expect(opening.active?.document.mainTask.title, 'Save before open');
      expect(opening.hasUnsavedChanges, isFalse);
    });

    testWidgets(
      'cancelling the picker or Save As, or failing to read, preserves tabs',
      (tester) async {
        final original = opening.active!;
        opening.renameInActive(original.document.mainTask.id, 'Keep this');
        await tester.pumpWidget(_app(opening));
        await tester.pumpAndSettle();

        files.openPath = null;
        await open(tester);
        expect(find.text('Unsaved changes'), findsNothing);
        expect(opening.sessions, [original]);

        files.openPath = targetPath;
        await open(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(opening.sessions, [original]);
        expect(original.dirty, isTrue);

        files.openPath = 'unreadable.tasks';
        await open(tester);
        await tester.tap(find.text("Don't Save"));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Could not open "unreadable.tasks"'),
          findsOneWidget,
        );
        expect(opening.sessions, [original]);
        expect(original.document.mainTask.title, 'Keep this');
        expect(original.dirty, isTrue);
      },
    );
  });

  tearDown(() {
    workspace.dispose();
  });

  group('App shell', () {
    testWidgets('boots with one Untitled tab', (tester) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      expect(find.text('Untitled'), findsOneWidget);
      expect(find.text('File'), findsOneWidget);
      expect(workspace.sessions, hasLength(1));
      expect(workspace.active, isNotNull);
    });

    testWidgets('renders the main task box title', (tester) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      // The canvas paints text, so look for the node title in the document.
      expect(workspace.active!.document.mainTask.title, 'Main Task');
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('adding a child updates the document and redraws', (
      tester,
    ) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      final mainId = workspace.active!.document.mainTask.id;
      final created = workspace.addChildToActive(mainId);
      await tester.pumpAndSettle();

      expect(created, isNotNull);
      expect(workspace.active!.document.mainTask.children, hasLength(1));
      expect(workspace.active!.dirty, isTrue);
    });

    testWidgets('deleting a child removes it from the tree', (tester) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      final mainId = workspace.active!.document.mainTask.id;
      final created = workspace.addChildToActive(mainId)!;
      await tester.pumpAndSettle();
      expect(workspace.deleteFromActive(created.id), isTrue);
      await tester.pumpAndSettle();

      expect(workspace.active!.document.mainTask.children, isEmpty);
    });

    testWidgets('renaming via the controller is undoable', (tester) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      final mainId = workspace.active!.document.mainTask.id;
      expect(workspace.renameInActive(mainId, 'Renamed'), isTrue);
      await tester.pumpAndSettle();
      expect(workspace.active!.document.mainTask.title, 'Renamed');

      workspace.undoActive();
      await tester.pumpAndSettle();
      expect(workspace.active!.document.mainTask.title, 'Main Task');
    });

    testWidgets('new document replaces the previous file', (tester) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      final original = workspace.active;
      await tester.tap(find.text('File'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();

      expect(workspace.sessions.single, isNot(same(original)));
      expect(find.text('Untitled'), findsOneWidget);
    });

    testWidgets('closing a clean tab removes it without a prompt', (
      tester,
    ) async {
      await tester.pumpWidget(_app(workspace));
      await tester.pumpAndSettle();

      final related = workspace.activeDocument!.addDependency();
      workspace.openDependency(related.mainTask.id);
      await tester.pumpAndSettle();
      final second = workspace.sessions[1];
      workspace.close(second);
      await tester.pumpAndSettle();

      expect(workspace.sessions, hasLength(1));
      expect(find.text('Save'), findsNothing);
    });
  });

  group('Tab labels', () {
    test('dirty marker appears in the tab label', () {
      final session = workspace.sessions.single;
      expect(session.tabLabel, 'Untitled');
      session.markDirty();
      expect(session.tabLabel, 'Untitled *');
    });

    test('display name comes from the file path', () {
      final session = workspace.sessions.single;
      session.filePath = r'C:\work\my tasks.tasks';
      expect(session.displayName, 'my tasks');
    });
  });
}
