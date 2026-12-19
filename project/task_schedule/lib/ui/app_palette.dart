import 'package:flutter/material.dart';

import '../model/task_details.dart';

AppThemePreset? taskStylePreset(TaskStyle style) => switch (style) {
  TaskStyle.theme => null,
  TaskStyle.indigo => AppThemePreset.indigo,
  TaskStyle.ocean => AppThemePreset.ocean,
  TaskStyle.forest => AppThemePreset.forest,
  TaskStyle.terracotta => AppThemePreset.terracotta,
  TaskStyle.orchid => AppThemePreset.orchid,
};

/// A coordinated palette for the task map and window controls.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    this.surface = Colors.white,
    required this.canvas,
    required this.gridDot,
    required this.chrome,
    required this.mainTaskFill,
    required this.mainTaskSubText,
    required this.subTaskFill,
    required this.depTaskFill,
    required this.depTaskText,
    required this.depConnector,
    required this.connector,
    required this.entryFill,
    required this.selectedFill,
    required this.boxBorder,
    required this.toolbarBorder,
    required this.selection,
    required this.entryText,
    required this.entrySubText,
    required this.icon,
    required this.shadow,
  });

  final Color surface;
  final Color mainTaskText = Colors.white;
  final Color taskUpcoming = const Color(0xFF417FE9);
  final Color taskInWindow = const Color(0xFF24B780);
  final Color taskOverdue = const Color(0xFFE85753);
  final Color canvas;
  final Color gridDot;
  final Color chrome;
  final Color mainTaskFill;
  final Color mainTaskSubText;
  final Color subTaskFill;
  final Color depTaskFill;
  final Color depTaskText;
  final Color depConnector;
  final Color connector;
  final Color entryFill;
  final Color selectedFill;
  final Color boxBorder;
  final Color toolbarBorder;
  final Color selection;
  final Color entryText;
  final Color entrySubText;
  final Color icon;
  final Color shadow;

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? AppThemePreset.indigo.colors;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(covariant AppColors? other, double t) =>
      t < 0.5 ? this : other ?? this;
}

