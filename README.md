# Task Schedule

Task Schedule 是一款轻量级 Windows 桌面任务管理工具。它用框图展示任务层级，支持将复杂任务逐层拆成更小的子任务，并将任务保存为 `.tasks` 文件。

## 快速开始

项目使用 Flutter 和 Visual Studio Community 的 Windows 桌面构建工具链。请在仓库根目录运行以下命令。

```powershell
cd project/task_schedule
flutter pub get
flutter run -d windows
```

## 项目文档

- [功能需求](doc/requirements.md)涵盖界面示意图、任务框图布局和 RelTask。
- [交互规范](doc/interaction.md)涵盖编辑、标签页、画布和菜单。
- [数据模型](doc/data-format.md)记录 `.tasks` 文件结构和字段规则。
- [开发指南](doc/development.md)涵盖工程约定、构建测试和 Windows 环境适配。
- [开发阶段](doc/roadmap.md)记录交付范围、实现状态、待验证项和验收标准。
