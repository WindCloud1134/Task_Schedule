/// The main application shell: menu bar, toolbar, content area and tab bar.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../app_language.dart';
import '../../services/save_prompt.dart';
import '../../services/task_export.dart';
import '../../services/task_excel_import.dart';
import '../../services/task_file_service.dart';
import '../../model/task_document.dart';
import '../../model/task_node.dart';
import '../dialogs/task_finder.dart';
import '../../state/document_session.dart';
import '../../state/shortcut_preferences.dart';
import '../../state/workspace_controller.dart';
import '../app_palette.dart';
import '../dialogs/preferences_dialog.dart';
import '../dialogs/theme_settings_dialog.dart';
import '../layout_preferences.dart';
import '../tabs/tab_strip.dart';
import '../tree/outline_canvas.dart';
import '../theme_preferences.dart';
import '../chrome/app_menu_bar.dart';
import 'file_drop_area.dart';

/// Shared availability for keyboard shortcuts and menu commands.
bool canRunCommand(
  WorkspaceController workspace,
  AppCommand command, {
  String? taskId,
}) {
  final session = workspace.active;
  final id = taskId ?? session?.selectedId;
  return switch (command) {
    AppCommand.newFile ||
    AppCommand.open ||
    AppCommand.exit ||
    AppCommand.shortcuts ||
    AppCommand.theme ||
    AppCommand.taskBoxSpacing ||
    AppCommand.hideEmptyCounts ||
    AppCommand.importExcel ||
    AppCommand.importLegacyTask => true,
    AppCommand.recentFiles => workspace.preferences.recent.isNotEmpty,
    AppCommand.restoreWorkspace => workspace.preferences.tabs.isNotEmpty,
    AppCommand.recoverDrafts => workspace.preferences.recoveryDrafts.isNotEmpty,
    AppCommand.previousTab ||
    AppCommand.nextTab => workspace.sessions.length > 1,
    AppCommand.undo => session?.document.canUndo ?? false,
    AppCommand.redo => session?.document.canRedo ?? false,
    AppCommand.deleteSelected =>
      id != null && session?.document.locate(id)?.parent != null,
    AppCommand.expandTask ||
    AppCommand.collapseTask ||
    AppCommand.focusParentTask =>
      id != null && session?.document.locate(id)?.parent != null,
    AppCommand.pasteTask =>
      workspace.hasCopiedTask &&
          id != null &&
          session?.document.locate(id) != null,
    AppCommand.copyTask ||
    AppCommand.copySubtree ||
    AppCommand.rename ||
    AppCommand.focusToolbar ||
    AppCommand.quickStatus =>
      id != null && session?.document.locate(id) != null,
    AppCommand.addChild =>
      session != null &&
          session.document.canAddChild(id ?? session.document.mainTask.id),
    AppCommand.addEntryChild =>
      id != null &&
          session != null &&
          id != session.document.mainTask.id &&
          session.document.canAddChild(id),
    AppCommand.zoomReset =>
      session != null && (session.zoom - 1.0).abs() > 0.001,
    AppCommand.save ||
    AppCommand.closeTab ||
    AppCommand.addDependency ||
    AppCommand.focusTask ||
    AppCommand.zoomIn ||
    AppCommand.zoomOut ||
    AppCommand.fitCanvas ||
    AppCommand.findTask ||
    AppCommand.exportSvg ||
    AppCommand.exportExcel => session != null,
  };
}

/// Shows [WorkspaceController.lastError] in a dialog and clears it.
///
/// Open/save failures are otherwise invisible: the dialog closes and nothing
/// seems to happen.
Future<void> reportLastError(
  BuildContext context,
  WorkspaceController workspace,
) async {
  final message = workspace.lastError;
  if (message == null) {
    return;
  }
  workspace.lastError = null;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        context.tr('Cannot open file'),
        style: TextStyle(fontSize: 16),
      ),
      content: Text(
        context.language.errorMessage(message),
        style: const TextStyle(fontSize: 13),
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.tr('OK')),
        ),
      ],
    ),
  );
}

