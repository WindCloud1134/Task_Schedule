/// Application commands, default shortcuts, and their per-user preferences.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../app_language.dart';
import '../services/user_preferences.dart';

enum ShortcutMouseButton {
  left(kPrimaryButton, 'Left Click'),
  right(kSecondaryButton, 'Right Click');

  const ShortcutMouseButton(this.buttons, this.label);

  final int buttons;
  final String label;

  static ShortcutMouseButton? fromButtons(int buttons) =>
      values.where((button) => button.buttons == buttons).firstOrNull;
}

/// One key or mouse button, with an exact set of modifiers.
class ShortcutBinding {
  const ShortcutBinding.key(
    LogicalKeyboardKey this.key, {
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  }) : button = null;

  const ShortcutBinding.mouse(
    ShortcutMouseButton this.button, {
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  }) : key = null;

  final LogicalKeyboardKey? key;
  final ShortcutMouseButton? button;
  final bool control;
  final bool alt;
  final bool shift;
  final bool meta;

  bool matchesModifiers(HardwareKeyboard keyboard) =>
      control == keyboard.isControlPressed &&
      alt == keyboard.isAltPressed &&
      shift == keyboard.isShiftPressed &&
      meta == keyboard.isMetaPressed;

  @override
  bool operator ==(Object other) =>
      other is ShortcutBinding &&
      key == other.key &&
      button == other.button &&
      control == other.control &&
      alt == other.alt &&
      shift == other.shift &&
      meta == other.meta;

  @override
  int get hashCode => Object.hash(key, button, control, alt, shift, meta);
}

enum AppCommand {
  newFile('New', [ShortcutBinding.key(LogicalKeyboardKey.keyN, control: true)]),
  open('Open…', [ShortcutBinding.key(LogicalKeyboardKey.keyO, control: true)]),
  save('Save', [ShortcutBinding.key(LogicalKeyboardKey.keyS, control: true)]),
  closeTab('Close Tab', [
    ShortcutBinding.key(LogicalKeyboardKey.keyW, control: true),
  ]),
  previousTab('Previous Tab', [
    ShortcutBinding.key(LogicalKeyboardKey.pageUp, control: true),
    ShortcutBinding.key(LogicalKeyboardKey.tab, control: true, shift: true),
  ]),
  nextTab('Next Tab', [
    ShortcutBinding.key(LogicalKeyboardKey.pageDown, control: true),
    ShortcutBinding.key(LogicalKeyboardKey.tab, control: true),
  ]),
  exit('Exit', []),
  findTask('Find Task…', [
    ShortcutBinding.key(LogicalKeyboardKey.keyF, control: true),
  ]),
  fitCanvas('Fit to Canvas', []),
  hideEmptyCounts('Toggle Empty Subtask Counts', []),
  importExcel('Import Excel…', []),
  importLegacyTask('Import Legacy Task File…', []),
  exportSvg('Export SVG…', []),
  exportExcel('Export Excel…', []),
  recentFiles('Recent Files…', []),
  restoreWorkspace('Restore Last Session', []),
  recoverDrafts('Recover Unsaved Drafts', []),
  undo('Undo', [ShortcutBinding.key(LogicalKeyboardKey.keyZ, control: true)]),
  redo('Redo', [
    ShortcutBinding.key(LogicalKeyboardKey.keyY, control: true),
    ShortcutBinding.key(LogicalKeyboardKey.keyZ, control: true, shift: true),
  ]),
  rename('Rename Task', [ShortcutBinding.key(LogicalKeyboardKey.f2)]),
  copyTask('Copy Task Only', [
    ShortcutBinding.key(LogicalKeyboardKey.keyC, control: true),
  ]),
  copySubtree('Copy with Subtasks', [
    ShortcutBinding.key(LogicalKeyboardKey.keyC, control: true, shift: true),
  ]),
  pasteTask('Paste as Subtask', [
    ShortcutBinding.key(LogicalKeyboardKey.keyV, control: true),
  ]),
  quickStatus('Quick Status…', [
    ShortcutBinding.key(LogicalKeyboardKey.keyE, control: true),
  ]),
  addChild('Add Child', [
    ShortcutBinding.key(LogicalKeyboardKey.enter, control: true),
    ShortcutBinding.mouse(ShortcutMouseButton.left, control: true),
  ]),
  addEntryChild('Add Child to Subtask Entry', [
    ShortcutBinding.key(LogicalKeyboardKey.enter, alt: true),
    ShortcutBinding.mouse(ShortcutMouseButton.left, alt: true),
  ]),
  addDependency('Add RelTask', [
    ShortcutBinding.mouse(ShortcutMouseButton.right, control: true),
  ]),
  deleteSelected('Delete Task', [
    ShortcutBinding.key(LogicalKeyboardKey.backspace, control: true),
  ]),
  focusTask('Focus Task', [ShortcutBinding.key(LogicalKeyboardKey.f6)]),
  focusParentTask('Focus Parent Task', [
    ShortcutBinding.key(LogicalKeyboardKey.arrowUp, alt: true),
  ]),
  expandTask('Expand Task', [
    ShortcutBinding.key(LogicalKeyboardKey.arrowRight, control: true),
  ]),
  collapseTask('Collapse Task', [
    ShortcutBinding.key(LogicalKeyboardKey.arrowLeft, control: true),
  ]),
  focusToolbar('Focus Task Toolbar', [
    ShortcutBinding.key(LogicalKeyboardKey.arrowLeft, alt: true),
  ]),
  zoomIn('Zoom In', [
    ShortcutBinding.key(LogicalKeyboardKey.equal, control: true),
    ShortcutBinding.key(LogicalKeyboardKey.equal, control: true, shift: true),
    ShortcutBinding.key(LogicalKeyboardKey.numpadAdd, control: true),
  ]),
  zoomOut('Zoom Out', [
    ShortcutBinding.key(LogicalKeyboardKey.minus, control: true),
    ShortcutBinding.key(LogicalKeyboardKey.numpadSubtract, control: true),
  ]),
  zoomReset('Actual Size', [
    ShortcutBinding.key(LogicalKeyboardKey.digit0, control: true),
  ]),
  shortcuts('Preferences…', [
    ShortcutBinding.key(LogicalKeyboardKey.comma, control: true),
  ]),
  theme('Theme…', []),
  taskBoxSpacing('Layout Preferences', []);

