# Development Guide

## From source to a Windows x64 installer

### 1. Set up the build environment

Run the commands in PowerShell on an x64 Windows machine. Start in the repository root, which contains `project/` and `installers/`.

- Install the Flutter SDK and add its `bin` directory to `PATH`. The verified toolchain is Flutter **3.47.9** with Dart **3.13.7**. Check the Dart SDK constraint in [pubspec.yaml](../project/task_schedule/pubspec.yaml) when selecting a different Flutter version.
- Install **Visual Studio 2022** with **Desktop development with C++**, including MSVC v143 x64/x86 build tools, a Windows SDK, and C++ CMake tools. The MSI also needs the x64 **Microsoft.VC143.CRT** files from the Visual Studio installation. [Flutter Windows setup](https://docs.flutter.dev/platform-integration/windows/setup)
- Install **Windows Python 3.12** with the `py` launcher for packaging. The build script uses `msilib`. If you installed Python without the launcher, run its 3.12 `python.exe` directly in place of `py -3.12`.

```powershell
flutter --version
flutter doctor -v
py -3.12 -c "import msilib"
```

In `flutter doctor -v`, verify the Windows and Visual Studio sections. A deprecation warning from the Python check is expected if the import succeeds.

### 2. Install dependencies, test, and compile

For a release, set `version:` in `project/task_schedule/pubspec.yaml` before building so the app and MSI use the same version. For an upgrade release, increment the major, minor, or patch number. Windows Installer compares those three numbers.

```powershell
Push-Location project/task_schedule
flutter pub get
flutter analyze
flutter test
flutter build windows --release
Pop-Location
```

Run each line in order and resolve any errors before proceeding to packaging. `flutter pub get` resolves project dependencies. `flutter analyze` and `flutter test` run static analysis and tests. The last command builds the x64 Release output on an x64 host.

The executable is `project/task_schedule/build/windows/x64/runner/Release/task_schedule.exe`. It needs the DLLs and `data/` folder alongside it. For development, enter `project/task_schedule` and run `flutter run -d windows`. Press `r` for hot reload, `R` for hot restart, or `q` to quit. For a separate debug build, use `flutter build windows --debug`. Close any running Task Schedule window before rebuilding if the executable is locked.

### 3. Build the MSI

From the repository root, locate the x64 Visual C++ runtime in Visual Studio 2022. If you already know its path, set `$crt` to the directory containing `msvcp140.dll`, `vcruntime140.dll`, and `vcruntime140_1.dll`.

```powershell
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio 2022 C++ tools not found.' }

$crt = Get-ChildItem (Join-Path $vs 'VC\Redist\MSVC') -Directory |
    Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
    Where-Object { Test-Path (Join-Path $_ 'vcruntime140_1.dll') } |
    Select-Object -First 1
if (-not $crt) { throw 'The x64 Microsoft.VC143.CRT directory was not found.' }

py -3.12 installers/windows/build_msi.py --crt-dir $crt
```

The packaging script bundles the Release files and runtime DLLs into `installers/windows/Task-Schedule-<version>+<build>-windows-x64.msi`. Pass `--output-dir` to write to another directory on the same drive as the repository.

### 4. Verify the installer

1. Run the MSI on a test Windows account and choose a custom folder. Only the Start menu option should be selected on a fresh install. Test desktop only, Start menu only, both, and neither. Verify that only the selected shortcuts appear. With neither selected, launch `task_schedule.exe` from the installation folder. On upgrade, check that the wizard recalls the previous choices and removes shortcuts you deselect.
2. In File Explorer, right-click a `.tasks` file and choose **Open in Task Schedule**. Repeat with the app already running to verify that the existing window opens the file.
3. For an upgrade release, install over the previous version and check that only the new version remains registered. Uninstall from Windows **Installed apps** and check that the shortcuts and right-click command are removed and that your project files are still present.

## Coding Standards

- For C++, follow the [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html).
- For C, use both the [Linux Kernel Coding Style](https://docs.kernel.org/process/coding-style.html) and the [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html).
- For other languages, use their official style guides or comparable conventions.
- Dart code follows `dart format` and the default `flutter_lints` rules.
- Maintain interface translations in `lib/app_language.dart`. Use `context.tr` for static labels. Keep user data and Excel template fields unchanged.
  - `ThemePreferences` stores the theme and language in `appearance.json`. Valid language tags are `en` and `zh-CN`. Missing or invalid values fall back to English. `MaterialApp` applies the selected locale to built-in Flutter dialogs.

## Project Conventions

- Name and location
  - The Flutter project name uses lowercase snake case: `task_schedule`. Flutter project names cannot include spaces.
  - The project root is `E:\Task_Schedule\project\task_schedule`.
  - The display name is `Task Schedule` and the organization identifier is `com.taskschedule`.
- State management
  - Use `provider` and `ChangeNotifier`.
  - The model layer is pure Dart with no Flutter dependency. It handles trees, validation, serialization, and undo history.
  - All tabs in a window share one `OpenTaskFile`, including its path and save state. Each `DocumentSession` displays one task tree and tracks its own selection, zoom and view position. Replacing the file disposes all previous tabs.
- Third-party packages used in `pubspec.yaml`

| Package | Version | Purpose |
|---|---|---|
| `provider` | ^6.1.5+1 | State management |
| `file_selector` | ^1.1.0 | Open and Save dialogs |
| `uuid` | ^4.6.0 | UUID v4 |
| `window_manager` | **0.5.2 (pinned)** | Default and minimum window sizes, window title |
| `win32` | ^6.4.0 | Windows DPAPI for local recovery drafts and legacy encrypted files |

  - Version 0.5.2 of `window_manager` has been verified for this project. Version 0.6.0 moved to `nativeapi`, which brings in a set of FFI dependencies.
  - The single-instance behavior calls the Win32 API directly from `windows/runner/main.cpp` using `CreateMutexW`, `FindWindowW`, and `ShowWindow`/`SetForegroundWindow`. See [Windows Environment Adaptations](#windows-environment-adaptations).
- Version control
  - The Git repository was initialized at `E:\Task_Schedule`. The `.gitignore` covers Flutter build output, `sketch map/.$*` backups, and manual verification files (`_*.png` and `_*.tasks`).
- Tests
  - Use `flutter test`.
  - Run `flutter test test/ui/outline_layout_test.dart` for a single test file and `dart format lib test` to format the code.
  - Unit tests cover JSON round trips, the limits of 32 children and 8 levels, 64-character title length and 32-character wrapping, collapse on creation and expansion on child addition, add/insert/delete, undo and redo, and layout including collapse, sibling subtree spacing, and wrapped row heights.
  - Widget tests cover basic actions such as creation, addition, deletion, and renaming, plus inline edit keys, canvas scroll behavior and scrollbar placement, and initial focus on open.
  - `flutter analyze` must pass before merging.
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
    - Find the running window using the application-specific class name `TASK_SCHEDULE_FLUTTER_WINDOW`. The window title includes the name of the current file.
    - `FlutterWindow::MessageHandler` handles `WM_APP+1` by restoring a minimized window and calling `SetForegroundWindow`. The second instance also tries to activate the window once. The running instance retries in the message handler because a background process may be denied foreground activation.
    - The second instance sends file paths via `WM_COPYDATA`. The running window opens those files.
