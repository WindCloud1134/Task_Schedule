/// Paints the outline boxes, entries and connectors.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../model/task_node.dart';
import '../app_palette.dart';
import '../app_theme.dart';
import '../task_status_style.dart';
import 'outline_layout.dart';

/// Draws one computed [OutlineLayout].
class OutlinePainter extends CustomPainter {
  OutlinePainter({
    required this.colors,
    required this.layout,
    required this.selectedId,
    this.hover,
    this.taskTime,
    required this.dragTargetId,
    required this.dropBefore,
    this.grabbedEntry,
    this.grabbedEntryOffset,
    this.editingId,
    this.textCache,
    this.showMetadata = true,
    this.hideEmptyCounts = false,
  }) : super(repaint: Listenable.merge([hover, taskTime, grabbedEntryOffset]));

  final AppColors colors;
  final bool showMetadata;
  final bool hideEmptyCounts;
  final OutlineLayout layout;
  final String? selectedId;
  final ValueListenable<String?>? hover;
  final ValueListenable<DateTime>? taskTime;
  final OutlineTextCache? textCache;
  String? get hoveredId => hover?.value;
  final String? dragTargetId;
  final OutlineEntry? grabbedEntry;
  String? get grabbedEntryId => grabbedEntry?.id;
  final ValueListenable<Offset>? grabbedEntryOffset;

  /// Places the drop placeholder above or below the target row. Null appends
  /// to the target box.
  final bool? dropBefore;

  /// Task whose title is being edited in place.
  ///
  /// Its title is skipped here: the inline editor draws the same text on top,
  /// and with a transparent editor the two would show through each other.
  final String? editingId;

  @override
  void paint(Canvas canvas, Size size) {
    final now = taskTime?.value ?? DateTime.now();
    _paintConnectors(canvas);
    _paintDependencies(canvas, now);
    for (final box in layout.boxes) {
      _paintBox(canvas, box, now);
    }
    final grabbedEntry = this.grabbedEntry;
    if (grabbedEntry != null) {
      final offset = grabbedEntryOffset?.value ?? Offset.zero;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      _paintEntry(canvas, grabbedEntry, now);
      canvas.restore();
    }
    _paintDropPlaceholder(canvas);
  }

  void _paintDependencies(Canvas canvas, DateTime now) {
    for (final dependency in layout.dependencies) {
      final palette =
          taskStylePreset(dependency.node.details.style)?.colors ?? colors;
      final rect = dependency.rect;
      final frame = RRect.fromRectAndRadius(
        rect,
        const Radius.circular(AppMetrics.boxCornerRadius),
      );
      canvas.drawRRect(frame, Paint()..color = palette.depTaskFill);
      if (!dependency.node.statusFollowsTime) {
        _paintTimeGradient(canvas, frame, dependency.node.timeStatusAt(now));
      }
      final border = Paint()
        ..color = hoveredId == dependency.node.id
            ? colors.selection
            : palette.depConnector
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (final edge in (Path()..addRRect(frame)).computeMetrics()) {
        for (var offset = 0.0; offset < edge.length; offset += 10) {
          canvas.drawPath(
            edge.extractPath(offset, math.min(offset + 6, edge.length)),
            border,
          );
        }
      }
      paintTaskStatusIcon(
        canvas,
        dependency.statusRect.center,
        dependency.node.effectiveStatusAt(now),
      );
      final showCount =
          showMetadata &&
          (!hideEmptyCounts || dependency.node.children.isNotEmpty);
      _paintTitleLines(
        canvas,
        dependency.titleLines,
        dependency.titleRect(layout.metrics, showCount: showCount),
        bold: true,
        color: palette.depTaskText,
      );
      if (showCount) {
        _paintText(
          canvas,
          directSubtaskCountLabel(dependency.node, layout.metrics.language),
          dependency.countRect(layout.metrics),
          color: palette.depTaskText,
          fontSize: layout.metrics.captionFontSize,
          align: TextAlign.left,
        );
      }
    }
  }

