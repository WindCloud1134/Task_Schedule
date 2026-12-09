import 'package:flutter/material.dart';

import '../../model/task_node.dart';
import '../task_status_style.dart';

typedef TaskStatusChange = ({
  TaskStatus? status,
  TaskStatusScope scope,
  bool followTime,
});

Future<TaskStatusChange?> showTaskStatusDialog(
  BuildContext context,
  TaskNode node,
) {
  var selected = node.status?.index ?? -1;
  var scope = node.statusScope ?? TaskStatusScope.taskOnly;
  var followTime = node.statusFollowsTime;
  return showDialog<TaskStatusChange>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Set Task Status'),
      scrollable: true,
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            DropdownButtonFormField<int>(
              initialValue: selected,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                const DropdownMenuItem(value: -1, child: Text('No Status')),
                for (final status in TaskStatus.values)
                  DropdownMenuItem(
                    value: status.index,
                    child: Row(
                      spacing: 8,
                      mainAxisSize: MainAxisSize.min,
                      children: [TaskStatusIcon(status), Text(status.label)],
                    ),
                  ),
              ],
              onChanged: (value) => selected = value ?? -1,
            ),
            FormField<bool>(
              initialValue: followTime,
              builder: (field) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Follow Task Time'),
                value: field.value ?? false,
                onChanged: (value) {
                  followTime = value ?? false;
                  field.didChange(followTime);
                },
              ),
            ),
            DropdownButtonFormField<TaskStatusScope>(
              isExpanded: true,
              initialValue: scope,
              decoration: const InputDecoration(labelText: 'Apply To'),
              items: const [
                DropdownMenuItem(
                  value: TaskStatusScope.taskOnly,
                  child: Text('This Task Only'),
                ),
                DropdownMenuItem(
                  value: TaskStatusScope.directChildren,
                  child: Text('This Task and Direct Subtasks'),
                ),
                DropdownMenuItem(
                  value: TaskStatusScope.allDescendants,
                  child: Text('This Task and All Descendants'),
                ),
              ],
              onChanged: (value) => scope = value ?? TaskStatusScope.taskOnly,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            status: selected < 0 ? null : TaskStatus.values[selected],
            scope: scope,
            followTime: followTime,
          )),
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}
