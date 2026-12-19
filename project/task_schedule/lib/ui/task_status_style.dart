import 'package:flutter/material.dart';

import '../app_language.dart';
import '../model/task_node.dart';
import 'app_palette.dart';

const taskStatusOptions = <TaskStatus?>[...TaskStatus.values, null];

String taskStatusLabel(TaskStatus? status) => status?.label ?? 'No Status';

extension TaskStatusStyle on TaskStatus {
  String get label => switch (this) {
    TaskStatus.notStarted => 'Not Started',
    TaskStatus.inProgress => 'In Progress',
    TaskStatus.completed => 'Completed',
    TaskStatus.failed => 'Failed',
  };

  Color get iconColor => switch (this) {
    TaskStatus.notStarted => const Color(0xFF6C7580),
    TaskStatus.inProgress => const Color(0xFFE8AA12),
    TaskStatus.completed => const Color(0xFF24AD68),
    TaskStatus.failed => const Color(0xFFE43143),
  };
}

class TaskStatusLabel extends StatelessWidget {
  const TaskStatusLabel(this.status, {super.key});

  final TaskStatus? status;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    mainAxisSize: MainAxisSize.min,
    children: [
      TaskStatusIcon(status),
      Text(context.tr(taskStatusLabel(status))),
    ],
  );
}

class TaskStatusIcon extends StatelessWidget {
  const TaskStatusIcon(this.status, {super.key});

  final TaskStatus? status;

  @override
  Widget build(BuildContext context) {
    final value = status;
    if (value == null) {
      return SizedBox.square(
        dimension: 18,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.of(context).icon, width: 2),
          ),
        ),
      );
    }
    return CustomPaint(
      size: const Size.square(18),
      painter: _StatusIcon(value),
    );
  }
}

class _StatusIcon extends CustomPainter {
  const _StatusIcon(this.status);

  final TaskStatus status;

  @override
  void paint(Canvas canvas, Size size) {
    paintTaskStatusIcon(canvas, size.center(Offset.zero), status);
  }

  @override
  bool shouldRepaint(covariant _StatusIcon oldDelegate) =>
      status != oldDelegate.status;
}

/// Task boxes and entries leave the icon area empty for unset statuses.
void paintTaskStatusIcon(Canvas canvas, Offset center, TaskStatus? status) {
  if (status == null) {
    return;
  }
  canvas.save();
  canvas.translate(center.dx, center.dy);
  final white = Paint()..color = Colors.white;
  canvas.drawCircle(Offset.zero, 8.5, Paint()..color = status.iconColor);
  canvas.drawCircle(
    Offset.zero,
    6.6,
    white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8,
  );
  white
    ..strokeWidth = 1.9
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  switch (status) {
    case TaskStatus.notStarted:
      canvas.drawLine(const Offset(-2.7, 0), const Offset(2.7, 0), white);
    case TaskStatus.inProgress:
      canvas.drawLine(const Offset(0, -3), const Offset(0, 0.7), white);
      canvas.drawCircle(
        const Offset(0, 3.1),
        0.95,
        white..style = PaintingStyle.fill,
      );
    case TaskStatus.completed:
      canvas.drawPath(
        Path()
          ..moveTo(-3.6, 0)
          ..lineTo(-1.1, 2.6)
          ..lineTo(3.8, -2.7),
        white,
      );
    case TaskStatus.failed:
      canvas.drawLine(const Offset(-2.8, -2.8), const Offset(2.8, 2.8), white);
      canvas.drawLine(const Offset(2.8, -2.8), const Offset(-2.8, 2.8), white);
  }
  canvas.restore();
}
