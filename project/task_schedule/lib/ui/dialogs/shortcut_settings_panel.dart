import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../state/shortcut_preferences.dart';
import '../app_palette.dart';

class ShortcutSettingsPanel extends StatefulWidget {
  const ShortcutSettingsPanel({
    super.key,
    required this.initialBindings,
    required this.enabled,
  });

  final ShortcutBindings initialBindings;
  final bool enabled;

  @override
  ShortcutSettingsPanelState createState() => ShortcutSettingsPanelState();
}

class ShortcutSettingsPanelState extends State<ShortcutSettingsPanel> {
  static const _columnWidths = <int, TableColumnWidth>{
    0: FlexColumnWidth(5),
    1: FlexColumnWidth(6),
    2: FixedColumnWidth(64),
  };
  static const _cellPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);

  late ShortcutBindings _draft = Map.of(widget.initialBindings);
  // Keep older custom bindings editable, and keep the list stable until Apply.
  late final _commands = AppCommand.values
      .where(
        (command) =>
            command.defaults.isNotEmpty ||
            (widget.initialBindings[command]?.isNotEmpty ?? false),
      )
      .toList();
  final _tableScroll = ScrollController();
  ShortcutBindings get bindings => Map.of(_draft);

  void reset() => setState(() => _draft = defaultShortcuts());

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  Future<void> _record(AppCommand command) async {
    final shortcut = await showDialog<ShortcutBinding>(
      context: context,
      builder: (context) => _RecordShortcutDialog(command, _draft),
    );
    if (mounted && shortcut != null) {
      setState(
        () => _draft[command] = [
          shortcut,
          if (command.pairsKeyboardAndMouse)
            for (final previous in _draft[command] ?? const <ShortcutBinding>[])
              if ((previous.key == null) != (shortcut.key == null)) previous,
        ],
      );
    }
  }

  TableRow _shortcutRow(AppCommand command, TextStyle? descriptionStyle) {
    final shortcuts = _draft[command] ?? const [];
    final label = shortcuts.isEmpty
        ? context.tr('Unassigned')
        : shortcuts
              .map(
                (binding) => shortcutLabel(binding, language: context.language),
              )
              .join(' / ');
    final description = switch (command) {
      AppCommand.addChild => context.tr(
        'Add a child to a box or a sibling to an entry.',
      ),
      AppCommand.addEntryChild => context.tr(
        'Add a child under the selected entry.',
      ),
      _ => null,
    };

    return TableRow(
      children: [
        Padding(
          padding: _cellPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.tr(command.label)),
              if (description != null)
                Text(description, style: descriptionStyle),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: ValueKey(command),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onPressed: widget.enabled ? () => _record(command) : null,
              child: Text(label, textAlign: TextAlign.left),
            ),
          ),
        ),
        Center(
          child: IconButton(
            tooltip: context.isChinese
                ? '清除${context.tr(command.label)}快捷键'
                : 'Clear ${command.label}',
            onPressed: !widget.enabled || shortcuts.isEmpty
                ? null
                : () => setState(() => _draft[command] = []),
            icon: const Icon(Icons.close, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _shortcutTable(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final headerStyle = textTheme.labelMedium?.copyWith(
      color: colors.entryText,
      fontWeight: FontWeight.w600,
    );
    final descriptionStyle = textTheme.bodySmall?.copyWith(
      color: colors.entrySubText,
    );
    final divider = BorderSide(color: colors.toolbarBorder);
    final radius = BorderRadius.circular(10);

    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.fromBorderSide(divider),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          children: [
            Table(
              columnWidths: _columnWidths,
              border: TableBorder(bottom: divider, verticalInside: divider),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: colors.subTaskFill),
                  children: [
                    for (final label in ['Action', 'Shortcut', 'Clear'])
                      Padding(
                        padding: _cellPadding,
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.tr(label),
                            style: headerStyle,
                            textAlign: label == 'Clear'
                                ? TextAlign.center
                                : TextAlign.start,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Expanded(
              child: ColoredBox(
                color: colors.entryFill,
                child: Scrollbar(
                  controller: _tableScroll,
                  thumbVisibility: true,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      controller: _tableScroll,
                      child: Table(
                        columnWidths: _columnWidths,
                        defaultVerticalAlignment:
                            TableCellVerticalAlignment.middle,
                        border: TableBorder(
                          horizontalInside: divider,
                          verticalInside: divider,
                        ),
                        children: [
                          for (final command in _commands)
                            _shortcutRow(command, descriptionStyle),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.tr('Select a shortcut to record a key or mouse combination.'),
      ),
      const SizedBox(height: 12),
      Expanded(child: _shortcutTable(context)),
    ],
  );
}

class _RecordShortcutDialog extends StatefulWidget {
  const _RecordShortcutDialog(this.command, this.bindings);

  final AppCommand command;
  final ShortcutBindings bindings;

  @override
  State<_RecordShortcutDialog> createState() => _RecordShortcutDialogState();
}

class _RecordShortcutDialogState extends State<_RecordShortcutDialog> {
  String? _error;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (isShortcutModifier(event.logicalKey)) {
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    _acceptShortcut(
      ShortcutBinding.key(
        event.logicalKey,
        control: keyboard.isControlPressed,
        alt: keyboard.isAltPressed,
        shift: keyboard.isShiftPressed,
        meta: keyboard.isMetaPressed,
      ),
    );
    return KeyEventResult.handled;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) {
      return;
    }
    final button = ShortcutMouseButton.fromButtons(event.buttons);
    if (button == null) {
      return;
    }
    final keyboard = HardwareKeyboard.instance;
    _acceptShortcut(
      ShortcutBinding.mouse(
        button,
        control: keyboard.isControlPressed,
        alt: keyboard.isAltPressed,
        shift: keyboard.isShiftPressed,
        meta: keyboard.isMetaPressed,
      ),
    );
  }

  void _acceptShortcut(ShortcutBinding shortcut) {
    if (!isAssignableShortcut(shortcut)) {
      setState(
        () => _error = shortcut.button != null
            ? context.tr('Hold Ctrl or Alt while clicking.')
            : context.tr('Use Ctrl or Alt with a key, F1–F12, or Delete.'),
      );
      return;
    }
    for (final entry in widget.bindings.entries) {
      if (entry.key != widget.command && entry.value.contains(shortcut)) {
        setState(
          () => _error = context.isChinese
              ? '${shortcutLabel(shortcut, language: context.language)} 已分配给「${context.tr(entry.key.label)}」。'
              : '${shortcutLabel(shortcut)} is assigned to ${entry.key.label}.',
        );
        return;
      }
    }
    Navigator.of(context).pop(shortcut);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AlertDialog(
      backgroundColor: colors.canvas,
      title: Text(context.tr(widget.command.label)),
      content: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onPointerDown,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.entryFill,
                    border: Border.all(color: colors.toolbarBorder),
                  ),
                  child: Text(
                    context.tr(
                      'Press a key combination, or hold Ctrl or Alt and click here. Press Esc to cancel.',
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}
