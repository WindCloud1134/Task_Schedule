/// The main application shell: menu bar, toolbar, content area and tab bar.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../services/save_prompt.dart';
import '../../services/task_export.dart';
import '../../services/task_excel_import.dart';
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
    AppCommand.importExcel => true,
    AppCommand.recentFiles => workspace.preferences.recent.isNotEmpty,
    AppCommand.restoreWorkspace => workspace.preferences.tabs.isNotEmpty,
    AppCommand.recoverDrafts => workspace.preferences.recoveryDrafts.isNotEmpty,
    AppCommand.previousTab ||
    AppCommand.nextTab => workspace.sessions.length > 1,
    AppCommand.undo => session?.document.canUndo ?? false,
    AppCommand.redo => session?.document.canRedo ?? false,
    AppCommand.deleteSelected =>
      id != null && session?.document.locate(id)?.parent != null,
    AppCommand.focusParentTask =>
      id != null && session?.document.locate(id)?.parent != null,
    AppCommand.rename => id != null && session?.document.locate(id) != null,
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
      title: const Text('Cannot open file', style: TextStyle(fontSize: 16)),
      content: Text(message, style: const TextStyle(fontSize: 13)),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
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
  });

  final ShortcutPreferences? shortcutPreferences;
  final ThemePreferences? themePreferences;
  final LayoutPreferences? layoutPreferences;
  final Future<void> Function()? onExit;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WindowListener {
  late final _shortcuts = widget.shortcutPreferences ?? ShortcutPreferences();
  final _defaultLayout = LayoutPreferences();
  final _canvasKey = GlobalKey<OutlineCanvasState>();
  bool _runningCommand = false;

  LayoutPreferences get _layoutPreferences =>
      widget.layoutPreferences ?? _defaultLayout;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _defaultLayout.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() {
    _runCommand(AppCommand.exit);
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
    for (final entry in _shortcuts.bindings.entries) {
      if (entry.value.any(
        (shortcut) =>
            shortcut.key == event.logicalKey &&
            shortcut.matchesModifiers(keyboard),
      )) {
        _runCommand(entry.key);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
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

  Future<void> _findTask({TaskStatus? status}) async {
    final workspace = context.read<WorkspaceController>();
    final session = workspace.active;
    if (session == null) return;
    final match = await showTaskFinder(
      context,
      status == null ? session.file.root : session.document,
      status: status,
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
        title: const Text('Recent Files'),
        children: [
          for (final path in workspace.preferences.recent)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(path),
              child: Text(path),
            ),
        ],
      ),
    );
    if (path != null && mounted) await workspace.openPath(path);
  }

  Future<void> _importExcel(WorkspaceController workspace) async {
    try {
      final document = await pickTaskWorkbook();
      if (mounted && document != null) {
        _canvasKey.currentState?.commitTitleEdit();
        workspace.importDocument(document);
      }
    } on Exception catch (error) {
      await _showTransferError('Import failed', error);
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
      await _showTransferError('Export failed', error);
    }
  }

  Future<void> _showTransferError(String title, Exception error) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(
          error is FormatException ? error.message : error.toString(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _runCommand(AppCommand command, {String? taskId}) async {
    final workspace = context.read<WorkspaceController>();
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
        case AppCommand.exportSvg:
        case AppCommand.exportExcel:
          await _export(session!, svg: command == AppCommand.exportSvg);
        case AppCommand.recentFiles:
          await _openRecentFile(workspace);
        case AppCommand.restoreWorkspace:
          await workspace.restoreLastSession();
          if (mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _canvasKey.currentState?.restoreCanvasCenter();
            });
            WidgetsBinding.instance.ensureVisualUpdate();
          }
        case AppCommand.recoverDrafts:
          await workspace.recoverDrafts();
        case AppCommand.newFile:
          workspace.newDocument();
        case AppCommand.open:
          await workspace.openViaDialog(
            confirmReplace: () async {
              if (!mounted) {
                return false;
              }
              _canvasKey.currentState?.commitTitleEdit();
              return confirmCloseWorkspace(context, workspace);
            },
          );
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
          _canvasKey.currentState?.commitTitleEdit();
          if (await confirmCloseWorkspace(context, workspace) && mounted) {
            _canvasKey.currentState?.rememberCanvasCenter();
            await workspace.saveWorkspaceOnExit();
            await widget.onExit?.call();
            return;
          }
        case AppCommand.undo:
          workspace.undoActive();
        case AppCommand.redo:
          workspace.redoActive();
        case AppCommand.deleteSelected:
          workspace.deleteFromActive(id!);
        case AppCommand.rename:
          session!.select(id, edit: true);
        case AppCommand.addChild:
        case AppCommand.addEntryChild:
          _canvasKey.currentState?.addChild(
            id ?? session!.document.mainTask.id,
          );
        case AppCommand.addDependency:
          workspace.addDependencyToActive();
        case AppCommand.focusTask:
          _canvasKey.currentState?.focusTaskBox(
            id ?? session!.document.mainTask.id,
          );
        case AppCommand.focusParentTask:
          final parent = session!.document.locate(id!)!.parent!;
          _canvasKey.currentState?.focusTaskBox(parent.id);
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AppMenuBar(
                  bindings: _shortcuts.bindings,
                  onCommand: _runCommand,
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: colors.toolbarBorder),
            Expanded(
              child: ListenableBuilder(
                listenable: _layoutPreferences,
                builder: (context, child) => _ContentArea(
                  canvasKey: _canvasKey,
                  onOpen: () => _runCommand(AppCommand.open),
                  mouseShortcut: _mouseShortcut,
                  onMouseShortcut: _runMouseShortcut,
                  layoutSettings: _layoutPreferences.settings,
                  onStatusPressed: (status) => _findTask(status: status),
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
  final ValueChanged<TaskStatus> onStatusPressed;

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
            'No document open',
            style: TextStyle(
              fontSize: 16,
              color: AppColors.of(context).entrySubText,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onOpen,
            child: const Text('Open a .tasks file'),
          ),
        ],
      ),
    );
  }
}
