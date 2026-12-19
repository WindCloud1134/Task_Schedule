# Interaction Specification

- Dropping files
  - Drag one file from Windows File Explorer into the content area and release when the prompt appears. This also works with no tabs open. The menu bar, tab strip and dialogs do not accept files. Dropping several files shows a reminder to choose one and leaves the window unchanged.
  - A `.tasks` file opens after its integrity check. A compatible `.xlsx` workbook becomes a new unsaved document. The original workbook stays unchanged. Use File → Import → Legacy Task File for older plaintext files.
- Selection
  - Left-click a MainTask box, a SubTask box, or a SubTask entry. Selection takes effect on mouse release and a shadow gives the selection a raised appearance.
  - Left-click empty space in the content area to clear the selection on mouse release.
- Editing titles
  - Double-click a task box to highlight it and edit its title.
  - Double-click a SubTask entry to edit that entry's title.
  - Double-click a RelTask preview to open or switch to its tab. Edit the task title in that tab.
  - Press `Enter` or click elsewhere to commit. Press `Esc` to cancel. Submitting an empty title restores the previous title.
  - Drag to select text in the editor and press `Ctrl+C` to copy it.
  - Titles are limited to **64 characters** (`kMaxTitleLength`). Typing stops at the limit and longer pasted text is truncated.
  - Title lines are limited to **32 characters** (`kTitleWrapLength`) and wrap sooner when the available width requires it. Break at a space where possible and at a character boundary otherwise.
  - Wrapping affects display only. Extra lines increase the box height while retaining its width.
  - Center all titles horizontally by default, including MainTask headers, SubTask headers, and SubTask entries. Center each line of a wrapped title independently.
  - When the box has entries, its title occupies the top row. In an empty box, **vertically center the title within the entire box**.
  - Use equal left and right insets on entry rows. Draw the collapse control over the right inset to keep titles centered in both branch and leaf entries.
  - The inline editor accepts multiple lines. Cap its width at the width of one title line, then grow it downward as needed. Center the text in the editor.
  - The editor uses a theme background that contrasts with the containing box or entry. Skip painting the title on the canvas while it is being edited to prevent duplicate text.
  - The editor matches the rendered title's font family, size, and weight. Both use 14 px, bold for headers and regular for entries. The text stays in place when editing begins.
  - Match the rendered title's position and vertical alignment as well. The editor fills the height of an empty box and centers the text. In a box with entries it occupies the top title row. This keeps the text from jumping vertically.
  - Phase one leaves on-disk file names unchanged.
- Task status
  - Both the task box and its entry in the parent box show a status icon in the upper-left corner. A gray dash means Not Started, a yellow exclamation mark means In Progress, a green check means Completed, and a red cross means Failed.
  - Use the `Set Status…` context-menu item to set or clear the status for the task, the task and its direct children, or the entire subtree. Left-click an existing icon to quickly change one task's status.
  - New tasks start with status unset. A hollow circle represents `No Status` in the status dialog, quick picker, and upper-right summary. Task boxes and entries hide this icon. Click the circle in the quick picker to clear a task's status, or click the circle or count in the summary to list tasks without a status. A batch update can be undone or redone in one step.
  - With This Task and All Descendants selected, new descendants inherit the scoped status and count toward the summary. With the direct-subtasks scope, new direct subtasks default to Not Started.
  - With `Follow Task Time` enabled, the status is Not Started before the start, In Progress during the range, and Failed after the end. You can set In Progress early, but the task still shows Failed after the end. Manually set Completed or Failed statuses persist.
