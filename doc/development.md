# 开发指南

## 代码规范

- 如果使用到 C++ 语言，代码规范参考 [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html)
- 如果使用到 C 语言，代码规范结合 [Linux kernel coding stype](https://docs.kernel.org/process/coding-style.html) 以及 [Google C++ Style Guide](https://google.github.io/styleguide/cppguide.html)
- 其他语言自行参考官方代码规范，或类比其他代码规范
- Dart 代码遵循 `dart format` 与 `flutter_lints` 默认规范
- 代码注释统一使用英文
- **工程中不出现中文**：注释、字符串字面量、界面文案一律用英文
  - 内置对话框（如 `showDatePicker`）也不例外：`MaterialApp` 必须设置 `localizationsDelegates` 与 `locale: Locale('en')`，否则会跟随系统语言显示中文

## 工程约定

- 工程名与位置
  - Flutter 工程名使用小写蛇形：`task_schedule`（Flutter 工程名不能包含空格）
  - 工程根目录：`E:\Task_Schedule\project\task_schedule`
  - 应用显示名：`Task Schedule`；org：`com.taskschedule`
- 状态管理
  - 使用 `provider` + `ChangeNotifier`
  - 模型层为纯 Dart，不依赖 Flutter，负责树结构、限制校验、序列化、撤销栈
  - 每个标签页对应一个会话对象（文件路径、文档树、撤销栈、脏标记）；应用级状态管理标签页列表与当前激活标签页
- 第三方库
  - 实际使用版本（见 `pubspec.yaml`）：

| 库 | 版本 | 用途 |
|---|---|---|
| `provider` | ^6.1.5+1 | 状态管理 |
| `file_selector` | ^1.1.0 | 打开 / 保存对话框 |
| `uuid` | ^4.6.0 | UUID v4 |
| `window_manager` | **0.5.2（固定版本）** | 默认窗口尺寸、最小尺寸、标题 |
| `win32` | ^6.4.0 | 已引入，目前未使用 |

  - `window_manager` 固定为 0.5.2 而不是 ^0.6.0：0.6.0 起改由 `nativeapi` 实现，会引入一整套 FFI 依赖；0.5.2 是本项目已验证可用的版本
  - **单实例最终没有用 `win32` 实现**，改为直接在 `windows/runner/main.cpp` 里用 Win32 API 完成（`CreateMutexW` + `FindWindowW` + `ShowWindow`/`SetForegroundWindow`），见"运行环境适配"
  - `win32` 属预留依赖，当前代码未引用；若后续阶段不再需要可移除
- 版本管理
  - 已在 `E:\Task_Schedule` 下执行 `git init`，`.gitignore` 覆盖 Flutter 构建产物、`sketch map/.$*` 备份文件，以及手工验证产生的临时文件（`_*.png`、`_*.tasks`）
- 常用命令
  - 所有命令都在**工程目录** `E:\Task_Schedule\project\task_schedule` 下执行；在仓库根目录 `E:\Task_Schedule` 执行会找不到 `pubspec.yaml`
  - 首次拉取或切换分支后，先拉依赖：

```bash
flutter pub get
```

  - **开发运行（推荐）**：编译并启动应用，终端保持占用，可热重载：

```bash
flutter run -d windows
```

    - 首次编译约 10–30 秒，之后热重载很快
    - 运行期间按键：`r` 热重载、`R` 热重启、`q` 退出应用、`d` 脱离（关掉终端但保留应用）
    - 窗口按 1280×800 居中打开，不最大化；启动即单实例，重复运行会聚焦已有窗口
    - 终端输出里的 `A Dart VM Service on Windows is available at: http://127.0.0.1:<port>/` 是 DevTools 地址，排查 UI 问题时可以打开
  - **构建可执行文件**：

```bash
flutter build windows            # Release 构建
flutter build windows --debug    # Debug 构建，产物与 flutter run 使用的一致
```

    - 产物路径：`build\windows\x64\runner\Release\task_schedule.exe`（或 `...\Debug\task_schedule.exe`）
    - 该 exe 依赖同目录下的 DLL 与 `data\` 目录，**不能单独拷走**，分发时要整个 `runner\<配置>` 目录
    - 直接双击 exe 与 `flutter run` 行为一致；命令行带文件路径可直接打开，例如 `task_schedule.exe "D:\work\a.tasks"`
  - **检查与测试**：

```bash
flutter analyze                  # 静态检查，合并前必须无问题
flutter test                     # 全部测试
flutter test test/ui/outline_layout_test.dart   # 只跑某个文件
dart format lib test             # 按仓库规范格式化
```

  - 常见问题：
    - **窗口全白**。Windows 版默认采用软件绘制。如果旧实例还在运行，重复启动只会聚焦旧窗口。请先关闭旧实例再启动。
    - **构建报文件被占用**：应用还开着。先结束进程再构建：`powershell -Command "Get-Process task_schedule -ErrorAction SilentlyContinue | Stop-Process -Force"`
    - **`flutter run` 报 `The log reader stopped unexpectedly`**：通常也是已有实例在运行导致单实例逻辑抢先退出，关掉已有窗口后重试
- 测试
  - 使用 `flutter test`
  - 单元测试覆盖：JSON 序列化/反序列化往返、32 / 8 层限制、标题 64 字符上限与 32 字符折行、新建任务默认折叠与添加后自动展开、添加/插入/删除、撤销重做、布局算法（含折叠、兄弟子树避让、折行后行高）
  - Widget 测试覆盖：新建、添加、删除、重命名等基本交互，行内编辑的键位行为，画布滚动与滚动条位置，打开时的初始聚焦
  - 合并前要求 `flutter analyze` 无问题
  - 当前状态：170 个用例全部通过，`flutter analyze` 无问题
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
    - 查找已运行窗口时**只按窗口类名 `FLUTTER_RUNNER_WIN32_WINDOW` 匹配，不匹配标题**。标题在首帧后会被改成 `Task Schedule - <文件名>`，若按标题 `Task Schedule` 精确查找，第二个实例将永远找不到已有窗口，从而启动出重复进程
    - `WM_APP+1` 由 `FlutterWindow::MessageHandler` 处理：恢复最小化窗口、`SetForegroundWindow`。第二个实例自己也会尝试一次，但后台进程抢前台不一定被允许，由主实例在消息处理中再试