/// The root layout of the app.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.shortcutPreferences,
    this.themePreferences,
    this.layoutPreferences,
    this.onExit,
    this.openRequests,
  });

  final ShortcutPreferences? shortcutPreferences;
  final ThemePreferences? themePreferences;
  final LayoutPreferences? layoutPreferences;
  final Future<void> Function()? onExit;
  final Stream<List<String>>? openRequests;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WindowListener {
  late final _shortcuts = widget.shortcutPreferences ?? ShortcutPreferences();
  final _defaultLayout = LayoutPreferences();
  final _canvasKey = GlobalKey<OutlineCanvasState>();
  bool _runningCommand = false;
  StreamSubscription<void>? _openRequests;

  LayoutPreferences get _layoutPreferences =>
      widget.layoutPreferences ?? _defaultLayout;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _openRequests = widget.openRequests
        ?.asyncMap((paths) async {
          await WidgetsBinding.instance.endOfFrame;
          if (mounted) await _openFiles(paths);
        })
        .listen(null);
  }

  @override
  void dispose() {
    _openRequests?.cancel();
    windowManager.removeListener(this);
    _defaultLayout.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() {
    _runCommand(AppCommand.exit);
  }

  Future<void> _setLanguage(AppLanguage language) async {
    try {
      await widget.themePreferences?.saveLanguage(language);
    } on IOException {
      if (mounted) {
        _showMessage(
          context.tr('Could not save the language setting. Try again.'),
        );
      }
    }
  }

  KeyEventResult _handleShortcut(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    AppCommand? lookup(LogicalKeyboardKey key) {
      for (final entry in _shortcuts.bindings.entries) {
        if (entry.value.any(
          (shortcut) =>
              shortcut.key == key && shortcut.matchesModifiers(keyboard),
        )) {
          return entry.key;
        }
      }
      return null;
    }

    final command =
        lookup(event.logicalKey) ??
        (event.logicalKey == LogicalKeyboardKey.numpadEnter
            ? lookup(LogicalKeyboardKey.enter)
            : null);
    if (command == null) return KeyEventResult.ignored;
    _runCommand(command, fromKeyboard: true);
    return KeyEventResult.handled;
  }

  AppCommand? _mouseShortcut(int buttons) {
    final button = ShortcutMouseButton.fromButtons(buttons);
    if (_runningCommand || button == null) {
      return null;
    }
    final keyboard = HardwareKeyboard.instance;
    for (final entry in _shortcuts.bindings.entries) {
      if (entry.value.any(
        (shortcut) =>
            shortcut.button == button && shortcut.matchesModifiers(keyboard),
      )) {
        return entry.key;
      }
    }
    return null;
  }

  void _runMouseShortcut(AppCommand command, String? clickedId) {
    final workspace = context.read<WorkspaceController>();
    final document = workspace.active?.document;
    if (command == AppCommand.addChild &&
        clickedId != null &&
        document?.dependencyById(clickedId) != null) {
      workspace.openDependency(clickedId);
      return;
    }
    _runCommand(command, taskId: clickedId ?? document?.mainTask.id);
  }

  Future<void> _findTask({({TaskStatus? status})? statusFilter}) async {
    final workspace = context.read<WorkspaceController>();
    final session = workspace.active;
    if (session == null) return;
    final match = await showTaskFinder(
      context,
      statusFilter == null ? session.file.root : session.document,
      statusFilter: statusFilter,
    );
    if (!mounted || match == null || !workspace.sessions.contains(session)) {
      return;
    }
    final target = workspace.showTaskTree(session.file, match.tree);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(workspace.active, target)) {
        _canvasKey.currentState?.revealTask(match.id);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _openRecentFile(WorkspaceController workspace) async {
    final path = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Recent Files')),
        children: [
          for (final path in workspace.preferences.recent)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(path),
              child: Text(path),
            ),
        ],
      ),
    );
    if (path != null && mounted) {
      await workspace.openPath(path, confirmReplace: _confirmReplacement);
    }
  }

  Future<bool> _confirmReplacement() async {
    if (!mounted) return false;
    _canvasKey.currentState?.commitTitleEdit();
    return confirmCloseWorkspace(context, context.read<WorkspaceController>());
  }

  Future<void> _replaceWith(
    WorkspaceController workspace,
    FutureOr<void> Function() replace,
  ) => workspace.whileAutoSavePaused(() async {
    if (await _confirmReplacement() && mounted) await replace();
  });

  // Explorer activation and drag-and-drop follow the same one-file policy.
  Future<void> _openFiles(List<String> paths) async {
    if (_runningCommand || paths.isEmpty) return;
    final workspace = context.read<WorkspaceController>();
    _runningCommand = true;
    try {
      if (paths.length != 1) {
        await _showTransferError(
          context.tr('Open one file at a time'),
          context.tr(
            'Each window holds one file. Choose a single .tasks or .xlsx file.',
          ),
        );
        return;
      }
      final path = paths.single;
      final lower = path.toLowerCase();
      if (lower.endsWith(kTasksExtension)) {
        await workspace.openPath(path, confirmReplace: _confirmReplacement);
      } else if (lower.endsWith('.xlsx')) {
        await _importExcel(workspace, path: path);
      } else {
        await _showTransferError(
          context.tr('Unsupported file'),
          context.tr('Choose a .tasks file or an Excel plan (.xlsx).'),
        );
      }
      if (mounted) await reportLastError(context, workspace);
    } finally {
      _runningCommand = false;
    }
  }

  Future<void> _importExcel(
    WorkspaceController workspace, {
    String? path,
  }) async {
    try {
      final document = path == null
          ? await pickTaskWorkbook()
          : decodeTaskExcel(await File(path).readAsBytes());
      if (mounted && document != null) {
        await _replaceWith(workspace, () {
          workspace.importDocument(document);
        });
      }
    } on Exception catch (error) {
      if (mounted) await _showTransferError(context.tr('Import failed'), error);
    }
  }

  Future<void> _importLegacyTask(WorkspaceController workspace) async {
    try {
      final path = await workspace.fileService.pickOpenPath();
      if (!mounted || path == null) return;
      final document = await workspace.fileService.loadLegacy(path);
      if (!mounted) return;
      await _replaceWith(workspace, () {
        workspace.importDocument(document);
      });
    } on Exception catch (error) {
      if (mounted) await _showTransferError(context.tr('Import failed'), error);
    }
  }

  Future<void> _export(DocumentSession session, {required bool svg}) async {
    try {
      final canvas = _canvasKey.currentState;
      if (svg && canvas == null) return;
      final data = svg ? canvas!.exportSvg() : null;
      final document = svg ? null : session.file.root.copy();
      await saveTaskExport(
        svg ? 'svg' : 'xlsx',
        svg ? session.document.mainTask.title : session.fileDisplayName,
        () => data ?? encodeTaskExcel(document!),
      );
    } on Exception catch (error) {
      if (mounted) await _showTransferError(context.tr('Export failed'), error);
    }
  }

  Future<void> _showTransferError(String title, Object error) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(
          context.language.errorMessage(
            error is FormatException ? error.message : error.toString(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('OK')),
          ),
        ],
      ),
    );
  }

  void _showMessage(String message) {
    final side = ((MediaQuery.sizeOf(context).width - 380) / 2).clamp(
      16.0,
      double.infinity,
    );
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, textAlign: TextAlign.center),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(side, 0, side, 48),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _runCommand(
    AppCommand command, {
    String? taskId,
    bool fromKeyboard = false,
  }) async {
    final workspace = context.read<WorkspaceController>();
    if (fromKeyboard &&
        (command == AppCommand.addChild ||
            command == AppCommand.addEntryChild)) {
      taskId = _canvasKey.currentState?.keyboardAddTarget(
        underEntry: command == AppCommand.addEntryChild,
      );
      if (taskId == null) return;
    }
    if (_runningCommand || !canRunCommand(workspace, command, taskId: taskId)) {
      return;
    }
    _runningCommand = true;
    final session = workspace.active;
    final id = taskId ?? session?.selectedId;
    try {
      switch (command) {
        case AppCommand.findTask:
          await _findTask();
        case AppCommand.fitCanvas:
          _canvasKey.currentState?.fitCanvas();
        case AppCommand.hideEmptyCounts:
          final preferences = workspace.preferences;
          setState(
            () => preferences.hideEmptyCounts = !preferences.hideEmptyCounts,
          );
          await preferences.persist();
        case AppCommand.importExcel:
          await _importExcel(workspace);
        case AppCommand.importLegacyTask:
          await _importLegacyTask(workspace);
        case AppCommand.exportSvg:
        case AppCommand.exportExcel:
          await _export(session!, svg: command == AppCommand.exportSvg);
        case AppCommand.recentFiles:
          await _openRecentFile(workspace);
        case AppCommand.restoreWorkspace:
          await workspace.restoreLastSession(
            confirmReplace: _confirmReplacement,
          );
          if (mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _canvasKey.currentState?.restoreCanvasCenter();
            });
            WidgetsBinding.instance.ensureVisualUpdate();
          }
        case AppCommand.recoverDrafts:
          await _replaceWith(workspace, workspace.recoverDrafts);
        case AppCommand.newFile:
          await _replaceWith(workspace, () {
            workspace.newDocument(title: context.tr('Main Task'));
          });
        case AppCommand.open:
          await workspace.openViaDialog(confirmReplace: _confirmReplacement);
        case AppCommand.save:
          await workspace.save(session!);
        case AppCommand.closeTab:
          await closeDocumentTab(context, workspace, session!);
        case AppCommand.previousTab:
        case AppCommand.nextTab:
          final step = command == AppCommand.nextTab ? 1 : -1;
          workspace.activate(
            (workspace.activeIndex + step) % workspace.sessions.length,
          );
        case AppCommand.exit:
          final exiting = await workspace.whileAutoSavePaused(() async {
            if (!mounted) return false;
            _canvasKey.currentState?.commitTitleEdit();
            if (!await confirmCloseWorkspace(context, workspace) || !mounted) {
              return false;
            }
            _canvasKey.currentState?.rememberCanvasCenter();
            await workspace.saveWorkspaceOnExit();
            await widget.onExit?.call();
            return true;
          });
          if (exiting) return;
        case AppCommand.undo:
          workspace.undoActive();
        case AppCommand.redo:
          workspace.redoActive();
        case AppCommand.copyTask:
        case AppCommand.copySubtree:
          final withSubtasks = command == AppCommand.copySubtree;
          workspace.copyTask(id!, includeSubtasks: withSubtasks);
          _showMessage(
            withSubtasks
                ? context.tr('Task and subtasks copied.')
                : context.tr('Task copied.'),
          );
        case AppCommand.pasteTask:
          try {
            final copy = workspace.pasteTask(id!);
            if (copy != null) {
              _showMessage(
                context.isChinese
                    ? '已将“${copy.title}”粘贴为子任务。'
                    : 'Pasted “${copy.title}” as a subtask.',
              );
            }
          } on TaskLimitException catch (error) {
            _showMessage(context.language.errorMessage(error.message));
          }
        case AppCommand.deleteSelected:
          workspace.deleteFromActive(id!);
        case AppCommand.rename:
          session!.select(id, edit: true);
        case AppCommand.quickStatus:
          await _canvasKey.currentState?.quickStatus(id!);
        case AppCommand.addChild:
        case AppCommand.addEntryChild:
          _canvasKey.currentState?.addChild(
            id ?? session!.document.mainTask.id,
            fromKeyboard: fromKeyboard,
          );
        case AppCommand.addDependency:
          workspace.addDependencyToActive(title: context.tr('New RelTask'));
        case AppCommand.focusTask:
          _canvasKey.currentState?.focusTaskBox(
            id ?? session!.document.mainTask.id,
          );
        case AppCommand.focusParentTask:
          final parent = session!.document.locate(id!)!.parent!;
          _canvasKey.currentState?.focusTaskBox(parent.id);
        case AppCommand.expandTask:
        case AppCommand.collapseTask:
          _canvasKey.currentState?.setTaskCollapsed(
            id!,
            command == AppCommand.collapseTask,
          );
        case AppCommand.focusToolbar:
          _canvasKey.currentState?.focusToolbar(id!);
        case AppCommand.zoomIn:
          _canvasKey.currentState?.zoomBy(DocumentSession.zoomStep);
        case AppCommand.zoomOut:
          _canvasKey.currentState?.zoomBy(1 / DocumentSession.zoomStep);
        case AppCommand.zoomReset:
          _canvasKey.currentState?.zoomTo(1.0);
        case AppCommand.theme:
          final preferences = widget.themePreferences;
          if (preferences != null) {
            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (context) =>
                  ThemeSettingsDialog(preferences: preferences),
            );
          }
        case AppCommand.taskBoxSpacing:
        case AppCommand.shortcuts:
          final saved = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => PreferencesDialog(
              shortcuts: _shortcuts,
              layout: _layoutPreferences,
              autoSave: workspace.preferences.autoSave,
              onAutoSaveChanged: workspace.configureAutoSave,
              initialSection: command == AppCommand.taskBoxSpacing
                  ? PreferencesSection.layout
                  : PreferencesSection.shortcuts,
            ),
          );
          if (saved == true && mounted) {
            setState(() {});
          }
      }
      if (mounted) {
        await reportLastError(context, workspace);
      }
    } finally {
      _runningCommand = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Focus(
      autofocus: true,
      onKeyEvent: _handleShortcut,
      child: Scaffold(
        backgroundColor: colors.chrome,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppMenuBar(
              bindings: _shortcuts.bindings,
              onCommand: _runCommand,
              onLanguage: _setLanguage,
            ),
            Divider(height: 1, thickness: 1, color: colors.toolbarBorder),
            Expanded(
              child: ListenableBuilder(
                listenable: _layoutPreferences,
                builder: (context, child) => FileDropArea(
                  onDrop: _openFiles,
                  child: _ContentArea(
                    canvasKey: _canvasKey,
                    onOpen: () => _runCommand(AppCommand.open),
                    mouseShortcut: _mouseShortcut,
                    onMouseShortcut: _runMouseShortcut,
                    layoutSettings: _layoutPreferences.settings,
                    onStatusPressed: (status) =>
                        _findTask(statusFilter: (status: status)),
                  ),
                ),
              ),
            ),
            Selector<WorkspaceController, String?>(
              selector: (context, workspace) => workspace.autoSaveError,
              builder: (context, error, child) => error == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Text(
                        context.language.errorMessage(error),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
            ),
            const TabStrip(),
          ],
        ),
      ),
    );
  }
}