- Task time
  - Each Task, including MainTask, can have a **start time** and an **end time**. Either endpoint can have date, hour, or minute precision.
  - Choose `Set Time…` in the context menu to open a dialog with Start and End rows.
    - Choose the date with the calendar (`showDatePicker`). The hour and minute dropdowns may be left empty. Select an hour to enable minutes.
    - The calendar and other built-in controls follow the selected interface language.
    - On first use, both endpoints default to the current system date, hour, and minute. When editing, each endpoint retains its setting. Choosing a date for an unset endpoint fills in the current system hour and minute.
    - The `×` at the right of each endpoint clears it individually. `Clear` clears both endpoints. `Cancel` discards changes.
  - A SubTask's range must fit inside its parent's range. Unset parent bounds inherit the constraints from higher levels. Equal bounds are allowed.
  - If only one endpoint is set, the other inherits any applicable ancestor bound or stays open. If shortening a parent's range would exclude an existing descendant time, the dialog reports the conflict and retains the previous range.
  - The range appears in two places, with left-aligned text.
    - On a line under the task box header, for both MainTask and SubTask.
    - At the right end of the entry's information line in the parent box.
  - Keep the separator visible so users can identify a missing endpoint.
    - Both endpoints: `11/14 22:08 - 11/15 22:08`
    - Date or hour precision: `11/14 - 11/15 22:--`
    - Start only: `11/14 22:08 - --/-- --:--`
    - End only: `--/-- --:-- - 11/15 22:08`
    - Neither endpoint: hide the line and leave the header height unchanged.
  - Setting either endpoint adds a gradient that fades to transparent inward from the box edges. Blue means the start is in the future, green means the current time is within the range, and red means the end has passed. Tasks with `Follow Task Time` enabled display the result through the status icon.
  - Colors change automatically according to local system time. Date precision includes the full day, hour precision includes the full hour, and minute precision includes the end minute itself.
  - If the end precedes the start, the range crosses a year boundary. Between occurrences, use the nearer endpoint to determine whether the task is upcoming or overdue.
  - Save time values to the `start` and `end` fields in the `.tasks` file. Omit unset values to preserve compatibility with older files.
  - Ignore unparseable time fields and continue opening the file.
- Collapse and expand
  - An entry with children **always shows** a collapse control on the right, including when the pointer is elsewhere.
    - A right-pointing `>` indicates collapsed. A downward `v` indicates expanded.
    - Hovering darkens the control to indicate it is clickable.
    - The **hit area is larger than the 24 px icon**. It extends to the row height with 14 px of extra clearance so near misses do not select the title.
  - Collapsing a Task hides its box and whole subtree. Its subtask entry remains in the parent box.
    - The right-pointing control indicates hidden content. Expanding restores the box and subtree together.
    - The same rule applies to leaf Tasks. A new empty Task starts collapsed and appears only as an entry.
  - Clicking the control collapses all descendants of that task immediately on mouse release. Click it again to expand.
  - **New SubTasks start collapsed.** The parent gets one collapsed entry with a right-pointing control. The box appears when adding a child automatically expands it.
  - **Adding a subtask automatically expands its parent** so the new entry is immediately visible.
  - Save the collapsed state in the file.
- Adding and deleting through context menus
  - `Add Child` appends a child to the selected node. The provisional default title is `New Task`. When adding from a subtask entry, the new entry enters title editing immediately if it is in the viewport.
  - `Delete` removes the selected node and its whole subtree without a second confirmation. Undo restores it.
  - Disable the corresponding Add or Insert items at 32 children or 8 levels of depth.
- Copying and pasting tasks
  - Select a task box or entry. Choose `Copy Task Only` or `Copy with Subtasks` from Edit or the context menu. The latter includes every descendant, even inside collapsed branches. RelTasks are separate trees and are excluded.
  - Select a destination task and choose `Paste as Subtask`. The copy appears at the end of its child list. The destination expands and stays selected for repeated pastes. You can also paste into another tab.
  - Each copy keeps the title, status settings, schedule, style, notes, and links as they were when copied. File links still point to the original files or folders. The app clears its task clipboard on exit and leaves the system text clipboard unchanged.
  - If a paste would exceed 32 direct children, 8 subtask levels, or the destination time range, the app explains why and inserts nothing. One undo removes the entire copy.
- Focusing tasks
  - Right-click empty space to open a menu containing only `Focus`. Selecting it resets the active tab to 100% zoom and centers the MainTask box in the content area.
  - Right-click a SubTask entry and choose `Focus` to reset to 100% zoom and center that task's box.
  - Expand a collapsed task before focusing it. This expansion can be undone.
  - Manually focusing a task animates the canvas position and zoom together over about 220 ms. Dragging or scrolling takes over the view. With system reduced motion enabled, focus changes immediately.
