import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../state/shortcut_preferences.dart';
import '../app_palette.dart';
import '../layout_preferences.dart';
import 'layout_settings_panel.dart';
import 'shortcut_settings_panel.dart';

enum PreferencesSection { shortcuts, layout }

class PreferencesDialog extends StatefulWidget {
  const PreferencesDialog({
    super.key,
    required this.shortcuts,
    required this.layout,
    required this.initialSection,
  });

  final ShortcutPreferences shortcuts;
  final LayoutPreferences layout;
  final PreferencesSection initialSection;

  @override
  State<PreferencesDialog> createState() => _PreferencesDialogState();
}

class _PreferencesDialogState extends State<PreferencesDialog> {
  final _shortcutsKey = GlobalKey<ShortcutSettingsPanelState>();
  final _layoutKey = GlobalKey<LayoutSettingsPanelState>();
  late var _section = widget.initialSection;
  bool _applying = false;
  String? _error;

  void _reset() {
    switch (_section) {
      case PreferencesSection.shortcuts:
        _shortcutsKey.currentState!.reset();
      case PreferencesSection.layout:
        _layoutKey.currentState!.reset();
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
      if (mounted) {
        Navigator.of(context).pop(shortcutsChanged);
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _applying = false;
          _section = savingSection;
          _error = switch (savingSection) {
            PreferencesSection.layout =>
              'Could not save the layout settings. Try again.',
            PreferencesSection.shortcuts =>
              layoutChanged
                  ? 'Layout saved. Could not save keyboard shortcuts. Try again.'
                  : 'Could not save keyboard shortcuts. Try again.',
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
      title: const Text('Preferences'),
      content: SizedBox(
        width: 660,
        height: 450,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<PreferencesSection>(
              segments: const [
                ButtonSegment(
                  value: PreferencesSection.shortcuts,
                  label: Text('Keyboard Shortcuts'),
                ),
                ButtonSegment(
                  value: PreferencesSection.layout,
                  label: Text('Layout'),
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
                ? 'Reset'
                : 'Restore Defaults',
          ),
        ),
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _applying ? null : _apply,
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}
