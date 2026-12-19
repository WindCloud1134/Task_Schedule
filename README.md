# Task Schedule

Task Schedule is a Windows desktop app for planning work as a task diagram. Break a project into subtasks, track their status, and open related task trees in separate tabs within the same file.

Simplified Chinese documentation is available in [`doc-zh/`](doc-zh/). See the [documentation index](#documentation) for guides in both languages.

## AI-assisted development

AI coding tools played a central role in developing Task Schedule. The project maintainer defined the requirements and guided the work. AI tools generated and revised application code, tests, and documentation.

## Install on Windows x64

**Ready-to-use installers are in [`installers/windows/`](installers/windows/).** The newest prebuilt package in this directory is [`Task-Schedule-1.0.1+2-windows-x64.msi`](installers/windows/Task-Schedule-1.0.1%2B2-windows-x64.msi). You can install it without Flutter, Visual Studio, or Python.

1. Double-click the MSI and choose an installation folder. The default is `%LOCALAPPDATA%\Programs\Task Schedule`.
2. Under **Shortcuts**, select either, both, or neither of the desktop and Start menu options. A new installation selects only the Start menu by default. Upgrades start with your previous choices.
3. Complete the wizard. Launch the app from a shortcut or run `task_schedule.exe` in the installation folder. You can also right-click a `.tasks` file and choose **Open in Task Schedule**. On Windows 11, this command may appear under **Show more options**.

To open `.tasks` files by double-clicking, choose Task Schedule under **Open with** or in Windows **Default apps**. To uninstall, use **Settings → Apps → Installed apps**.

Prebuilt packages may predate changes in the source tree. To include the latest local changes, [build a new MSI](#build-a-windows-x64-installer).

## Working with task files

Each window holds one project file. Opening or importing another file replaces the current project after you confirm any unsaved changes. You can drag a single `.tasks` file or a compatible Excel plan (`.xlsx`) into the content area.

Newly saved `.tasks` files use a compressed binary format with an integrity check. You can copy them between computers and open them without a password. See [file format and legacy migration](doc-en/data-format.md#saving-and-opening-tasks-files).

## Disclaimer

Task Schedule is provided “as is” without warranties of any kind. The [MIT License](LICENSE) sets out the full warranty disclaimer and limitations of liability.

Software errors can lead to data loss or incorrect schedules. Keep backups of important project files, especially before upgrading or migrating older files. After importing an Excel plan, verify task relationships and dates before relying on the schedule.

## Build a Windows x64 installer

Run the following steps in **PowerShell** on x64 Windows, starting in the repository root. Stop and resolve any errors before continuing to the next step.

### 1. Check the build tools

- **Flutter** on `PATH`. The tested toolchain uses Flutter 3.47.9 and Dart 3.13.7. See [pubspec.yaml](project/task_schedule/pubspec.yaml) for the Dart SDK constraint.
- **Visual Studio 2022** with **Desktop development with C++**, MSVC v143 x64/x86 tools, a Windows SDK, C++ CMake tools, and the x64 Visual C++ runtime files.
- **Python 3.12 for Windows** with the `py` launcher. The [packaging script](installers/windows/build_msi.py) uses `msilib`.

```powershell
flutter --version
flutter doctor -v
py -3.12 -c "import msilib"
```

Check the Windows and Visual Studio sections of the doctor report. A deprecation warning is expected if the `msilib` import succeeds.

### 2. Build and test the app

Check the `version:` field in [pubspec.yaml](project/task_schedule/pubspec.yaml) before building. The MSI filename uses the full `major.minor.patch+build` value. For an upgrade, increment the major, minor, or patch number because Windows Installer compares those three components.

```powershell
Push-Location .\project\task_schedule
flutter pub get
flutter analyze
flutter test
flutter build windows --release
Pop-Location
```

The build produces `project/task_schedule/build/windows/x64/runner/Release/task_schedule.exe`. Keep the DLLs and the `data/` folder beside it for packaging. For development, run `flutter run -d windows` from `project/task_schedule/` after installing dependencies.

### 3. Package the MSI

Back in the repository root, locate the x64 runtime and pass its directory to the packaging script. The script bundles the Release files and runtime DLLs. **Running it again with the same version and output directory replaces the existing MSI.** To keep that package, append `--output-dir .\build\msi` to the final command.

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

py -3.12 .\installers\windows\build_msi.py --crt-dir $crt
```

The default output is `installers/windows/Task-Schedule-<version>+<build>-windows-x64.msi`. Install the new MSI on a test account and check that the application launches and opens a `.tasks` file. See the [installer verification checklist](doc-en/development.md#4-verify-the-installer) for upgrade and uninstall checks.

## Documentation

| Topic | English | Simplified Chinese |
| --- | --- | --- |
| Features and task diagrams | [Requirements](doc-en/requirements.md) | [需求说明](doc-zh/requirements.md) |
| Menus, editing, and shortcuts | [Interaction guide](doc-en/interaction.md) | [交互指南](doc-zh/interaction.md) |
| File format and migration | [Data model](doc-en/data-format.md) | [数据格式](doc-zh/data-format.md) |
| Toolchain, packaging, and tests | [Development guide](doc-en/development.md) | [开发指南](doc-zh/development.md) |
| Milestones and acceptance criteria | [Roadmap](doc-en/roadmap.md) | [路线图](doc-zh/roadmap.md) |
