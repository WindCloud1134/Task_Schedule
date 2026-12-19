/// The zoom control shown in the bottom-right corner of the canvas.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../app_palette.dart';
import '../app_theme.dart';

/// A capsule-shaped zoom control: `+ | 100% | -`.
///
/// The percentage in the middle is editable: click it, type a value and press
/// Enter. Values outside the allowed range are clamped rather than rejected, so
/// typing "999" lands on the maximum instead of doing nothing.
class ZoomControl extends StatefulWidget {
  const ZoomControl({
    super.key,
    required this.zoom,
    required this.onZoomIn,
    required this.onZoomOut,
    this.onZoomChanged,
    required this.minZoom,
    required this.maxZoom,
  });

  /// Current zoom, 1.0 being 100%.
  final double zoom;

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  /// Sets the zoom to an arbitrary level, used by the editable percentage.
  ///
  /// The control clamps the value to [minZoom]..[maxZoom] before calling this.
  final ValueChanged<double>? onZoomChanged;

  /// Bounds used to grey out the buttons at the limits.
  final double minZoom;
  final double maxZoom;

  @override
  State<ZoomControl> createState() => _ZoomControlState();
}

class _ZoomControlState extends State<ZoomControl> {
  AppColors get _colors => AppColors.of(context);

  /// Whether the percentage is currently being typed into.
  bool _editing = false;

  final TextEditingController _percentController = TextEditingController();
  final FocusNode _percentFocus = FocusNode(debugLabel: 'zoom-percent');
  final FocusNode _percentKeyFocus = FocusNode(debugLabel: 'zoom-percent-keys');

  @override
  void initState() {
    super.initState();
    _percentFocus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _percentFocus.removeListener(_onFocusChanged);
    _percentFocus.dispose();
    _percentKeyFocus.dispose();
    _percentController.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_percentFocus.hasFocus && _editing) {
      _commitPercent();
    }
  }

  /// Enters edit mode with the current value selected, so typing replaces it.
  void _beginEditing() {
    final text = '${(widget.zoom * 100).round()}';
    _percentController.text = text;
    _percentController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
    setState(() => _editing = true);
    _percentFocus.requestFocus();
  }

  /// Applies the typed value, clamped to the allowed range.
  void _commitPercent() {
    if (!_editing) {
      return;
    }
    setState(() => _editing = false);

    final typed = double.tryParse(_percentController.text.trim());
    if (typed == null) {
      // Unparsable input falls back to the current zoom instead of jumping.
      return;
    }
    final clamped = (typed / 100).clamp(widget.minZoom, widget.maxZoom);
    widget.onZoomChanged?.call(clamped);
  }

  void _cancelEditing() {
    if (!_editing) {
      return;
    }
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final canZoomIn = widget.zoom < widget.maxZoom - 0.0001;
    final canZoomOut = widget.zoom > widget.minZoom + 0.0001;

    return _capsule(canZoomIn: canZoomIn, canZoomOut: canZoomOut);
  }

  Widget _capsule({required bool canZoomIn, required bool canZoomOut}) {
    const radius = Radius.circular(999);
    return DecoratedBox(
      // No fill: the control sits directly on the canvas so the drawing shows
      // through. The border is what makes it readable against the background.
      decoration: BoxDecoration(
        border: Border.all(color: _colors.connector),
        borderRadius: const BorderRadius.all(radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _segmentButton(
            icon: Icons.add,
            tooltip: context.tr('Zoom in'),
            enabled: canZoomIn,
            onPressed: widget.onZoomIn,
            first: true,
          ),
          _divider(),
          _percentageField(),
          _divider(),
          _segmentButton(
            icon: Icons.remove,
            tooltip: context.tr('Zoom out'),
            enabled: canZoomOut,
            onPressed: widget.onZoomOut,
            first: false,
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(width: 1, height: 18, color: _colors.boxBorder);
  }

  /// The middle segment: a read-only label that turns into an input on click.
  Widget _percentageField() {
    final style = TextStyle(
      fontSize: 12,
      fontFamily: AppTypography.family,
      color: _colors.entryText,
      fontWeight: FontWeight.w600,
    );

    if (!_editing) {
      return Tooltip(
        message: context.tr('Click to set zoom'),
        waitDuration: const Duration(milliseconds: 600),
        child: InkWell(
          onTap: _beginEditing,
          child: SizedBox(
            width: 64,
            height: 28,
            child: Center(
              child: Text('${(widget.zoom * 100).round()}%', style: style),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 64,
      height: 28,
      child: KeyboardListener(
        focusNode: _percentKeyFocus,
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _cancelEditing();
          }
        },
        child: TextField(
          controller: _percentController,
          focusNode: _percentFocus,
          autofocus: true,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          // Digits only: the field is a percentage, the % sign is a suffix.
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          keyboardType: TextInputType.number,
          style: style,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            hintText: '',
          ),
          onSubmitted: (_) => _commitPercent(),
          onTapOutside: (_) => _commitPercent(),
        ),
      ),
    );
  }

  Widget _segmentButton({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onPressed,
    required bool first,
  }) {
    const radius = Radius.circular(999);
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        onTap: enabled ? onPressed : null,
        borderRadius: BorderRadius.horizontal(
          left: first ? radius : Radius.zero,
          right: first ? Radius.zero : radius,
        ),
        child: SizedBox(
          width: 32,
          height: 28,
          child: Icon(
            icon,
            size: 16,
            color: enabled ? _colors.icon : _colors.icon.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }
}
