import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/user_preferences.dart';
import 'app_palette.dart';

class ThemePreferences extends ChangeNotifier {
  ThemePreferences() : this._(null, AppThemePreset.indigo);

  ThemePreferences._(this._file, this._preset);

  final File? _file;
  AppThemePreset _preset;

  AppThemePreset get preset => _preset;

  static Future<ThemePreferences> openForCurrentUser() async {
    final file = preferenceFileForCurrentUser('appearance.json');
    return file == null ? ThemePreferences() : load(file);
  }

  static Future<ThemePreferences> load(File file) async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        for (final preset in AppThemePreset.values) {
          if (data['theme'] == preset.name) {
            return ThemePreferences._(file, preset);
          }
        }
      }
    } on FileSystemException {
      // The preferences file may not exist on first launch.
    } on FormatException {
      // An invalid preferences file falls back to the default theme.
    }
    return ThemePreferences._(file, AppThemePreset.indigo);
  }

  Future<void> save(AppThemePreset preset) async {
    if (preset == _preset) {
      return;
    }
    if (_file case final file?) {
      final json = const JsonEncoder.withIndent('  ')
          .convert({'theme': preset.name});
      await writePreferenceFile(file, '$json\n');
    }
    _preset = preset;
    notifyListeners();
  }
}
