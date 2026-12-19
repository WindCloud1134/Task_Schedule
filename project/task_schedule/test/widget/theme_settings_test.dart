import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/app_language.dart';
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
      expect(preferences.language, AppLanguage.english);
      await preferences.save(AppThemePreset.ocean);
      await preferences.saveLanguage(AppLanguage.simplifiedChinese);
      expect(preferences.preset, AppThemePreset.ocean);
      await preferences.save(AppThemePreset.black);

      final reloaded = await ThemePreferences.load(file);
      addTearDown(reloaded.dispose);
      expect(reloaded.preset, AppThemePreset.black);
      expect(reloaded.language, AppLanguage.simplifiedChinese);
      await file.writeAsString('{"theme":"black","language":"invalid"}');
      final legacy = await ThemePreferences.load(file);
      expect(legacy.preset, AppThemePreset.black);
      expect(legacy.language, AppLanguage.english);
      legacy.dispose();

      for (final invalid in ['{"theme":"missing"}', '{']) {
        await file.writeAsString(invalid);
        final fallback = await ThemePreferences.load(file);
        expect(fallback.preset, AppThemePreset.indigo);
        fallback.dispose();
      }
    },
  );

  testWidgets(
    'Settings switches between English and Simplified Chinese in place',
    (tester) async {
      final prefs = ThemePreferences();
      addTearDown(prefs.dispose);
      await tester.pumpWidget(TaskScheduleApp(themePreferences: prefs));
      await tester.pumpAndSettle();
      final outline = find.byType(OutlineCanvas);
      final session = tester.widget<OutlineCanvas>(outline).session;
      final root = session.document.mainTask;
      root.title = 'File';
      session.select(root.id);
      session.setZoom(0.75);
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Settings');
      await tap('Language');
      expect(find.text('English'), findsOneWidget);
      await tap('简体中文');
      expect(prefs.language, AppLanguage.simplifiedChinese);
      expect(
        Localizations.localeOf(tester.element(outline)),
        const Locale('zh', 'CN'),
      );
      expect(find.text('文件'), findsOneWidget);
      expect(find.text('未命名'), findsOneWidget);
      expect(find.byTooltip('备注'), findsOneWidget);
      expect(find.byTooltip('未设置状态'), findsOneWidget);
      expect(tester.widget<OutlineCanvas>(outline).session, same(session));
      expect(session.zoom, 0.75);
      expect(session.selectedId, root.id);
      expect(root.title, 'File');
      expect(session.dirty, isFalse);
      await tap('设置');
      await tap('偏好设置…');
      expect(find.text('快捷键'), findsOneWidget);
      await tap('自动保存');
      expect(find.text('自动保存修改'), findsOneWidget);
      await tap('取消');
      await tap('文件');
      await tap('新建');
      expect(
        tester.widget<OutlineCanvas>(outline).session.document.mainTask.title,
        '主任务',
      );
      await tap('设置');
      await tap('语言');
      await tap('English');
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Untitled'), findsOneWidget);
      expect(prefs.language, AppLanguage.english);
    },
  );

  testWidgets(
    'the Theme menu applies Black without replacing the canvas session',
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
      expect(find.byType(RadioListTile<AppThemePreset>), findsNWidgets(6));
      await tester.tap(find.text('Forest'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(preferences.preset, AppThemePreset.indigo);

      await openThemes();
      await tester.ensureVisible(find.text('Black'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Black'));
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
      final colors = AppThemePreset.black.colors;
      final theme = Theme.of(tester.element(outline));
      expect(find.text('Apply'), findsNothing);
      expect(preferences.preset, AppThemePreset.black);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.surface, colors.surface);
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
