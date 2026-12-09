import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/ui/dialogs/task_note_controller.dart';

void main() {
  test(
    'insertion in repeated text preserves formatting on the correct characters',
    () {
      final controller = TaskNoteController('aa', [
        (start: 0, end: 1, marks: 1),
      ]);
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: 1);
      controller.toggleMark(NoteMark.bold);
      controller.value = const TextEditingValue(
        text: 'aaa',
        selection: TextSelection.collapsed(offset: 2),
      );
      expect(controller.spans, [(start: 0, end: 1, marks: 1)]);
    },
  );

  test('Enter continues a numbered list and a blank item ends the list', () {
    final controller = TaskNoteController('1. Before\n2. After', []);
    addTearDown(controller.dispose);
    controller.selection = const TextSelection.collapsed(offset: 9);
    controller.value = const TextEditingValue(
      text: '1. Before\n\n2. After',
      selection: TextSelection.collapsed(offset: 10),
    );
    expect(controller.text, '1. Before\n2. \n3. After');
    expect(controller.selection.baseOffset, 13);

    controller.value = const TextEditingValue(
      text: '1. Before\n2. \n\n3. After',
      selection: TextSelection.collapsed(offset: 14),
    );
    expect(controller.text, '1. Before\n\n1. After');
    expect(controller.selection.baseOffset, 10);
  });
}
