import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../model/task_details.dart';
import '../../services/task_link_service.dart';
import '../app_palette.dart';
import 'task_note_dialog.dart';

enum TaskTool {
  websites('Websites', Icons.language_outlined),
  note('Note', Icons.sticky_note_2_outlined),
  style('Style', Icons.palette_outlined),
  fileLinks('File Links', Icons.attach_file_rounded);

  const TaskTool(this.label, this.icon);

  final String label;
  final IconData icon;

  bool hasContent(TaskDetails details) => switch (this) {
    websites => details.websites.isNotEmpty,
    note => details.note.isNotEmpty,
    style => details.style != TaskStyle.theme,
    fileLinks => details.fileLinks.isNotEmpty,
  };
}

Future<TaskDetails?> showTaskTool(
  BuildContext context,
  TaskTool tool,
  TaskDetails details,
) async {
  switch (tool) {
    case TaskTool.note:
      return showTaskNote(context, details);
    case TaskTool.style:
      final style = await _pickStyle(context, details.style);
      return style == null ? null : details.copyWith(style: style);
    case TaskTool.websites:
    case TaskTool.fileLinks:
      final websites = tool == TaskTool.websites;
      final links = await showDialog<List<String>>(
        context: context,
        builder: (_) => _TaskLinksDialog(
          tool: tool,
          links: websites ? details.websites : details.fileLinks,
        ),
      );
      if (links == null) {
        return null;
      }
      return websites
          ? details.copyWith(websites: links)
          : details.copyWith(fileLinks: links);
  }
}

Future<TaskStyle?> _pickStyle(BuildContext context, TaskStyle current) {
  var draft = current;
  return showDialog<TaskStyle>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Task Style'),
        scrollable: true,
        content: SizedBox(
          width: 300,
          child: RadioGroup<TaskStyle>(
            groupValue: draft,
            onChanged: (style) {
              if (style != null) {
                setState(() => draft = style);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final style in TaskStyle.values)
                  RadioListTile<TaskStyle>(
                    value: style,
                    title: Text(taskStylePreset(style)?.label ?? 'Use Theme'),
                    secondary: CircleAvatar(
                      radius: 9,
                      backgroundColor:
                          (taskStylePreset(style)?.colors ??
                                  AppColors.of(context))
                              .mainTaskFill,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft),
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
}

class _TaskLinksDialog extends StatefulWidget {
  const _TaskLinksDialog({required this.tool, required this.links});

  final TaskTool tool;
  final List<String> links;

  @override
  State<_TaskLinksDialog> createState() => _TaskLinksDialogState();
}

class _TaskLinksDialogState extends State<_TaskLinksDialog> {
  late final _links = widget.links.toList();
  String? _error;
  bool get _websites => widget.tool == TaskTool.websites;

  Future<void> _open(String link) async {
    final opened = await openTaskLink(link, website: _websites);
    if (mounted) {
      setState(() => _error = opened ? null : 'Could not open $link');
    }
  }

  Future<void> _editWebsite([int? index]) async {
    final original = index == null ? '' : _links[index];
    final form = GlobalKey<FormState>();
    var draft = original;
    final link = await showDialog<String>(
      context: context,
      builder: (context) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.pop(context, TaskDetails.parseWebsite(draft)!.toString());
          }
        }

        return AlertDialog(
          title: Text(index == null ? 'Add Website' : 'Edit Website'),
          content: SizedBox(
            width: 380,
            child: Form(
              key: form,
              child: TextFormField(
                initialValue: original,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Website URL',
                  hintText: 'https://example.com',
                ),
                validator: (value) =>
                    TaskDetails.parseWebsite(value ?? '') == null
                    ? 'Enter an HTTP or HTTPS address.'
                    : null,
                onChanged: (value) => draft = value,
                onFieldSubmitted: (_) => submit(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(index == null ? 'Add' : 'Update'),
            ),
          ],
        );
      },
    );
    if (mounted && link != null) {
      setState(() {
        _error = null;
        if (index != null) {
          _links[index] = link;
        } else if (!_links.contains(link)) {
          _links.add(link);
        }
      });
    }
  }

  Future<void> _addFiles() async {
    try {
      final files = await openFiles();
      if (mounted && files.isNotEmpty) {
        setState(() {
          _error = null;
          for (final file in files) {
            if (!_links.contains(file.path)) {
              _links.add(file.path);
            }
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the file picker.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.tool.label),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_links.isEmpty)
              Text(_websites ? 'No websites added.' : 'No file links added.'),
            for (var i = 0; i < _links.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Tooltip(
                  message: _links[i],
                  child: Text(
                    _links[i],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.open_in_new),
                      tooltip: 'Open link',
                      onPressed: () => _open(_links[i]),
                    ),
                    if (_websites)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Edit website',
                        onPressed: () => _editWebsite(i),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Remove link',
                      onPressed: () => setState(() {
                        _links.removeAt(i);
                        _error = null;
                      }),
                    ),
                  ],
                ),
              ),
            if (_error case final error?)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _websites ? _editWebsite : _addFiles,
              icon: const Icon(Icons.add),
              label: Text(_websites ? 'Add Website' : 'Add Files'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _links),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
