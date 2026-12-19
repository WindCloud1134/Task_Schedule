/// The interactive outline canvas: hit testing, selection, inline title
/// editing, collapse toggles, drag reordering and the context menu.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode, lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app_language.dart';
import '../../model/task_document.dart';
import '../../model/task_node.dart';
import '../../services/task_export.dart';
import '../../state/document_session.dart';
import '../../state/shortcut_preferences.dart';
import '../../state/workspace_controller.dart';
import '../app_palette.dart';
import '../app_theme.dart';
import '../dialogs/task_details_dialog.dart';
import '../dialogs/task_status_dialog.dart';
import '../dialogs/time_range_dialog.dart';
import '../layout_preferences.dart';
import 'canvas_pan_cursor.dart';
import 'outline_layout.dart';
import 'outline_painter.dart';
import 'task_preview_badges.dart';
import 'task_status_picker.dart';
import 'task_status_summary.dart';
import 'zoom_control.dart';

/// Callback used to lay out text the same way the painter will.
///
/// The style must match the painter's exactly (family and weight); a mismatched
/// style makes measured and painted widths disagree, which clips wrapped titles
/// with an ellipsis.
double measureWithCanvas(String text, double fontSize, {bool bold = false}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: fontSize,
        fontFamily: AppTypography.family,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Scroll offset that presents [target] in the middle of [viewport] along
/// [axis].
///
/// When the target is taller (or wider) than the viewport, centring would push
/// both ends off screen — for the main task that hides its header and the first
/// entries. In that case the target is aligned to the start of the viewport
/// instead, so the title and the leading rows stay visible and the rest is
/// reachable by scrolling.
///
/// Layout coordinates and scroll offsets share an origin, so the centred offset
/// is simply the delta between the two centres. The result may be negative or
/// past the maximum extent; callers clamp it to the scroll range, which pins a
/// target near an edge to that edge.
double scrollOffsetToCentre(Rect target, Size viewport, Axis axis) {
  final targetStart = axis == Axis.horizontal ? target.left : target.top;
  final targetSize = axis == Axis.horizontal ? target.width : target.height;
  final viewportSize = axis == Axis.horizontal
      ? viewport.width
      : viewport.height;

  if (targetSize > viewportSize) {
    // Leading edge to the leading edge of the viewport.
    return targetStart;
  }
  final targetCentre = axis == Axis.horizontal
      ? target.center.dx
      : target.center.dy;
  return targetCentre - viewportSize / 2;
}

typedef _ToolbarTarget = ({TaskNode node, Rect rect, Rect title, bool isEntry});

/// Draws and drives one document's outline.
class OutlineCanvas extends StatefulWidget {
  const OutlineCanvas({
    super.key,
    required this.session,
    required this.mouseShortcut,
    required this.onMouseShortcut,
    this.layoutSettings = LayoutPreferences.defaults,
    this.hideEmptyCounts = true,
    this.onStatusPressed,
  });

  final DocumentSession session;
  final AppCommand? Function(int buttons) mouseShortcut;
  final void Function(AppCommand command, String? taskId) onMouseShortcut;
  final TaskLayoutSettings layoutSettings;
  final bool hideEmptyCounts;
  final ValueChanged<TaskStatus?>? onStatusPressed;

  @override
  OutlineCanvasState createState() => OutlineCanvasState();
}

class OutlineCanvasState extends State<OutlineCanvas>
    with SingleTickerProviderStateMixin {
  static const _panMarginFraction = 0.25;
  static const _zoomDuration = Duration(milliseconds: 145);
  static const _focusDuration = Duration(milliseconds: 220);

  OutlineLayout? _layout;
  AppLanguage _language = AppLanguage.english;
  String? _layoutSignature;

  final _hover = ValueNotifier<String?>(null);
  final _taskTime = ValueNotifier(DateTime.now());
  Timer? _taskTimeTimer;
  final _textCache = OutlineTextCache();
  String? _dragId;
  String? _dropTargetId;
  bool? _dropBefore;

  Offset? _dragStartLocal;
  Offset _dragOrigin = Offset.zero;
  Offset _dragCanvasOrigin = Offset.zero;
  OutlineEntry? _grabbedEntry;
  final _dragOffset = ValueNotifier(Offset.zero);
  bool _dragging = false;
  bool _panning = false;
  Offset? _pendingPanOrigin;

  final FocusNode _focusNode = FocusNode(debugLabel: 'outline');
  final _toolFocus = {
    for (final tool in TaskTool.values) tool: FocusNode(debugLabel: tool.label),
  };
  final TextEditingController _editController = TextEditingController();
  final FocusNode _editFocus = FocusNode(debugLabel: 'outline-edit');
  Rect? _editRect;
  String? _editingId;
  // An expanded task can be selected on its box or in its parent's entry.
  String? _selectedBoxId;
  ({String id, bool fromBox, bool dependency})? _lastTitleTap;

  /// Whether the current edit started on a box header rather than a row.
  ///
  /// Box headers are drawn bold, rows are not, so the editor has to match.
  bool _editingBoxHeader = false;
  String? _editingOriginal;
  bool _committing = false;

  final _horizontal = _CanvasScrollController();
  final _vertical = _CanvasScrollController();
  late final AnimationController _viewAnimation;
  late double _zoomTarget;
  late double _zoomFrom;
  // Draw the current frame's scale. The session records the requested scale.
  late double _zoom;
  bool get _showMetadata => _zoom >= 0.65;
  ({Offset viewportPoint, Offset layoutPoint, bool usePanMargins})? _zoomAnchor;

  /// Leading offset applied to the drawing so a task can be centred near a
  /// canvas edge. Updated on every build.
  Offset _contentPadding = Offset.zero;
  ({OutlineLayout layout, Offset mainOrigin})? _layoutView;
  ({String id, double top})? _addedChildAnchor;
  double _extraCanvasTop = 0;
  double _extraCanvasBottom = 0;
  String? _anchoredNewChildId;
  bool _hasPanMargins = false;
  // With no task ID, the origin is a fixed allowance for the interrupted view.
  ({Offset from, String? taskId})? _focusView;

  @override
  void initState() {
    super.initState();
    _zoom = _zoomFrom = _zoomTarget = widget.session.zoom;
    _viewAnimation = AnimationController(vsync: this, value: 1)
      ..addListener(_alignViewFrame);
    widget.session.addListener(_onSessionChanged);
    PaintingBinding.instance.systemFonts.addListener(_onSystemFontsChanged);
    _editFocus.addListener(_onEditFocusChanged);
    // Handle title-editing keys even when EditableText consumes them before
    // they reach the canvas focus node.
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    _scheduleInitialFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = context.language;
    if (_language != language) {
      _language = language;
      _layoutSignature = null;
    }
  }

  @override
  void didUpdateWidget(OutlineCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layoutSettings != oldWidget.layoutSettings) {
      _layoutSignature = null;
    }
    if (!identical(oldWidget.session, widget.session)) {
      _rememberCanvasCenter(oldWidget.session);
      oldWidget.session.removeListener(_onSessionChanged);
      widget.session.addListener(_onSessionChanged);
      oldWidget.session.editing = false;
      _editingId = null;
      _selectedBoxId = null;
      _lastTitleTap = null;
      _editRect = null;
      _editingOriginal = null;
      _editingBoxHeader = false;
      _editFocus.unfocus();
      _hover.value = null;
      _textCache.clear();
      _focusView = null;
      _layoutView = null;
      _addedChildAnchor = null;
      _extraCanvasTop = 0;
      _extraCanvasBottom = 0;
      _anchoredNewChildId = null;
      _panning = false;
      _dragId = null;
      _dropTargetId = null;
      _dropBefore = null;
      _dragging = false;
      _grabbedEntry = null;
      _dragOffset.value = Offset.zero;
      _hasPanMargins = false;
      _pendingPanOrigin = null;
      _snapZoom(widget.session.zoom);
      _scheduleInitialFocus();
    }
  }

  /// Runs the initial focus once the current frame has laid the canvas out, so
  /// the scroll controllers have their extents.
  void _scheduleInitialFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (!restoreCanvasCenter()) _focusMainTaskIfPending();
      if (!widget.session.editing && ModalRoute.isCurrentOf(context) == true) {
        _focusNode.requestFocus();
      }
    });
  }

  /// Handles the title editor's submit and cancel keys.
  bool _handleGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent || _editingId == null || !_editFocus.hasFocus) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _cancelEditing();
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final value = _editController.value;
      if (value.isComposingRangeValid && !value.composing.isCollapsed) {
        return false;
      }
      commitTitleEdit();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    PaintingBinding.instance.systemFonts.removeListener(_onSystemFontsChanged);
    widget.session.removeListener(_onSessionChanged);
    _focusNode.dispose();
    for (final focus in _toolFocus.values) {
      focus.dispose();
    }
    _editController.dispose();
    _editFocus.dispose();
    _hover.dispose();
    _dragOffset.dispose();
    _taskTimeTimer?.cancel();
    _taskTime.dispose();
    _textCache.clear();
    _viewAnimation.dispose();
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  void _onSystemFontsChanged() {
    _textCache.clear();
    setState(() => _layoutSignature = null);
  }

  void _onSessionChanged() {
    if (!mounted) {
      return;
    }
    if (widget.session.zoom != _zoomTarget) {
      _snapZoom(widget.session.zoom);
    }
    if (widget.session.editing && !_editFocus.hasFocus && !_committing) {
      final id = widget.session.selectedId;
      if (id != null) {
        _beginEditing(
          id,
          widget.session.document.locate(id)?.node.title ?? '',
          fromBox: id == _selectedBoxId,
        );
      }
    } else if (!widget.session.editing && _editFocus.hasFocus) {
      _cancelEditing();
    }
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Initial focus
  // ---------------------------------------------------------------------------

  /// Scrolls so the main task box is centred in the viewport.
  ///
  /// Called once per document, after the first frame, when the scroll views
  /// have their extents. A document whose content fits entirely stays at the
  /// origin: the layout is already anchored to the top-left padding, and
  /// scrolling a non-overflowing canvas would only misalign it.
  void _focusMainTaskIfPending() {
    final session = widget.session;
    if (!session.pendingInitialFocus) {
      return;
    }
    if (!_horizontal.hasClients || !_vertical.hasClients) {
      return;
    }
    // Consume only once the scroll positions are actually available.
    session.consumeInitialFocus();

    final layout = _ensureLayout();
    final mainBox = layout.boxesById[session.document.mainTask.id];
    if (mainBox == null) {
      return;
    }
    final viewport = _viewportSize();
    if (viewport == null) {
      return;
    }
    _centerOn(mainBox.rect, viewport);
  }

  /// Scrolls both axes so [target] sits in the middle of [viewport].
  void _centerOn(Rect target, Size viewport) {
    final horizontal = _horizontal.position;
    final vertical = _vertical.position;

    if (horizontal.maxScrollExtent > 0) {
      _horizontal.jumpTo(
        scrollOffsetToCentre(
          target,
          viewport,
          Axis.horizontal,
        ).clamp(horizontal.minScrollExtent, horizontal.maxScrollExtent),
      );
    }
    if (vertical.maxScrollExtent > 0) {
      _vertical.jumpTo(
        scrollOffsetToCentre(
          target,
          viewport,
          Axis.vertical,
        ).clamp(vertical.minScrollExtent, vertical.maxScrollExtent),
      );
    }
  }

  void revealTask(String id) {
    final document = widget.session.document;
    final workspace = context.read<WorkspaceController>();
    var parent = document.locate(id)?.parent;
    while (parent != null) {
      if (parent.collapsed) workspace.setCollapsedInActive(parent.id, false);
      parent = document.locate(parent.id)?.parent;
    }
    focusTaskBox(id);
  }

  void rememberCanvasCenter() => _rememberCanvasCenter(widget.session);

  bool restoreCanvasCenter() {
    final center = widget.session.canvasCenter;
    if (center == null || _viewportSize() == null) return false;
    widget.session.consumeInitialFocus();
    _centerCanvasAt(center);
    return true;
  }

  void _rememberCanvasCenter(DocumentSession session) {
    final viewport = _viewportSize();
    if (viewport == null) return;
    final scroll = Offset(_horizontal.offset, _vertical.offset);
    session.canvasCenter = _layoutPoint(viewport.center(Offset.zero) + scroll);
  }

  void _centerCanvasAt(Offset center) {
    final viewport = _viewportSize();
    if (viewport == null) return;
    _focusView = (from: center, taskId: null);
    _zoomAnchor = (
      viewportPoint: viewport.center(Offset.zero),
      layoutPoint: center,
      usePanMargins: false,
    );
    _alignViewFrame();
    setState(() {});
  }

  List<int> exportSvg() =>
      encodeTaskSvg(_ensureLayout(), AppColors.of(context));

  void fitCanvas() {
    final viewport = _viewportSize();
    if (viewport == null) return;
    final layout = _ensureLayout();
    final zoom = math
        .min(
          math.max(1.0, viewport.width - 64) / layout.size.width,
          math.max(1.0, viewport.height - 104) / layout.size.height,
        )
        .clamp(DocumentSession.minZoom, 1.0);
    final center = layout.size.center(Offset.zero);
    _focusView = (from: center, taskId: null);
    _hasPanMargins = false;
    _zoomAnchor = (
      viewportPoint: viewport.center(Offset.zero),
      layoutPoint: center,
      usePanMargins: false,
    );
    _animateViewTo(zoom, _focusDuration, Curves.easeInOutCubic);
    _alignViewFrame();
    setState(() {});
  }

  /// Expands a task's box if needed and centres it at actual size.
  void focusTaskBox(String id) {
    final session = widget.session;
    final node = session.document.locate(id)?.node;
    final viewport = _viewportSize();
    if (node == null || viewport == null) {
      return;
    }
    final scroll = Offset(_horizontal.offset, _vertical.offset);
    var from = _layoutPoint(viewport.center(Offset.zero) + scroll);
    if (node.collapsed) {
      final oldEntry = _ensureLayout().entriesById[id];
      context.read<WorkspaceController>().setCollapsedInActive(id, false);
      final newEntry = _ensureLayout().entriesById[id];
      if (oldEntry != null && newEntry != null) {
        // Expanding can shift the layout origin. Keep the clicked row in place
        // at the start of the transition before moving to the expanded box.
        from += newEntry.rect.center - oldEntry.rect.center;
      }
    }
    _select(id, fromBox: true);
    _zoomAnchor = null;
    _focusView = (from: from, taskId: id);
    _panning = false;
    _hasPanMargins = false;
    _pendingPanOrigin = null;
    _animateViewTo(1.0, _focusDuration, Curves.easeInOutCubic);
  }

  // ---------------------------------------------------------------------------
  // Zoom
  // ---------------------------------------------------------------------------

  /// Changes zoom by a step, including any steps still being animated.
  void zoomBy(double factor) => zoomTo(widget.session.zoom * factor);

  /// Animates to [target], using the viewport centre unless supplied a pointer.
  void zoomTo(double target, {Offset? focalPoint}) {
    final session = widget.session;
    final next = target.clamp(DocumentSession.minZoom, DocumentSession.maxZoom);
    if ((next - session.zoom).abs() < 0.0001) {
      return;
    }
    final viewport = _viewportSize();
    if (viewport == null) {
      session.setZoom(next);
      return;
    }

    final point = focalPoint ?? viewport.center(Offset.zero);
    final scroll = Offset(_horizontal.offset, _vertical.offset);
    _holdFocusBounds();
    _zoomAnchor = (
      viewportPoint: point,
      layoutPoint: (point + scroll) / _zoom - _contentPadding,
      usePanMargins: focalPoint != null,
    );
    _animateViewTo(next, _zoomDuration, Curves.easeOutCubic);
  }

  void _animateViewTo(double zoom, Duration duration, Curve curve) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    _zoomFrom = _zoom;
    _zoomTarget = zoom;
    _viewAnimation.value = animate ? 0 : 1;
    widget.session.setZoom(zoom);
    if (animate) {
      _viewAnimation.animateTo(1, duration: duration, curve: curve);
    }
  }

  void _snapZoom(double zoom) {
    _holdFocusBounds();
    _zoomAnchor = null;
    _zoomFrom = _zoomTarget = zoom;
    _viewAnimation.value = 1;
  }

  void _interruptViewAnimation() {
    if (!_viewAnimation.isAnimating) {
      return;
    }
    final current = _zoom;
    _snapZoom(current);
    if (!widget.session.setZoom(current)) {
      _snapZoom(widget.session.zoom);
    }
  }

  void _alignViewFrame() {
    final progress = _viewAnimation.value;
    final focusing = _focusView?.taskId != null;
    _zoom = focusing
        ? lerpDouble(_zoomFrom, _zoomTarget, progress)!
        : math.exp(
            lerpDouble(math.log(_zoomFrom), math.log(_zoomTarget), progress)!,
          );

    final anchor = _zoomAnchor;
    final viewport = _viewportSize();
    final layout = _layout;
    if (viewport == null || layout == null) {
      return;
    }
    final point = focusing ? _focusCenter(layout) : anchor?.layoutPoint;
    if (point == null) {
      return;
    }
    if (anchor?.usePanMargins ?? false) {
      _hasPanMargins = true;
    }
    final zoom = _zoom;
    final bounds = _canvasBounds(layout, viewport, zoom);
    // The offset corrections and leading padding describe the same frame,
    // including when another wheel event arrives before the next build.
    _updateLayoutView(layout, bounds, viewport, keepMainPosition: false);
    final pivot = anchor?.viewportPoint ?? viewport.center(Offset.zero);
    final target = (point - bounds.topLeft) * zoom - pivot;
    _horizontal.alignForView(
      target.dx.clamp(0.0, math.max(0.0, bounds.width * zoom - viewport.width)),
    );
    _vertical.alignForView(
      target.dy.clamp(
        0.0,
        math.max(0.0, bounds.height * zoom - viewport.height),
      ),
    );
  }

  Offset? _focusCenter(OutlineLayout layout) {
    final focus = _focusView;
    if (focus == null || focus.taskId == null) {
      return focus?.from;
    }
    final target = layout.boxesById[focus.taskId]?.rect.center;
    if (target == null) {
      return null;
    }
    // Interpolate the target's screen displacement, so it approaches the
    // centre smoothly even when the scale is changing at the same time.
    final remaining = (1 - _viewAnimation.value) * _zoomFrom / _zoom;
    return target + (focus.from - target) * remaining;
  }

  /// Preserve the visible bounds when a wheel or drag takes over from Focus.
  void _holdFocusBounds() {
    final layout = _layout;
    if (_focusView?.taskId != null && layout != null) {
      final center = _focusCenter(layout);
      _focusView = center == null ? null : (from: center, taskId: null);
    }
  }

  /// Scrolls so the content point [contentPoint] is back under [focalPoint].
  void _restoreFocalPoint(Offset focalPoint, Offset contentPoint, double zoom) {
    // Screen position is `layout * zoom + padding * zoom - scroll`; pick the
    // scroll offset that puts [contentPoint] back under [focalPoint].
    if (_horizontal.hasClients) {
      final h = _horizontal.position;
      final target =
          contentPoint.dx * zoom + _contentPadding.dx * zoom - focalPoint.dx;
      _horizontal.jumpTo(target.clamp(h.minScrollExtent, h.maxScrollExtent));
    }
    if (_vertical.hasClients) {
      final v = _vertical.position;
      final target =
          contentPoint.dy * zoom + _contentPadding.dy * zoom - focalPoint.dy;
      _vertical.jumpTo(target.clamp(v.minScrollExtent, v.maxScrollExtent));
    }
  }

  /// Claims Ctrl+wheel before the surrounding scroll views handle the signal.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }
    if (!HardwareKeyboard.instance.isControlPressed) {
      _interruptViewAnimation();
      return;
    }
    if (event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final viewport = context.findRenderObject();
      if (viewport is! RenderBox) {
        return;
      }
      // A full wheel notch is about 100 logical pixels. Preserve the fraction
      // for wheels and touchpads that send smaller deltas.
      final factor = math.pow(
        DocumentSession.zoomStep,
        -event.scrollDelta.dy / 100,
      );
      zoomTo(
        widget.session.zoom * factor,
        focalPoint: viewport.globalToLocal(event.position),
      );
    });
  }

  /// Size of the visible canvas area, or null before the first layout pass.
  Size? _viewportSize() {
    if (!_horizontal.hasClients || !_vertical.hasClients) {
      return null;
    }
    return Size(
      _horizontal.position.viewportDimension,
      _vertical.position.viewportDimension,
    );
  }

  // ---------------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------------

  OutlineLayout _ensureLayout() {
    final document = widget.session.document;
    final related = document.dependencies;
    final dependencies = related.map((task) => task.mainTask);
    final signature =
        '${_grabbedEntry?.id}|${_signatureOf(document.mainTask, dependencies)}';
    final cached = _layout;
    // Undo can replace nodes without changing any of the layout measurements.
    if (cached != null &&
        signature == _layoutSignature &&
        identical(cached.boxes.first.node, document.mainTask) &&
        cached.dependencies.length == related.length &&
        cached.dependencies.indexed.every(
          (item) => identical(item.$2.node, related[item.$1].mainTask),
        )) {
      return cached;
    }
    _textCache.layoutChanged();
    final widths = <(String, double, bool), double>{};
    final layout = computeOutlineLayout(
      document.mainTask,
      measureText: (text, size) => widths.putIfAbsent((
        text,
        size,
        false,
      ), () => measureWithCanvas(text, size)),
      measureBoldText: (text, size) => widths.putIfAbsent((
        text,
        size,
        true,
      ), () => measureWithCanvas(text, size, bold: true)),
      metrics: OutlineMetrics(
        language: _language,
        columnGap: widget.layoutSettings.horizontal,
        subtreeGap: widget.layoutSettings.vertical,
        boxWidth: widget.layoutSettings.boxWidth,
        entryWidth: widget.layoutSettings.entryWidth,
      ),
      dependencies: dependencies,
      excludedEntryId: _grabbedEntry?.id,
    );
    _layout = layout;
    _layoutSignature = signature;
    _syncTaskTimeClock(document);
    return layout;
  }

  void _syncTaskTimeClock(TaskDocument document) {
    bool hasTime(TaskNode node) => node.start != null || node.end != null;
    bool hasTimedSubtree(TaskNode node) =>
        hasTime(node) || node.children.any(hasTimedSubtree);

    if (hasTimedSubtree(document.mainTask) ||
        document.dependencies.any(
          (dependency) => hasTime(dependency.mainTask),
        )) {
      if (_taskTimeTimer == null) {
        _refreshTaskTime();
      }
    } else {
      _taskTimeTimer?.cancel();
      _taskTimeTimer = null;
    }
  }

  void _refreshTaskTime() {
    final now = DateTime.now();
    _taskTime.value = now;
    // Wake at the next wall-clock minute, without rebuilding the canvas.
    const minute = Duration.microsecondsPerMinute;
    final delay = minute - (now.microsecondsSinceEpoch % minute);
    _taskTimeTimer = Timer(Duration(microseconds: delay), _refreshTaskTime);
  }

  String _signatureOf(TaskNode node, Iterable<TaskNode> dependencies) {
    final buffer = StringBuffer();
    void walk(TaskNode current) {
      buffer
        ..write(current.id)
        ..write('|')
        ..write(current.title)
        ..write('|')
        ..write(current.collapsed)
        ..write('|')
        ..write(current.timeRangeLabel)
        ..write('|')
        ..write(current.status?.index)
        ..write('|')
        ..write(current.statusScope?.index)
        ..write('|')
        ..write(current.statusFollowsTime)
        ..write('|')
        ..write(current.details.style.index)
        ..write(';');
      for (final child in current.children) {
        walk(child);
      }
    }

    walk(node);
    for (final dependency in dependencies) {
      buffer
        ..write(dependency.id)
        ..write('|')
        ..write(dependency.title)
        ..write('|')
        ..write(dependency.children.length)
        ..write('|')
        ..write(dependency.timeRangeLabel)
        ..write('|')
        ..write(dependency.status?.index)
        ..write('|')
        ..write(dependency.statusFollowsTime)
        ..write('|')
        ..write(dependency.details.style.index)
        ..write(';');
    }
    return buffer.toString();
  }

  // ---------------------------------------------------------------------------
  // Hit testing
  // ---------------------------------------------------------------------------

  /// Converts a pointer position inside the canvas into layout coordinates.
  ///
  /// The drawing is scaled by `session.zoom` and then shifted by
  /// [_contentPadding] (which is in layout units). Undo both, in the reverse
  /// order, so pointer positions line up with the painted rects.
  Offset _layoutPoint(Offset local) => local / _zoom - _contentPadding;

  /// Hit-test the layout already positioned in the viewport. Revalidating the
  /// document signature for every pointer event walks the entire task tree.
  OutlineLayout get _hitLayout => _layoutView?.layout ?? _ensureLayout();

  OutlineDependency? _dependencyAt(Offset local) {
    final point = _layoutPoint(local);
    for (final dependency in _hitLayout.dependencies) {
      if (dependency.rect.contains(point)) {
        return dependency;
      }
    }
    return null;
  }

  String? _entryAt(Offset local) {
    final point = _layoutPoint(local);
    return _entryAtPoint(_boxAtPoint(point), point)?.id;
  }

  String? _boxAt(Offset local) => _boxAtPoint(_layoutPoint(local))?.id;

  OutlineBox? _boxAtPoint(Offset point) {
    for (final box in _hitLayout.boxes) {
      if (box.rect.contains(point)) {
        return box;
      }
    }
    return null;
  }

  OutlineEntry? _entryAtPoint(OutlineBox? box, Offset point) {
    if (box == null) {
      return null;
    }
    for (final entry in box.entries) {
      if (entry.rect.contains(point)) {
        return entry;
      }
    }
    return null;
  }

  String? _hitTest(Offset local) {
    final point = _layoutPoint(local);
    final box = _boxAtPoint(point);
    return _entryAtPoint(box, point)?.id ?? box?.id;
  }

  bool _isDependency(OutlineLayout layout, String? id) =>
      id != null && layout.dependencies.any((preview) => preview.node.id == id);

  void _updateHover(String? id, {required bool overDependency}) {
    final previous = _hover.value;
    if (!mounted || previous == id) {
      return;
    }
    _hover.value = id;
    // Only a change in cursor requires rebuilding the mouse region.
    if (_isDependency(_hitLayout, previous) != overDependency) {
      setState(() {});
    }
  }

  AppCommand? _mouseShortcutAt(PointerDownEvent event) {
    final command = widget.mouseShortcut(event.buttons);
    if (command == AppCommand.addDependency &&
        _hitTest(event.localPosition) != widget.session.document.mainTask.id) {
      return null;
    }
    if (command == AppCommand.addEntryChild &&
        _entryAt(event.localPosition) == null) {
      return null;
    }
    return command;
  }

  Widget _withCanvasGestures(Widget child) => RawGestureDetector(
    gestures: {
      _MouseShortcutTap:
          GestureRecognizerFactoryWithHandlers<_MouseShortcutTap>(
            _MouseShortcutTap.new,
            (recognizer) => recognizer
              ..lookup = _mouseShortcutAt
              ..capture = (command, position) {
                final session = widget.session;
                final taskId =
                    _dependencyAt(position)?.node.id ??
                    (command == AppCommand.addChild
                        ? _boxAt(position)
                        : _hitTest(position));
                return () {
                  if (mounted && identical(widget.session, session)) {
                    widget.onMouseShortcut(command, taskId);
                  }
                };
              },
          ),
      SerialTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
            () => SerialTapGestureRecognizer(
              allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
            ),
            (recognizer) => recognizer
              ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
              ..onSerialTapUp = _onPrimaryTap,
          ),
    },
    child: child,
  );

  void _onPrimaryTap(SerialTapUpDetails details) {
    final point = _layoutPoint(details.localPosition);
    final box = _boxAtPoint(point);
    final entry = _entryAtPoint(box, point);
    final statusRect = entry?.statusRect ?? box?.statusRect;
    final statusNode = entry?.node ?? box?.node;
    if (statusRect?.contains(point) == true &&
        statusNode != null &&
        statusNode.hasStatus) {
      _editStatus(
        statusRect!.center,
        statusNode,
        entry?.effectiveTimeRange ?? box?.effectiveTimeRange,
      );
      return;
    }
    if (entry != null &&
        entry.collapseButtonRect(_hitLayout.metrics)?.contains(point) == true) {
      _lastTitleTap = null;
      _toggleCollapsed(entry.id);
      return;
    }

    final dependency = box == null
        ? _dependencyAt(details.localPosition)
        : null;
    final id = dependency?.node.id ?? entry?.id ?? box?.id;
    final fromBox = box != null && entry == null;
    final target = id == null
        ? null
        : (id: id, fromBox: fromBox, dependency: dependency != null);
    // Nearby rows may fall within the same gesture's double-tap distance.
    // Only act when both clicks were on the same task surface.
    if (details.count > 1 && target != null && target == _lastTitleTap) {
      _lastTitleTap = null;
      if (dependency != null) {
        commitTitleEdit();
        context.read<WorkspaceController>().openDependency(target.id);
      } else {
        _editTitle(target.id, fromBox: fromBox);
      }
      return;
    }
    _lastTitleTap = target;
    _select(dependency == null ? id : null, fromBox: fromBox);
  }

  // ---------------------------------------------------------------------------
  // Inline editing
  // ---------------------------------------------------------------------------

  void _editTitle(String id, {required bool fromBox}) {
    final node = widget.session.document.locate(id)?.node;
    if (node != null) {
      _select(id, edit: true, fromBox: fromBox);
      _beginEditing(id, node.title, fromBox: fromBox);
    }
  }

  /// Starts inline editing of [id].
  ///
  /// A task can be edited from two places: the row that references it inside
  /// its parent box, and its own box header. Both hold the same title, so the
  /// edit field has to appear where the user actually clicked. [fromBox]
  /// selects the second case.
  void _beginEditing(String id, String currentTitle, {bool fromBox = false}) {
    final layout = _ensureLayout();
    final entry = layout.entriesById[id];
    final box = layout.boxesById[id];

    final boxHeaderRect = box?.titleRect(layout.metrics);
    final entryTitleRect = entry?.titleTextRect(
      layout.metrics,
      showMetadata: _showMetadata,
      hideEmptyCounts: widget.hideEmptyCounts,
    );

    // Prefer the requested source, then fall back to whichever exists.
    final useBoxHeader = fromBox
        ? boxHeaderRect != null
        : entryTitleRect == null;
    final rect = useBoxHeader
        ? (boxHeaderRect ?? entryTitleRect)
        : (entryTitleRect ?? boxHeaderRect);
    if (rect == null) {
      return;
    }
    // Derived from what was actually found, so callers that open the editor
    // without knowing the source (e.g. pressing Enter on a selection) still get
    // the right weight.
    _openTitleEditor(id, currentTitle, rect, boxHeader: useBoxHeader);
  }

  void _openTitleEditor(
    String id,
    String currentTitle,
    Rect rect, {
    required bool boxHeader,
  }) {
    _editingId = id;
    _editingBoxHeader = boxHeader;
    _editingOriginal = currentTitle;
    _editController.text = currentTitle;
    _editController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: currentTitle.length,
    );
    // Keep the field exactly as wide as one wrapped title line so its text
    // breaks at the same place the painted title will.
    final width = math.min(rect.width, _wrapWidth());
    final left = rect.center.dx - width / 2;
    _editRect = Rect.fromLTWH(left, rect.top, width, rect.height);
    _editFocus.requestFocus();
    setState(() {});
  }

  /// Width of a full display line of title text, in canvas pixels.
  ///
  /// Used to stop the inline editor from being wider than one wrapped line.
  double _wrapWidth() {
    final painter = TextPainter(
      text: TextSpan(
        text: 'M' * kTitleWrapLength,
        style: TextStyle(fontSize: 14, fontFamily: AppTypography.family),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width + 8;
  }

  /// Applies the active inline title before checking for unsaved changes.
  void commitTitleEdit() {
    final id = _editingId;
    if (id == null || _committing) {
      return;
    }
    _committing = true;
    final text = _editController.text.trim();
    final original = _editingOriginal ?? '';
    final workspace = context.read<WorkspaceController>();
    if (text.isNotEmpty && text != original) {
      workspace.renameInActive(id, text);
    }
    _editingId = null;
    _anchoredNewChildId = null;
    _editingBoxHeader = false;
    _editingOriginal = null;
    _editRect = null;
    widget.session.stopEditing();
    _committing = false;
    _focusNode.requestFocus();
    setState(() {});
  }

  void _cancelEditing() {
    if (_editingId == null) {
      return;
    }
    _editingId = null;
    _anchoredNewChildId = null;
    _editingBoxHeader = false;
    _editingOriginal = null;
    _editRect = null;
    widget.session.stopEditing();
    _focusNode.requestFocus();
    if (mounted) {
      setState(() {});
    }
  }

  void _onEditFocusChanged() {
    if (!_editFocus.hasFocus && _editingId != null && !_committing) {
      // Clicking elsewhere commits the edit, matching common desktop editors.
      commitTitleEdit();
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _select(String? id, {bool edit = false, bool fromBox = false}) {
    final boxId = fromBox ? id : null;
    if (_selectedBoxId != boxId) {
      setState(() => _selectedBoxId = boxId);
    }
    widget.session.select(id, edit: edit);
    _focusNode.requestFocus();
  }

  Future<void> _openTaskTool(TaskTool tool, String id) async {
    final session = widget.session;
    final node = session.document.locate(id)?.node;
    if (node == null) {
      return;
    }
    final details = await showTaskTool(context, tool, node.details);
    if (mounted && details != null && identical(widget.session, session)) {
      final workspace = context.read<WorkspaceController>();
      if (identical(workspace.active, session)) {
        workspace.setDetailsInActive(id, details);
      }
    }
    if (mounted && identical(widget.session, session)) {
      _focusNode.requestFocus();
    }
  }

  void _toggleCollapsed(String id) {
    final document = widget.session.document;
    final node = document.locate(id)?.node;
    if (node == null) {
      return;
    }
    context.read<WorkspaceController>().setCollapsedInActive(
      id,
      !node.collapsed,
    );
    _layoutSignature = null;
  }

  String? keyboardAddTarget({required bool underEntry}) {
    final target = _toolbarTarget(_hitLayout);
    if (target == null) return null;
    if (!target.isEntry) return underEntry ? null : target.node.id;
    return underEntry
        ? target.node.id
        : widget.session.document.locate(target.node.id)?.parent?.id;
  }

  void addChild(String id, {bool fromKeyboard = false}) {
    _interruptViewAnimation();
    final source = _hitLayout.entriesById[id];
    final viewport = _viewportSize();
    final sourceTop = source == null || viewport == null
        ? null
        : (source.rect.top + _contentPadding.dy) * _zoom - _vertical.offset;
    final workspace = context.read<WorkspaceController>();
    final created = workspace.addChildToActive(
      id,
      title: context.tr('New Task'),
    );
    if (created != null) {
      _layoutSignature = null;
      if (fromKeyboard) {
        _selectByKeyboard(created.id, edit: true);
        return;
      }
      var edit = true;
      if (sourceTop != null && viewport != null) {
        final layout = _ensureLayout();
        final parent = layout.entriesById[id];
        final child = layout.entriesById[created.id];
        if (parent != null && child != null) {
          _addedChildAnchor = (id: id, top: sourceTop);
          final title = child.titleTextRect(
            layout.metrics,
            showMetadata: _showMetadata,
            hideEmptyCounts: widget.hideEmptyCounts,
          );
          final titleTop = sourceTop + (title.top - parent.rect.top) * _zoom;
          edit =
              titleTop >= 0 &&
              titleTop + title.height * _zoom <= viewport.height;
          _anchoredNewChildId = edit ? created.id : null;
        }
      }
      _select(created.id, edit: edit);
    }
  }

  void _delete(String id) {
    final removed = context.read<WorkspaceController>().deleteFromActive(id);
    if (removed) {
      _layoutSignature = null;
      setState(() {});
    }
  }

  // ---------------------------------------------------------------------------
  // Keyboard navigation
  // ---------------------------------------------------------------------------

  void _selectByKeyboard(String id, {bool edit = false}) {
    _interruptViewAnimation();
    _select(id, edit: edit, fromBox: edit && id == _selectedBoxId);
    _revealSelection();
  }

  // Wait for the new layout and scroll extents after adding or expanding.
  void _revealSelection({bool enterToolbar = false}) {
    final session = widget.session;
    final id = session.selectedId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.session != session || session.selectedId != id) {
        return;
      }
      final target = _toolbarTarget(_hitLayout);
      final viewport = _viewportSize();
      if (target == null || viewport == null) return;
      final rect = target.isEntry ? target.rect : target.title;
      final visible =
          ((rect.topLeft + _currentCanvasOrigin) * _zoom) & (rect.size * _zoom);
      void reveal(
        ScrollController controller,
        double start,
        double end,
        double extent, {
        double startMargin = 24,
      }) {
        const margin = 24.0;
        if (start >= startMargin && end <= extent - margin) return;
        final delta = (start + end - extent) / 2;
        final next = (controller.offset + delta).clamp(
          0.0,
          controller.position.maxScrollExtent,
        );
        if (next != controller.offset) controller.jumpTo(next);
      }

      reveal(_horizontal, visible.left, visible.right, viewport.width);
      reveal(
        _vertical,
        visible.top,
        visible.bottom,
        viewport.height,
        startMargin: _toolbarClearance,
      );
      if (enterToolbar) {
        _toolFocus[TaskTool.values.first]!.requestFocus();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void setTaskCollapsed(String id, bool collapsed) {
    final node = widget.session.document.locate(id)?.node;
    if (node == null || node.collapsed == collapsed) return;
    _toggleCollapsed(id);
    _selectByKeyboard(id);
  }

  void focusToolbar(String id) {
    _interruptViewAnimation();
    if (widget.session.selectedId != id) _select(id);
    _revealSelection(enterToolbar: true);
  }

  KeyEventResult _handleToolbarKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _focusNode.requestFocus();
      return KeyEventResult.handled;
    }
    final tools = TaskTool.values;
    final current = tools.indexWhere((tool) => _toolFocus[tool]!.hasFocus);
    if (current < 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      final id = widget.session.selectedId;
      if (event is KeyDownEvent && id != null) {
        _openTaskTool(tools[current], id);
      }
      return KeyEventResult.handled;
    }
    final step = switch (key) {
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.tab => keyboard.isShiftPressed ? -1 : 1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    _toolFocus[tools[(current + step) % tools.length]]!.requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if ((event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        _editFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final pressed = HardwareKeyboard.instance;
    if (pressed.isControlPressed ||
        pressed.isAltPressed ||
        pressed.isMetaPressed ||
        pressed.isShiftPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final selectedId = widget.session.selectedId;
    final document = widget.session.document;
    final location = selectedId == null ? null : document.locate(selectedId);

    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        location != null) {
      if (event is KeyDownEvent) {
        _selectByKeyboard(location.node.id, edit: true);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      final ordered = _visibleNodes();
      if (ordered.isEmpty) {
        return KeyEventResult.handled;
      }
      final current = selectedId == null
          ? -1
          : ordered.indexWhere((n) => n.node.id == selectedId);
      final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      var next = current == -1
          ? (delta > 0 ? 0 : ordered.length - 1)
          : current + delta;
      next = next.clamp(0, ordered.length - 1);
      if (key == LogicalKeyboardKey.home) next = 0;
      if (key == LogicalKeyboardKey.end) next = ordered.length - 1;
      _selectByKeyboard(ordered[next].node.id);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (location == null) {
        _selectByKeyboard(document.mainTask.id);
      } else if (location.node.children.isNotEmpty) {
        if (location.node.collapsed) _toggleCollapsed(location.node.id);
        _selectByKeyboard(location.node.children.first.id);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _selectByKeyboard(location?.parent?.id ?? document.mainTask.id);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _select(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Nodes in on-screen order, skipping subtrees of collapsed nodes.
  List<NodeLocation> _visibleNodes() {
    final document = widget.session.document;
    final ordered = <NodeLocation>[];
    void walk(TaskNode node, TaskNode? parent, int depth) {
      ordered.add(
        NodeLocation(
          node: node,
          parent: parent,
          index: parent == null ? -1 : parent.children.indexOf(node),
          depth: depth,
        ),
      );
      if (node.collapsed) {
        return;
      }
      for (final child in node.children) {
        walk(child, node, depth + 1);
      }
    }

    walk(document.mainTask, null, 0);
    return ordered;
  }

  // ---------------------------------------------------------------------------
  // Context menu
  // ---------------------------------------------------------------------------

  PopupMenuItem<String> get _focusMenuItem =>
      PopupMenuItem<String>(value: 'focus', child: Text(context.tr('Focus')));

  Future<void> _showDependencyMenu(Offset position, String id) async {
    final session = widget.session;
    final choice = await _menu(position, <PopupMenuEntry<String>>[
      PopupMenuItem<String>(
        value: 'open',
        child: Text(context.tr('Open RelTask')),
      ),
    ]);
    if (choice == 'open' && mounted && identical(widget.session, session)) {
      context.read<WorkspaceController>().openDependency(id);
    }
  }

  Future<void> _showContextMenu(
    Offset globalPosition,
    String? targetId, {
    required bool fromEntry,
  }) async {
    final session = widget.session;
    final document = session.document;
    final location = targetId == null ? null : document.locate(targetId);
    if (location == null) {
      final choice = await _menu(globalPosition, [_focusMenuItem]);
      if (choice == 'focus' && mounted && identical(widget.session, session)) {
        focusTaskBox(document.mainTask.id);
      }
      return;
    }

    final node = location.node;
    final isMain = location.parent == null;
    final workspace = context.read<WorkspaceController>();
    const clipboardCommands = [
      AppCommand.copyTask,
      AppCommand.copySubtree,
      AppCommand.pasteTask,
    ];
    final canAddChild =
        node.children.length < kMaxChildren && location.depth < kMaxDepth;
    final choice = await _menu(globalPosition, <PopupMenuEntry<String>>[
      PopupMenuItem<String>(
        value: 'add',
        enabled: canAddChild,
        child: Text(context.tr('Add Child')),
      ),
      if (isMain)
        PopupMenuItem<String>(
          value: 'add-dep',
          child: Text(context.tr('Add RelTask')),
        ),
      const PopupMenuDivider(),
      if (fromEntry) _focusMenuItem,
      PopupMenuItem<String>(
        value: 'status',
        child: Text(context.tr('Set Status…')),
      ),
      PopupMenuItem<String>(
        value: 'time',
        child: Text(context.tr('Set Time…')),
      ),
      const PopupMenuDivider(),
      for (final command in clipboardCommands)
        PopupMenuItem<String>(
          value: command.name,
          enabled: command != AppCommand.pasteTask || workspace.hasCopiedTask,
          child: Text(context.tr(command.label)),
        ),
      const PopupMenuDivider(),
      PopupMenuItem<String>(
        value: 'delete',
        enabled: !isMain,
        child: Text(context.tr('Delete')),
      ),
    ]);

    if (!mounted || !identical(widget.session, session)) {
      return;
    }
    for (final command in clipboardCommands) {
      if (choice == command.name) {
        widget.onMouseShortcut(command, node.id);
        return;
      }
    }
    switch (choice) {
      case 'add':
        addChild(node.id);
      case 'add-dep':
        context.read<WorkspaceController>().addDependencyToActive(
          title: context.tr('New RelTask'),
        );
      case 'focus':
        focusTaskBox(node.id);
      case 'time':
        await _editTime(node.id);
      case 'status':
        await _editStatusScope(node);
      case 'delete':
        _delete(node.id);
    }
  }

  Future<void> quickStatus(String id) async {
    final layout = _hitLayout;
    final entry = layout.entriesById[id];
    final box = layout.boxesById[id];
    if (box != null && (id == _selectedBoxId || entry == null)) {
      await _editStatus(
        box.statusRect.center,
        box.node,
        box.effectiveTimeRange,
      );
    } else if (entry != null) {
      await _editStatus(
        entry.statusRect.center,
        entry.node,
        entry.effectiveTimeRange,
      );
    }
  }

  Future<void> _editStatus(
    Offset iconCenter,
    TaskNode node,
    TaskTimeRange? effectiveTimeRange,
  ) async {
    _lastTitleTap = null;
    commitTitleEdit();
    final viewport = context.findRenderObject()! as RenderBox;
    final center = viewport.localToGlobal(
      (iconCenter + _currentCanvasOrigin) * _zoom,
    );
    final session = widget.session;
    final result = await showTaskStatusPicker(
      context,
      anchor: Rect.fromCenter(
        center: center,
        width: 17 * _zoom,
        height: 17 * _zoom,
      ),
      current: node.effectiveStatusAt(
        _taskTime.value,
        effectiveTimeRange: effectiveTimeRange,
      ),
    );
    if (result == null || !mounted || !identical(widget.session, session)) {
      return;
    }
    final workspace = context.read<WorkspaceController>();
    if (identical(workspace.active, session) &&
        workspace.setStatusInActive(node.id, result.status)) {
      setState(() {});
    }
  }

  Future<void> _editStatusScope(TaskNode node) async {
    final session = widget.session;
    final result = await showTaskStatusDialog(context, node);
    if (result == null || !mounted || !identical(widget.session, session)) {
      return;
    }
    final workspace = context.read<WorkspaceController>();
    if (identical(workspace.active, session)) {
      workspace.setStatusInActive(
        node.id,
        result.status,
        scope: result.scope,
        followTime: result.followTime,
      );
    }
  }

  /// Opens the time dialog for [id] and applies the result.
  Future<void> _editTime(String id) async {
    final session = widget.session;
    final document = session.document;
    final node = document.locate(id)?.node;
    if (node == null) {
      return;
    }
    final result = await showTimeRangeDialog(
      context,
      node: node,
      validate: (range) => document.timeRangeError(id, range),
    );
    if (result == null || !mounted || !identical(widget.session, session)) {
      return;
    }
    final workspace = context.read<WorkspaceController>();
    if (!identical(workspace.active, session)) {
      return;
    }
    workspace.setTimeInActive(
      id,
      start: result.start,
      end: result.end,
      startPrecision: result.startPrecision,
      endPrecision: result.endPrecision,
      clearStart: result.start == null,
      clearEnd: result.end == null,
    );
    _layoutSignature = null;
    setState(() {});
  }

  Future<T?> _menu<T>(Offset globalPosition, List<PopupMenuEntry<T>> entries) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(globalPosition, globalPosition),
      Offset.zero & overlay.size,
    );
    return showMenu<T>(context: context, position: position, items: entries);
  }

  // ---------------------------------------------------------------------------
  // Drag and drop
  // ---------------------------------------------------------------------------

  void _panCanvas(Offset delta) {
    if (!_horizontal.hasClients || !_vertical.hasClients) {
      return;
    }
    final movement = delta / _zoom;
    final pending = _pendingPanOrigin;
    if (pending != null) {
      _pendingPanOrigin = pending - movement;
      return;
    }
    final currentScroll = Offset(_horizontal.offset, _vertical.offset) / _zoom;
    final target = currentScroll - _contentPadding - movement;
    if (_hasPanMargins) {
      // Start each update at the clamped position so reversing at an edge
      // moves the canvas immediately.
      _restoreFocalPoint(Offset.zero, target, _zoom);
      return;
    }

    _pendingPanOrigin = target;
    setState(() => _hasPanMargins = true);
    // Let the scroll views lay out the fixed margin before changing offsets.
    final session = widget.session;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(widget.session, session)) {
        return;
      }
      final target = _pendingPanOrigin;
      _pendingPanOrigin = null;
      if (target != null) {
        _restoreFocalPoint(Offset.zero, target, _zoom);
      }
    });
  }

  void _endPan() {
    if (_panning) {
      setState(() => _panning = false);
    }
  }

  String? _draggableEntryAt(Offset local) {
    final point = _layoutPoint(local);
    final entry = _entryAtPoint(_boxAtPoint(point), point);
    if (entry == null ||
        (entry.node.hasStatus && entry.statusRect.contains(point)) ||
        entry.collapseButtonRect(_hitLayout.metrics)?.contains(point) == true) {
      return null;
    }
    return entry.id;
  }

  void _grabEntry(String id, Offset local) {
    final entry = _hitLayout.entriesById[id];
    if (entry == null) {
      return;
    }
    _lastTitleTap = null;
    commitTitleEdit();
    _select(id);
    _dragOrigin = _layoutPoint(local);
    _dragCanvasOrigin = _currentCanvasOrigin;
    _dragOffset.value = Offset.zero;
    setState(() {
      _dragId = id;
      _dragging = true;
      _grabbedEntry = entry;
    });
  }

  void _updateEntryDrop(Offset local) {
    final id = _dragId;
    if (id == null) {
      return;
    }
    final point = _layoutPoint(local);
    _dragOffset.value = point - _dragOrigin;
    final box = _boxAtPoint(point);
    String? targetId;
    bool? before;
    if (box != null && widget.session.document.canMoveTask(id, box.id)) {
      targetId = box.id;
      for (final entry in box.entries) {
        final probe = entry.rect.inflate(AppMetrics.entryVerticalGap / 2);
        if (probe.contains(point)) {
          targetId = entry.id == id ? null : entry.id;
          before = targetId == null ? null : point.dy < entry.rect.center.dy;
          break;
        }
      }
    }
    if (_dropTargetId != targetId || _dropBefore != before) {
      setState(() {
        _dropTargetId = targetId;
        _dropBefore = before;
      });
    }
  }

  void _clearEntryDrag() {
    _dragOffset.value = Offset.zero;
    setState(() {
      _dragId = null;
      _dropTargetId = null;
      _dropBefore = null;
      _dragging = false;
      _grabbedEntry = null;
    });
  }

  void _finishDrag() {
    final id = _dragId;
    final targetId = _dropTargetId;
    final before = _dropBefore;
    _clearEntryDrag();
    if (id == null || targetId == null) {
      return;
    }
    final target = widget.session.document.locate(targetId);
    if (target == null) {
      return;
    }
    final parent = before == null ? target.node : target.parent;
    if (parent == null) {
      return;
    }
    final slot = before == null
        ? parent.children.length
        : target.index + (before ? 0 : 1);
    context.read<WorkspaceController>().moveChildToIndexInActive(
      parent.id,
      id,
      slot,
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  Offset get _currentCanvasOrigin =>
      _contentPadding - Offset(_horizontal.offset, _vertical.offset) / _zoom;

  /// The same world-space bounds are used for painting and zoom corrections.
  Rect _canvasBounds(OutlineLayout layout, Size size, double zoom) {
    final viewport = size / zoom;
    final main = layout.boxesById[widget.session.document.mainTask.id]?.rect;
    final padX = main == null
        ? 0.0
        : math.max(0.0, viewport.width / 2 - main.center.dx);
    // Leave enough scroll range to reveal the first title below the toolbar
    // even when zooming out shrinks the layout's own top padding.
    final padY = math.max(
      _toolbarClearance / zoom - layout.metrics.verticalPadding,
      main == null ? 0.0 : math.max(0.0, viewport.height / 2 - main.center.dy),
    );
    var bounds = Rect.fromLTRB(
      -padX,
      -padY,
      layout.size.width + padX,
      layout.size.height + padY,
    );
    final focusCenter = _focusCenter(layout);
    if (focusCenter != null) {
      bounds = bounds.expandToInclude(
        Rect.fromCenter(
          center: focusCenter,
          width: viewport.width,
          height: viewport.height,
        ),
      );
    }
    if (_hasPanMargins) {
      final marginX = viewport.width * _panMarginFraction;
      final marginY = viewport.height * _panMarginFraction;
      bounds = Rect.fromLTRB(
        bounds.left - marginX,
        bounds.top - marginY,
        math.max(bounds.right, bounds.left + viewport.width) + marginX,
        math.max(bounds.bottom, bounds.top + viewport.height) + marginY,
      );
    }
    return Rect.fromLTRB(
      bounds.left,
      bounds.top - _extraCanvasTop,
      bounds.right,
      bounds.bottom + _extraCanvasBottom,
    );
  }

  void _updateLayoutView(
    OutlineLayout layout,
    Rect bounds,
    Size viewport, {
    required bool keepMainPosition,
    double? entryScrollTarget,
  }) {
    final mainOrigin =
        (layout.boxes.first.rect.topLeft - bounds.topLeft) * _zoom;
    final previous = _layoutView;
    if (keepMainPosition &&
        previous != null &&
        !identical(previous.layout, layout) &&
        !_viewAnimation.isAnimating) {
      // Normalising a taller branch shifts the whole outline in layout space.
      // Apply the same displacement to the scroll offsets before this frame
      // paints, so the MainTask header retains its screen position.
      final delta = mainOrigin - previous.mainOrigin;
      _horizontal.shiftForLayout(
        delta.dx,
        bounds.width * _zoom - viewport.width,
      );
      _vertical.shiftForLayout(
        entryScrollTarget == null
            ? delta.dy
            : entryScrollTarget - _vertical.offset,
        bounds.height * _zoom - viewport.height,
      );
    }
    _layoutView = (layout: layout, mainOrigin: mainOrigin);
    _contentPadding = -bounds.topLeft;
  }

  @override
  Widget build(BuildContext context) {
    final layout = _ensureLayout();
    final session = widget.session;

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKey,
      child: ListenableBuilder(
        listenable: _viewAnimation,
        builder: (context, child) => _buildViewport(layout, session),
      ),
    );
  }

  _ToolbarTarget? _toolbarTarget(OutlineLayout layout) {
    final id = widget.session.selectedId;
    if (id == null) return null;
    final entry = layout.entriesById[id];
    final box = layout.boxesById[id];
    if (entry != null && (id != _selectedBoxId || box == null)) {
      return (
        node: entry.node,
        rect: entry.rect,
        title: entry.titleRect,
        isEntry: true,
      );
    }
    if (box == null) return null;
    return (
      node: box.node,
      rect: box.rect,
      title: box.titleRect(layout.metrics),
      isEntry: false,
    );
  }

  static const _toolbarSize = Size(160, 38);
  static const _topInset = 16.0;
  static double get _toolbarClearance => _topInset + _toolbarSize.height + 8;

  Widget _taskToolbar(_ToolbarTarget target, Rect rect, AppColors colors) {
    final details = target.node.details;
    return Positioned.fromRect(
      rect: rect,
      child: _ToolbarHitRegion(
        child: MouseRegion(
          child: Material(
            color: colors.surface,
            shadowColor: colors.shadow,
            elevation: 5,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: colors.boxBorder),
            ),
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: _handleToolbarKey,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final tool in TaskTool.values)
                    IconButton(
                      focusNode: _toolFocus[tool],
                      style: ButtonStyle(
                        side: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.focused)
                              ? BorderSide(color: colors.selection, width: 2)
                              : BorderSide.none,
                        ),
                      ),
                      tooltip: context.tr(tool.label),
                      color: tool.hasContent(details)
                          ? colors.selection
                          : colors.icon,
                      iconSize: 19,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openTaskTool(tool, target.node.id),
                      icon: Icon(tool.icon),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildViewport(
    OutlineLayout layout,
    DocumentSession session,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      // The scroll views must be at least as large as the viewport.
      // Otherwise the horizontal Scrollbar, whose track is laid out at
      // the bottom of its own (short) content box, is drawn below the
      // visible area instead of along the bottom edge of the window.
      // Content is centre-offset so a drawing smaller than the
      // viewport is not stuck in the top-left corner. Scroll ranges only
      // exist when the content overflows, so padding is the only way to
      // position a small layout.
      //
      // The padding is expressed in layout units and then scaled, so the
      // centring follows the zoom level.
      final zoom = _zoom;
      final viewport = constraints.biggest;
      var scrollBounds = _canvasBounds(layout, viewport, zoom);
      double? entryScrollTarget;
      final entryAnchor = _addedChildAnchor;
      _addedChildAnchor = null;
      final anchoredEntry = entryAnchor == null
          ? null
          : layout.entriesById[entryAnchor.id];
      if (entryAnchor != null && anchoredEntry != null) {
        final anchorY = anchoredEntry.rect.top - entryAnchor.top / zoom;
        final top = math.min(scrollBounds.top, anchorY);
        final bottom = math.max(
          scrollBounds.bottom,
          anchorY + viewport.height / zoom,
        );
        _extraCanvasTop += scrollBounds.top - top;
        _extraCanvasBottom += bottom - scrollBounds.bottom;
        scrollBounds = Rect.fromLTRB(
          scrollBounds.left,
          top,
          scrollBounds.right,
          bottom,
        );
        entryScrollTarget = (anchorY - top) * zoom;
      }
      _updateLayoutView(
        layout,
        scrollBounds,
        viewport,
        keepMainPosition: true,
        entryScrollTarget: entryScrollTarget,
      );
      if (_grabbedEntry != null) {
        final canvasOrigin = _currentCanvasOrigin;
        final shift = _dragCanvasOrigin - canvasOrigin;
        _dragOffset.value += shift;
        _dragCanvasOrigin = canvasOrigin;
      }
      final padX = _contentPadding.dx;
      final padY = _contentPadding.dy;
      final contentWidth = math.max(
        scrollBounds.width * zoom,
        constraints.maxWidth,
      );
      final contentHeight = math.max(
        scrollBounds.height * zoom,
        constraints.maxHeight,
      );
      final colors = AppColors.of(context);
      final showPreviews =
          _editRect == null &&
          !_panning &&
          !_dragging &&
          !_viewAnimation.isAnimating;
      final toolbarTarget = _editRect == null ? _toolbarTarget(layout) : null;
      final toolbarRect = toolbarTarget == null
          ? null
          : Offset((viewport.width - _toolbarSize.width) / 2, _topInset) &
                _toolbarSize;
      final editedNode = layout.boxesById[_editingId]?.node;
      final editPalette = _editingBoxHeader && editedNode != null
          ? taskStylePreset(editedNode.details.style)?.colors ?? colors
          : colors;
      final editingMainHeader =
          _editingBoxHeader && _editingId == session.document.mainTask.id;
      final editColor = editPalette.entryText;
      final editFill = editingMainHeader
          ? editPalette.selectedFill
          : Color.lerp(
              _editingBoxHeader
                  ? editPalette.subTaskFill
                  : editPalette.entryFill,
              editPalette.selection,
              0.27,
            )!;
      final canvas = Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _CanvasGrid(colors.gridDot)),
              ),
            ),
          ),
          Positioned.fill(
            child: Scrollbar(
              controller: _vertical,
              thumbVisibility: false,
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.vertical,
              child: SingleChildScrollView(
                controller: _vertical,
                child: Scrollbar(
                  controller: _horizontal,
                  thumbVisibility: false,
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: _horizontal,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: contentWidth,
                      height: contentHeight,
                      // Hear Ctrl+wheel before the enclosing scroll views.
                      child: Listener(
                        onPointerSignal: _onPointerSignal,
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: MouseRegion(
                                cursor: _panning || _dragging
                                    ? canvasGrabbingCursor(context)
                                    : _isDependency(layout, _hover.value)
                                    ? SystemMouseCursors.click
                                    : MouseCursor.defer,
                                onHover: (event) {
                                  final dependency = _dependencyAt(
                                    event.localPosition,
                                  );
                                  _updateHover(
                                    dependency?.node.id ??
                                        _hitTest(event.localPosition),
                                    overDependency: dependency != null,
                                  );
                                },
                                onExit: (_) =>
                                    _updateHover(null, overDependency: false),
                                child: _withCanvasGestures(
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    dragStartBehavior: DragStartBehavior.down,
                                    onSecondaryTapUp: (details) {
                                      _lastTitleTap = null;
                                      final dependency = _dependencyAt(
                                        details.localPosition,
                                      );
                                      if (dependency != null) {
                                        commitTitleEdit();
                                        _showDependencyMenu(
                                          details.globalPosition,
                                          dependency.node.id,
                                        );
                                        return;
                                      }
                                      final entryId = _entryAt(
                                        details.localPosition,
                                      );
                                      final id =
                                          entryId ??
                                          _boxAt(details.localPosition);
                                      _select(id, fromBox: entryId == null);
                                      _showContextMenu(
                                        details.globalPosition,
                                        id,
                                        fromEntry: entryId != null,
                                      );
                                    },
                                    onLongPressStart: (details) {
                                      final id = _draggableEntryAt(
                                        details.localPosition,
                                      );
                                      if (id != null) {
                                        _interruptViewAnimation();
                                        _grabEntry(id, details.localPosition);
                                      }
                                    },
                                    onLongPressMoveUpdate: (details) {
                                      if (_dragging) {
                                        _updateEntryDrop(details.localPosition);
                                      }
                                    },
                                    onLongPressEnd: (_) {
                                      if (_dragging) {
                                        _finishDrag();
                                      }
                                    },
                                    onLongPressCancel: () {
                                      if (_dragging) {
                                        _clearEntryDrag();
                                      }
                                    },
                                    onPanStart: (details) {
                                      _interruptViewAnimation();
                                      _dragStartLocal = details.localPosition;
                                      _dragId = _draggableEntryAt(
                                        details.localPosition,
                                      );
                                      if (details.kind ==
                                              PointerDeviceKind.mouse &&
                                          _hitTest(details.localPosition) ==
                                              null &&
                                          _dependencyAt(
                                                details.localPosition,
                                              ) ==
                                              null) {
                                        setState(() => _panning = true);
                                      }
                                    },
                                    onPanUpdate: (details) {
                                      if (_panning) {
                                        _panCanvas(details.delta);
                                        return;
                                      }
                                      final id = _dragId;
                                      if (id == null) {
                                        return;
                                      }
                                      if (!_dragging) {
                                        final start = _dragStartLocal;
                                        if (start == null ||
                                            (details.localPosition - start)
                                                    .distance <
                                                6) {
                                          return;
                                        }
                                        _grabEntry(id, start);
                                      }
                                      _updateEntryDrop(details.localPosition);
                                    },
                                    onPanEnd: (_) {
                                      _endPan();
                                      if (_dragging) {
                                        _finishDrag();
                                      } else {
                                        _dragId = null;
                                      }
                                    },
                                    onPanCancel: () {
                                      _endPan();
                                      _clearEntryDrag();
                                    },
                                    // Scale first so the drawing is painted at its final size (keeps
                                    // glyphs crisp), then shift it by the padding.
                                    child: Transform.translate(
                                      offset: Offset(padX * zoom, padY * zoom),
                                      child: Transform.scale(
                                        scale: zoom,
                                        alignment: Alignment.topLeft,
                                        child: RepaintBoundary(
                                          child: CustomPaint(
                                            size: layout.size,
                                            painter: OutlinePainter(
                                              colors: colors,
                                              layout: layout,
                                              selectedId: session.selectedId,
                                              hover: _hover,
                                              taskTime: _taskTime,
                                              textCache: _textCache,
                                              dragTargetId: _dropTargetId,
                                              dropBefore: _dropBefore,
                                              grabbedEntry: _grabbedEntry,
                                              grabbedEntryOffset: _dragOffset,
                                              editingId: _editingId,
                                              showMetadata: _showMetadata,
                                              hideEmptyCounts:
                                                  widget.hideEmptyCounts,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (_editRect != null)
                              Positioned(
                                left: (_editRect!.left + padX) * zoom,
                                top: (_editRect!.top + padY) * zoom,
                                width: _editRect!.width * zoom,
                                // Centre the field at its natural height. The
                                // title area is the minimum, so wrapped input
                                // can still grow downwards.
                                child: Container(
                                  constraints: BoxConstraints(
                                    minHeight: _editRect!.height * zoom,
                                  ),
                                  alignment: Alignment.center,
                                  // The edit fill leaves the title baseline in place.
                                  child: Material(
                                    color: editFill,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: TextField(
                                      controller: _editController,
                                      focusNode: _editFocus,
                                      autofocus: true,
                                      // Hard cap on the title. A LengthLimiting
                                      // formatter also blocks paste beyond the
                                      // limit, which a controller listener would
                                      // only correct after the fact.
                                      inputFormatters: <TextInputFormatter>[
                                        LengthLimitingTextInputFormatter(
                                          kMaxTitleLength,
                                        ),
                                      ],
                                      // Titles are displayed wrapped every
                                      // kTitleWrapLength characters. Mirror that
                                      // here so the field grows exactly like the
                                      // painted title will.
                                      maxLines: null,
                                      minLines: 1,
                                      scrollPadding:
                                          _editingId == _anchoredNewChildId
                                          ? EdgeInsets.zero
                                          : const EdgeInsets.all(20),
                                      keyboardType: TextInputType.text,
                                      textInputAction: TextInputAction.done,
                                      // The painted title is centred in
                                      // its area; a top-aligned field
                                      // would jump up when editing
                                      // starts.
                                      textAlignVertical:
                                          TextAlignVertical.center,
                                      // Match the painted title, which is centred.
                                      textAlign: TextAlign.center,
                                      cursorColor: editColor,
                                      style: TextStyle(
                                        // Same size, family and weight as
                                        // the painter, so the text does
                                        // not shift or resize on entering
                                        // edit mode. Box headers are bold,
                                        // rows are not.
                                        fontSize:
                                            AppMetrics.titleFontSize * zoom,
                                        fontFamily: AppTypography.family,
                                        color: editColor,
                                        fontWeight: _editingBoxHeader
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        height:
                                            AppMetrics.titleLineHeight /
                                            AppMetrics.titleFontSize,
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 2,
                                        ),
                                        border: InputBorder.none,
                                        filled: false,
                                        fillColor: Colors.transparent,
                                      ),
                                      onSubmitted: (_) => commitTitleEdit(),
                                      onTapOutside: (_) => commitTitleEdit(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: _topInset,
            left: toolbarRect == null ? 16 : toolbarRect.right + 8,
            right: 16,
            child: Align(
              alignment: Alignment.topRight,
              child: TaskStatusSummary(
                document: session.document,
                taskTime: _taskTime,
                onStatusPressed: widget.onStatusPressed,
              ),
            ),
          ),
          // Bottom-right zoom control, floating above the scroll views.
          Positioned(
            right: 16,
            bottom: 16,
            child: ZoomControl(
              zoom: zoom,
              minZoom: DocumentSession.minZoom,
              maxZoom: DocumentSession.maxZoom,
              onZoomIn: () => zoomBy(DocumentSession.zoomStep),
              onZoomOut: () => zoomBy(1 / DocumentSession.zoomStep),
              onZoomChanged: zoomTo,
            ),
          ),
        ],
      );
      final previews = TaskPreviewBadges(
        toolbarRect: toolbarRect,
        layout: layout,
        selectedId: session.selectedId,
        onDetailsChanged: (id, details) {
          if (!mounted || !identical(widget.session, session)) return;
          final workspace = context.read<WorkspaceController>();
          if (identical(workspace.active, session)) {
            workspace.setDetailsInActive(id, details);
          }
        },
        bounds: scrollBounds,
        viewport: viewport,
        zoom: zoom,
        horizontal: _horizontal,
        vertical: _vertical,
        enabled: showPreviews,
        child: canvas,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          previews,
          if (toolbarTarget != null && toolbarRect != null)
            _taskToolbar(toolbarTarget, toolbarRect, colors),
        ],
      );
    },
  );
}

/// The toolbar can overlap nearby tasks. Check modifiers at hit-test
/// time so a shortcut click can reach that entry even before the next frame.
class _ToolbarHitRegion extends SingleChildRenderObjectWidget {
  const _ToolbarHitRegion({required super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) => _ToolbarHitBox();
}

class _ToolbarHitBox extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed) return false;
    return super.hitTest(result, position: position);
  }
}

/// A quiet, viewport-sized backdrop that stays behind the scroll views.
class _CanvasGrid extends CustomPainter {
  const _CanvasGrid(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 24.0;
    canvas.drawPoints(
      PointMode.points,
      <Offset>[
        for (var y = spacing / 2; y < size.height; y += spacing)
          for (var x = spacing / 2; x < size.width; x += spacing) Offset(x, y),
      ],
      Paint()
        ..color = color
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _CanvasGrid oldDelegate) =>
      oldDelegate.color != color;
}

/// Updates viewport alignment against the incoming animation frame's bounds.
class _CanvasScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _CanvasScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
  );

  void alignForView(double value) =>
      (position as _CanvasScrollPosition).alignForView(value);

  void shiftForLayout(double displacement, double maxExtent) {
    if (!hasClients || displacement.abs() < 0.0001) {
      return;
    }
    final target = (offset + displacement).clamp(0.0, math.max(0.0, maxExtent));
    position.correctBy(target - offset);
  }
}

class _CanvasScrollPosition extends ScrollPositionWithSingleContext {
  _CanvasScrollPosition({
    required super.physics,
    required super.context,
    required super.oldPosition,
    required super.initialPixels,
    required super.keepScrollOffset,
  });

  void alignForView(double value) {
    if (activity is! IdleScrollActivity) {
      goIdle();
    }
    if (pixels != value) {
      // The caller clamps to the incoming frame's extents. Using jumpTo here
      // would settle against the outgoing extents before the scale changes.
      forcePixels(value);
    }
  }
}

/// Claims a bound button on press, then runs it only if it becomes a tap.
class _MouseShortcutTap extends BaseTapGestureRecognizer {
  _MouseShortcutTap() : super(supportedDevices: {PointerDeviceKind.mouse});

  late AppCommand? Function(PointerDownEvent event) lookup;
  late VoidCallback Function(AppCommand command, Offset position) capture;
  VoidCallback? _action;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      state == GestureRecognizerState.ready &&
      super.isPointerAllowed(event) &&
      lookup(event) != null;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    final command = lookup(event);
    if (command == null) {
      return;
    }
    _action = capture(command, event.localPosition);
    super.addAllowedPointer(event);
    // The same press must not also select, drag, or open the normal menu.
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleTapDown({required PointerDownEvent down}) {}

  @override
  void handleTapUp({
    required PointerDownEvent down,
    required PointerUpEvent up,
  }) {
    final action = _action;
    _action = null;
    action?.call();
  }

  @override
  void handleTapCancel({
    required PointerDownEvent down,
    PointerCancelEvent? cancel,
    required String reason,
  }) {
    _action = null;
  }

  @override
  String get debugDescription => 'mouse shortcut';
}
