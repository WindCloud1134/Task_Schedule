import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../state/shortcut_preferences.dart';
import '../../state/workspace_preferences.dart';
import '../app_palette.dart';
import '../layout_preferences.dart';
import 'layout_settings_panel.dart';
import 'shortcut_settings_panel.dart';

enum PreferencesSection { shortcuts, layout, autoSave }

class PreferencesDialog extends StatefulWidget {
  const PreferencesDialog({
    super.key,
    required this.shortcuts,
    required this.layout,
    required this.initialSection,
    required this.autoSave,
    required this.onAutoSaveChanged,
  });

  final ShortcutPreferences shortcuts;
  final LayoutPreferences layout;
  final PreferencesSection initialSection;
  final AutoSaveSettings autoSave;
  final Future<void> Function(AutoSaveSettings) onAutoSaveChanged;

  @override
  State<PreferencesDialog> createState() => _PreferencesDialogState();
}

class _PreferencesDialogState extends State<PreferencesDialog> {
  final _shortcutsKey = GlobalKey<ShortcutSettingsPanelState>();
  final _layoutKey = GlobalKey<LayoutSettingsPanelState>();
  late var _section = widget.initialSection;
  late bool _autoSaveEnabled = widget.autoSave.enabled;
  late final _interval = TextEditingController(
    text: widget.autoSave.intervalMinutes.toString(),
  );
  String? _intervalError;
  bool _applying = false;

  @override
  void dispose() {
    _interval.dispose();
    super.dispose();
  }

  String? _error;

  void _reset() {
    switch (_section) {
      case PreferencesSection.shortcuts:
        _shortcutsKey.currentState!.reset();
      case PreferencesSection.layout:
        _layoutKey.currentState!.reset();
      case PreferencesSection.autoSave:
        _autoSaveEnabled = WorkspacePreferences.autoSaveDefaults.enabled;
        _interval.text = WorkspacePreferences.autoSaveDefaults.intervalMinutes
            .toString();
        _intervalError = null;
    }
    setState(() => _error = null);
  }

  Future<void> _apply() async {
    if (_applying) {
      return;
    }
    final layout = _layoutKey.currentState!.validatedSettings();
    if (layout == null) {
      setState(() {
        _section = PreferencesSection.layout;
        _error = null;
      });
      return;
    }
    final minutes = int.tryParse(_interval.text);
    final valid =
        minutes != null &&
        minutes >= 1 &&
        minutes <= WorkspacePreferences.maxAutoSaveMinutes;
    if (_autoSaveEnabled && !valid) {
      setState(() {
        _section = PreferencesSection.autoSave;
        _intervalError = context.isChinese
            ? '请输入 1 至 ${WorkspacePreferences.maxAutoSaveMinutes} 分钟。'
            : 'Enter 1 to ${WorkspacePreferences.maxAutoSaveMinutes} minutes.';
        _error = null;
      });
      return;
    }
    final autoSave = (
      enabled: _autoSaveEnabled,
      intervalMinutes: valid ? minutes : widget.autoSave.intervalMinutes,
    );
    final bindings = _shortcutsKey.currentState!.bindings;
    final shortcutsChanged = AppCommand.values.any(
      (command) =>
          !listEquals(bindings[command], widget.shortcuts.bindings[command]),
    );
    final layoutChanged = layout != widget.layout.settings;
    setState(() {
      _applying = true;
      _error = null;
    });
    var savingSection = PreferencesSection.layout;
    try {
      if (layoutChanged) {
        await widget.layout.save(layout);
      }
      savingSection = PreferencesSection.shortcuts;
      if (shortcutsChanged) {
        await widget.shortcuts.save(bindings);
      }
      savingSection = PreferencesSection.autoSave;
      if (autoSave != widget.autoSave) {
        await widget.onAutoSaveChanged(autoSave);
      }
      if (mounted) {
        Navigator.of(context).pop(shortcutsChanged);
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _applying = false;
          _section = savingSection;
          _error = switch (savingSection) {
            PreferencesSection.layout => context.tr(
              'Could not save the layout settings. Try again.',
            ),
            PreferencesSection.shortcuts =>
              layoutChanged
                  ? context.tr(
                      'Layout saved. Could not save keyboard shortcuts. Try again.',
                    )
                  : context.tr('Could not save keyboard shortcuts. Try again.'),
            PreferencesSection.autoSave => context.tr(
              'Could not save the auto-save settings. Try again.',
            ),
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_applying,
    child: AlertDialog(
      backgroundColor: AppColors.of(context).canvas,
      title: Text(context.tr('Preferences')),
      content: SizedBox(
        width: 660,
        height: 450,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<PreferencesSection>(
              segments: [
                ButtonSegment(
                  value: PreferencesSection.shortcuts,
                  label: Text(context.tr('Keyboard Shortcuts')),
                ),
                ButtonSegment(
                  value: PreferencesSection.layout,
                  label: Text(context.tr('Layout')),
                ),
                ButtonSegment(
                  value: PreferencesSection.autoSave,
                  label: Text(context.tr('Auto-save')),
                ),
              ],
              selected: {_section},
              showSelectedIcon: false,
              onSelectionChanged: _applying
                  ? null
                  : (selection) {
                      FocusScope.of(context).unfocus();
                      setState(() => _section = selection.single);
                    },
            ),
            const SizedBox(height: 14),
            Expanded(
              child: IndexedStack(
                index: _section.index,
                sizing: StackFit.expand,
                children: [
                  ExcludeFocus(
                    excluding: _section != PreferencesSection.shortcuts,
                    child: ShortcutSettingsPanel(
                      key: _shortcutsKey,
                      initialBindings: widget.shortcuts.bindings,
                      enabled: !_applying,
                    ),
                  ),
                  ExcludeFocus(
                    excluding: _section != PreferencesSection.layout,
                    child: LayoutSettingsPanel(
                      key: _layoutKey,
                      initialSettings: widget.layout.settings,
                      enabled: !_applying,
                    ),
                  ),
                  ExcludeFocus(
                    excluding: _section != PreferencesSection.autoSave,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.tr('Auto-save changes')),
                          subtitle: Text(
                            context.tr(
                              'Automatically save changes to files you have already saved.',
                            ),
                          ),
                          value: _autoSaveEnabled,
                          onChanged: _applying
                              ? null
                              : (value) {
                                  setState(() {
                                    _autoSaveEnabled = value;
                                    _intervalError = null;
                                  });
                                },
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 230,
                          child: TextField(
                            controller: _interval,
                            enabled: _autoSaveEnabled && !_applying,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: context.tr('Save interval'),
                              suffixText: context.tr('minutes'),
                              errorText: _intervalError,
                            ),
                            onChanged: (_) {
                              if (_intervalError != null) {
                                setState(() => _intervalError = null);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_error case final message?)
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : _reset,
          child: Text(
            _section == PreferencesSection.layout
                ? context.tr('Reset')
                : context.tr('Restore Defaults'),
          ),
        ),
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _applying ? null : _apply,
          child: Text(context.tr('Apply')),
        ),
      ],
    ),
  );
}
