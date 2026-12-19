import 'dart:math' as math;
import 'dart:ui' show clampDouble;

import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_node.dart';
import '../app_palette.dart';
import '../task_status_style.dart';

const _panelWidth = 48.0;
const _optionHeight = 34.0;
const _panelPadding = 6.0;
const _arrowWidth = 8.0;
const _edgeGap = 8.0;

/// A dismissed picker returns null. A selection with a null status clears it.
Future<({TaskStatus? status})?> showTaskStatusPicker(
  BuildContext context, {
  required Rect anchor,
  required TaskStatus? current,
}) {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final localAnchor = anchor.shift(-overlay.localToGlobal(Offset.zero));
  final colors = AppColors.of(context);
  return showGeneralDialog<({TaskStatus? status})>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, _, _) => LayoutBuilder(
      builder: (context, constraints) {
        final height =
            taskStatusOptions.length * _optionHeight + _panelPadding * 2;
        const width = _panelWidth + _arrowWidth;
        final leftOfIcon = localAnchor.left - width - 3;
        final opensLeft = leftOfIcon >= _edgeGap;
        final left = clampDouble(
          opensLeft ? leftOfIcon : localAnchor.right + 3,
          _edgeGap,
          math.max(_edgeGap, constraints.maxWidth - width - _edgeGap),
        );
        final top = clampDouble(
          localAnchor.center.dy - height / 2,
          _edgeGap,
          math.max(_edgeGap, constraints.maxHeight - height - _edgeGap),
        );
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: width,
              height: height,
              child: CustomPaint(
                painter: _PickerBubble(
                  opensLeft: opensLeft,
                  arrowY: clampDouble(
                    localAnchor.center.dy - top,
                    12,
                    height - 12,
                  ),
                  colors: colors,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    opensLeft ? 0 : _arrowWidth,
                    _panelPadding,
                    opensLeft ? _arrowWidth : 0,
                    _panelPadding,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        for (final status in taskStatusOptions)
                          Tooltip(
                            message: context.tr(taskStatusLabel(status)),
                            child: Semantics(
                              selected: status == current,
                              child: InkWell(
                                key: ValueKey<TaskStatus?>(status),
                                autofocus: status == current,
                                focusColor: colors.selection.withValues(
                                  alpha: 0.25,
                                ),
                                onTap: () =>
                                    Navigator.of(context).pop((status: status)),
                                child: SizedBox(
                                  height: _optionHeight,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: status == current
                                            ? colors.selectedFill
                                            : null,
                                      ),
                                      child: TaskStatusIcon(status),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _PickerBubble extends CustomPainter {
  const _PickerBubble({
    required this.opensLeft,
    required this.arrowY,
    required this.colors,
  });

  final bool opensLeft;
  final double arrowY;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final panel = Rect.fromLTWH(
      opensLeft ? 0 : _arrowWidth,
      0,
      _panelWidth,
      size.height,
    );
    final arrowBase = opensLeft ? panel.right - 1 : panel.left + 1;
    final tip = opensLeft ? size.width : 0.0;
    final arrow = Path()
      ..moveTo(arrowBase, arrowY - 6)
      ..lineTo(tip, arrowY)
      ..lineTo(arrowBase, arrowY + 6)
      ..close();
    final bubble = Path.combine(
      PathOperation.union,
      Path()
        ..addRRect(RRect.fromRectAndRadius(panel, const Radius.circular(8))),
      arrow,
    );
    canvas.drawShadow(bubble, colors.shadow, 5, false);
    canvas.drawPath(bubble, Paint()..color = colors.chrome);
    canvas.drawPath(
      bubble,
      Paint()
        ..color = colors.toolbarBorder
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _PickerBubble oldDelegate) =>
      opensLeft != oldDelegate.opensLeft ||
      arrowY != oldDelegate.arrowY ||
      colors != oldDelegate.colors;
}
