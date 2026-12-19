/// The tab bar: one tab per open task tree, drag reordering and an overflow
/// menu for tabs that do not fit.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_language.dart';
import '../../services/save_prompt.dart';
import '../../state/document_session.dart';
import '../../state/workspace_controller.dart';
import '../app_palette.dart';

/// Height of the tab bar.
const double kTabBarHeight = 40;
const double _tabWidth = 160;

String _tabLabel(BuildContext context, DocumentSession session) {
  if (session.filePath != null ||
      !identical(session.document, session.file.root)) {
    return session.tabLabel;
  }
  return context.tr('Untitled') + (session.dirty ? ' *' : '');
}

/// Bottom tab strip listing every open document.
class TabStrip extends StatefulWidget {
  const TabStrip({super.key});

  @override
  State<TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<TabStrip> {
  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceController>();
    final sessions = workspace.sessions;
    final colors = AppColors.of(context);

    return Container(
      height: kTabBarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: colors.chrome,
        border: Border(top: BorderSide(color: colors.toolbarBorder)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Reserve room for the overflow button.
          final hasOverflowRoom =
              sessions.length * _tabWidth > constraints.maxWidth - 36;
          final available = constraints.maxWidth - (hasOverflowRoom ? 36 : 0);
          final maxVisible = (available / _tabWidth).floor().clamp(1, 64);
          final needsOverflow = hasOverflowRoom && sessions.length > maxVisible;
          final visible = needsOverflow
              ? sessions.take(maxVisible).toList()
              : sessions;

          return Row(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (var i = 0; i < visible.length; i++)
                        _Tab(
                          key: ObjectKey(visible[i]),
                          session: visible[i],
                          index: i,
                          active: identical(visible[i], workspace.active),
                          onActivate: () => workspace.activate(i),
                          onClose: () =>
                              closeDocumentTab(context, workspace, visible[i]),
                          onReorder: (from, to) =>
                              workspace.reorderTabs(from, to),
                        ),
                    ],
                  ),
                ),
              ),
              if (needsOverflow)
                PopupMenuButton<int>(
                  tooltip: context.tr('Show all tabs'),
                  icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                  padding: EdgeInsets.zero,
                  itemBuilder: (context) => <PopupMenuEntry<int>>[
                    for (var i = 0; i < sessions.length; i++)
                      PopupMenuItem<int>(
                        value: i,
                        child: Text(
                          _tabLabel(context, sessions[i]),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                  ],
                  onSelected: workspace.activate,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.session,
    required this.index,
    required this.active,
    required this.onActivate,
    required this.onClose,
    required this.onReorder,
  });

  final DocumentSession session;
  final int index;
  final bool active;
  final VoidCallback onActivate;
  final VoidCallback onClose;
  final void Function(int from, int to) onReorder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tab = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onActivate,
        child: Container(
          height: 30,
          padding: const EdgeInsets.only(left: 12, right: 4),
          decoration: BoxDecoration(
            color: active ? colors.selectedFill : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: active ? colors.boxBorder : Colors.transparent,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _tabLabel(context, session),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: active ? colors.entryText : colors.entrySubText,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              SizedBox(
                width: 22,
                height: 22,
                child: IconButton(
                  iconSize: 13,
                  padding: EdgeInsets.zero,
                  color: colors.icon,
                  hoverColor: colors.selection.withValues(alpha: 0.1),
                  tooltip: context.tr('Close'),
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Draggable<int>(
      data: index,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          width: _tabWidth,
          height: 30,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.selectedFill,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            _tabLabel(context, session),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ),
      child: DragTarget<int>(
        onWillAcceptWithDetails: (details) => details.data != index,
        onAcceptWithDetails: (details) =>
            onReorder(details.data, details.data < index ? index + 1 : index),
        builder: (context, candidates, rejected) {
          return SizedBox(
            width: _tabWidth,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Padding(padding: const EdgeInsets.only(right: 4), child: tab),
                if (candidates.isNotEmpty)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 2,
                    child: ColoredBox(color: colors.selection),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
