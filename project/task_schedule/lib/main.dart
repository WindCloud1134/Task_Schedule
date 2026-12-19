/// Entry point for the Task Schedule desktop app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'app_language.dart';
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
  final openRequests = StreamController<List<String>>();
  const fileActivation = MethodChannel('task_schedule/file_activation');
  fileActivation.setMethodCallHandler((call) async {
    if (call.method == 'openFiles') {
      openRequests.add(_existingPaths((call.arguments as List).cast<String>()));
    }
  });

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
      openRequests: openRequests.stream,
      shortcutPreferences: shortcutPreferences,
      themePreferences: themePreferences,
      layoutPreferences: layoutPreferences,
      workspacePreferences: workspacePreferences,
      onExit: windowManager.destroy,
    ),
  );
  if (Platform.isWindows) {
    await fileActivation.invokeMethod<void>('ready');
  }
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
    this.openRequests,
    this.shortcutPreferences,
    this.themePreferences,
    this.layoutPreferences,
    this.workspacePreferences,
    this.onExit,
  });

  /// Files to open on startup, for example when launched from Explorer.
  final List<String> initialFiles;
  final Stream<List<String>>? openRequests;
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
  late final Stream<List<String>> _requests = _fileRequests();

  @override
  void initState() {
    super.initState();
    final language = (widget.themePreferences ?? _defaultThemes).language;
    _workspace.newDocument(title: language.translate('Main Task'));
  }

  Stream<List<String>> _fileRequests() async* {
    if (widget.initialFiles.isNotEmpty) yield widget.initialFiles;
    if (widget.openRequests case final requests?) yield* requests;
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
            openRequests: _requests,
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
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: AppLanguage.values.map(
            (language) => language.locale,
          ),
          locale: themes.language.locale,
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
    final name = session?.filePath == null
        ? context.tr('Untitled')
        : session!.fileDisplayName;
    final title = session == null ? 'Task Schedule' : 'Task Schedule - $name';
    if (title != _lastTitle) {
      _lastTitle = title;
      // The native window is unavailable in widget tests; ignore failures.
      windowManager.setTitle(title).catchError((Object _) {});
    }
    return widget.child;
  }
}