- Floating task toolbar
  - The horizontal toolbar appears at the top center of the content area only when a task box or subtask entry is selected. It stays in place as you scroll or zoom. Click empty space, press `Esc` to clear the selection, or start editing the title to hide it.
  - `Websites` manages HTTP/HTTPS URLs. Add, edit, remove, or open links in the default browser.
  - `Note` opens a centered editor that supports bold, italic, underline, bulleted lists, and numbered lists. Select text to toggle formatting. Press Enter in a list to continue with another item.
  - `Style` sets the task box palette from built-in options. Choose `Use Theme` to return to the current theme palette.
  - `File Links` supports selecting local files or using `Add Folder` to choose a directory. Click a file to open it in its default app, or click a folder to open it in File Explorer. Links store paths.
  - Hover over an unselected task box or SubTask entry to see icons for its websites, note, and file links on the left. The icons move to the right if the toolbar would cover them. Click an icon to preview the content, even when the task is collapsed. Selecting a task hides the preview icons on both its box and its entry.
  - Click `Edit` at the top right of the `Note` preview to edit the note. Click `Add` in the `Websites` or `File Links` preview to open the link manager. Click `Save` to apply your changes.
  - Click a link to open the website, file, or folder. To remove a link, click × at the end of its row, check the address or path, and choose `Remove` or `Cancel`. Files and folders stay on disk. Press `Ctrl+Z` on the canvas to undo a removal.
  - Clicking `Save` or `Apply` records an undoable task change that is saved in the `.tasks` file.
- Undo and redo
  - Undo and redo cover adding, deleting, reordering by drag, moving between boxes, renaming, and collapsing or expanding.
  - Each tab keeps its own undo stack with at least 100 steps.
  - The defaults are `Ctrl+Z` for undo and `Ctrl+Y` or `Ctrl+Shift+Z` for redo.
- Drag reordering
  - Press and hold the left mouse button on a subtask entry. The entry lifts and follows the grab cursor, the remaining entries close up, and the source box shrinks. Drag to reorder within a box or move to another task box on the same canvas.
  - Drag over the upper or lower half of an entry to show an insertion placeholder in the corresponding gap. Drag over blank space in a task box to show an append placeholder at the end.
  - Moving a node moves its entire subtree. Reject a drop that would exceed the limits of 32 children or 8 levels.
  - Reject drops into the node's own descendants to prevent cycles. Dragging across files is disabled.
- Keyboard navigation
  - `Up` / `Down` moves the selection through visible nodes in display order.
  - `Right` selects the first child, expanding the branch if needed. `Left` selects the parent and leaves the branch open.
  - `Ctrl+Right` expands the selected subtask. `Ctrl+Left` collapses it. The canvas scrolls to keep the keyboard selection in view.
  - `Enter` edits the selected node's title.
- Tabs
  - Each window holds one file. Tabs show its RootTask and RelTasks.
  - Creating, opening or importing a file replaces all tabs with the new document's RootTask. If the current file has unsaved changes, choose Save, Don't Save or Cancel. Cancellation or a failed save or read leaves the current tabs and their contents in place.
  - To open or switch to a RelTask tab, right-click its diagram and choose `Open RelTask` or Ctrl+left-click the diagram.
  - Saving any of these tabs saves the entire `.tasks` file. When there are unsaved changes, every tab for that file shows a dirty marker (`*`).
  - Each tab has a close button. Closing the last tab for a file with unsaved changes prompts with Save / Don't Save / Cancel.
  - Tabs support drag reordering.
  - When the tab bar overflows, a dropdown on the right lists the hidden tabs, as in common browsers.
- Canvas scrolling
  - Hold the left mouse button on empty canvas space and drag to pan horizontally and vertically. Panning is available even when the entire diagram fits.
  - Panning bounds extend beyond the normal scroll area by 25% of the content width on each side and 25% of the content height at the top and bottom. Dragging stops at the boundary and reversing direction moves back immediately.
  - When content overflows, it can scroll horizontally and vertically.
  - Adding a child from a subtask entry preserves that entry's vertical screen position. If the new entry is outside the viewport, select it first and scroll to it to edit the title. Other layout changes use the MainTask box's upper-left corner as the canvas anchor.
  - Scrollbars float above the content and appear only while scrolling.
  - When everything fits and the canvas is at its initial position, no scrollbars appear. The scroll area is always at least as large as the viewport, keeping scrollbars near the window edges.
