import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/main.dart';
import 'package:task_schedule/state/shortcut_preferences.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/dialogs/shortcut_settings_panel.dart';
import 'package:task_schedule/ui/theme_preferences.dart';
import 'package:task_schedule/ui/tree/outline_canvas.dart';
import 'package:task_schedule/ui/tree/outline_painter.dart';

void main() {
  test(
    'theme preferences survive a reload and recover from invalid data',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'task-schedule-theme',
      );
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/appearance.json');
      final preferences = await ThemePreferences.load(file);
      addTearDown(preferences.dispose);
      expect(preferences.preset, AppThemePreset.indigo);
      await preferences.save(AppThemePreset.ocean);
      await preferences.save(AppThemePreset.orchid);

      final reloaded = await ThemePreferences.load(file);
      addTearDown(reloaded.dispose);
      expect(reloaded.preset, AppThemePreset.orchid);

      for (final invalid in ['{"theme":"missing"}', '{']) {
        await file.writeAsString(invalid);
        final fallback = await ThemePreferences.load(file);
        expect(fallback.preset, AppThemePreset.indigo);
        fallback.dispose();
      }
    },
  );

  testWidgets(
    'the Theme menu item applies a palette without replacing the canvas session',
    (tester) async {
      final preferences = ThemePreferences();
      addTearDown(preferences.dispose);
      await tester.pumpWidget(TaskScheduleApp(themePreferences: preferences));
      await tester.pumpAndSettle();

      final outline = find.byType(OutlineCanvas);
      final originalState = tester.state<OutlineCanvasState>(outline);
      final session = tester.widget<OutlineCanvas>(outline).session;
      session.setZoom(0.75);
      session.select(session.document.mainTask.id);
      await tester.pumpAndSettle();

      Future<void> openThemes() async {
        await tester.tap(find.text('Theme'));
        await tester.pumpAndSettle();
      }

      await openThemes();
      expect(find.byType(RadioListTile<AppThemePreset>), findsNWidgets(5));
      await tester.tap(find.text('Forest'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(preferences.preset, AppThemePreset.indigo);

      await openThemes();
      await tester.tap(find.text('Terracotta'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final painting =
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter is OutlinePainter,
                    ),
                  )
                  .painter
              as OutlinePainter;
      final colors = AppThemePreset.terracotta.colors;
      expect(find.text('Apply'), findsNothing);
      expect(preferences.preset, AppThemePreset.terracotta);
      expect(painting.colors, same(colors));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        colors.chrome,
      );
      expect(tester.state<OutlineCanvasState>(outline), same(originalState));
      expect(tester.widget<OutlineCanvas>(outline).session, same(session));
      expect(session.zoom, 0.75);
      expect(session.selectedId, session.document.mainTask.id);
      expect(session.dirty, isFalse);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preferences…'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        colors.canvas,
      );
      expect(
        find.descendant(
          of: find.byType(ShortcutSettingsPanel),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox && widget.color == colors.entryFill,
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey(AppCommand.newFile)));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AlertDialog>(find.byType(AlertDialog).last)
            .backgroundColor,
        colors.canvas,
      );
    },
  );
}
