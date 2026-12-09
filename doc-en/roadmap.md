# Development Roadmap

Complete each phase before moving to the next.

## Phase One — Window and Application Shell

Build the desktop application shell first, with basic click interactions and the ability to add and delete SubTasks.

- Deliverables
  - A Flutter Windows project that launches with `flutter run -d windows`, runs as a single instance, and opens centered at 1280×800.
  - A native title bar showing `Task Schedule - <filename>`.
  - Working `File`, `Edit`, and `View` menus, with placeholders for `Settings` and `Help`.
  - A thin divider between the menu bar and the content area.
  - A tab bar with multiple tabs, switching, dirty markers, confirmation on close, drag reordering, and an overflow dropdown.
  - Content area
    - A main task box and recursively laid-out child boxes. Each Task has its own box and parent boxes grow as entries are added.
    - Click to select and double-click to edit titles.
    - Entries with children always show a control to collapse or expand the task.
    - Context menus offer Add Child and Delete and enforce the limits of 32 children and 8 levels. See the [Interaction Specification](interaction.md) for the current menu.
    - Drag reordering.
    - Keyboard navigation.
    - Undo and redo.
  - Creation, opening, and saving of `.tasks` JSON files, with a Save As dialog on the first save of an Untitled file.
- Outside the scope of phase one
  - A custom title bar, dark theme, and UI language switching.
  - Remembering window size or position and restoring the previous session.
  - Tab shortcuts.
  - Renaming files on disk from the app.
- Implementation status at the time of the source update

| Item | Status | Notes |
|---|---|---|
| Project shell and build | ✅ Complete | `flutter build windows` passes |
| Single instance | ✅ Complete | Native implementation without the `win32` package |
| Startup and minimum dimensions | ✅ Complete | Centered at 1280×800, minimum 1024×700 |
| 64-character title limit | ✅ Complete | Enforced in the editor, model, and loader |
| 32-character title wrapping | ✅ Complete | Breaks at word boundaries when possible, and increases box height |
| Spacing between sibling boxes | ✅ Complete | Two-pass push-and-pull algorithm with regression coverage |
| Canvas scrolling and scrollbars | ✅ Complete | No scrollbars when content fits |
| Ctrl+wheel zoom | ✅ Complete | 20%–400%, pointer anchor, Ctrl+0 reset |
| Lower-right zoom control | ✅ Complete | Pill with +/− and the percentage, no fill, always visible, percentage accepts manual input and clamps to bounds |
| Focus MainTask on open | ✅ Complete | Center with a leading offset when the box fits, align to the top when it overflows |
| File name in the native title bar | ✅ Complete | `Task Schedule - Demo` |
| Four File menu items | ✅ Complete | New / Open… / Save / Exit |
| Edit menu (Undo/Redo/Delete) | ✅ Complete | Items disable according to undo and selection state |
| View menu (zoom) | ✅ Complete | Zoom In / Out / Actual Size, with a live percentage |
| Settings / Help placeholders | ✅ Complete | Menus open and placeholder items are disabled |
| Divider between menus and content | ✅ Complete | Thin divider |
| Multiple tabs, switching, and closing | ✅ Complete | |
| Tab dirty marker `*` | ✅ Complete | |
| Prompt when closing a dirty tab | ✅ Complete | Save / Don't Save / Cancel |
| Tab drag reordering | ⚠️ Implemented, **manual verification pending** | Uses `Draggable`/`DragTarget` |
| Tab overflow dropdown | ✅ Complete | Dropdown button on the right |
| Main task and recursive subtask box layout | ✅ Complete | Parent boxes grow as entries are added |
| Additional entry line with `N subtasks` | ✅ Complete | All entries show the subtask count |
| Connectors and arrows | ✅ Complete | Shared line leaves the parent's right midpoint and branches to each visible child's left midpoint |
| Click to select / click empty space to deselect | ✅ Complete | |
| Centered titles | ✅ Complete | Headers, entries, and their editors are centered |
| Double-click title editing | ✅ Complete | Inline multiline TextField |
| Enter commits / Esc cancels / click away commits | ✅ Complete | A global `HardwareKeyboard` handler intercepts Esc because `EditableText` consumes it |
| Collapse control and toggle behavior | ✅ Complete | Each Task entry has a control, collapse hides the Task's box and subtree, and new Tasks start collapsed |
| Context menu | ✅ Complete | Limits disable the relevant items |
| Limit of 32 children and 8 levels | ✅ Complete | Covered by unit tests |
| Drag reordering | ⚠️ Implemented, **manual verification pending** | Confirm the interaction on a real system |
| Keyboard navigation (↑↓←→ / Enter / Delete) | ✅ Complete | |
| Undo and redo | ✅ Complete | Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z |
| 100-step undo stack | ✅ Complete | Covered by unit tests |
| New (Untitled) | ✅ Complete | |
| Open and save `.tasks` | ✅ Complete | Integration tests verify file round trips |
| Save As dialog | ✅ Complete | Opens on the first save |
| Error dialog | ✅ Complete | Explains why opening failed |
| Open from the command line | ✅ Additional feature | `task_schedule.exe foo.tasks` |