- Zoom
  - Ctrl+scroll up zooms in and Ctrl+scroll down zooms out. Each full wheel step multiplies or divides zoom by 1.1. Fractional inputs are converted proportionally and accumulate toward the target zoom.
  - Zoom ranges from 20% to 400% (`DocumentSession.minZoom` / `maxZoom`). Further scrolling at the limits leaves zoom unchanged.
  - Wheel zoom anchors at the **pointer**. Buttons, menus, and keyboard commands anchor at the center of the content area. The anchor stays stable during the transition where the bounds allow it.
  - A short animation connects zoom levels and respects the system's reduced motion setting.
  - `Ctrl+0` resets zoom to 100% by default.
  - Each tab remembers its own zoom level when switching tabs. Zoom is view state and is omitted from the file.
  - Text is redrawn at the new scale (`Transform.scale`) and stays sharp at all zoom levels.
  - Selection, double-click editing, collapse controls, context menus, drag actions, and hit testing all use the zoomed positions.
  - A floating pill-shaped control in the **lower-right corner** looks like `+ | 100% | −`.
    - The left `+` zooms in and the right `−` zooms out by the same step as the wheel (×1.1 / ÷1.1). Disable the appropriate button at 20% or 400%.
    - The center displays the current percentage and can be edited. Click the number, press `Enter` or click elsewhere to submit, or press `Esc` to cancel.
      - Accept digits only and clamp to 20%–400%. Typing 999 yields 400% and typing 1 yields 20%.
    - The control is always visible and ready to use.
    - Draw only the outline and symbols. The canvas shows through the transparent background.
    - The control floats above the canvas and neither scrolls nor scales with it.
    - Screen coordinates are `layoutCoordinate * zoom + padding * zoom - scrollOffset`. Reverse those operations for hit testing. The wrong order shifts all click positions.
- Initial focus on open
  - Automatically focus the MainTask box when a document is first shown.
    - If the box fits, align its geometric center with the viewport center.
    - If the box is too tall or too wide, align its top or left edge with the corresponding viewport edge so the title and earliest entries remain visible. Scroll to see the rest.
  - When all content fits, the viewport has no scroll range. Center by applying a leading offset to the drawing and reverse it during hit testing to keep click positions aligned.
  - Initial focus runs only on the first display, preserving any later scroll position.
  - Each tab runs initial focus once, whether the file is new or opened from disk. Returning to an already focused tab does not refocus it.
- Menu bar
  - `File`
    - `New` creates an Untitled document with an empty main task.
    - `Open…` opens one `.tasks` file. Recent Files, double-clicking a file in Explorer and dropping a file use the same replacement rules.
    - `Save` saves the active tab's file. The first save of an Untitled file opens a Save As dialog.
    - `Close Tab` closes the active tab and prompts to save according to file state.
    - `Exit`, the window close button, and `Alt+F4` share the same exit flow. For each modified file, save, discard changes, or cancel the exit. The window remains open if saving is canceled or fails.
  - `Edit`
    - `Undo` and `Redo` are disabled when no corresponding action is available.
    - `Add Child`, `Add RelTask`, `Rename Task`, `Quick Status…`, and `Delete Task` provide task editing commands.
  - `View`
    - `Zoom In` (Ctrl+scroll up) and `Zoom Out` (Ctrl+scroll down) use the same steps as wheel zoom.
    - `Actual Size` resets to 100% and is disabled if zoom is already 100%.
    - `Focus Task`, `Previous Tab`, and `Next Tab` provide focus and tab switching commands.
    - The current percentage at the bottom updates live while the menu is open.
  - The top-level `Theme` menu opens the built-in themes with color swatches. Choose `Black` for the dark theme, then click `Apply`. The app remembers the selection.
  - Under `Settings` → `Language` (`设置` → `语言`), choose `English` or `简体中文`. English is the default. The change takes effect immediately and persists across restarts. New tasks get default titles in the selected language. Existing titles, notes and Excel template fields stay unchanged.
  - `Settings` → `Preferences…` includes `Keyboard Shortcuts`, `Layout`, and `Auto-save`. Switching pages preserves pending edits. Click `Apply` to save changes.
  - Enable scheduled writes under `Auto-save`. It is off by default and starts at a five-minute interval, adjustable from 1 to 1,440 minutes. It writes changed files that already have a save path. Use Save to choose an initial location. Untitled files retain crash recovery drafts. If auto-save fails, the window displays the error and retries at the next interval.
  - `Layout` configures task box gaps and widths. At 100% zoom, horizontal gaps range from 32 to 192 px and default to 64 px. Vertical gaps range from 12 to 144 px and default to 50 px.
  - The `Default`, `Compact`, and `Spacious` presets use horizontal/vertical gaps of 64/50, 48/24, and 96/80 px, respectively. All use automatic widths. Adjust values after choosing a preset and click `Apply` to activate them.
  - Task box widths range from 180 to 800 px and task entry widths from 150 to 780 px. Leave either blank for automatic width. When both are set, allow at least 20 px of padding between their widths. Titles and times wrap in narrow boxes.
  - `Reset` restores default gaps and automatic widths. Click `Apply` to apply the changes immediately and save them in the current Windows user's configuration directory.
  - `Help` contains a disabled `About Task Schedule` placeholder.
  - State-dependent menu items update live while their menu is open, including undo availability, selection, and zoom.
    - Menus show current shortcuts. The app shell executes the commands.

