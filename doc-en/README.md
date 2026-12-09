# Task Schedule

Task Schedule is a lightweight Windows desktop task manager. It displays task hierarchies as diagrams, lets you break complex tasks into smaller subtasks, and saves your work in `.tasks` files.

## Quick start

The project uses Flutter and the Visual Studio Community Windows desktop build tools. Run these commands from the repository root.

```powershell
cd project/task_schedule
flutter pub get
flutter run -d windows
```

## Project documentation

- [Functional Requirements](requirements.md) covers the UI sketches, the task diagram layout, and RelTask.
- [Interaction Specification](interaction.md) covers editing, tabs, the canvas, and menus.
- [Data Model](data-format.md) documents the `.tasks` file structure and field rules.
- [Development Guide](development.md) covers project conventions, builds, tests, and Windows environment adaptations.
- [Development Roadmap](roadmap.md) records the delivery scope, implementation status, pending verification, and acceptance criteria.
