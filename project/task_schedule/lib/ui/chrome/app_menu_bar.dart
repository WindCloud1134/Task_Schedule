/// The application menu bar: File, Edit, View, Theme, Settings and Help.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_language.dart';
import '../../state/shortcut_preferences.dart';
import '../../state/workspace_controller.dart';
import '../app_palette.dart';
import '../shell/app_shell.dart' show canRunCommand;

class AppMenuBar extends StatelessWidget {
  const AppMenuBar({
    super.key,
    required this.bindings,
    required this.onCommand,
    required this.onLanguage,
  });

  final ShortcutBindings bindings;
  final ValueChanged<AppCommand> onCommand;
  final ValueChanged<AppLanguage> onLanguage;

  static const _style = TextStyle(fontSize: 13);
  static const _itemButtonStyle = ButtonStyle(
    padding: WidgetStatePropertyAll<EdgeInsets>(
      EdgeInsets.symmetric(horizontal: 12),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MenuBar(
      style: const MenuStyle(
        elevation: WidgetStatePropertyAll<double>(0),
        padding: WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.zero),
        backgroundColor: WidgetStatePropertyAll<Color>(Colors.transparent),
      ),
      children: [
        _menu(context.tr('File'), [
          _command(AppCommand.newFile),
          _command(AppCommand.open),
          _command(AppCommand.recentFiles),
          _command(AppCommand.restoreWorkspace),
          _command(AppCommand.recoverDrafts),
          _command(AppCommand.save),
          _menu(context.tr('Import'), [
            _command(AppCommand.importExcel, label: 'Excel…'),
            _command(AppCommand.importLegacyTask, label: 'Legacy Task File…'),
          ]),
          _menu(context.tr('Export'), [
            _command(AppCommand.exportSvg, label: 'SVG…'),
            _command(AppCommand.exportExcel, label: 'Excel…'),
          ]),
          _command(AppCommand.closeTab),
          const Divider(height: 1),
          _command(AppCommand.exit),
        ]),
        _menu(context.tr('Edit'), [
          _command(AppCommand.findTask),
          _command(AppCommand.undo),
          _command(AppCommand.redo),
          const Divider(height: 1),
          _command(AppCommand.copyTask),
          _command(AppCommand.copySubtree),
          _command(AppCommand.pasteTask),
          const Divider(height: 1),
          _command(AppCommand.addChild),
          _command(AppCommand.addDependency),
          _command(AppCommand.rename),
          _command(AppCommand.quickStatus),
          _command(AppCommand.deleteSelected),
        ]),
        _menu(context.tr('View'), [
          _command(AppCommand.focusTask),
          _command(AppCommand.previousTab),
          _command(AppCommand.nextTab),
          const Divider(height: 1),
          _command(AppCommand.zoomIn),
          _command(AppCommand.zoomOut),
          _command(AppCommand.zoomReset),
          _command(AppCommand.fitCanvas),
          _command(AppCommand.hideEmptyCounts),
          const Divider(height: 1),
          MenuItemButton(
            style: _itemButtonStyle,
            onPressed: null,
            child: SizedBox(
              width: 230,
              child: Consumer<WorkspaceController>(
                builder: (context, workspace, _) {
                  final zoom = workspace.active?.zoom ?? 1.0;
                  return Text(
                    '${context.tr('Zoom')}: ${(zoom * 100).round()}%',
                    style: _style.copyWith(
                      color: AppColors.of(context).entrySubText,
                    ),
                  );
                },
              ),
            ),
          ),
        ]),
        MenuItemButton(
          style: const ButtonStyle(
            padding: WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.zero),
          ),
          onPressed: () => onCommand(AppCommand.theme),
          child: _menuLabel(context.tr('Theme')),
        ),
        _menu(context.tr('Settings'), [
          _command(AppCommand.shortcuts),
          _menu(context.tr('Language'), [
            for (final language in AppLanguage.values)
              MenuItemButton(
                style: _itemButtonStyle,
                onPressed: () => onLanguage(language),
                leadingIcon: SizedBox.square(
                  dimension: 18,
                  child: language == context.language
                      ? const Icon(Icons.check, size: 18)
                      : null,
                ),
                child: Text(language.nameInLanguage, style: _style),
              ),
          ]),
        ]),
        _menu(context.tr('Help'), [
          MenuItemButton(
            style: _itemButtonStyle,
            onPressed: null,
            child: SizedBox(
              width: 230,
              child: Text(context.tr('About Task Schedule'), style: _style),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _menu(String label, List<Widget> items) =>
      SubmenuButton(menuChildren: items, child: _menuLabel(label));

  Widget _menuLabel(String label) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Text(label, style: _style),
  );

  Widget _command(AppCommand command, {String? label}) {
    final shortcut = bindings[command]?.firstOrNull;
    // Keep availability current while the submenu is open.
    return Consumer<WorkspaceController>(
      builder: (context, workspace, _) => MenuItemButton(
        style: _itemButtonStyle,
        onPressed: canRunCommand(workspace, command)
            ? () => onCommand(command)
            : null,
        child: SizedBox(
          width: 230,
          child: Row(
            children: [
              Expanded(
                child: Text(context.tr(label ?? command.label), style: _style),
              ),
              if (shortcut != null)
                Text(
                  shortcutLabel(shortcut, language: context.language),
                  style: _style.copyWith(
                    color: AppColors.of(context).entrySubText,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
