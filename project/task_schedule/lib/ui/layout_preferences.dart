import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/user_preferences.dart';
import 'app_theme.dart';

typedef TaskLayoutSettings = ({
  double horizontal,
  double vertical,
  double? boxWidth,
  double? entryWidth,
});

enum TaskLayoutPreset {
  standard('Default', LayoutPreferences.defaults),
  compact('Compact', (
    horizontal: 48,
    vertical: 24,
    boxWidth: null,
    entryWidth: null,
  )),
  spacious('Spacious', (
    horizontal: 96,
    vertical: 80,
    boxWidth: null,
    entryWidth: null,
  ));

  const TaskLayoutPreset(this.label, this.settings);

  final String label;
  final TaskLayoutSettings settings;
}

class LayoutPreferences extends ChangeNotifier {
  LayoutPreferences() : this._(null, defaults);

  LayoutPreferences._(this._file, this._settings);

  static const TaskLayoutSettings defaults = (
    horizontal: AppMetrics.columnGap,
    vertical: AppMetrics.subtreeGap,
    boxWidth: null,
    entryWidth: null,
  );
  static const horizontalMin = 32;
  static const horizontalMax = 192;
  static const verticalMin = 12;
  static const verticalMax = 144;
  static const boxWidthMin = 180;
  static const boxWidthMax = 800;
  static const entryWidthMin = 150;
  static const entryWidthMax = 780;

  final File? _file;
  TaskLayoutSettings _settings;

  TaskLayoutSettings get settings => _settings;

  static Future<LayoutPreferences> openForCurrentUser() async {
    final file = preferenceFileForCurrentUser('layout.json');
    return file == null ? LayoutPreferences() : load(file);
  }

  static Future<LayoutPreferences> load(File file) async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        return LayoutPreferences._(
          file,
          _boundedSettings(
            data['horizontal'],
            data['vertical'],
            data['boxWidth'],
            data['entryWidth'],
          ),
        );
      }
    } on FileSystemException {
      // First launch can have no preferences file.
    } on FormatException {
      // Recover from an unreadable preferences file using the defaults.
    }
    return LayoutPreferences._(file, defaults);
  }

  Future<void> save(TaskLayoutSettings settings) async {
    final bounded = _boundedSettings(
      settings.horizontal,
      settings.vertical,
      settings.boxWidth,
      settings.entryWidth,
    );
    if (bounded == _settings) {
      return;
    }
    if (_file case final file?) {
      final json = const JsonEncoder.withIndent('  ').convert({
        'horizontal': bounded.horizontal.toInt(),
        'vertical': bounded.vertical.toInt(),
        if (bounded.boxWidth != null) 'boxWidth': bounded.boxWidth!.toInt(),
        if (bounded.entryWidth != null)
          'entryWidth': bounded.entryWidth!.toInt(),
      });
      await writePreferenceFile(file, '$json\n');
    }
    _settings = bounded;
    notifyListeners();
  }

  static TaskLayoutSettings _boundedSettings(
    Object? horizontal,
    Object? vertical,
    Object? box,
    Object? entry,
  ) {
    double? read(Object? value, int min, int max) =>
        value is num && value.isFinite
        ? value.clamp(min, max).roundToDouble()
        : null;
    final boxWidth = read(box, boxWidthMin, boxWidthMax);
    final entryLimit = boxWidth == null
        ? entryWidthMax
        : (boxWidth - AppMetrics.boxPadding * 2).toInt();

    return (
      horizontal:
          read(horizontal, horizontalMin, horizontalMax) ?? defaults.horizontal,
      vertical: read(vertical, verticalMin, verticalMax) ?? defaults.vertical,
      boxWidth: boxWidth,
      entryWidth: read(entry, entryWidthMin, entryLimit),
    );
  }
}
