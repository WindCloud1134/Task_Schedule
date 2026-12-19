import 'dart:io';

import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../app_palette.dart';
import '../theme_preferences.dart';

class ThemeSettingsDialog extends StatefulWidget {
  const ThemeSettingsDialog({super.key, required this.preferences});

  final ThemePreferences preferences;

  @override
  State<ThemeSettingsDialog> createState() => _ThemeSettingsDialogState();
}

class _ThemeSettingsDialogState extends State<ThemeSettingsDialog> {
  late AppThemePreset _selection = widget.preferences.preset;
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _apply() async {
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.preferences.save(_selection);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(context.tr('Theme')),
        scrollable: true,
        content: SizedBox(
          width: 350,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<AppThemePreset>(
                groupValue: _selection,
                onChanged: (preset) {
                  if (preset != null && !_saving) {
                    setState(() => _selection = preset);
                  }
                },
                child: Column(
                  children: [
                    for (final preset in AppThemePreset.values)
                      RadioListTile<AppThemePreset>(
                        value: preset,
                        title: Text(context.tr(preset.label)),
                        enabled: !_saving,
                        contentPadding: EdgeInsets.zero,
                        subtitle: preset == AppThemePreset.indigo
                            ? Text(context.tr('Default'))
                            : null,
                        secondary: _PaletteSwatches(colors: preset.colors),
                      ),
                  ],
                ),
              ),
              if (_saveFailed)
                Text(
                  context.tr('Could not save the theme. Try again.'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: _saving ? null : _apply,
            child: Text(context.tr('Apply')),
          ),
        ],
      ),
    );
  }
}

class _PaletteSwatches extends StatelessWidget {
  const _PaletteSwatches({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        for (final color in [
          colors.mainTaskFill,
          colors.subTaskFill,
          colors.depTaskFill,
          colors.connector,
          colors.selection,
        ])
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: colors.boxBorder),
            ),
          ),
      ],
    );
  }
}
