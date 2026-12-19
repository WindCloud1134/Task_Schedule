import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_details.dart';
import 'task_note_controller.dart';

Future<TaskDetails?> showTaskNote(BuildContext context, TaskDetails details) =>
    showDialog<TaskDetails>(
      context: context,
      builder: (_) => _NoteDialog(details: details),
    );

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.details});

  final TaskDetails details;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _editor = TaskNoteController(
    widget.details.note,
    widget.details.noteSpans,
  );
  final _editorFocus = FocusNode(debugLabel: 'task-note');

  @override
  void dispose() {
    _editor.dispose();
    _editorFocus.dispose();
    super.dispose();
  }

  Widget _formatButton(
    String label,
    IconData icon,
    bool selected,
    VoidCallback apply,
  ) {
    return IconButton(
      tooltip: label,
      iconSize: 19,
      isSelected: selected,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon),
      onPressed: () {
        apply();
        _editorFocus.requestFocus();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Note')),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFieldTapRegion(
              child: ListenableBuilder(
                listenable: _editor,
                builder: (context, _) => Wrap(
                  children: [
                    _formatButton(
                      context.tr('Bold'),
                      Icons.format_bold,
                      _editor.isMarked(NoteMark.bold),
                      () => _editor.toggleMark(NoteMark.bold),
                    ),
                    _formatButton(
                      context.tr('Italic'),
                      Icons.format_italic,
                      _editor.isMarked(NoteMark.italic),
                      () => _editor.toggleMark(NoteMark.italic),
                    ),
                    _formatButton(
                      context.tr('Underline'),
                      Icons.format_underlined,
                      _editor.isMarked(NoteMark.underline),
                      () => _editor.toggleMark(NoteMark.underline),
                    ),
                    _formatButton(
                      context.tr('Bulleted List'),
                      Icons.format_list_bulleted,
                      _editor.isList(NoteList.bullets),
                      () => _editor.toggleList(NoteList.bullets),
                    ),
                    _formatButton(
                      context.tr('Numbered List'),
                      Icons.format_list_numbered,
                      _editor.isList(NoteList.numbered),
                      () => _editor.toggleList(NoteList.numbered),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _editor,
              focusNode: _editorFocus,
              autofocus: true,
              minLines: 5,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                labelText: context.tr('Task note'),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            widget.details.copyWith(
              note: _editor.text,
              noteSpans: _editor.spans,
            ),
          ),
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}
