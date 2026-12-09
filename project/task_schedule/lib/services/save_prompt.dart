/// Save / discard / cancel prompt used when closing dirty documents.
library;

import 'package:flutter/material.dart';

import '../state/document_session.dart';
import '../state/workspace_controller.dart';

/// The user's choice in the save prompt.
enum SavePromptAction { save, discard, cancel }

/// Shows a modal prompt for [displayName]. Returns null when dismissed.
Future<SavePromptAction?> showSavePrompt(
  BuildContext context,
  String displayName,
) {
  return showDialog<SavePromptAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Unsaved changes', style: TextStyle(fontSize: 16)),
        content: Text(
          'Do you want to save the changes you made to "$displayName"?',
          style: const TextStyle(fontSize: 13),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(SavePromptAction.cancel),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(SavePromptAction.discard),
            child: const Text("Don't Save"),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(SavePromptAction.save),
            child: const Text('Save'),
          ),
        ],
      );
    },
  );
}

/// Confirms discarding or saving changes to the file behind this tab.
Future<bool> confirmCloseSession(
  BuildContext context,
  WorkspaceController workspace,
  DocumentSession session,
) async {
  final action = await showSavePrompt(context, session.fileDisplayName);
  switch (action) {
    case SavePromptAction.save:
      final outcome = await workspace.save(session);
      return outcome == SaveOutcome.saved && !session.dirty;
    case SavePromptAction.discard:
      return true;
    case SavePromptAction.cancel:
    case null:
      return false;
  }
}

/// Asks once per dirty file before closing all tabs in the workspace.
Future<bool> confirmCloseWorkspace(
  BuildContext context,
  WorkspaceController workspace,
) async {
  final prompted = <OpenTaskFile>{};
  for (final session in workspace.sessions) {
    if (!session.dirty || !prompted.add(session.file)) {
      continue;
    }
    if (!context.mounted ||
        !await confirmCloseSession(context, workspace, session)) {
      return false;
    }
  }
  return context.mounted;
}

/// Closes a tab while keeping the shared file alive in any other open tabs.
Future<void> closeDocumentTab(
  BuildContext context,
  WorkspaceController workspace,
  DocumentSession session,
) async {
  if (session.dirty &&
      workspace.isLastTabForFile(session) &&
      !await confirmCloseSession(context, workspace, session)) {
    return;
  }
  workspace.close(session);
}
