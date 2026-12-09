import 'package:flutter/material.dart';

import '../../model/task_details.dart';
import '../../services/task_link_service.dart';
import '../app_palette.dart';
import 'task_details_dialog.dart';
import 'task_note_controller.dart';

Future<void> showTaskPreview(
  BuildContext context,
  TaskTool tool,
  TaskDetails details,
) {
  final badge = context.findRenderObject()! as RenderBox;
  final anchor = badge.localToGlobal(Offset.zero) & badge.size;
  return showGeneralDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    barrierDismissible: true,
    barrierLabel: 'Dismiss preview',
    transitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = (constraints.maxWidth - gap * 2).clamp(0.0, 380.0);
        final left = anchor.left.clamp(gap, constraints.maxWidth - width - gap);
        final below = constraints.maxHeight - anchor.bottom - gap * 2;
        final above = anchor.top - gap * 2;
        final showBelow = below >= 200 || below >= above;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: showBelow ? anchor.bottom + gap : null,
              bottom: showBelow
                  ? null
                  : constraints.maxHeight - anchor.top + gap,
              width: width,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (showBelow ? below : above).clamp(0.0, 300.0),
                ),
                child: _TaskPreview(tool: tool, details: details),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _TaskPreview extends StatefulWidget {
  const _TaskPreview({required this.tool, required this.details});

  final TaskTool tool;
  final TaskDetails details;

  @override
  State<_TaskPreview> createState() => _TaskPreviewState();
}

class _TaskPreviewState extends State<_TaskPreview> {
  late final _note = widget.tool == TaskTool.note
      ? TaskNoteController(widget.details.note, widget.details.noteSpans)
      : null;
  String? _error;

  @override
  void dispose() {
    _note?.dispose();
    super.dispose();
  }

  Future<void> _open(String link) async {
    final opened = await openTaskLink(
      link,
      website: widget.tool == TaskTool.websites,
    );
    if (mounted) {
      setState(() => _error = opened ? null : 'Could not open $link');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final note = _note;
    final links = widget.tool == TaskTool.websites
        ? widget.details.websites
        : widget.details.fileLinks;
    return Material(
      elevation: 6,
      shadowColor: colors.shadow,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.boxBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: colors.entryFill,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(
                children: [
                  Icon(widget.tool.icon, size: 16, color: colors.selection),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.tool.label,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Close preview',
                    icon: const Icon(Icons.close, size: 17),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: note != null
                  ? SelectableText.rich(
                      note.buildTextSpan(
                        context: context,
                        withComposing: false,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final link in links)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Tooltip(
                              message: link,
                              child: Text(
                                link,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            trailing: IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.open_in_new, size: 17),
                              tooltip: widget.tool == TaskTool.websites
                                  ? 'Open website'
                                  : 'Open file',
                              onPressed: () => _open(link),
                            ),
                            onTap: () => _open(link),
                          ),
                        if (_error case final error?)
                          Text(
                            error,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
