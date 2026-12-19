import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_details.dart';
import '../../services/task_link_service.dart';
import '../app_palette.dart';
import 'task_details_dialog.dart';
import 'task_note_controller.dart';

Future<void> showTaskPreview(
  BuildContext context,
  TaskTool tool,
  TaskDetails details,
  ValueChanged<TaskDetails> onChanged,
) {
  final badge = context.findRenderObject()! as RenderBox;
  final anchor = badge.localToGlobal(Offset.zero) & badge.size;
  return showGeneralDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    barrierDismissible: true,
    barrierLabel: context.tr('Dismiss preview'),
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
                child: _TaskPreview(
                  tool: tool,
                  details: details,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _TaskPreview extends StatefulWidget {
  const _TaskPreview({
    required this.tool,
    required this.details,
    required this.onChanged,
  });

  final TaskTool tool;
  final TaskDetails details;
  final ValueChanged<TaskDetails> onChanged;

  @override
  State<_TaskPreview> createState() => _TaskPreviewState();
}

class _TaskPreviewState extends State<_TaskPreview> {
  late TaskDetails _details = widget.details;
  bool get _websites => widget.tool == TaskTool.websites;
  List<String> get _links => _websites ? _details.websites : _details.fileLinks;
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
    final opened = await openTaskLink(link, website: _websites);
    if (mounted && _links.contains(link)) {
      setState(
        () => _error = opened
            ? null
            : context.isChinese
            ? '无法打开 $link'
            : 'Could not open $link',
      );
    }
  }

  Future<void> _edit() async {
    final result = await showTaskTool(context, widget.tool, _details);
    if (!mounted || result == null) return;
    widget.onChanged(result);
    Navigator.of(context).pop();
  }

  Future<void> _remove(int index) async {
    final link = _links[index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _websites
              ? context.tr('Remove website?')
              : context.tr('Remove file link?'),
        ),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(link),
              if (!_websites)
                Text(
                  context.tr(
                    'Only the link will be removed from the task. The file or folder will stay on disk.',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Remove')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final remaining = _links.toList()..removeAt(index);
    final updated = _websites
        ? _details.copyWith(websites: remaining)
        : _details.copyWith(fileLinks: remaining);
    widget.onChanged(updated);
    if (remaining.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _details = updated;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final note = _note;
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
                      context.tr(widget.tool.label),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colors.selection,
                    ),
                    onPressed: _edit,
                    child: Text(
                      note == null ? context.tr('Add') : context.tr('Edit'),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: context.tr('Close preview'),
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
                        for (final (index, link) in _links.indexed)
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
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.open_in_new, size: 17),
                                  tooltip: _websites
                                      ? context.tr('Open website')
                                      : context.tr('Open file or folder'),
                                  onPressed: () => _open(link),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.close, size: 17),
                                  tooltip: _websites
                                      ? context.tr('Remove website')
                                      : context.tr('Remove file link'),
                                  onPressed: () => _remove(index),
                                ),
                              ],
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