## Default Shortcuts

`Keyboard Shortcuts` lists actions with default bindings, even after you clear a shortcut. Other actions with custom shortcuts from earlier versions stay visible until you clear their bindings and apply the changes.

| Action | Default shortcut |
| --- | --- |
| New / Open / Save | `Ctrl+N` / `Ctrl+O` / `Ctrl+S` |
| Close current tab | `Ctrl+W` |
| Previous / next tab | `Ctrl+Page Up` / `Ctrl+Page Down`, or `Ctrl+Shift+Tab` / `Ctrl+Tab` |
| Undo / redo | `Ctrl+Z` / `Ctrl+Y` (`Ctrl+Shift+Z` also redoes) |
| Rename / delete selected subtask | `F2` / `Ctrl+Backspace` |
| Copy the selected task only | `Ctrl+C` |
| Copy the selected task with all descendants | `Ctrl+Shift+C` |
| Paste as a subtask of the selected task | `Ctrl+V` |
| Set or clear the selected task's status | `Ctrl+E` opens the picker. Use `↑` / `↓` to choose, `Enter` to confirm, or `Esc` to cancel. |
| Append a subtask entry | `Ctrl+Enter` or Ctrl+left-click adds a child to a task box or a sibling to an entry. |
| Add a child under the selected entry | `Alt+Enter` or Alt+left-click the entry |
| Expand / collapse the selected subtask | `Ctrl+→` / `Ctrl+←` keeps the current task selected. |
| Select the parent / first child | `←` / `→`. Moving to the first child also expands a collapsed branch. |
| Previous / next visible task | `↑` / `↓` skips hidden descendants. |
| Main task / last visible task | `Home` / `End` |
| Enter the floating toolbar | `Alt+←`. Use the arrow keys, `Tab`, or `Shift+Tab` to cycle through tools. Press `Enter` or Space to open one, or `Esc` to return to the task. |
| Open or switch to a RelTask tab | Ctrl+left-click the RelTask preview, using the `Add Child` mouse shortcut |
| Add a RelTask to the current MainTask | Ctrl+right-click the MainTask box itself, outside its subtask entries |
| Focus selected task | `F6`. With no selection, focus the current tab's MainTask. |
| Focus parent task | `Alt+↑` centers the parent box at 100% zoom. |
| Zoom in / out / reset to 100% | `Ctrl+=` or `Ctrl++` / `Ctrl+-` / `Ctrl+0` |
| Open shortcut settings | `Ctrl+,` |

On the `Keyboard Shortcuts` page under `Settings` → `Preferences…`, the table shows `Action`, `Shortcut`, and `Clear` columns. The header stays visible while scrolling. Click a shortcut, then press a new key combination. You can also hold Ctrl or Alt and click the left or right mouse button in the recording area. The new combination replaces the action's previous shortcut, and the UI reports conflicts. Use `Clear` to remove a single shortcut or `Restore Defaults` to restore the entire default set. Click `Apply` to activate the changes and save them in the current Windows user's configuration directory.

Creating a task with the keyboard opens its title editor. Text editors handle keystrokes during text entry. Press `Enter` to commit the title or `Esc` to cancel the edit. Both add-task commands support keyboard and mouse shortcuts together. Replacing one binding keeps the other.


## Search, Recovery, and Export

- Ctrl+F searches task titles in the current file, including collapsed tasks and RelTasks. Select a result to jump to it. Click a status count to list the matching tasks from the active diagram.
- The File menu offers Recent Files, Restore Last Session, and Recover Unsaved Drafts. Session restore reopens the tabs and views of the last active file. Draft recovery opens one unsaved copy at a time and keeps other drafts available for later.
- Under File → Export, choose SVG or Excel. The Project Plan sheet includes work items, owners, priorities, statuses, planned dates, deliverables, and notes. It freezes headers and identifiers and supports filtering. The Guide sheet explains how to assign and import work.
- File → Import → Excel accepts Project Plan and legacy Tasks worksheets. The new format rebuilds the hierarchy from Task ID and Parent ID, so complete rows may be sorted. A Workstream becomes a RelTask.
- Planned dates accept Excel dates or month/day text. Task Schedule retains month, day, and time. Owner, priority, and deliverable are stored in .tasks. Import uses the listed statuses and reads notes as plain text.
- The View menu offers Fit to Canvas and Toggle Empty Subtask Counts. Zero counts are hidden by default. Below 65% zoom, the canvas hides child counts and schedule text.
