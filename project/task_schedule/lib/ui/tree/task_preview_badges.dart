import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../model/task_details.dart';
import '../../model/task_node.dart';
import '../app_palette.dart';
import '../dialogs/task_details_dialog.dart';
import '../dialogs/task_preview.dart';
import 'outline_layout.dart';

typedef _HoveredTask = ({String id, bool isEntry});
typedef _TaskTarget = ({TaskNode node, Rect rect, bool isEntry});

class TaskPreviewBadges extends StatefulWidget {
  const TaskPreviewBadges({
    super.key,
    required this.layout,
    required this.selectedId,
    required this.toolbarRect,
    required this.bounds,
    required this.viewport,
    required this.zoom,
    required this.horizontal,
    required this.vertical,
    required this.enabled,
    required this.onDetailsChanged,
    required this.child,
  });

  static const _tools = [TaskTool.websites, TaskTool.note, TaskTool.fileLinks];
  static const _buttonExtent = 22.0;
  static const _gap = 5.0;
  static const _topInset = 10.0;

  static bool hasContents(TaskDetails details) =>
      _tools.any((tool) => tool.hasContent(details));

  final OutlineLayout layout;
  final String? selectedId;
  final Rect? toolbarRect;
  final Rect bounds;
  final Size viewport;
  final double zoom;
  final ScrollController horizontal;
  final ScrollController vertical;
  final bool enabled;
  final void Function(String id, TaskDetails details) onDetailsChanged;
  final Widget child;

  @override
  State<TaskPreviewBadges> createState() => _TaskPreviewBadgesState();
}

class _TaskPreviewBadgesState extends State<TaskPreviewBadges> {
  _HoveredTask? _hovered;

  Offset get _scroll => Offset(
    widget.horizontal.hasClients ? widget.horizontal.offset : 0,
    widget.vertical.hasClients ? widget.vertical.offset : 0,
  );

