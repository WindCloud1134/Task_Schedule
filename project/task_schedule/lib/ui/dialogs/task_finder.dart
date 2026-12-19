import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_document.dart';
import '../../model/task_node.dart';
import '../task_status_style.dart';

typedef TaskMatch = ({TaskDocument tree, String id, String title, String path});

Future<TaskMatch?> showTaskFinder(
  BuildContext context,
  TaskDocument document, {
  ({TaskStatus? status})? statusFilter,
}) {
  final matches = <TaskMatch>[];
  final now = DateTime.now();

  void visitNode(
    TaskDocument tree,
    TaskNode node,
    String path,
    TaskTimeRange inherited,
  ) {
    final range = node.timeRange.withFallback(inherited);
    if (statusFilter == null ||
        node.effectiveStatusAt(now, effectiveTimeRange: range) ==
            statusFilter.status) {
      matches.add((tree: tree, id: node.id, title: node.title, path: path));
    }
    final childPath = path.isEmpty ? node.title : '$path / ${node.title}';
    for (final child in node.children) {
      visitNode(tree, child, childPath, range);
    }
  }

  void visitTree(TaskDocument tree, String path) {
    visitNode(tree, tree.mainTask, path, const TaskTimeRange());
    for (final related in tree.dependencies) {
      visitTree(
        related,
        path.isEmpty ? tree.mainTask.title : '$path / ${tree.mainTask.title}',
      );
    }
  }

  if (statusFilter == null) {
    visitTree(document, '');
  } else {
    visitNode(document, document.mainTask, '', const TaskTimeRange());
    // The canvas tally includes the active subtree and visible RelTask roots.
    for (final related in document.dependencies) {
      final node = related.mainTask;
      if (node.effectiveStatusAt(now, effectiveTimeRange: node.timeRange) ==
          statusFilter.status) {
        matches.add((
          tree: related,
          id: node.id,
          title: node.title,
          path: document.mainTask.title,
        ));
      }
    }
  }

  var query = '';
  return showDialog<TaskMatch>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final results = matches
            .where((result) => result.title.toLowerCase().contains(query))
            .toList(growable: false);
        void open(TaskMatch match) => Navigator.of(context).pop(match);
        return AlertDialog(
          title: statusFilter == null
              ? Text(context.tr('Find Task'))
              : TaskStatusLabel(statusFilter.status),
          content: SizedBox(
            width: 480,
            height: 360,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: context.tr('Search task titles'),
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                  onSubmitted: (_) {
                    if (results.isNotEmpty) open(results.first);
                  },
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: results.isEmpty
                      ? Center(child: Text(context.tr('No matching tasks')))
                      : ListView.builder(
                          itemCount: results.length,
                          itemBuilder: (context, index) {
                            final result = results[index];
                            return ListTile(
                              title: Text(result.title),
                              subtitle: result.path.isEmpty
                                  ? null
                                  : Text(result.path),
                              onTap: () => open(result),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.tr('Close')),
            ),
          ],
        );
      },
    ),
  );
}
