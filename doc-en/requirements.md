# Functional Requirements

## Page Layout

The current interface uses the default Indigo theme. The menu bar is at the top, document tabs are at the bottom, and zoom controls are in the lower-right corner of the canvas.

![Task Schedule interface showing the menu bar, task canvas, zoom controls, and tabs](../doc-zh/assets/task-schedule-window.png)

- The outermost container is the application window.
  - Phase one uses the native system title bar. It shows the app name and current file name, for example `Task Schedule - my tasks`.
  - The menu bar contains `File`, `Edit`, `View`, `Theme`, `Settings`, and `Help`. See the [Interaction Specification](interaction.md).
  - A thin line separates the menu bar from the content area, which displays the task diagram.
    - The canvas has a light dot-grid background. The main task uses a darker header color. Subtask boxes use a lighter header color. Entries show details on a light background with secondary text.
  - A tab bar below the content area supports multiple tabs.
  - Theme and appearance
    - The built-in themes include five light options (Indigo, Ocean, Forest, Terracotta, and Orchid) and a dark option (Black). Indigo is the default. The UI supports English (default) and Simplified Chinese.
    - The theme supplies colors for the canvas, tasks, connectors, selection states, and window controls.
    - The default font is `Segoe UI`. Body text and node titles use 14 px. Menus and tabs use 13 px.
  - Window behavior
    - The window opens centered at 1280×800 with the native title bar and starts unmaximized.
    - The provisional minimum size is 1024×700.
    - Launching the app again focuses the existing window. The app runs as a single instance.
    - Window size and position are not remembered.

## Features

- The canvas centers the active tab's main task diagram. The main task title sits at the top of its box.
  - A main task or subtask can have up to **32** direct subtasks.
  - Subtasks can nest up to **8** levels below MainTask, which is at level 0.
  - The detail below shows a RelTask preview on the left and expanded subtask boxes arranged by depth on the right.

    ![Task diagram detail with a RelTask on the left and nested subtask boxes on the right](../doc-zh/assets/task-hierarchy.png)
- Relationship between tasks and diagram boxes
  - MainTask and SubTask are both **Tasks**. MainTask is the root of a task tree. A SubTask is a child task in that tree.
  - Each row in a task box is a **subtask entry** that references one Task.
  - An expanded Task renders its own box. Collapsing a Task hides its box and subtree. New Tasks start collapsed.
  - A leaf Task has a box with a title and no entries.
  - Adding a SubTask inserts a collapsed entry in the parent box. The subtask's box stays hidden on the right until the SubTask expands. Adding its first child automatically expands it and displays that child in its box.
- Phase-one diagram layout
  - The main task box lists only its **direct subtasks**, one entry per row. Each subtask needs its own box to support features such as collapse and expansion.
  - The parent box grows downward as entries are added and has no internal scrollbar.
  - **Every** SubTask entry has an information line below its title showing its child count, such as `3 subtasks`.
    - Leaf counts are hidden by default. Use the View menu to show `0 subtasks`.
    - The entry title centers vertically when no information is visible below it.
    - The count is **left-aligned at the edge of the entry**, without the title's horizontal inset.
    - The right end of that line displays the task's time range, if set, in the form `11/14 22:08 - 11/15 22:08`. Automatic width leaves a gap between the fields. When a fixed width is too narrow, the range moves below the count and can wrap.
  - **Each Task has its own box** listing its direct subtasks. A leaf task box displays only the title.
  - Child boxes occupy successive columns to the right by depth. Sibling boxes are stacked vertically without overlap.
  - **Boxes at the same depth share a left edge**. Each column starts one gap past the right edge of the widest box in the preceding column. Using each parent's right edge would misalign boxes when parent widths differ.
  - Adjacent columns default to a 64 px horizontal gap at 100% zoom. This gap is configurable.
  - **The child boxes as a group are vertically centered on their parent box.** The midpoint of the group's vertical extent aligns with the parent's midpoint. A deep subtree can therefore extend above and below a parent with only a few entries.
  - A horizontal line leaves the midpoint of the parent's right edge and meets a shared vertical line between columns. Branches then reach the midpoints of the visible child boxes' left edges.
  - Subtask boxes follow the same pattern as the main task box, with the SubTask title above its entries.
