import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app_language.dart';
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
        title: Text(context.tr('Task Style')),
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
                    title: Text(
                      context.tr(taskStylePreset(style)?.label ?? 'Use Theme'),
                    ),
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
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft),
            child: Text(context.tr('Apply')),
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
      setState(
        () => _error = opened
            ? null
            : context.isChinese
            ? '无法打开 $link'
            : 'Could not open $link',
      );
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
          title: Text(
            index == null
                ? context.tr('Add Website')
                : context.tr('Edit Website'),
          ),
          content: SizedBox(
            width: 380,
            child: Form(
              key: form,
              child: TextFormField(
                initialValue: original,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: context.tr('Website URL'),
                  hintText: 'https://example.com',
                ),
                validator: (value) =>
                    TaskDetails.parseWebsite(value ?? '') == null
                    ? context.tr('Enter an HTTP or HTTPS address.')
                    : null,
                onChanged: (value) => draft = value,
                onFieldSubmitted: (_) => submit(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(
                index == null ? context.tr('Add') : context.tr('Update'),
              ),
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

  Future<void> _addFiles() => _pickLocalLinks(
    () async => (await openFiles()).map((file) => file.path),
    context.tr('Could not open the file picker.'),
  );

  Future<void> _addFolder() => _pickLocalLinks(() async {
    final folder = await getDirectoryPath();
    return [?folder];
  }, context.tr('Could not open the folder picker.'));

  Future<void> _pickLocalLinks(
    Future<Iterable<String>> Function() pick,
    String error,
  ) async {
    try {
      final paths = await pick();
      if (!mounted || paths.isEmpty) return;
      setState(() {
        _error = null;
        for (final path in paths) {
          if (!_links.contains(path)) _links.add(path);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr(widget.tool.label)),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_links.isEmpty)
              Text(
                _websites
                    ? context.tr('No websites added.')
                    : context.tr('No file links added.'),
              ),
            for (var i = 0; i < _links.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: _websites ? null : () => _open(_links[i]),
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
                      tooltip: context.tr('Open link'),
                      onPressed: () => _open(_links[i]),
                    ),
                    if (_websites)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: context.tr('Edit website'),
                        onPressed: () => _editWebsite(i),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Remove link'),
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
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: _websites ? _editWebsite : _addFiles,
                  icon: const Icon(Icons.add),
                  label: Text(
                    _websites
                        ? context.tr('Add Website')
                        : context.tr('Add Files'),
                  ),
                ),
                if (!_websites)
                  TextButton.icon(
                    onPressed: _addFolder,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: Text(context.tr('Add Folder')),
                  ),
              ],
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
          onPressed: () => Navigator.pop(context, _links),
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}
