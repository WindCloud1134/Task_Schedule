# 开发指南

## 从源码生成 Windows x64 安装包

### 1. 准备编译环境

在 Windows x64 上使用 PowerShell。请从包含 `project/` 和 `installers/` 的仓库根目录开始。

- 安装 Flutter SDK，并将其 `bin` 目录加入 `PATH`。已验证 Flutter **3.47.9** 和 Dart **3.13.7**。使用其他 Flutter 版本时，请核对 [pubspec.yaml](../project/task_schedule/pubspec.yaml) 中的 Dart SDK 约束。
- 安装 **Visual Studio 2022**，选择 **使用 C++ 的桌面开发** 工作负载，包含 MSVC v143 x64/x86 编译工具、Windows SDK 和 C++ CMake 工具。打包还需要 Visual Studio 安装中的 x64 **Microsoft.VC143.CRT** 文件。[Flutter Windows 环境配置](https://docs.flutter.dev/platform-integration/windows/setup)
- 安装 Windows 版 **Python 3.12** 和 `py` 启动器，用于运行依赖 `msilib` 的打包脚本。如果未安装启动器，可以直接用 Python 3.12 的 `python.exe` 代替 `py -3.12`。

```powershell
flutter --version
flutter doctor -v
py -3.12 -c "import msilib"
```

检查 `flutter doctor -v` 中的 Windows 和 Visual Studio 两项。若 Python 检查成功导入模块，出现弃用提示是正常的。

### 2. 安装依赖、测试和编译

发布新版本时，先修改 `project/task_schedule/pubspec.yaml` 中的 `version:`，让程序与 MSI 使用同一版本。发布升级包时，需递增主版本号、次版本号或补丁版本号，Windows Installer 按这三段比较版本。

```powershell
Push-Location project/task_schedule
flutter pub get
flutter analyze
flutter test
flutter build windows --release
Pop-Location
```

按顺序执行。任何一步报错，都应先解决再继续打包。`flutter pub get` 安装工程依赖，`flutter analyze` 和 `flutter test` 分别执行静态检查和测试，最后一条 Flutter 命令在 x64 主机上编译 x64 Release 产物。

可执行文件位于 `project/task_schedule/build/windows/x64/runner/Release/task_schedule.exe`，运行时依赖同目录下的 DLL 和 `data/` 目录。开发时可进入 `project/task_schedule` 执行 `flutter run -d windows`，按 `r` 热重载、`R` 热重启、`q` 退出。需要单独生成调试版时，执行 `flutter build windows --debug`。如果构建报可执行文件被占用，请关闭正在运行的 Task Schedule 窗口后重试。

### 3. 生成 MSI

回到仓库根目录，在 Visual Studio 2022 安装中查找 x64 Visual C++ 运行库。如果已知路径，可以直接将 `$crt` 设为包含 `msvcp140.dll`、`vcruntime140.dll` 和 `vcruntime140_1.dll` 的目录。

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

脚本将 Release 产物和运行库 DLL 打进 `installers/windows/Task-Schedule-<版本>+<构建号>-windows-x64.msi`。可通过 `--output-dir` 指定同一驱动器上的其他输出目录。

### 4. 验证安装包

1. 在测试用 Windows 账户中运行 MSI，选择自定义目录。首次安装默认仅勾选开始菜单快捷方式。分别验证仅桌面、仅开始菜单、两项全选和两项都不选，确认只创建所选快捷方式。两项都不选时，可从安装目录运行 `task_schedule.exe`。升级时检查向导是否沿用上次选择，并确认更改选项后旧快捷方式已移除。
2. 在资源管理器中右键单击 `.tasks` 文件，选择 **Open in Task Schedule**。在应用已运行时再试一次，确认文件在现有窗口中打开。
3. 发布升级包时，从上一版本安装后执行升级，确认 Windows 只保留新版的安装记录。再从 **已安装的应用** 卸载，检查快捷方式和右键菜单项均已移除，项目文件仍在原处。

## 代码规范

- 如果使用到 C++ 语言，代码规范参考 [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html)
- 如果使用到 C 语言，代码规范结合 [Linux kernel coding stype](https://docs.kernel.org/process/coding-style.html) 以及 [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html)
- 其他语言自行参考官方代码规范，或类比其他代码规范
- Dart 代码遵循 `dart format` 与 `flutter_lints` 默认规范
- 代码注释统一使用英文
- 在 `lib/app_language.dart` 中维护界面译文。静态文案通过 `context.tr` 获取。用户数据和 Excel 模板字段不参与翻译。
  - `ThemePreferences` 在 `appearance.json` 中保存主题和语言。语言值为 `en` 或 `zh-CN`，缺失或无效时使用英文。`MaterialApp` 将所选语言用于 Flutter 内置对话框。

## 工程约定

- 工程名与位置
  - Flutter 工程名使用小写蛇形：`task_schedule`（Flutter 工程名不能包含空格）
  - 工程根目录：`E:\Task_Schedule\project\task_schedule`
  - 应用显示名：`Task Schedule`；org：`com.taskschedule`
- 状态管理
  - 使用 `provider` + `ChangeNotifier`
  - 模型层为纯 Dart，不依赖 Flutter，负责树结构、限制校验、序列化、撤销栈
  - 窗口内所有标签页共用一个 `OpenTaskFile`，共享文件路径和保存状态。每个 `DocumentSession` 显示该文件的一棵任务树，独立保留选中项、缩放及视角。替换文件时统一释放旧标签页。
- 第三方库
  - 实际使用版本（见 `pubspec.yaml`）：

| 库 | 版本 | 用途 |
|---|---|---|
| `provider` | ^6.1.5+1 | 状态管理 |
| `file_selector` | ^1.1.0 | 打开 / 保存对话框 |
| `uuid` | ^4.6.0 | UUID v4 |
| `window_manager` | **0.5.2（固定版本）** | 默认窗口尺寸、最小尺寸、标题 |
| `win32` | ^6.4.0 | 通过 Windows DPAPI 保护本机恢复草稿并读取旧版加密文件 |

  - `window_manager` 固定为 0.5.2 而不是 ^0.6.0：0.6.0 起改由 `nativeapi` 实现，会引入一整套 FFI 依赖；0.5.2 是本项目已验证可用的版本
  - **单实例最终没有用 `win32` 实现**，改为直接在 `windows/runner/main.cpp` 里用 Win32 API 完成（`CreateMutexW` + `FindWindowW` + `ShowWindow`/`SetForegroundWindow`），见"运行环境适配"
- 版本管理
  - 已在 `E:\Task_Schedule` 下执行 `git init`，`.gitignore` 覆盖 Flutter 构建产物、`sketch map/.$*` 备份文件，以及手工验证产生的临时文件（`_*.png`、`_*.tasks`）
- 测试
  - 使用 `flutter test`
  - 可用 `flutter test test/ui/outline_layout_test.dart` 运行单个测试文件，用 `dart format lib test` 格式化代码
  - 单元测试覆盖：JSON 序列化/反序列化往返、32 / 8 层限制、标题 64 字符上限与 32 字符折行、新建任务默认折叠与添加后自动展开、添加/插入/删除、撤销重做、布局算法（含折叠、兄弟子树避让、折行后行高）
  - Widget 测试覆盖：新建、添加、删除、重命名等基本交互，行内编辑的键位行为，画布滚动与滚动条位置，打开时的初始聚焦
  - 合并前要求 `flutter analyze` 无问题
- 代码组织（阶段一实际结构）

```
project/task_schedule/lib/
  main.dart                    应用入口、窗口初始化（尺寸/居中）、命令行文件参数
  model/                       纯 Dart，无 Flutter 依赖
    task_node.dart             节点、32/8/标题长度限制常量、标题折行、子树统计、起止时间与格式化
    task_document.dart         文档、查找、增删改、JSON 序列化
    undo_history.dart          JSON 快照式撤销栈（100 步）
  services/
    task_file_service.dart     .tasks 读写、对话框、TaskFileException
    save_prompt.dart           Save / Don't Save / Cancel 对话框
  state/
    document_session.dart      单个标签页（文档 + 路径 + 脏标记 + 选中 + 待初始聚焦标记 + 缩放级别）
    workspace_controller.dart  标签页集合 + 所有编辑入口（带撤销）
  ui/
    app_palette.dart           内置主题的配色与语义色值
    app_theme.dart             尺寸、字体和 Flutter 主题配置
    theme_preferences.dart     用户主题选择，保存至 %APPDATA%/Task Schedule/appearance.json
    chrome/app_menu_bar.dart   File / Edit / View / Theme / Settings / Help 菜单
    shell/app_shell.dart       外壳布局、File 动作、错误提示
    tabs/tab_strip.dart        标签栏、拖拽排序、溢出下拉
    tree/outline_layout.dart   纯函数布局计算（可单测）
    tree/outline_painter.dart  CustomPainter 绘制（标题折行排版、共有分支连线、编辑中跳过标题）
    tree/outline_canvas.dart   命中测试、选中、行内编辑、右键菜单、拖拽、滚动、初始聚焦、缩放
    tree/zoom_control.dart     右下角胶囊缩放控件（始终显示）
    dialogs/time_range_dialog.dart  设置任务起止时间的对话框
project/task_schedule/windows/runner/
    main.cpp                   单实例（按窗口类名查找）、软件绘制、窗口标题/尺寸
    flutter_window.cpp         首帧重绘补偿、WM_APP+1 激活处理
```

## 运行环境适配

- 开发机显示适配器为 `OrayIddDriver Device`（向日葵虚拟显示器）+ RTX 2060 SUPER，以下三项改动为解决该环境下的问题，**不属于业务功能**，保留即可：
  - **软件绘制**（`windows/runner/main.cpp`）
    - 在受影响的桌面上，两种硬件渲染方式都能启动，但窗口内容为白色。Windows 版默认使用 Flutter 的 Skia 软件绘制。
    - 需要硬件加速时可传入 `--hardware-rendering` 使用 Skia，或传入 `--enable-impeller` 使用 Impeller。
  - **首帧重绘补偿**（`windows/runner/flutter_window.cpp`）
    - 启动后 400 ms 触发一次 `WM_TIMER`，重设 Flutter view 尺寸并 `InvalidateRect`，避免首帧丢失导致空白
  - **启动顺序**（`lib/main.dart`）
    - 必须 `show()` 在调整窗口之前，否则该环境下同样出现空白首帧
    - 阶段一的窗口策略已从「启动最大化」改为「按 1280×800 居中」，`maximize()` 调用已移除；这条经验对后续恢复窗口尺寸/位置记忆仍然适用
  - **单实例**（`windows/runner/main.cpp`、`flutter_window.cpp`）
    - 命名互斥量 `Local\TaskSchedule.SingleInstance`；第二个实例向已运行窗口发 `WM_APP+1` 并退出
    - 使用应用专属的窗口类名 `TASK_SCHEDULE_FLUTTER_WINDOW` 查找已运行的窗口。打开文件后，窗口标题会包含文件名
    - `WM_APP+1` 由 `FlutterWindow::MessageHandler` 处理：恢复最小化窗口、`SetForegroundWindow`。第二个实例自己也会尝试一次，但后台进程抢前台不一定被允许，由主实例在消息处理中再试
    - 第二个实例通过 `WM_COPYDATA` 转发文件路径，由已运行的窗口打开文件
