import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/task_status_style.dart';

void main() {
  for (final preset in [AppThemePreset.indigo, AppThemePreset.black]) {
    testWidgets('No Status paints a hollow ring in ${preset.name}', (
      tester,
    ) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Theme(
          data: ThemeData(extensions: [preset.colors]),
          child: Center(
            child: RepaintBoundary(key: key, child: const TaskStatusIcon(null)),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        addTearDown(image.dispose);
        final pixels = (await image.toByteData(
          format: ImageByteFormat.rawRgba,
        ))!;
        int pixel(int x, int y) => pixels.getUint32((y * image.width + x) * 4);
        final color = preset.colors.icon.toARGB32();
        final rgba = ((color & 0xffffff) << 8) | 0xff;
        expect(pixel(9, 1), rgba);
        expect(pixel(9, 16), rgba);
        expect(pixel(1, 9), rgba);
        expect(pixel(16, 9), rgba);
        expect(pixel(9, 9), 0);
        expect(pixel(1, 1), 0);
      });
    });
  }
}