  const AppCommand(this.label, this.defaults);

  final String label;
  final List<ShortcutBinding> defaults;

  bool get pairsKeyboardAndMouse =>
      this == AppCommand.addChild || this == AppCommand.addEntryChild;
}

typedef ShortcutBindings = Map<AppCommand, List<ShortcutBinding>>;

ShortcutBindings defaultShortcuts() => <AppCommand, List<ShortcutBinding>>{
  for (final command in AppCommand.values) command: command.defaults,
};

String shortcutLabel(
  ShortcutBinding shortcut, {
  AppLanguage language = AppLanguage.english,
}) => <String>[
  if (shortcut.control) 'Ctrl',
  if (shortcut.alt) 'Alt',
  if (shortcut.shift) 'Shift',
  switch (shortcut.key) {
    LogicalKeyboardKey.arrowUp => '↑',
    LogicalKeyboardKey.arrowDown => '↓',
    LogicalKeyboardKey.arrowLeft => '←',
    LogicalKeyboardKey.arrowRight => '→',
    final key => key?.keyLabel ?? language.translate(shortcut.button!.label),
  },
].join('+');

bool isShortcutModifier(LogicalKeyboardKey key) {
  const modifiers = <LogicalKeyboardKey>[
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altGraph,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.meta,
  ];
  return modifiers.contains(key) || key.synonyms.any(modifiers.contains);
}

bool isAssignableShortcut(ShortcutBinding shortcut) {
  final key = shortcut.key;
  if (key == LogicalKeyboardKey.escape ||
      shortcut.meta ||
      (shortcut.alt && key == LogicalKeyboardKey.f4)) {
    return false;
  }
  return shortcut.control ||
      shortcut.alt ||
      (key != null &&
          (!shortcut.shift &&
              (key == LogicalKeyboardKey.delete ||
                  (key.keyId >= LogicalKeyboardKey.f1.keyId &&
                      key.keyId <= LogicalKeyboardKey.f12.keyId))));
}

/// Uses in-memory defaults when there is no backing file, such as in tests.
class ShortcutPreferences {
  ShortcutPreferences({this.file, ShortcutBindings? bindings})
    : _bindings = bindings ?? defaultShortcuts();

