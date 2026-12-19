import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app_language.dart';
import '../services/user_preferences.dart';
import 'app_palette.dart';

class ThemePreferences extends ChangeNotifier {
  ThemePreferences() : this._(null, AppThemePreset.indigo);

  ThemePreferences._(
    this._file,
    this._preset, [
    this._language = AppLanguage.english,
  ]);

  final File? _file;
  AppThemePreset _preset;
  AppLanguage _language;

  AppThemePreset get preset => _preset;
  AppLanguage get language => _language;

  static Future<ThemePreferences> openForCurrentUser() async {
    final file = preferenceFileForCurrentUser('appearance.json');
    return file == null ? ThemePreferences() : load(file);
  }

  static Future<ThemePreferences> load(File file) async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        final preset = AppThemePreset.values.firstWhere(
          (value) => value.name == data['theme'],
          orElse: () => AppThemePreset.indigo,
        );
        final language = AppLanguage.values.firstWhere(
          (value) => value.locale.toLanguageTag() == data['language'],
          orElse: () => AppLanguage.english,
        );
        return ThemePreferences._(file, preset, language);
      }
    } on FileSystemException {
      // The preferences file may not exist on first launch.
    } on FormatException {
      // An invalid preferences file falls back to the default theme.
    }
    return ThemePreferences._(file, AppThemePreset.indigo);
  }

  Future<void> save(AppThemePreset preset) => _save(preset, _language);

  Future<void> saveLanguage(AppLanguage language) => _save(_preset, language);

  Future<void> _save(AppThemePreset preset, AppLanguage language) async {
    if (preset == _preset && language == _language) {
      return;
    }
    if (_file case final file?) {
      final json = const JsonEncoder.withIndent('  ').convert({
        'theme': preset.name,
        'language': language.locale.toLanguageTag(),
      });
      await writePreferenceFile(file, '$json\n');
    }
    _preset = preset;
    _language = language;
    notifyListeners();
  }
}
