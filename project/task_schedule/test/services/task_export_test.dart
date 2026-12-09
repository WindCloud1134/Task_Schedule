import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:task_schedule/model/task_details.dart';
import 'package:task_schedule/model/task_document.dart';
import 'package:task_schedule/model/task_node.dart';
import 'package:task_schedule/services/task_excel_import.dart';
import 'package:task_schedule/services/task_export.dart';
import 'package:task_schedule/ui/app_palette.dart';
import 'package:task_schedule/ui/tree/outline_layout.dart';

void main() {
  test('SVG exports task text as escaped vector markup', () {
    final document = TaskDocument.empty();
    document.mainTask.title = 'Root & <review>';
    final layout = computeOutlineLayout(
      document.mainTask,
      measureText: (text, _) => text.length * 8.0,
    );
    final svg = utf8.decode(
      encodeTaskSvg(layout, AppThemePreset.indigo.colors),
    );
    expect(svg, startsWith('<svg '));
    expect(svg, contains('<rect '));
    expect(svg, contains('Root &amp; &lt;review&gt;'));
    expect(svg, endsWith('</svg>'));
  });

  test('Excel includes collapsed and related tasks as safe text cells', () {
    final root = TaskDocument.empty();
    final child = root.addChild(root.mainTask.id)!;
    child.title = '=1+2';
    root.addDependency(title: 'Parallel & planning');

    final zip = ZipDecoder().decodeBytes(encodeTaskExcel(root), verify: true);
    expect(zip.findFile('xl/workbook.xml'), isNotNull);
    final sheet = utf8.decode(
      zip.findFile('xl/worksheets/sheet1.xml')!.content as List<int>,
    );
    expect(sheet, contains('<t xml:space="preserve">=1+2</t>'));
    expect(sheet, contains('Parallel &amp; planning'));
    final table = utf8.decode(
      zip.findFile('xl/tables/table1.xml')!.content as List<int>,
    );
    expect(table, contains('autoFilter ref="A5:M8"'));
    expect(sheet, contains('<tableParts count="1">'));
    expect(sheet, contains('topLeftCell="E6"'));
    expect(sheet, contains('<dataValidations count="3">'));
    expect(zip.findFile('xl/worksheets/sheet2.xml'), isNotNull);
    expect(sheet, isNot(contains('<f>')));
  });

  test('import restores nested related trees, even when their names match', () {
    final plan = TaskDocument.empty();
    final first = plan.addDependency(title: 'Same name');
    plan.addDependency(title: 'Same name');
    final nested = first.addDependency(title: 'Nested');
    final child = nested.addChild(nested.mainTask.id)!
      ..title = 'Report & review'
      ..status = TaskStatus.completed
      ..start = DateTime(2000, 6, 1)
      ..startPrecision = TaskTimePrecision.date
      ..end = DateTime(2000, 6, 2, 10)
      ..endPrecision = TaskTimePrecision.hour
      ..details = TaskDetails(
        note: 'One\nTwo',
        websites: ['https://example.com'],
        owner: 'Product team',
        priority: TaskPriority.high,
        deliverable: 'Approved launch checklist',
      );
    final imported = decodeTaskExcel(Uint8List.fromList(encodeTaskExcel(plan)));
    expect(imported.dependencies, hasLength(2));
    expect(imported.dependencies.last.dependencies, isEmpty);
    final result = imported
        .dependencies
        .first
        .dependencies
        .single
        .mainTask
        .children
        .single;
    expect(result.title, child.title);
    expect(result.status, child.status);
    expect(result.timeRangeLabel, child.timeRangeLabel);
    expect(result.details.note, child.details.note);
    expect(result.details.websites, child.details.websites);
    final savedPlan = TaskDocument.parse(imported.toJsonString());
    final savedDetails = savedPlan
        .dependencies
        .first
        .dependencies
        .single
        .mainTask
        .children
        .single
        .details;
    expect(savedDetails.owner, 'Product team');
    expect(savedDetails.priority, TaskPriority.high);
    expect(savedDetails.deliverable, 'Approved launch checklist');
  });

  test('accepts the original workbook layout without ID columns', () {
    final workbook = _replaceSheet(TaskDocument.empty(), (_) {
      String row(List<String> values) =>
          '<row>${values.map((value) => '<c t="inlineStr"><is><t>$value</t></is></c>').join()}</row>';
      return '<worksheet><sheetData>'
          '${row(['Task', 'Tree', 'Parent path', 'Depth', 'Status', 'Time range', 'Notes', 'Websites', 'File links'])}'
          '${row(['Plan', 'Plan', '', '0'])}'
          '${row(['Parallel', 'Parallel', 'Plan', '0'])}'
          '${row(['Study', 'Parallel', 'Plan / Parallel', '1'])}'
          '</sheetData></worksheet>';
    }, legacy: true);
    final imported = decodeTaskExcel(workbook);
    expect(
      imported.dependencies.single.mainTask.children.single.title,
      'Study',
    );
  });

  test('import accepts sorted rows and rejects circular parent IDs', () {
    final plan = TaskDocument.empty();
    final child = plan.addChild(plan.mainTask.id)!..title = 'Design';
    plan.addChild(child.id)!.title = 'Review';
    final sorted = _replaceSheet(plan, (sheet) {
      final rows = RegExp(r'<row r="[678]">.*?</row>')
          .allMatches(sheet)
          .toList();
      return sheet.replaceRange(
        rows.first.start,
        rows.last.end,
        rows.reversed.map((row) => row[0]).join(),
      );
    });
    final imported = decodeTaskExcel(sorted);
    expect(imported.mainTask.children.single.children.single.title, 'Review');

    final cycle = _replaceSheet(
      plan,
      (sheet) => sheet.replaceFirst(
        '<c r="B7" s="0" t="inlineStr"><is><t xml:space="preserve">T-1',
        '<c r="B7" s="0" t="inlineStr"><is><t xml:space="preserve">T-3',
      ),
    );
    expect(
      () => decodeTaskExcel(cycle),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('cycle'),
        ),
      ),
    );
  });

  test('reads a timestamp entered into a date-formatted Excel column', () {
    final plan = TaskDocument.empty();
    plan.mainTask.start = DateTime(2000, 6, 1, 8, 30);
    final bytes = _replaceSheet(
      plan,
      (sheet) => sheet.replaceFirst('<c r="H6" s="6">', '<c r="H6" s="4">'),
    );
    final task = decodeTaskExcel(bytes).mainTask;
    expect(task.start, DateTime(2000, 6, 1, 8, 30));
    expect(task.startPrecision, TaskTimePrecision.minute);
  });

  test('reports a missing required header', () {
    final bytes = _replaceSheet(
      TaskDocument.empty(),
      (sheet) => sheet.replaceFirst('Planned Finish', 'Finish'),
    );
    expect(
      () => decodeTaskExcel(bytes),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Planned Finish'),
        ),
      ),
    );
  });

  test('reads shared strings and column references written by Excel', () {
    final bytes = _replaceSheet(
      TaskDocument.empty(),
      (sheet) => sheet.replaceFirst(
        '<c r="D6" s="0" t="inlineStr"><is><t xml:space="preserve">Main Task</t></is></c>',
        '<c r="D6" t="s"><v>0</v></c>',
      ),
      sharedStrings:
          '<sst><si><r><t>Main </t></r><r><t>Task</t></r></si></sst>',
    );
    expect(decodeTaskExcel(bytes).mainTask.title, 'Main Task');
  });
}

Uint8List _replaceSheet(
  TaskDocument plan,
  String Function(String) replace, {
  String? sharedStrings,
  bool legacy = false,
}) {
  const path = 'xl/worksheets/sheet1.xml';
  final zip = ZipDecoder().decodeBytes(encodeTaskExcel(plan));
  final updated = Archive();
  for (final entry in zip.files) {
    if (entry.name == path) {
      final bytes = utf8.encode(
        replace(utf8.decode(entry.content as List<int>)),
      );
      updated.addFile(ArchiveFile(path, bytes.length, bytes));
    } else if (legacy && entry.name == 'xl/workbook.xml') {
      final bytes = utf8.encode(
        utf8
            .decode(entry.content as List<int>)
            .replaceFirst('Project Plan', 'Tasks'),
      );
      updated.addFile(ArchiveFile(entry.name, bytes.length, bytes));
    } else {
      updated.addFile(entry);
    }
  }
  if (sharedStrings != null) {
    final bytes = utf8.encode(sharedStrings);
    updated.addFile(ArchiveFile('xl/sharedStrings.xml', bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(updated)!);
}
