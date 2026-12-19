/// Shared typography and dimensions for the Task Schedule UI.
library;

import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Sizes used by the outline canvas.
abstract final class AppMetrics {
  static const double boxHeaderHeight = 40;
  static const double entryHeight = 34;
  static const double entryVerticalGap = 6;

  /// Height of one wrapped line of a box or entry title.
  static const double titleLineHeight = 20;

  /// Font size of box and entry titles, shared by the painter and the inline
  /// editor so entering edit mode does not resize the text.
  static const double titleFontSize = 14;
  static const double boxPadding = 10;
  static const double boxMinWidth = 200;
  static const double boxAutoMaxWidth = 360;
  static const double columnGap = 64;
  static const double subtreeGap = 50;
  static const double boxCornerRadius = 12;
  static const double bodyFontSize = 14;
  static const double captionFontSize = 12;
}

/// Fonts and theme.
abstract final class AppTypography {
  static const String family = 'Segoe UI';

  static ThemeData theme([AppThemePreset preset = AppThemePreset.indigo]) {
    final colors = preset.colors;
    final base = ThemeData(
      useMaterial3: true,
      brightness: preset.brightness,
      fontFamily: family,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: colors.selection,
            brightness: preset.brightness,
          ).copyWith(
            surface: colors.surface,
            onSurface: colors.entryText,
            onSurfaceVariant: colors.entrySubText,
          ),
    );
    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[colors],
      textTheme: base.textTheme.apply(
        fontFamily: family,
        bodyColor: colors.entryText,
      ),
      visualDensity: VisualDensity.compact,
    );
  }
}