  @override
  void didUpdateWidget(TaskPreviewBadges oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled ||
        widget.layout.boxes.first.id != oldWidget.layout.boxes.first.id) {
      _hovered = null;
    }
  }

  _TaskTarget? _hoveredTarget() {
    final hovered = _hovered;
    if (hovered == null || hovered.id == widget.selectedId) {
      return null;
    }
    final id = hovered.id;
    if (hovered.isEntry) {
      final entry = widget.layout.entriesById[id];
      return entry == null
          ? null
          : (node: entry.node, rect: entry.rect, isEntry: true);
    }
    if (widget.layout.boxesById[id] case final box?) {
      return (node: box.node, rect: box.rect, isEntry: false);
    }
    for (final preview in widget.layout.dependencies) {
      if (preview.node.id == id) {
        return (node: preview.node, rect: preview.rect, isEntry: false);
      }
    }
    return null;
  }

  Rect _screenRect(Rect task) =>
      ((task.topLeft - widget.bounds.topLeft) * widget.zoom - _scroll) &
      (task.size * widget.zoom);

  Rect? _badgeRect(_TaskTarget target, int count) {
    const gap = TaskPreviewBadges._gap;
    const width = TaskPreviewBadges._buttonExtent;
    final height = width * count;
    final anchor = _screenRect(target.rect);
    final viewport = widget.viewport;
    if (count == 0 ||
        !anchor.overlaps(Offset.zero & viewport) ||
        viewport.width < width + gap * 2 ||
        viewport.height < height + gap * 2) {
      return null;
    }
    final top = target.isEntry
        ? anchor.center.dy - height / 2
        : anchor.top + TaskPreviewBadges._topInset;
    final badges = Rect.fromLTWH(
      (anchor.left - width - gap).clamp(gap, viewport.width - width - gap),
      top.clamp(gap, viewport.height - height - gap),
      width,
      height,
    );
    // Keep previews clear of the fixed toolbar when the canvas scrolls.
    final toolbar = widget.toolbarRect;
    if (toolbar == null || !badges.overlaps(toolbar)) return badges;
    final right = Rect.fromLTWH(
      (anchor.right + gap).clamp(gap, viewport.width - width - gap),
      badges.top,
      width,
      height,
    );
    return right.overlaps(toolbar) ? null : right;
  }

  void _setHover(_HoveredTask? target) {
    if (mounted && _hovered != target) {
      setState(() => _hovered = target);
    }
  }

  void _hoverAt(Offset point) {
    if (_hoveredTarget() case final target?) {
      final count = TaskPreviewBadges._tools
          .where((tool) => tool.hasContent(target.node.details))
          .length;
      final badges = _badgeRect(target, count);
      if (badges != null) {
        // Keep short badge strips reachable from either edge of the entry.
        final anchor = _screenRect(target.rect);
        final onRight = badges.center.dx > anchor.center.dx;
        final inEntryGap =
            target.isEntry &&
            Rect.fromLTRB(
              onRight ? anchor.right : badges.left,
              anchor.top,
              onRight ? badges.right : anchor.left,
              anchor.bottom,
            ).contains(point);
        if (inEntryGap ||
            badges.inflate(TaskPreviewBadges._gap).contains(point)) {
          return;
        }
      }
    }
    final local = widget.bounds.topLeft + (point + _scroll) / widget.zoom;
    for (final box in widget.layout.boxes) {
      if (box.rect.contains(local)) {
        for (final entry in box.entries) {
          if (entry.rect.contains(local) &&
              (entry.id == widget.selectedId ||
                  TaskPreviewBadges.hasContents(entry.node.details))) {
            _setHover((id: entry.id, isEntry: true));
            return;
          }
        }
        _setHover(
          TaskPreviewBadges.hasContents(box.node.details)
              ? (id: box.id, isEntry: false)
              : null,
        );
        return;
      }
    }
    for (final preview in widget.layout.dependencies) {
      if (preview.rect.contains(local)) {
        _setHover(
          TaskPreviewBadges.hasContents(preview.node.details)
              ? (id: preview.node.id, isEntry: false)
              : null,
        );
        return;
      }
    }
    _setHover(null);
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.enabled ? _hoveredTarget() : null;
    final tools = target == null
        ? const <TaskTool>[]
        : [
            for (final tool in TaskPreviewBadges._tools)
              if (tool.hasContent(target.node.details)) tool,
          ];
    return MouseRegion(
      onEnter: widget.enabled ? (event) => _hoverAt(event.localPosition) : null,
      onHover: widget.enabled ? (event) => _hoverAt(event.localPosition) : null,
      onExit: (_) => _setHover(null),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (target != null && tools.isNotEmpty)
            ListenableBuilder(
              listenable: Listenable.merge([
                widget.horizontal,
                widget.vertical,
              ]),
              child: _badgeStrip(context, target.node, tools),
              builder: (context, child) {
                final rect = _badgeRect(target, tools.length);
                return Stack(
                  children: [
                    if (rect != null)
                      Positioned.fromRect(rect: rect, child: child!),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _badgeStrip(
    BuildContext context,
    TaskNode node,
    List<TaskTool> tools,
  ) {
    final details = node.details;
    final onChanged = widget.onDetailsChanged;
    final colors =
        taskStylePreset(details.style)?.colors ?? AppColors.of(context);
    return Material(
      color: colors.entryFill,
      elevation: 2,
      shadowColor: colors.shadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: colors.boxBorder),
      ),
      child: Column(
        children: [
          for (final tool in tools)
            SizedBox.square(
              dimension: TaskPreviewBadges._buttonExtent,
              child: Builder(
                builder: (context) => IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 14,
                  color: colors.selection,
                  tooltip: context.isChinese
                      ? '预览${context.tr(tool.label)}'
                      : 'Preview ${tool.label}',
                  icon: Icon(tool.icon),
                  onPressed: () => showTaskPreview(
                    context,
                    tool,
                    details,
                    (updated) => onChanged(node.id, updated),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
