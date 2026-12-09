# Development Guide

## Coding Standards

- For C++, follow the [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html).
- For C, use both the [Linux Kernel Coding Style](https://docs.kernel.org/process/coding-style.html) and the [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html).
- For other languages, use their official style guides or comparable conventions.
- Dart code follows `dart format` and the default `flutter_lints` rules.
- Use English throughout the application project, including comments, string literals, and UI copy.
  - This includes built-in dialogs such as `showDatePicker`. Configure `localizationsDelegates` and `locale: Locale('en')` in `MaterialApp` to keep dialogs in English on systems set to Chinese.

## Project Conventions

- Name and location
  - The Flutter project name uses lowercase snake case: `task_schedule`. Flutter project names cannot include spaces.
  - The project root is `E:\Task_Schedule\project\task_schedule`.
  - The display name is `Task Schedule` and the organization identifier is `com.taskschedule`.
- State management
  - Use `provider` and `ChangeNotifier`.
  - The model layer is pure Dart with no Flutter dependency. It handles trees, validation, serialization, and undo history.
  - Each tab has its own session object with a file path, document tree, undo stack, and dirty flag. Application state tracks the list of tabs and the active tab.
- Third-party packages used in `pubspec.yaml`

| Package | Version | Purpose |
|---|---|---|
| `provider` | ^6.1.5+1 | State management |
| `file_selector` | ^1.1.0 | Open and Save dialogs |
| `uuid` | ^4.6.0 | UUID v4 |
| `window_manager` | **0.5.2 (pinned)** | Default and minimum window sizes, window title |
| `win32` | ^6.4.0 | Included for potential future use |

  - Version 0.5.2 of `window_manager` has been verified for this project. Version 0.6.0 moved to `nativeapi`, which brings in a set of FFI dependencies.
  - The single-instance behavior calls the Win32 API directly from `windows/runner/main.cpp` using `CreateMutexW`, `FindWindowW`, and `ShowWindow`/`SetForegroundWindow`. See [Windows Environment Adaptations](#windows-environment-adaptations).
  - The current code does not reference the `win32` package. Remove it if a later phase no longer needs it.
- Version control
  - The Git repository was initialized at `E:\Task_Schedule`. The `.gitignore` covers Flutter build output, `sketch map/.$*` backups, and manual verification files (`_*.png` and `_*.tasks`).
- Common commands
  - Run all commands from **the Flutter project directory**, `E:\Task_Schedule\project\task_schedule`. The repository root does not contain `pubspec.yaml`.
  - Fetch dependencies after the first checkout or a branch change.

```bash
flutter pub get
```

  - **Run in development mode (recommended).** This builds and starts the app, keeps the terminal session active, and supports hot reload.

```bash
flutter run -d windows
```

    - The first build takes about 10–30 seconds. Subsequent hot reloads are quick.
    - Press `r` to hot reload, `R` to hot restart, `q` to quit, or `d` to detach and leave the app running.
    - The window opens centered at 1280×800 and starts unmaximized. Subsequent launches focus the existing window.
    - The terminal line `A Dart VM Service on Windows is available at: http://127.0.0.1:<port>/` gives the DevTools address for troubleshooting UI issues.
  - **Build the executable.**

```bash
flutter build windows            # Release build
flutter build windows --debug    # Debug build, equivalent to the output used by flutter run
```

    - Output: `build\windows\x64\runner\Release\task_schedule.exe` or `...\Debug\task_schedule.exe`.
    - The executable depends on the DLLs and `data\` directory beside it. Distribute the entire `runner\<configuration>` directory.
    - Double-clicking the executable starts the app with the same behavior as `flutter run`. Pass a file path to open it directly, for example `task_schedule.exe "D:\work\a.tasks"`.
  - **Analyze and test.**

```bash
flutter analyze                  # Static analysis, must pass before merging
flutter test                     # Run all tests
flutter test test/ui/outline_layout_test.dart   # Run one test file
dart format lib test             # Apply repository formatting
```

  - Troubleshooting
    - **Blank white window.** The Windows runner defaults to software rendering. An already running instance can keep its original rendering mode, so close that window before trying another launch.
    - **Build reports a file in use.** Close the app or stop the existing process before rebuilding: `powershell -Command "Get-Process task_schedule -ErrorAction SilentlyContinue | Stop-Process -Force"`.
    - **`flutter run` reports `The log reader stopped unexpectedly`.** This usually means the single-instance logic exited because an app window was already open. Close the existing window and retry.
- Tests
  - Use `flutter test`.
  - Unit tests cover JSON round trips, the limits of 32 children and 8 levels, 64-character title length and 32-character wrapping, collapse on creation and expansion on child addition, add/insert/delete, undo and redo, and layout including collapse, sibling subtree spacing, and wrapped row heights.
  - Widget tests cover basic actions such as creation, addition, deletion, and renaming, plus inline edit keys, canvas scroll behavior and scrollbar placement, and initial focus on open.
  - `flutter analyze` must pass before merging.
  - Recorded status: all 170 tests passed and `flutter analyze` reported no issues.
- Source layout implemented in phase one

```
project/task_schedule/lib/
  main.dart                    App entry point, window initialization (size and centering), file arguments
  model/                       Pure Dart, with no Flutter dependency
    task_node.dart             Nodes, 32/8 and title limits, wrapping, subtree counts, start/end times and formatting
    task_document.dart         Documents, lookup, edits, JSON serialization
    undo_history.dart          JSON snapshot undo stack (100 steps)
  services/
    task_file_service.dart     .tasks I/O, dialogs, TaskFileException
    save_prompt.dart           Save / Don't Save / Cancel dialog
  state/
    document_session.dart      Tab document, path, dirty flag, selection, pending initial focus, and zoom
    workspace_controller.dart  Tab collection and all edit entry points, with undo
  ui/
    app_palette.dart           Built-in theme palettes and semantic colors
    app_theme.dart             Dimensions, fonts, and Flutter theme configuration
    theme_preferences.dart     Stores the user's theme in %APPDATA%/Task Schedule/appearance.json
    chrome/app_menu_bar.dart   File / Edit / View / Theme / Settings / Help menus
    shell/app_shell.dart       App shell layout, File actions, and error prompts
    tabs/tab_strip.dart        Tab bar, drag reordering, and overflow dropdown
    tree/outline_layout.dart   Pure, unit-testable layout calculations
    tree/outline_painter.dart  CustomPainter for wrapping, shared connectors, and hiding titles during edits
    tree/outline_canvas.dart   Hit testing, selection, inline editing, context menus, dragging, scrolling, focus, zoom
    tree/zoom_control.dart     Always-visible pill-shaped zoom control
    dialogs/time_range_dialog.dart  Dialog for setting task start and end times
project/task_schedule/windows/runner/
    main.cpp                   Single instance by window class, software rendering, window title and size
    flutter_window.cpp         First-frame redraw and WM_APP+1 activation handling
```

## Windows Environment Adaptations

- The development machine uses an `OrayIddDriver Device` virtual display adapter (Sunlogin) and an RTX 2060 SUPER. Keep the environment-specific adjustments below.
  - **Software rendering** (`windows/runner/main.cpp`)
    - On the affected desktop, both hardware renderers initialize but leave the client area white. The runner defaults to Flutter’s Skia software compositor.
    - Pass `--hardware-rendering` to use hardware-accelerated Skia or `--enable-impeller` to use Impeller.
  - **Force a first-frame redraw** (`windows/runner/flutter_window.cpp`)
    - A `WM_TIMER` fires once 400 ms after startup. It resizes the Flutter view and calls `InvalidateRect` to recover from a missed first frame.
  - **Startup order** (`lib/main.dart`)
    - Call `show()` before adjusting the window to avoid a blank first frame on this setup.
    - Phase one changed startup from maximized to centered at 1280×800 and removed the `maximize()` call. Preserve the call order if window size and position are restored in a later phase.
  - **Single instance** (`windows/runner/main.cpp` and `flutter_window.cpp`)
    - Use the named mutex `Local\TaskSchedule.SingleInstance`. A second instance sends `WM_APP+1` to the running window and exits.
    - Find the running window by its class name `FLUTTER_RUNNER_WIN32_WINDOW` alone. After the first frame, its title changes to `Task Schedule - <filename>`. An exact search for `Task Schedule` would miss the running window and allow another process to start.
    - `FlutterWindow::MessageHandler` handles `WM_APP+1` by restoring a minimized window and calling `SetForegroundWindow`. The second instance also tries to activate the window once. The running instance retries in the message handler because a background process may be denied foreground activation.
