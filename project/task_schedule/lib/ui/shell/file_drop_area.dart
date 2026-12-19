import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../app_palette.dart';

/// The single content area shared by the empty workspace and all open tabs.
class FileDropArea extends StatefulWidget {
  const FileDropArea({super.key, required this.onDrop, required this.child});

  final Future<void> Function(List<String>) onDrop;
  final Widget child;

  @override
  State<FileDropArea> createState() => _FileDropAreaState();
}

class _FileDropAreaState extends State<FileDropArea> {
  static const _channel = MethodChannel('task_schedule/file_drop');
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_handleDrag);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _handleDrag(MethodCall call) async {
    final box = context.findRenderObject() as RenderBox?;
    var inside = false;
    if (call.method != 'leave' &&
        box != null &&
        box.hasSize &&
        ModalRoute.isCurrentOf(context) == true) {
      final args = call.arguments as List;
      final point =
          Offset((args[0] as int).toDouble(), (args[1] as int).toDouble()) /
          View.of(context).devicePixelRatio;
      inside = box.size.contains(box.globalToLocal(point));
    }
    final hovering = inside && call.method == 'hover';
    if (_hovering != hovering) setState(() => _hovering = hovering);
    if (inside && call.method == 'drop') {
      await widget.onDrop(((call.arguments as List)[2] as List).cast<String>());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_hovering && ModalRoute.isCurrentOf(context) == true)
          IgnorePointer(
            child: Container(
              margin: const EdgeInsets.all(8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.canvas.withValues(alpha: 0.86),
                border: Border.all(color: colors.selection, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.file_open_outlined,
                    size: 36,
                    color: colors.selection,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('Drop one file here'),
                    style: TextStyle(
                      color: colors.entryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    context.tr(
                      'Replace the current document with a .tasks file or Excel plan (.xlsx)',
                    ),
                    style: TextStyle(color: colors.entrySubText),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