/// Built-in palettes. The enum names are stored in the user's settings.
enum AppThemePreset {
  indigo(
    'Indigo',
    AppColors(
      canvas: Color(0xFFF7F8FC),
      gridDot: Color(0xFFDCE0ED),
      chrome: Color(0xFFFDFDFF),
      mainTaskFill: Color(0xFF35356A),
      mainTaskSubText: Color(0xFFD7DBF3),
      subTaskFill: Color(0xFFE8ECF9),
      depTaskFill: Color(0xFFE5F4F0),
      depTaskText: Color(0xFF20554F),
      depConnector: Color(0xFF588980),
      connector: Color(0xFF777FB0),
      entryFill: Color(0xFFF3F5FB),
      selectedFill: Color(0xFFE9EBFF),
      boxBorder: Color(0xFFD6DBEB),
      toolbarBorder: Color(0xFFE1E5EF),
      selection: Color(0xFF5254C7),
      entryText: Color(0xFF272B45),
      entrySubText: Color(0xFF5D647D),
      icon: Color(0xFF535B76),
      shadow: Color(0x3028315A),
    ),
  ),
  ocean(
    'Ocean',
    AppColors(
      canvas: Color(0xFFF3F9FC),
      gridDot: Color(0xFFD3E4ED),
      chrome: Color(0xFFFBFDFF),
      mainTaskFill: Color(0xFF164B75),
      mainTaskSubText: Color(0xFFD4ECFC),
      subTaskFill: Color(0xFFD9EEF8),
      depTaskFill: Color(0xFFFFF0CD),
      depTaskText: Color(0xFF624714),
      depConnector: Color(0xFF9C783E),
      connector: Color(0xFF4F89AB),
      entryFill: Color(0xFFEFF7FC),
      selectedFill: Color(0xFFDDF2FA),
      boxBorder: Color(0xFFCADFEB),
      toolbarBorder: Color(0xFFDCEAF0),
      selection: Color(0xFF176A93),
      entryText: Color(0xFF1F3A4C),
      entrySubText: Color(0xFF4C6574),
      icon: Color(0xFF436679),
      shadow: Color(0x301B4562),
    ),
  ),
  forest(
    'Forest',
    AppColors(
      canvas: Color(0xFFF6F9F4),
      gridDot: Color(0xFFD9E4D4),
      chrome: Color(0xFFFCFEFA),
      mainTaskFill: Color(0xFF2B503B),
      mainTaskSubText: Color(0xFFD9EAD8),
      subTaskFill: Color(0xFFDFEEDF),
      depTaskFill: Color(0xFFFAE9D6),
      depTaskText: Color(0xFF644325),
      depConnector: Color(0xFFA5754C),
      connector: Color(0xFF658565),
      entryFill: Color(0xFFF1F6EF),
      selectedFill: Color(0xFFDCEEDB),
      boxBorder: Color(0xFFD1DECF),
      toolbarBorder: Color(0xFFDCE6D8),
      selection: Color(0xFF326A45),
      entryText: Color(0xFF273A2E),
      entrySubText: Color(0xFF526658),
      icon: Color(0xFF486252),
      shadow: Color(0x302A4B34),
    ),
  ),
  terracotta(
    'Terracotta',
    AppColors(
      canvas: Color(0xFFFDF7F2),
      gridDot: Color(0xFFEBDACF),
      chrome: Color(0xFFFFFCF8),
      mainTaskFill: Color(0xFF873F32),
      mainTaskSubText: Color(0xFFFFE1D4),
      subTaskFill: Color(0xFFF8DFD2),
      depTaskFill: Color(0xFFE7EEE0),
      depTaskText: Color(0xFF425840),
      depConnector: Color(0xFF73856D),
      connector: Color(0xFFAE796A),
      entryFill: Color(0xFFFCF2EB),
      selectedFill: Color(0xFFFBE6DA),
      boxBorder: Color(0xFFE9D6CA),
      toolbarBorder: Color(0xFFF0E2D8),
      selection: Color(0xFF9F4B38),
      entryText: Color(0xFF452F2B),
      entrySubText: Color(0xFF705951),
      icon: Color(0xFF75584D),
      shadow: Color(0x305D342C),
    ),
  ),
  orchid(
    'Orchid',
    AppColors(
      canvas: Color(0xFFFAF6FC),
      gridDot: Color(0xFFE8DCEC),
      chrome: Color(0xFFFFFBFF),
      mainTaskFill: Color(0xFF5F3D72),
      mainTaskSubText: Color(0xFFF0DDF7),
      subTaskFill: Color(0xFFEEE2F7),
      depTaskFill: Color(0xFFFBE7ED),
      depTaskText: Color(0xFF743C55),
      depConnector: Color(0xFFAB6D87),
      connector: Color(0xFF956EAC),
      entryFill: Color(0xFFF7F0FA),
      selectedFill: Color(0xFFF1E2FA),
      boxBorder: Color(0xFFE4D5EB),
      toolbarBorder: Color(0xFFEDE2F1),
      selection: Color(0xFF794A95),
      entryText: Color(0xFF402E4A),
      entrySubText: Color(0xFF695573),
      icon: Color(0xFF685475),
      shadow: Color(0x304E345F),
    ),
  ),
  black(
    'Black',
    AppColors(
      surface: Color(0xFF191C21),
      canvas: Color(0xFF0E1013),
      gridDot: Color(0xFF292F38),
      chrome: Color(0xFF15181C),
      mainTaskFill: Color(0xFF26354B),
      mainTaskSubText: Color(0xFFC6D7EF),
      subTaskFill: Color(0xFF242B35),
      depTaskFill: Color(0xFF243131),
      depTaskText: Color(0xFFCBE5DD),
      depConnector: Color(0xFF81ADA0),
      connector: Color(0xFF778AA5),
      entryFill: Color(0xFF1F252E),
      selectedFill: Color(0xFF2C3D56),
      boxBorder: Color(0xFF3C4756),
      toolbarBorder: Color(0xFF303844),
      selection: Color(0xFFA0BCF1),
      entryText: Color(0xFFF4F6FA),
      entrySubText: Color(0xFFB9C3D2),
      icon: Color(0xFFCCD5E2),
      shadow: Color(0x66000000),
    ),
    Brightness.dark,
  );

  const AppThemePreset(
    this.label,
    this.colors, [
    this.brightness = Brightness.light,
  ]);

  final String label;
  final AppColors colors;
  final Brightness brightness;
}
