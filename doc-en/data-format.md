# Data Model

- The current writer uses version 1. Files without a version are read as version 1. Unsupported versions and non-integer versions are rejected.
- Task files use the `.tasks` extension and contain UTF-8 JSON. Users choose the location when opening or saving a file.
- Node IDs use UUID v4.
- The order of nodes in their `children` array determines their display order. The file stores no separate sort field.
- The phase-one JSON structure contains one MainTask. `formatVersion` supports future format upgrades.

```json
{
  "formatVersion": 1,
  "id": "3f2b0c1e-...",
  "mainTask": {
    "id": "9a1c7d2f-...",
    "title": "My Main Task",
    "collapsed": false,
    "children": [
      {
        "id": "c4e8a1b3-...",
        "title": "SubTask 1",
        "collapsed": false,
        "children": []
      }
    ]
  }
}
```

- When a MainTask has RelTasks, add a `dependencies` array alongside `mainTask`. Store entries in the same order as the diagrams on the left. Each entry has its own `mainTask` and can have its own `dependencies`. Store `formatVersion` only at the top level and omit `dependencies` when there are no RelTasks.
- Time fields (`start` and `end`)
  - Both are optional ISO 8601 strings representing the task's start and end times.
  - A date is required. The user may omit minutes, or omit both hours and minutes. On write, set the year to 2000 and set seconds and omitted time components to zero.
  - `startPrecision` and `endPrecision` can record `date` (date only) or `hour` (through the hour). Read a missing precision field as minute precision for compatibility with existing files.
  - **Omit both keys when neither endpoint is set.** Files that do not use the time feature keep the same structure as earlier versions.
  - Treat unparseable values as unset and continue opening the file.
- Each task can use `status` to record `notStarted`, `inProgress`, `completed`, or `failed`. Read missing or unknown values as unset and omit the field when unset.
- The optional `statusScope` records which tasks show a status. Its values are `taskOnly`, `directChildren`, and `allDescendants`. For a new subtask, the nearest explicitly configured scope determines whether it displays an initial status.
- `statusFollowsTime: true` derives the displayed status from the task's schedule. Manually saved `completed` and `failed` statuses take precedence.
- Each task can store floating toolbar content in an optional `details` object.
  - `note` is multiline text. List markers such as `• ` or `1. ` are stored in the text.
  - The optional `noteSpans` array stores inline formatting. Each element is an object such as `{ "start": 0, "end": 4, "marks": 1 }`. Ranges use half-open UTF-16 indices `[start, end)`. The bits in `marks` represent bold (1), italic (2), and underline (4).
  - `websites` is an array of website addresses in the order they were added.
  - `fileLinks` is an array of absolute local file paths. The task file stores the paths.
  - Optional planning fields `owner`, `priority`, and `deliverable` store a work owner, priority, and expected output. The priority values are `high`, `medium`, and `low`.
  - `style` is an optional palette name. Supported values are `indigo`, `ocean`, `forest`, `terracotta`, and `orchid`. Omit it to use the current app theme.
  - Omit empty fields. For older files without `details`, use empty lists, an empty note, and the default palette.
- Title (`title`)
  - The maximum length is **64 characters** (`kMaxTitleLength`). The input field enforces the limit, the model's `rename` method truncates longer values, and the loader normalizes overlong titles in manually edited files.
  - The file always stores titles as **single-line text**. On screen, titles wrap every **32 characters** (`kTitleWrapLength`), breaking at spaces when possible and at character boundaries otherwise.
