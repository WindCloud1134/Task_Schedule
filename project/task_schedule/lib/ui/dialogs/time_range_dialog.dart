/// Dialog for editing a task's start and end time.
library;

import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_node.dart';

/// Shows the time editor for [node] and returns the new window, or null when
/// the dialog was dismissed.
Future<TaskTimeRange?> showTimeRangeDialog(
  BuildContext context, {
  required TaskNode node,
  String? Function(TaskTimeRange range)? validate,
}) {
  return showDialog<TaskTimeRange>(
    context: context,
    builder: (context) => _TimeRangeDialog(node: node, validate: validate),
  );
}

class _TimeRangeDialog extends StatefulWidget {
  const _TimeRangeDialog({required this.node, required this.validate});

  final TaskNode node;
  final String? Function(TaskTimeRange range)? validate;

  @override
  State<_TimeRangeDialog> createState() => _TimeRangeDialogState();
}

typedef _TimeSelection = ({DateTime date, int? hour, int? minute});

class _TimeRangeDialogState extends State<_TimeRangeDialog> {
  _TimeSelection? _start;
  _TimeSelection? _end;
  String? _error;

  @override
  void initState() {
    super.initState();
    final range = widget.node.timeRange;
    if (range.isSet) {
      _start = _selection(range.start, range.startPrecision);
      _end = _selection(range.end, range.endPrecision);
    } else {
      _start = _end = _systemTime();
    }
  }

  _TimeSelection _systemTime() {
    final now = DateTime.now();
    return (date: now, hour: now.hour, minute: now.minute);
  }

  _TimeSelection? _selection(DateTime? date, TaskTimePrecision precision) =>
      date == null
      ? null
      : (
          date: date,
          hour: precision == TaskTimePrecision.date ? null : date.hour,
          minute: precision == TaskTimePrecision.minute ? date.minute : null,
        );

  /// Picks a date with the calendar, keeping the current time of day.
  Future<void> _pickDate({required bool isStart}) async {
    final current = (isStart ? _start : _end) ?? _systemTime();
    final initial = current.date;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, initial.month, initial.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2000, 12, 31),
      helpText: isStart ? context.tr('Start date') : context.tr('End date'),
    );
    if (picked == null || !mounted) {
      return;
    }
    _updateEnd(isStart, (
      date: picked,
      hour: current.hour,
      minute: current.minute,
    ));
  }

  void _updateEnd(bool isStart, _TimeSelection? value) {
    setState(() {
      if (isStart) {
        _start = value;
      } else {
        _end = value;
      }
      _error = null;
    });
  }

  void _submit() {
    DateTime? stamp(_TimeSelection? value) => value == null
        ? null
        : DateTime(
            2000,
            value.date.month,
            value.date.day,
            value.hour ?? 0,
            value.minute ?? 0,
          );
    TaskTimePrecision precision(_TimeSelection? value) {
      if (value?.minute != null) {
        return TaskTimePrecision.minute;
      }
      return value?.hour == null
          ? TaskTimePrecision.date
          : TaskTimePrecision.hour;
    }

    final range = TaskTimeRange(
      start: stamp(_start),
      end: stamp(_end),
      startPrecision: precision(_start),
      endPrecision: precision(_end),
    );
    final error = widget.validate?.call(range);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(range);
  }

  void _clear() {
    Navigator.of(context).pop(const TaskTimeRange());
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(context.tr('Task time'), style: TextStyle(fontSize: 16)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.tr(
              'Pick a date for each end. Hours and minutes are optional.',
            ),
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          _endEditor(context.tr('Start'), isStart: true),
          const SizedBox(height: 10),
          _endEditor(context.tr('End'), isStart: false),
          if (_error case final error?) ...<Widget>[
            const SizedBox(height: 10),
            SizedBox(
              width: 384,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  context.language.errorMessage(error),
                  style: TextStyle(color: colors.error),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(onPressed: _clear, child: Text(context.tr('Clear'))),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _submit, child: Text(context.tr('OK'))),
      ],
    );
  }

  Widget _endEditor(String label, {required bool isStart}) {
    final value = isStart ? _start : _end;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 48,
          child: Text(label, style: const TextStyle(fontSize: 13)),
        ),
        SizedBox(
          width: 132,
          child: OutlinedButton(
            onPressed: () => _pickDate(isStart: isStart),
            child: Text(
              value == null
                  ? context.tr('Pick date')
                  : '${value.date.month}/${value.date.day}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _timeDropdown(
          value: value?.hour,
          count: 24,
          hint: 'HH',
          onChanged: value == null
              ? null
              : (hour) => _updateEnd(isStart, (
                  date: value.date,
                  hour: hour,
                  minute: hour == null ? null : value.minute,
                )),
        ),
        const Text(' : ', style: TextStyle(fontSize: 13)),
        _timeDropdown(
          value: value?.minute,
          count: 60,
          hint: 'mm',
          onChanged: value == null || value.hour == null
              ? null
              : (minute) => _updateEnd(isStart, (
                  date: value.date,
                  hour: value.hour,
                  minute: minute,
                )),
        ),
        if (value != null) ...<Widget>[
          const SizedBox(width: 4),
          IconButton(
            tooltip: context.isChinese
                ? '清除$label时间'
                : 'Clear ${label.toLowerCase()}',
            iconSize: 16,
            onPressed: () => _updateEnd(isStart, null),
            icon: const Icon(Icons.close),
          ),
        ],
      ],
    );
  }

  Widget _timeDropdown({
    required int? value,
    required int count,
    required String hint,
    required ValueChanged<int?>? onChanged,
  }) {
    const unset = -1;
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 92,
      child: DropdownButtonFormField<int>(
        initialValue: onChanged == null ? null : value ?? unset,
        isDense: true,
        isExpanded: true,
        style: TextStyle(fontSize: 13, color: colors.onSurface),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 8,
          ),
        ),
        items: <DropdownMenuItem<int>>[
          DropdownMenuItem(
            value: unset,
            child: Text(
              '$hint –',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (var v = 0; v < count; v++)
            DropdownMenuItem<int>(
              value: v,
              child: Text(v.toString().padLeft(2, '0')),
            ),
        ],
        onChanged: onChanged == null
            ? null
            : (picked) => onChanged(picked == unset ? null : picked),
      ),
    );
  }
}
