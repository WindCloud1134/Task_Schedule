/// Entry point for the Task Schedule desktop app.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'state/shortcut_preferences.dart';
import 'state/workspace_controller.dart';
import 'state/workspace_preferences.dart';
import 'ui/app_theme.dart';
import 'ui/layout_preferences.dart';
import 'ui/shell/app_shell.dart';
import 'ui/theme_preferences.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final shortcutPreferences = await ShortcutPreferences.openForCurrentUser();
  final themePreferences = await ThemePreferences.openForCurrentUser();
  final layoutPreferences = await LayoutPreferences.openForCurrentUser();
  final workspacePreferences = await WorkspacePreferences.open();

  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(true);
  const windowOptions = WindowOptions(
    title: 'Task Schedule',
    size: Size(1280, 800),
    minimumSize: Size(1024, 700),
    center: true,
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });
  runApp(
    TaskScheduleApp(
      initialFiles: _existingPaths(args),
      shortcutPreferences: shortcutPreferences,
      themePreferences: themePreferences,
      layoutPreferences: layoutPreferences,
      workspacePreferences: workspacePreferences,
      onExit: windowManager.destroy,
    ),
  );
}

/// Keeps the arguments that name an existing file; this filters out the
/// Chromium/Flutter flags the runner may forward.
List<String> _existingPaths(List<String> args) {
  return args
      .where((arg) => !arg.startsWith('-') && File(arg).existsSync())
      .toList();
}

/// Root widget.
class TaskScheduleApp extends StatefulWidget {
  const TaskScheduleApp({
    super.key,
    this.initialFiles = const <String>[],
    this.shortcutPreferences,
    this.themePreferences,
    this.layoutPreferences,
    this.workspacePreferences,
    this.onExit,
  });

  /// Files to open on startup, for example when launched from Explorer.
  final List<String> initialFiles;
  final ShortcutPreferences? shortcutPreferences;
  final ThemePreferences? themePreferences;
  final LayoutPreferences? layoutPreferences;
  final WorkspacePreferences? workspacePreferences;
  final Future<void> Function()? onExit;

  @override
  State<TaskScheduleApp> createState() => _TaskScheduleAppState();
}

class _TaskScheduleAppState extends State<TaskScheduleApp> {
  late final WorkspaceController _workspace = WorkspaceController(
    preferences: widget.workspacePreferences,
  );
  final ThemePreferences _defaultThemes = ThemePreferences();

  @override
  void initState() {
    super.initState();
    _openInitialFiles();
  }

  Future<void> _openInitialFiles() async {
    for (final path in widget.initialFiles) {
      await _workspace.openPath(path);
    }
    if (_workspace.sessions.isEmpty) {
      _workspace.newDocument();
    }
  }

  @override
  void dispose() {
    _defaultThemes.dispose();
    _workspace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themes = widget.themePreferences ?? _defaultThemes;
    return ChangeNotifierProvider<WorkspaceController>.value(
      value: _workspace,
      child: ListenableBuilder(
        listenable: themes,
        child: _WindowTitleSync(
          child: AppShell(
            shortcutPreferences: widget.shortcutPreferences,
            themePreferences: themes,
            layoutPreferences: widget.layoutPreferences,
            onExit: widget.onExit,
          ),
        ),
        builder: (context, child) => MaterialApp(
          title: 'Task Schedule',
          debugShowCheckedModeBanner: false,
          theme: AppTypography.theme(themes.preset),
          themeAnimationDuration: Duration.zero,
          // The UI is English-only. Without these the built-in dialogs (date
          // picker in particular) follow the system locale and render in
          // whatever language Windows is set to.
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('en')],
          locale: const Locale('en'),
          home: child,
        ),
      ),
    );
  }
}

/// Keeps the native window title in sync with the active document.
class _WindowTitleSync extends StatefulWidget {
  const _WindowTitleSync({required this.child});

  final Widget child;

  @override
  State<_WindowTitleSync> createState() => _WindowTitleSyncState();
}

class _WindowTitleSyncState extends State<_WindowTitleSync> {
  String? _lastTitle;

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceController>();
    final session = workspace.active;
    final name = session?.fileDisplayName ?? 'Untitled';
    final title = session == null ? 'Task Schedule' : 'Task Schedule - $name';
    if (title != _lastTitle) {
      _lastTitle = title;
      // The native window is unavailable in widget tests; ignore failures.
      windowManager.setTitle(title).catchError((Object _) {});
    }
    return widget.child;
  }
}