- Pending work and verification
  - [ ] **Manually verify the Save and Open dialogs.** Remote desktop DPI scaling and window focus made it difficult for automation to reliably click native Open and Save buttons. Integration tests covered the file round trip. The native buttons still require a manual check.
  - [ ] **Manually verify drag reordering.** Entry and tab dragging are implemented. The automation could not reliably reproduce dragging.
  - [ ] **Verify Esc cancellation on a real system.** Widget coverage passes. An input method window intercepted automated keystrokes on the development machine, so the manual behavior remains unconfirmed.
  - [ ] **Verify the editor's vertical position in empty boxes.** The editor and renderer now share a vertically centered region. A simulated double-click missed the empty box on the development machine. Check manually that text stays centered when editing starts.
  - [ ] Remove or use the reserved `win32` dependency.
  - [ ] Decide whether to keep the extra command-line file opening feature.
  - [ ] **Reproduce the extra canvas scrollbar on the affected system.** An unexpected scrollbar appeared between the canvas and tab bar, but could not be reproduced reliably. The scroll area now fills at least the viewport to keep scrollbars near the window edge, and `outline_scroll_test.dart` covers common cases. If it recurs, record the window dimensions and content state.
- Fixes made in this round
  - **Overlapping SubTask boxes.** Child boxes originally centered on their corresponding entry rows independently, causing adjacent siblings to overlap. A two-pass spacing algorithm now resolves the overlap. See [Features](requirements.md#features).
  - **Single-instance enforcement failed.** `FindWindowW` looked for the exact title `Task Schedule`, but the window changed its title to `Task Schedule - <filename>` after the first frame. Another instance would miss it and launch a separate process. The lookup now uses the window class, and the running instance handles `WM_APP+1`.
  - **Wrapped title lines were truncated with ellipses.** Width measurement used the whole title and a different font style from rendering. It now measures the widest wrapped line, derives available width from the actual drawing rectangle, and uses matching text styles.
  - **Collapse controls disappeared when the pointer left.** An `if (!hovered) return;` in `_paintChevron` made collapsed branches resemble leaves when the pointer moved away. Entries with children now always get a control, and hovering changes only its shade.
  - **Fitting content could not be centered.** Initial focus relied on scrolling. With no overflow, `maxScrollExtent` was zero and MainTask stayed in the upper-left corner. A leading drawing offset now centers it, with corresponding coordinate adjustments for hit testing, inline editing, and dragging.
  - **Centered titles still appeared left-aligned.** Setting `TextAlign` to center was insufficient. With only `maxWidth`, `TextPainter` shrank the line box to the text width. It now receives a fixed width via `layout(minWidth: w, maxWidth: w)`.
  - **Entry titles were centered unevenly.** Entries with a collapse control reserved extra room on the right and only 6 px on the left, so their titles sat left of leaf titles. Entries now have symmetrical insets and draw the control over the right inset.
  - **Sibling connectors.** Earlier in phase one, each subtask entry had its own connector. Following the sketch, the connections now share a starting point at the parent's right midpoint and branch before the child column.
  - **Temporary verification files were checked in.** `.gitignore` now excludes `_*.png` and `_*.tasks` to keep manually created screenshots and test files out of the repository.
- Test inventory (170 cases recorded)
  - `test/model/task_document_test.dart` covers the 32-child and 8-level limits, adding, deleting, editing, sorting, collapsing, the undo stack, 64-character titles, title wrapping, collapse on creation, and expansion on child addition.
  - `test/model/serialization_test.dart` covers JSON structure, round trips, and normalization of long titles on load.
  - `test/model/task_time_test.dart` covers time formatting, one or both endpoints and unset times, retaining month/day/hour/minute, clearing, serialization round trips, and ignoring damaged times.
  - `test/widget/time_dialog_test.dart` covers the date button and hour/minute dropdowns, system time defaults, existing values taking precedence, and OK/Clear/Cancel.
  - `test/ui/outline_layout_test.dart` covers parent box growth, child diagrams on the right, sibling spacing, wrapped row height and box width, fully visible lines, symmetric title insets, hiding the box and subtree on collapse, and collapsed defaults for new tasks.
  - `test/ui/title_alignment_test.dart` covers the fixed-width `TextPainter` layout required for centering. Setting only `maxWidth` leaves no space for alignment.
  - `test/ui/connector_group_test.dart` covers the shared vertical segment, parent and child edge midpoints, removing branches on collapse, and connectors on both sides.
  - `test/ui/column_alignment_test.dart` covers aligned left edges at the same depth, starting deeper columns after the widest box, alignment across uneven depths, and connectors that still start at the parent edge.
  - `test/ui/edit_entry_points_test.dart` verifies the same Task has different rectangles for its entry and box header, allowing the editor to appear in the correct location.
  - `test/services/task_file_service_test.dart` covers actual file reads and writes, duplicate open handling, and errors for corrupt files.
  - `test/widget/app_shell_test.dart` covers the shell, tabs, and dirty markers.
  - `test/widget/inline_edit_test.dart` covers Esc to cancel, Enter and click-away to commit, truncation at 64 characters, a transparent editor without fill, and font size, family, and weight matching the rendered title.
  - `test/widget/outline_scroll_test.dart` covers canvas scroll bounds, no scrollbar for fitting content, and the canvas meeting the tab bar.
  - `test/widget/collapse_affordance_test.dart` covers always-visible controls for entries with children, controls visible on collapsed rows without hover, and hiding the box and subtree on collapse.
  - `test/widget/initial_focus_test.dart` covers centering on open when the box fits, top alignment when it overflows, keeping large box titles visible, and consuming each tab's initial focus request only once.
  - `test/widget/canvas_hit_test.dart` covers correct hit testing after centering for selection, double-click editing, and clearing selection on empty space.
  - `test/widget/zoom_test.dart` covers zoom levels and bounds, Ctrl+wheel changes, Ctrl+0 reset, and hit testing after zoom.
  - `test/widget/menu_bar_test.dart` covers top-level items and menu contents, View zoom actions and percentage, and Edit undo/delete behavior and disabled states.
  - `test/widget/zoom_control_test.dart` covers placement and percentage, no background fill, visibility when the pointer moves in and out, the zoom buttons and disabled bounds, percentage entry, and clamping.
- Acceptance criteria
  - [x] `flutter analyze` reports no issues and all `flutter test` cases pass.
  - [x] The app launches as a single instance, opens centered at 1280×800, and displays the current file name in the title bar.
  - [x] All four File commands are available. New, Open, and Save work, and a `.tasks` round trip preserves content.
  - [x] Edit and View commands work and disable when their states do not apply.
  - [x] Add children to MainTask and SubTasks at any supported depth. Deleting a SubTask removes its entire subtree.
  - [x] The limits of 32 children and 8 levels apply, and the relevant menu items disable at the limits.
  - [x] Double-click to edit box and entry titles, press `Enter` to commit, and press `Esc` to cancel.
  - [x] Edit the same Task from its entry in the parent box or its own header. The editor appears where the user clicked.
  - [x] The editor is transparent without fill and matches the rendered title's font size, family, weight, and position. Text stays in place when editing begins.
  - [x] Every Task entry has a collapse control. Collapse hides the task box and subtree, expansion restores them, and new tasks start collapsed and expand when a child is added.
  - [x] Opening a document centers its MainTask box. If the box exceeds the viewport, align it at the top so the title stays visible.
  - [x] All headers and entry titles are horizontally centered. Center each wrapped line and use symmetric entry insets.
  - [x] Ctrl+wheel zoom anchors at the pointer and ranges from 20% to 400%. `Ctrl+0` resets it. Hit testing remains accurate at different zoom levels.
  - [x] The lower-right zoom control has working zoom buttons and a live percentage. It has no fill, is always visible. Manually entered values clamp to 20%–400%.
  - [x] One connector leaves the parent's right midpoint and branches to the left midpoint of each visible child.
  - [x] Each Task's start and end times include month/day/hour/minute, use a calendar and dropdowns, and default to current system time.
  - [x] The range appears beneath the task's header and at the right end of its entry's information line, in the form `11/14 22:08 - 11/15 22:08`, and is persisted in the file.
  - [x] Child counts align left in the information line. Zero counts are hidden by default.
  - [x] Reorder entries within a box and move them between boxes. Invalid drops are rejected.
  - [x] Undo and redo cover all edit operations.
  - [ ] Tabs support multiple open tabs, switching, dirty markers, close prompts, drag reordering, and an overflow dropdown. Drag reordering is the only item pending confirmation.

## Phase Two — Core Features

- Implemented RelTask creation, left-side layout, opening through the context menu, double-click title editing, and storage in the same file as described in [Features](requirements.md#features). Fill in the remaining details during development.
- Implemented [configurable shortcuts](interaction.md#default-shortcuts) for file and task actions, tab switching, and zoom.

## Phase Three — Detailed Features

## Phase Four — Optimization
