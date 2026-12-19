import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_document.dart';
import '../../model/task_node.dart';
import '../app_palette.dart';
import '../task_status_style.dart';

class TaskStatusSummary extends StatelessWidget {
  const TaskStatusSummary({
    super.key,
    required this.document,
    required this.taskTime,
    this.onStatusPressed,
  });

  final TaskDocument document;
  final ValueListenable<DateTime> taskTime;
  final ValueChanged<TaskStatus?>? onStatusPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime>(
    valueListenable: taskTime,
    builder: (context, now, _) => _buildCounts(context, now),
  );

  Widget _buildCounts(BuildContext context, DateTime now) {
    final counts = {for (final status in taskStatusOptions) status: 0};
    void count(TaskNode task, TaskTimeRange effectiveTimeRange) {
      final status = task.effectiveStatusAt(
        now,
        effectiveTimeRange: effectiveTimeRange,
      );
      counts[status] = counts[status]! + 1;
    }

    void countTree(TaskNode task, TaskTimeRange inherited) {
      final range = task.timeRange.withFallback(inherited);
      count(task, range);
      for (final child in task.children) {
        countTree(child, range);
      }
    }

    countTree(document.mainTask, const TaskTimeRange());
    // Dependency previews show only the root of each separate task tree.
    for (final dependency in document.dependencies) {
      count(dependency.mainTask, dependency.mainTask.timeRange);
    }

    final colors = AppColors.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topRight,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.chrome,
            border: Border.all(color: colors.toolbarBorder),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                for (final status in taskStatusOptions)
                  Tooltip(
                    message: context.tr(taskStatusLabel(status)),
                    child: InkWell(
                      onTap: onStatusPressed == null
                          ? null
                          : () => onStatusPressed!(status),
                      child: Semantics(
                        button: onStatusPressed != null,
                        label:
                            '${context.tr(taskStatusLabel(status))}: ${counts[status]}',
                        excludeSemantics: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            TaskStatusIcon(status),
                            Text(
                              '${counts[status]}',
                              style: TextStyle(
                                color: colors.entryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
