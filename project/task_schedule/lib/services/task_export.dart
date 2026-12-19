import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';

import '../ui/app_palette.dart';
import '../ui/tree/outline_layout.dart';

export 'task_plan_workbook.dart' show encodeTaskExcel;

Future<void> saveTaskExport(
  String extension,
  String title,
  List<int> Function() encode,
) async {
  final fileName = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  final location = await getSaveLocation(
    suggestedName: '$fileName.$extension',
    acceptedTypeGroups: [
      XTypeGroup(label: extension.toUpperCase(), extensions: [extension]),
    ],
  );
  if (location == null) return;
  final path = location.path;
  final output = path.toLowerCase().endsWith('.$extension')
      ? path
      : '$path.$extension';
  await File(output).writeAsBytes(encode(), flush: true);
}

String _xml(String text) => const HtmlEscape(HtmlEscapeMode.element).convert(
  text.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), ''),
);

String _color(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

List<int> encodeTaskSvg(OutlineLayout layout, AppColors colors) {
  const padding = 16;
  final width = layout.size.width + 2 * padding;
  final height = layout.size.height + 2 * padding;
  final svg = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" '
    'viewBox="-$padding -$padding $width $height" font-family="Segoe UI, sans-serif">',
  );
  void rect(Rect bounds, Color fill, Color stroke, {bool dashed = false}) {
    svg.write(
      '<rect x="${bounds.left}" y="${bounds.top}" width="${bounds.width}" '
      'height="${bounds.height}" rx="8" fill="${_color(fill)}" '
      'stroke="${_color(stroke)}"${dashed ? ' stroke-dasharray="5 4"' : ''}/>',
    );
  }

  void lines(
    List<String> text,
    Rect bounds,
    Color color, {
    double size = 14,
    double step = 20,
    bool bold = false,
  }) {
    for (var i = 0; i < text.length; i++) {
      svg.write(
        '<text x="${bounds.center.dx}" y="${bounds.top + size + i * step}" '
        'text-anchor="middle" fill="${_color(color)}" font-size="$size" '
        'font-weight="${bold ? 700 : 400}">${_xml(text[i])}</text>',
      );
    }
  }

  rect(Rect.fromLTWH(-16, -16, width, height), colors.canvas, colors.canvas);
  for (final group in layout.connectors) {
    for (final tip in group.tips) {
      final color = tip.dx < group.start.dx
          ? colors.depConnector
          : colors.connector;
      svg.write(
        '<path d="M ${group.start.dx} ${group.start.dy} '
        'H ${group.trunkX} V ${tip.dy} H ${tip.dx}" fill="none" '
        'stroke="${_color(color)}" stroke-width="1.7"/>',
      );
    }
  }
  final metrics = layout.metrics;
  for (final box in layout.boxes) {
    final palette = taskStylePreset(box.node.details.style)?.colors ?? colors;
    rect(box.rect, palette.surface, palette.boxBorder);
    lines(
      box.titleLines,
      box.titleRect(metrics),
      palette.entryText,
      bold: true,
    );
    if (box.timeLines.isNotEmpty) {
      final area = box.titleRect(metrics);
      lines(
        box.timeLines,
        area.translate(0, area.height),
        palette.entrySubText,
        size: 12,
        step: metrics.subLineHeight,
      );
    }
    for (final entry in box.entries) {
      rect(entry.rect, palette.entryFill, palette.entryFill);
      final title = entry.titleTextRect(metrics);
      lines(entry.titleLines, title, palette.entryText);
      if (entry.hasSubLine) {
        final metadata = [
          directSubtaskCountLabel(entry.node, metrics.language),
          ?entry.node.timeRangeLabel,
        ].join('   ');
        lines(
          [metadata],
          title.translate(0, title.height),
          palette.entrySubText,
          size: 10,
        );
      }
    }
  }
  for (final related in layout.dependencies) {
    rect(related.rect, colors.depTaskFill, colors.depConnector, dashed: true);
    lines(
      related.titleLines,
      related.titleRect(metrics),
      colors.depTaskText,
      bold: true,
    );
    lines(
      [directSubtaskCountLabel(related.node, metrics.language)],
      related.countRect(metrics),
      colors.depTaskText,
      size: 12,
    );
  }
  svg.write('</svg>');
  return utf8.encode(svg.toString());
}