  void _paintConnectors(Canvas canvas) {
    final paint = Paint()
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final group in layout.connectors) {
      final start = group.start;
      final trunkX = group.trunkX;
      final leftward = group.tips.first.dx < start.dx;
      final direction = leftward ? -1.0 : 1.0;
      paint.color = leftward ? colors.depConnector : colors.connector;

      // Round each branch where it leaves the shared vertical trunk.
      double radiusAt(Offset tip) => math.min(
        8,
        math.min((tip.dy - start.dy).abs(), (tip.dx - trunkX).abs()),
      );
      final first = group.tips.first;
      final last = group.tips.last;
      final top = math.min(start.dy, first.dy + radiusAt(first));
      final bottom = math.max(start.dy, last.dy - radiusAt(last));
      canvas.drawLine(start, Offset(trunkX, start.dy), paint);
      if (top < bottom) {
        canvas.drawLine(Offset(trunkX, top), Offset(trunkX, bottom), paint);
      }
      for (final tip in group.tips) {
        final radius = radiusAt(tip);
        final joinY = tip.dy - (tip.dy - start.dy).sign * radius;
        final branch = Path()
          ..moveTo(trunkX, joinY)
          ..quadraticBezierTo(
            trunkX,
            tip.dy,
            trunkX + direction * radius,
            tip.dy,
          )
          ..lineTo(tip.dx, tip.dy);
        canvas.drawPath(branch, paint);
        _paintArrow(canvas, tip, paint, leftward: leftward);
      }
    }
  }

  void _paintArrow(
    Canvas canvas,
    Offset tip,
    Paint paint, {
    bool leftward = false,
  }) {
    const double length = 6;
    const double halfWidth = 3.5;
    final baseX = tip.dx + (leftward ? length : -length);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(baseX, tip.dy - halfWidth)
      ..lineTo(baseX, tip.dy + halfWidth)
      ..close();
    canvas.drawPath(path, paint..style = PaintingStyle.fill);
    paint.style = PaintingStyle.stroke;
  }

  void _paintBox(Canvas canvas, OutlineBox box, DateTime now) {
    final isSelected = selectedId == box.id;
    final isMain = box.depth == 0;
    final palette = taskStylePreset(box.node.details.style)?.colors ?? colors;
    final rect = box.rect;
    final frame = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(AppMetrics.boxCornerRadius),
    );
    final headerBottom = box.entries.isEmpty
        ? rect.bottom
        : rect.top + box.headerHeightOffset;
    if (isSelected) {
      _paintSelectionShadow(canvas, frame, elevation: 13);
    } else {
      canvas.drawShadow(
        Path()..addRRect(frame),
        colors.shadow,
        isMain ? 5 : 3,
        false,
      );
    }
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(rect, Paint()..color = colors.surface);
    final header = Rect.fromLTRB(rect.left, rect.top, rect.right, headerBottom);
    canvas.drawRect(
      header,
      Paint()..color = isMain ? palette.mainTaskFill : palette.subTaskFill,
    );
    canvas.restore();
    if (!box.node.statusFollowsTime && box.node.timeRange.isSet) {
      _paintTimeGradient(canvas, frame, box.effectiveTimeRange.statusAt(now));
    }

    final isHovered = hoveredId == box.id;
    canvas.drawRRect(
      frame,
      Paint()
        ..color = isSelected
            ? colors.selection
            : isHovered
            ? colors.selection.withValues(alpha: 0.5)
            : palette.boxBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2 : 1,
    );
    paintTaskStatusIcon(
      canvas,
      box.statusRect.center,
      box.node.effectiveStatusAt(
        now,
        effectiveTimeRange: box.effectiveTimeRange,
      ),
    );

    final headerRect = box.titleRect(layout.metrics);
    final padding = layout.metrics.boxPadding;
    if (box.id != editingId) {
      _paintTitleLines(
        canvas,
        box.titleLines,
        headerRect,
        bold: true,
        color: isMain ? palette.mainTaskText : palette.entryText,
      );
    }

    for (var i = 0; showMetadata && i < box.timeLines.length; i++) {
      // Left-aligned, matching the row caption, so time reads as metadata.
      final rangeArea = Rect.fromLTWH(
        rect.left + AppMetrics.boxPadding,
        headerRect.bottom + i * layout.metrics.subLineHeight,
        rect.width - padding * 2,
        layout.metrics.subLineHeight,
      );
      _paintText(
        canvas,
        box.timeLines[i],
        rangeArea,
        bold: false,
        color: isMain ? palette.mainTaskSubText : palette.entrySubText,
        fontSize: layout.metrics.captionFontSize,
        align: TextAlign.left,
        verticalCenter: false,
      );
    }

    for (final entry in box.entries) {
      _paintEntry(canvas, entry, now);
    }
  }

  void _paintSelectionShadow(
    Canvas canvas,
    RRect frame, {
    required double elevation,
  }) {
    canvas.drawShadow(
      Path()..addRRect(frame),
      colors.shadow.withValues(alpha: 0.72),
      elevation,
      false,
    );
  }

  void _paintTimeGradient(Canvas canvas, RRect frame, TaskTimeStatus? status) {
    final color = switch (status) {
      TaskTimeStatus.upcoming => colors.taskUpcoming,
      TaskTimeStatus.inWindow => colors.taskInWindow,
      TaskTimeStatus.overdue => colors.taskOverdue,
      null => null,
    };
    if (color == null) {
      return;
    }

    // Keep the inside half of the blurred stroke so the tint fades inwards
    // along the entire rounded frame, including the corners.
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRRect(
      frame,
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();
  }

  void _paintEntry(Canvas canvas, OutlineEntry entry, DateTime now) {
    final isSelected = selectedId == entry.id;
    final isHovered = hoveredId == entry.id;
    final frame = RRect.fromRectAndRadius(entry.rect, const Radius.circular(8));

    if (isSelected) {
      _paintSelectionShadow(
        canvas,
        frame,
        elevation: grabbedEntryId == entry.id ? 12 : 8,
      );
    }
    canvas.drawRRect(frame, Paint()..color = colors.entryFill);

    if (isSelected || isHovered) {
      final outline = Paint()
        ..color = isSelected
            ? colors.selection
            : colors.selection.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2 : 1.2;
      canvas.drawRRect(frame, outline);
    }
    paintTaskStatusIcon(
      canvas,
      entry.statusRect.center,
      entry.node.effectiveStatusAt(
        now,
        effectiveTimeRange: entry.effectiveTimeRange,
      ),
    );

    final titleArea = entry.titleTextRect(
      layout.metrics,
      showMetadata: showMetadata,
      hideEmptyCounts: hideEmptyCounts,
    );

    if (entry.id != editingId) {
      _paintTitleLines(canvas, entry.titleLines, titleArea, bold: false);
    }

    if (showMetadata && entry.hasSubLine) {
      final subArea = Rect.fromLTWH(
        entry.rect.left + AppMetrics.boxPadding / 2,
        titleArea.bottom,
        entry.rect.width - AppMetrics.boxPadding,
        layout.metrics.subLineHeight,
      );
      final showCount = !hideEmptyCounts || entry.node.children.isNotEmpty;
      if (showCount) {
        _paintText(
          canvas,
          directSubtaskCountLabel(entry.node, layout.metrics.language),
          subArea,
          bold: false,
          color: colors.entrySubText,
          fontSize: layout.metrics.captionFontSize,
          align: TextAlign.left,
          verticalCenter: false,
        );
      }

      // Keep the time right-aligned below the count if both cannot fit.
      for (var i = 0; i < entry.timeLines.length; i++) {
        final line = showCount && entry.timeOnSeparateLines ? i + 1 : i;
        _paintText(
          canvas,
          entry.timeLines[i],
          subArea.translate(0, line * layout.metrics.subLineHeight),
          bold: false,
          color: colors.entrySubText,
          fontSize: layout.metrics.captionFontSize,
          align: TextAlign.right,
          verticalCenter: false,
        );
      }
    }

    // Outside the hasSubLine branch: an empty collapsed task still shows a
    // chevron, that being the only way to expand it again.
    _paintChevron(canvas, entry.node.collapsed, entry, isHovered);
  }

  /// Paints pre-split title lines stacked from the top of [area].
  ///
  /// Every title line is horizontally centred. The collapse chevron is drawn
  /// separately and overlays the row's right inset, so it does not shift the
  /// text off-centre.
  void _paintTitleLines(
    Canvas canvas,
    List<String> lines,
    Rect area, {
    required bool bold,
    Color? color,
  }) {
    if (lines.isEmpty) {
      return;
    }
    // Centre the block of lines vertically inside the available area.
    final blockHeight = lines.length * layout.metrics.titleLineHeight;
    var dy = area.top + math.max(0, (area.height - blockHeight) / 2);
    for (final line in lines) {
      _paintText(
        canvas,
        line,
        Rect.fromLTWH(
          area.left,
          dy,
          area.width,
          layout.metrics.titleLineHeight,
        ),
        bold: bold,
        color: color,
        align: TextAlign.center,
      );
      dy += layout.metrics.titleLineHeight;
    }
  }

  /// Paints the collapse toggle of an entry.
  ///
  /// Any entry that has children always shows its chevron, whether or not the
  /// pointer is over it. Hovering only darkens it so the clickable target is
  /// easier to spot; it is never the thing that makes it appear.
  void _paintChevron(
    Canvas canvas,
    bool collapsed,
    OutlineEntry entry,
    bool hovered,
  ) {
    final buttonRect = entry.collapseButtonRect(layout.metrics);
    if (buttonRect == null) {
      return;
    }
    final paint = Paint()
      ..color = hovered ? colors.icon : colors.icon.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final center = buttonRect.center;
    final path = Path();
    if (collapsed) {
      // Right-pointing chevron.
      path
        ..moveTo(center.dx - 3, center.dy - 4)
        ..lineTo(center.dx + 2, center.dy)
        ..lineTo(center.dx - 3, center.dy + 4);
    } else {
      // Down-pointing chevron.
      path
        ..moveTo(center.dx - 4, center.dy - 2)
        ..lineTo(center.dx, center.dy + 3)
        ..lineTo(center.dx + 4, center.dy - 2);
    }
    canvas.drawPath(path, paint);
  }

  Rect? get dropPlaceholderRect {
    final targetId = dragTargetId;
    if (targetId == null) {
      return null;
    }
    final gap = layout.metrics.entryGap;
    final before = dropBefore;
    if (before != null) {
      final entry = layout.entriesById[targetId];
      if (entry == null) {
        return null;
      }
      final top = before ? entry.rect.top - gap : entry.rect.bottom;
      return Rect.fromLTWH(entry.rect.left, top, entry.rect.width, gap);
    }
    final box = layout.boxesById[targetId];
    if (box == null) {
      return null;
    }
    final padding = layout.metrics.boxPadding;
    final top = box.entries.isEmpty
        ? box.rect.bottom + gap / 2
        : box.entries.last.rect.bottom;
    return Rect.fromLTWH(
      box.rect.left + padding,
      top,
      box.rect.width - padding * 2,
      gap,
    );
  }

  void _paintDropPlaceholder(Canvas canvas) {
    final rect = dropPlaceholderRect;
    if (rect == null) {
      return;
    }
    final slot = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      const Radius.circular(4),
    );
    canvas.drawRRect(slot, Paint()..color = colors.selectedFill);
    canvas.drawRRect(
      slot,
      Paint()
        ..color = colors.selection
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  void _paintText(
    Canvas canvas,
    String text,
    Rect area, {
    bool bold = false,
    Color? color,
    double fontSize = AppMetrics.titleFontSize,
    TextAlign align = TextAlign.center,
    bool verticalCenter = true,
  }) {
    if (text.isEmpty) {
      return;
    }
    final key = (
      text: text,
      width: math.max(0.0, area.width),
      bold: bold,
      color: color ?? colors.entryText,
      fontSize: fontSize,
      align: align,
    );
    final cached = textCache?._get(key);
    final painter = cached ?? _layoutText(key);
    final dy = verticalCenter
        ? area.top + (area.height - painter.height) / 2
        : area.top;
    painter.paint(canvas, Offset(area.left, dy));
    if (cached == null) {
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant OutlinePainter oldDelegate) {
    if (oldDelegate.showMetadata != showMetadata ||
        oldDelegate.hideEmptyCounts != hideEmptyCounts) {
      return true;
    }
    return oldDelegate.colors != colors ||
        oldDelegate.layout != layout ||
        oldDelegate.selectedId != selectedId ||
        oldDelegate.hover != hover ||
        oldDelegate.taskTime != taskTime ||
        oldDelegate.textCache != textCache ||
        oldDelegate.dragTargetId != dragTargetId ||
        oldDelegate.grabbedEntry != grabbedEntry ||
        oldDelegate.grabbedEntryOffset != grabbedEntryOffset ||
        oldDelegate.dropBefore != dropBefore ||
        oldDelegate.editingId != editingId;
  }
}

typedef _TextLayoutKey = ({
  String text,
  double width,
  bool bold,
  Color color,
  double fontSize,
  TextAlign align,
});

TextPainter _layoutText(_TextLayoutKey key) => TextPainter(
  text: TextSpan(
    text: key.text,
    style: TextStyle(
      fontSize: key.fontSize,
      fontWeight: key.bold ? FontWeight.w600 : FontWeight.w400,
      color: key.color,
      fontFamily: AppTypography.family,
    ),
  ),
  textAlign: key.align,
  textDirection: TextDirection.ltr,
  maxLines: 1,
  ellipsis: '…',
  // Alignment needs a fixed line width, including for short labels.
)..layout(minWidth: key.width, maxWidth: key.width);

/// Retains shaped text across outline repaints and bounds native memory use.
class OutlineTextCache {
  static const _capacity = 2048;
  final _painters = <_TextLayoutKey, TextPainter>{};

  TextPainter? _get(_TextLayoutKey key) {
    final existing = _painters[key];
    if (existing != null) {
      return existing;
    }
    if (_painters.length == _capacity) {
      // Keep existing entries when a single drawing exceeds the cache size.
      return null;
    }
    return _painters[key] = _layoutText(key);
  }

  void layoutChanged() {
    if (_painters.length == _capacity) {
      clear();
    }
  }

  void clear() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }
}