- Wrapping and sizing
  - Horizontally center each title line in both headers and entries.
  - Titles longer than 32 characters wrap according to the [Data Model](data-format.md#data-model). Wrapping increases the box height while retaining its width.
  - Display every wrapped line in full without ellipsis truncation.
  - Place sibling boxes close to their entries while maintaining clearance even when the boxes are tall. If both constraints cannot be met, prioritize avoiding overlap. See the layout algorithm below.
- RelTask (phase two)
  - Each window holds one file. Opening or importing a document replaces all tabs with its RootTask. Cancellation or failure preserves the previous content.
  - One `.tasks` file can contain multiple MainTasks. The first Task created in the file is the RootTask. A RelTask is another MainTask in the same file.
  - RelTask previews appear to the left of the main task box, as shown in [Page Layout](#page-layout).
  - The RelTask preview uses a contrasting theme color, a dashed border, and matching connectors.
  - RelTask previews use the same sizing rules as ordinary task headers. The default size is 200 × 60 px, and long titles increase the height as they wrap.
  - The lower-left corner shows the direct subtask count. Deeper descendants do not contribute to this count.
  - RelTask previews use the configured gaps. At 100% zoom the defaults are 50 px vertically and 64 px horizontally between the preview column and the MainTask.
  - Right-click the current main task box and choose `Add RelTask` to add a RelTask diagram to its left.
  - Right-click a RelTask diagram and choose `Open RelTask` to open it in a new tab. The tab uses the RelTask's MainTask title. If already open, activate its tab.
  - Double-click a RelTask preview to open or activate its tab. Editing the title in that tab also updates the preview.
  - The new tab displays the RelTask's main task diagram and subtree in the same way as the RootTask.
- Diagram layout algorithm (`outline_layout.dart`, pure functions suitable for unit testing)
  - Each node with children generates a box to its right that lists only its direct children.
  - **Rows stay compact** as subtrees grow, so the layout remains compact even when zoomed out.
  - Reserve an information line per entry for the child count. Wrapped titles increase the row height by the number of additional lines.
  - Space sibling subtrees with **two passes**.
    1. In the forward pass, place each child box as close as possible to its ideal position aligned with its entry. When clearance is insufficient, push the box down to preserve the configured minimum vertical gap between sibling subtrees. The default is 50 px at 100% zoom.
    2. In the reverse pass, work upward and pull each box back toward its ideal position as far as the next sibling allows.
    - When there is room, the boxes align with their entries. With less room, the passes prevent overlap.
  - Automatic box width is based on text and padding and is capped at 360 px at 100% zoom. The `Layout` page under `Settings` → `Preferences…` accepts a fixed box or entry width. Text wraps to the available width.
  - **Center the child group vertically.** Compute its vertical extent after the two passes, then translate the group until its midpoint aligns with its parent's. This prevents deeper levels from drifting downward as each parent stays near the top of its child group.
  - **Use one column per depth.** Start each column `columnGap` past the right edge of the widest box in the preceding column. Align all boxes in a column at their left edges.
    - The shared connector starts at the midpoint of the parent's right edge. Its vertical segment sits halfway between the parent and the child column. Rounded branches turn toward each visible child and end in an arrow at the midpoint of its left edge.
    - If one visible child is vertically aligned with the parent, use a straight horizontal line. Collapsed subtask entries have no branch.
  - When measuring a box, derive the available text width from the actual drawing rectangle. See the measurement details below.
- Text measurement and rendering
  - Layout measures width with `measureWithCanvas`. Rendering uses `TextPainter`. The `fontFamily` and `fontWeight` must match exactly to prevent wrapped lines from being truncated with `…`.
  - Give `TextPainter` a fixed width using `layout(minWidth: width, maxWidth: width)`. Setting only `maxWidth` lets the line box shrink to the text width, leaving `TextAlign` no extra space for centering.
  - Include drawing padding in the box width. The header's text width is `boxWidth - 2 * boxPadding`. The entry title area also excludes the space reserved for the collapse control. Leave a small amount of slack for subpixel rounding.