  final File? file;
  ShortcutBindings _bindings;

  ShortcutBindings get bindings => _bindings;

  // The first release wrote every command, including unchanged defaults.
  static const _previousDefaults = <AppCommand, List<ShortcutBinding>>{
    AppCommand.addChild: [
      ShortcutBinding.key(LogicalKeyboardKey.enter, control: true),
    ],
    AppCommand.addDependency: [
      ShortcutBinding.key(LogicalKeyboardKey.enter, control: true, shift: true),
    ],
    AppCommand.deleteSelected: [ShortcutBinding.key(LogicalKeyboardKey.delete)],
    AppCommand.focusParentTask: [
      ShortcutBinding.key(LogicalKeyboardKey.arrowLeft, alt: true),
    ],
  };

  static Future<ShortcutPreferences> openForCurrentUser() async {
    final file = preferenceFileForCurrentUser('shortcuts.json');
    return file == null ? ShortcutPreferences() : load(file);
  }

  static Future<ShortcutPreferences> load(File file) async {
    final bindings = <AppCommand, List<ShortcutBinding>>{};
    final assigned = <ShortcutBinding>{};
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is Map<String, dynamic>) {
        for (final command in AppCommand.values) {
          final stored = json[command.name];
          if (stored is! List) {
            continue;
          }
          final parsed = stored
              .map(_parse)
              .whereType<ShortcutBinding>()
              .toList();
          if (json['version'] == null &&
              listEquals(parsed, _previousDefaults[command])) {
            continue;
          }
          if (stored.isEmpty || parsed.isNotEmpty) {
            bindings[command] = parsed.where(assigned.add).toList();
          }
        }
        // Older mouse customizations predate the two Enter shortcuts. Give
        // explicit bindings priority and leave deliberately cleared rows empty.
        if (json['version'] == null || json['version'] == 2) {
          for (final entry in bindings.entries) {
            if (entry.key.pairsKeyboardAndMouse &&
                entry.value.isNotEmpty &&
                entry.value.every((binding) => binding.button != null)) {
              entry.value.addAll(
                entry.key.defaults.where(
                  (binding) => binding.key != null && assigned.add(binding),
                ),
              );
            }
          }
        }
      }
    } on FileSystemException {
      // A first launch or an inaccessible preferences file uses the defaults.
    } on FormatException {
      // Invalid JSON should never prevent the application opening.
    }
    return ShortcutPreferences(
      file: file,
      bindings: {
        for (final command in AppCommand.values)
          command:
              bindings[command] ??
              command.defaults.where(assigned.add).toList(),
      },
    );
  }

  Future<void> save(ShortcutBindings bindings) async {
    final file = this.file;
    if (file != null) {
      final json = <String, Object>{
        'version': 3,
        for (final entry in bindings.entries)
          if (!listEquals(entry.value, entry.key.defaults))
            entry.key.name: [
              for (final shortcut in entry.value)
                <String, Object>{
                  if (shortcut.key case final key?) 'key': key.keyId,
                  if (shortcut.button case final button?) 'mouse': button.name,
                  if (shortcut.control) 'ctrl': true,
                  if (shortcut.alt) 'alt': true,
                  if (shortcut.shift) 'shift': true,
                },
            ],
      };
      await writePreferenceFile(
        file,
        '${const JsonEncoder.withIndent('  ').convert(json)}\n',
      );
    }
    _bindings = bindings;
  }

  static ShortcutBinding? _parse(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      return null;
    }
    final control = raw['ctrl'] == true;
    final alt = raw['alt'] == true;
    final shift = raw['shift'] == true;
    ShortcutBinding? shortcut;
    if (raw['key'] case final int id) {
      final key = LogicalKeyboardKey.findKeyByKeyId(id);
      if (key != null && !isShortcutModifier(key)) {
        shortcut = ShortcutBinding.key(
          key,
          control: control,
          alt: alt,
          shift: shift,
        );
      }
    } else if (raw['mouse'] case final String name) {
      final button = ShortcutMouseButton.values
          .where((button) => button.name == name)
          .firstOrNull;
      if (button != null) {
        shortcut = ShortcutBinding.mouse(
          button,
          control: control,
          alt: alt,
          shift: shift,
        );
      }
    }
    return shortcut != null && isAssignableShortcut(shortcut) ? shortcut : null;
  }
}