class _ContentArea extends StatelessWidget {
  const _ContentArea({
    required this.canvasKey,
    required this.onOpen,
    required this.mouseShortcut,
    required this.onMouseShortcut,
    required this.layoutSettings,
    required this.onStatusPressed,
  });

  final GlobalKey<OutlineCanvasState> canvasKey;
  final VoidCallback onOpen;
  final AppCommand? Function(int buttons) mouseShortcut;
  final void Function(AppCommand command, String? taskId) onMouseShortcut;
  final TaskLayoutSettings layoutSettings;
  final ValueChanged<TaskStatus?> onStatusPressed;

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceController>();
    final session = workspace.active;
    return Container(
      color: AppColors.of(context).canvas,
      child: session == null
          ? _EmptyState(onOpen: onOpen)
          : OutlineCanvas(
              key: canvasKey,
              session: session,
              mouseShortcut: mouseShortcut,
              onMouseShortcut: onMouseShortcut,
              layoutSettings: layoutSettings,
              onStatusPressed: onStatusPressed,
              hideEmptyCounts: workspace.preferences.hideEmptyCounts,
            ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            context.tr('No document open'),
            style: TextStyle(
              fontSize: 16,
              color: AppColors.of(context).entrySubText,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onOpen,
            child: Text(context.tr('Open a .tasks file')),
          ),
        ],
      ),
    );
  }
}
