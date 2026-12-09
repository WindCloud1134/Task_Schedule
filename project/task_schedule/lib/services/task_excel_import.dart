import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

import '../model/task_details.dart';
import '../model/task_document.dart';
import '../model/task_node.dart';
import '../ui/task_status_style.dart';
import 'task_excel_format.dart';

Future<TaskDocument?> pickTaskWorkbook() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Excel workbooks', extensions: ['xlsx']),
    ],
  );
  if (file == null) return null;
  if (!file.name.toLowerCase().endsWith('.xlsx')) {
    throw const FormatException('Choose an Excel (.xlsx) workbook.');
  }
  return decodeTaskExcel(await file.readAsBytes());
}

TaskDocument decodeTaskExcel(Uint8List bytes) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    final workbook = _readPart(zip, 'xl/workbook.xml');
    final sheets = _child(workbook, 'sheets');
    final isPlan =
        sheets != null &&
        _children(
          sheets,
          'sheet',
        ).any((sheet) => sheet.getAttribute('name') == planSheetName);
    final rows = _readWorkbookRows(
      zip,
      workbook,
      isPlan ? planSheetName : 'Tasks',
    );
    return _readTaskRows(isPlan ? _normalizePlanRows(rows) : rows);
  } on ArchiveException {
    throw const FormatException('The file is not a readable Excel workbook.');
  } on XmlException {
    throw const FormatException('The Excel workbook contains invalid XML.');
  } on RangeError {
    throw const FormatException('The Excel workbook is damaged or incomplete.');
  }
}

Iterable<XmlElement> _children(XmlElement element, String name) =>
    element.childElements.where((child) => child.name.local == name);

XmlElement? _child(XmlElement element, String name) =>
    _children(element, name).firstOrNull;

XmlElement _readPart(Archive zip, String name) {
  final entry = zip.findFile(name);
  if (entry == null) throw FormatException('Missing workbook part: $name.');
  return XmlDocument.parse(utf8.decode(entry.content as List<int>)).rootElement;
}

Iterable<_WorkbookRow> _readWorkbookRows(
  Archive zip,
  XmlElement workbook,
  String sheetName,
) sync* {
  final sheets = _child(workbook, 'sheets');
  final sheet = sheets == null
      ? null
      : _children(sheets, 'sheet')
            .where((element) => element.getAttribute('name') == sheetName)
            .firstOrNull;
  if (sheet == null) {
    throw const FormatException(
      'The workbook needs a Project Plan or Tasks sheet.',
    );
  }
  final id = sheet.attributes
      .where((attribute) => attribute.name.local == 'id')
      .firstOrNull
      ?.value;
  final relations = _readPart(zip, 'xl/_rels/workbook.xml.rels');
  final relation = _children(relations, 'Relationship')
      .where(
        (element) =>
            element.getAttribute('Id') == id &&
            (element.getAttribute('Type')?.endsWith('/worksheet') ?? false),
      )
      .firstOrNull;
  final target = relation?.getAttribute('Target');
  if (target == null || relation?.getAttribute('TargetMode') == 'External') {
    throw const FormatException('The Tasks sheet could not be loaded.');
  }
  final sheetPath = Uri.parse('/xl/workbook.xml').resolve(target).path;
  final data = _child(_readPart(zip, sheetPath.substring(1)), 'sheetData');
  if (data == null) throw const FormatException('The Tasks sheet has no rows.');

  String text(XmlElement item) {
    final result =
        _children(item, 't').map((value) => value.innerText).join() +
        _children(
          item,
          'r',
        ).map((run) => _child(run, 't')?.innerText ?? '').join();
    return result.replaceAllMapped(
      RegExp(r'_x([0-9a-fA-F]{4})_'),
      (match) => String.fromCharCode(int.parse(match[1]!, radix: 16)),
    );
  }

  final sharedStrings = zip.findFile('xl/sharedStrings.xml') == null
      ? const <String>[]
      : _children(
          _readPart(zip, 'xl/sharedStrings.xml'),
          'si',
        ).map(text).toList();
  final dates = sheetName == planSheetName
      ? _dateStyles(zip)
      : const <int, TaskTimePrecision>{};
  final date1904 = _child(workbook, 'workbookPr')?.getAttribute('date1904');
  final epoch = date1904 == '1' || date1904 == 'true'
      ? DateTime.utc(1904)
      : DateTime.utc(1899, 12, 30);
  var rowIndex = 0;
  for (final row in _children(data, 'row')) {
    rowIndex++;
    final number = row.getAttribute('r') ?? '$rowIndex';
    final cells = <int, String>{};
    var nextColumn = 0;
    for (final cell in _children(row, 'c')) {
      final reference = cell.getAttribute('r');
      if (reference != null) {
        final letters = RegExp(r'^([A-Z]{1,3})[0-9]+$')
            .firstMatch(reference)?[1];
        if (letters == null) {
          throw FormatException('Row $number: Invalid cell reference.');
        }
        nextColumn =
            letters.codeUnits.fold(0, (n, letter) => n * 26 + letter - 64) - 1;
      }
      if (_child(cell, 'f') != null) {
        throw FormatException('Row $number: Replace formulas with values.');
      }
      final value = _child(cell, 'v')?.innerText ?? '';
      final type = cell.getAttribute('t');
      String content;
      if (type == 's') {
        final index = int.tryParse(value);
        if (index == null || index < 0 || index >= sharedStrings.length) {
          throw FormatException('Row $number: Invalid shared text.');
        }
        content = sharedStrings[index];
      } else if (type == 'inlineStr') {
        final inline = _child(cell, 'is');
        content = inline == null ? '' : text(inline);
      } else if (type == 'e') {
        throw FormatException('Row $number: Replace error cells with values.');
      } else if (type == 'd' && sheetName == planSheetName) {
        final date = DateTime.tryParse(value);
        if (date == null) {
          throw FormatException('Row $number: Invalid Excel date.');
        }
        content = TaskNode.formatStamp(
          date,
          precision: value.contains('T')
              ? TaskTimePrecision.minute
              : TaskTimePrecision.date,
        );
      } else {
        final precision = dates[int.tryParse(cell.getAttribute('s') ?? '')];
        final serial = double.tryParse(value);
        content =
            precision != null &&
                serial != null &&
                serial.isFinite &&
                serial >= 0 &&
                serial < 2958466
            ? _formatExcelTime(epoch, serial, precision)
            : value;
      }
      cells[nextColumn++] = content;
    }
    if (cells.values.any((value) => value.trim().isNotEmpty)) {
      yield (number: number, cells: cells);
    }
  }
}

class _ImportedTree {
  _ImportedTree(this.root, this.path);

  final TaskNode root;
  final String path;
  final related = <_ImportedTree>[];

  TaskDocument build() => TaskDocument(
    mainTask: root,
    dependencies: related.map((tree) => tree.build()),
  );
}

typedef _ImportedTask = ({
  TaskNode node,
  _ImportedTree tree,
  int depth,
  String path,
  TaskTimeRange time,
});

TaskDocument _readTaskRows(
  Iterable<({String number, Map<int, String> cells})> rows,
) {
  final input = rows.iterator;
  if (!input.moveNext()) {
    throw const FormatException('The Tasks sheet is empty.');
  }
  final header = <String, int>{};
  for (final entry in input.current.cells.entries) {
    final name = entry.value.trim();
    if (name.isEmpty) continue;
    if (header.containsKey(name)) {
      throw FormatException('Duplicate column: $name.');
    }
    header[name] = entry.key;
  }
  for (final column in taskWorkbookColumns) {
    if (!header.containsKey(column)) {
      throw FormatException('Missing column: $column.');
    }
  }
  final keyed = taskWorkbookIdColumns.every(header.containsKey);
  if (!keyed && taskWorkbookIdColumns.any(header.containsKey)) {
    throw const FormatException('Include both Task ID and Parent ID columns.');
  }

  _ImportedTree? root;
  _ImportedTree? currentTree;
  final rootsByPath = <String, List<_ImportedTree>>{};
  final tasksById = <String, _ImportedTask>{};
  final branch = <_ImportedTask>[];
  const uuid = Uuid();

  while (input.moveNext()) {
    final row = input.current;
    String cell(String name) => row.cells[header[name]] ?? '';
    Never invalid(String message) =>
        throw FormatException('Row ${row.number}: $message');
    final title = cell('Task').trim();
    if (title.isEmpty ||
        title.length > kMaxTitleLength ||
        title.contains(RegExp(r'[\r\n]'))) {
      invalid('Task must be a single line of 1–$kMaxTitleLength characters.');
    }
    final depth = int.tryParse(cell('Depth').trim());
    if (depth == null || depth < 0 || depth > kMaxDepth) {
      invalid('Depth must be an integer from 0 to $kMaxDepth.');
    }
    final treeName = cell('Tree').trim();
    final declaredPath = cell('Parent path').trim();
    final key = cell('Task ID').trim();
    final parentKey = cell('Parent ID').trim();
    if (keyed && (key.isEmpty || tasksById.containsKey(key))) {
      invalid('Task ID must be present and unique.');
    }
    final rawStatus = cell('Status').trim();
    final status = TaskStatus.values
        .where((value) => value.label.toLowerCase() == rawStatus.toLowerCase())
        .firstOrNull;
    if (status == null && rawStatus.isNotEmpty) {
      invalid('Unknown status "$rawStatus".');
    }
    final timeLabel = cell('Time range').trim();
    final endpoints = timeLabel.isEmpty
        ? const <String>[]
        : timeLabel.split(' - ');
    if (timeLabel.isNotEmpty && endpoints.length != 2) {
      invalid(
        'Use the exported Time range format, for example 6/1 08:00 - 6/2.',
      );
    }
    final start = endpoints.isEmpty
        ? null
        : _readTime(endpoints.first, invalid);
    final end = endpoints.isEmpty ? null : _readTime(endpoints.last, invalid);

    final priorityText = cell('Priority').trim();
    final priority = TaskPriority.values
        .where(
          (value) => value.label.toLowerCase() == priorityText.toLowerCase(),
        )
        .firstOrNull;
    if (priorityText.isNotEmpty && priority == null) {
      invalid('Choose High, Medium or Low for Priority.');
    }
    final node = TaskNode(
      id: uuid.v4(),
      title: title,
      status: status,
      start: start?.date,
      end: end?.date,
      startPrecision: start?.precision ?? TaskTimePrecision.minute,
      endPrecision: end?.precision ?? TaskTimePrecision.minute,
      details: TaskDetails(
        note: cell('Notes'),
        owner: cell('Owner').trim(),
        priority: priority,
        deliverable: cell('Deliverable'),
        websites: _lines(cell('Websites')),
        fileLinks: _lines(cell('File links')),
      ),
    );

    late final _ImportedTask task;
    if (depth == 0) {
      if (treeName != title) {
        invalid('A tree root must have the same Task and Tree names.');
      }
      final owner = keyed ? tasksById[parentKey] : null;
      _ImportedTree? relatedTo;
      if (root != null) {
        if (keyed) {
          if (owner == null || owner.depth != 0) {
            invalid(
              'A RelTask must reference an earlier tree root in Parent ID.',
            );
          }
          relatedTo = owner.tree;
        } else {
          final matches = rootsByPath[declaredPath];
          if (matches == null || matches.length != 1) {
            invalid(
              'RelTask parent path is missing or ambiguous. Include Task ID and Parent ID to disambiguate.',
            );
          }
          relatedTo = matches.single;
        }
      } else if (parentKey.isNotEmpty || declaredPath.isNotEmpty) {
        invalid('The first task must be the main tree root with no parent.');
      }
      final path = relatedTo == null ? title : '${relatedTo.path} / $title';
      final tree = _ImportedTree(node, path);
      relatedTo?.related.add(tree);
      root ??= tree;
      currentTree = tree;
      (rootsByPath[path] ??= []).add(tree);
      task = (
        node: node,
        tree: tree,
        depth: depth,
        path: path,
        time: node.timeRange,
      );
      branch.clear();
    } else {
      final parent = keyed
          ? tasksById[parentKey]
          : depth <= branch.length
          ? branch[depth - 1]
          : null;
      if (parent == null || parent.depth != depth - 1) {
        invalid('A subtask must follow its parent and be one level deeper.');
      }
      if (treeName != parent.tree.root.title ||
          (!keyed &&
              (!identical(parent.tree, currentTree) ||
                  declaredPath != parent.path))) {
        invalid('The Tree or Parent path does not match the parent task.');
      }
      if (parent.node.children.length >= kMaxChildren) {
        invalid('Each task can have at most $kMaxChildren children.');
      }
      final effectiveTime = node.timeRange.withFallback(parent.time);
      if (!parent.time.contains(effectiveTime)) {
        invalid('The time range falls outside the parent task.');
      }
      parent.node.children.add(node);
      task = (
        node: node,
        tree: parent.tree,
        depth: depth,
        path: '${parent.path} / $title',
        time: effectiveTime,
      );
    }
    if (keyed) {
      tasksById[key] = task;
    } else {
      branch.length = depth;
      branch.add(task);
    }
  }
  if (root == null) {
    throw const FormatException('The Tasks sheet needs at least one task.');
  }
  return root.build();
}

List<String> _lines(String value) => const LineSplitter()
    .convert(value)
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

({DateTime date, TaskTimePrecision precision})? _readTime(
  String value,
  Never Function(String) invalid,
) {
  if (value == TaskNode.emptyStamp) return null;
  final parts = RegExp(r'^(\d{1,2})/(\d{1,2})(?: (\d{2}):(\d{2}|--))?$')
      .firstMatch(value);
  if (parts == null) invalid('Invalid time "$value".');
  final month = int.parse(parts[1]!);
  final day = int.parse(parts[2]!);
  final hour = int.tryParse(parts[3] ?? '') ?? 0;
  final minutes = int.tryParse(parts[4] ?? '') ?? 0;
  final date = DateTime(2000, month, day, hour, minutes);
  if (date.month != month || date.day != day || hour > 23 || minutes > 59) {
    invalid('Invalid time "$value".');
  }
  final precision = parts[3] == null
      ? TaskTimePrecision.date
      : parts[4] == '--'
      ? TaskTimePrecision.hour
      : TaskTimePrecision.minute;
  return (date: date, precision: precision);
}

typedef _WorkbookRow = ({String number, Map<int, String> cells});

Iterable<_WorkbookRow> _normalizePlanRows(Iterable<_WorkbookRow> rows) sync* {
  final input = rows.iterator;
  Map<String, int>? header;
  while (input.moveNext()) {
    final columns = input.current.cells;
    if (!columns.values.contains('Task ID')) continue;
    header = {
      for (final entry in columns.entries) entry.value.trim(): entry.key,
    };
    break;
  }
  if (header == null) {
    throw const FormatException('Keep the Project Plan column headers.');
  }
  final columns = header;
  for (final name in planHeaders) {
    if (!columns.containsKey(name)) {
      throw FormatException('Missing column: $name.');
    }
  }

  final data = <String, _WorkbookRow>{};
  final children = <String, List<String>>{};
  String field(_WorkbookRow row, String name) => row.cells[columns[name]] ?? '';
  String? projectId;
  while (input.moveNext()) {
    final row = input.current;
    Never invalid(String message) =>
        throw FormatException('Row ${row.number}: $message');
    final id = field(row, 'Task ID').trim();
    final parent = field(row, 'Parent ID').trim();
    final type = field(row, 'Type').trim();
    if (id.isEmpty || data.containsKey(id)) {
      invalid('Enter a unique Task ID.');
    }
    if (!planTypes.contains(type)) {
      invalid('Choose Project, Workstream or Task.');
    }
    if (type == planTypes.first) {
      if (projectId != null || parent.isNotEmpty) {
        invalid('Use one Project row and leave its Parent ID blank.');
      }
      projectId = id;
    } else if (parent.isEmpty) {
      invalid('Enter the parent task ID.');
    }
    data[id] = row;
    (children[parent] ??= []).add(id);
  }
  if (projectId == null) throw const FormatException('Add a Project row.');
  for (final entry in data.entries) {
    final row = entry.value;
    final parent = field(row, 'Parent ID').trim();
    if (parent.isNotEmpty && !data.containsKey(parent)) {
      throw FormatException(
        'Row ${row.number}: Parent ID "$parent" does not exist.',
      );
    }
    if (field(row, 'Type').trim() == planTypes[1] &&
        field(data[parent]!, 'Type').trim() == planTypes[2]) {
      throw FormatException(
        'Row ${row.number}: A Workstream needs a Project or Workstream parent.',
      );
    }
  }

  const legacy = [
    ...taskWorkbookColumns,
    ...taskWorkbookIdColumns,
    'Owner',
    'Priority',
    'Deliverable',
  ];
  yield (number: '$planHeaderRow', cells: legacy.asMap());
  final pending = [(id: projectId, name: '', depth: 0)];
  final visited = <String>{};
  while (pending.isNotEmpty) {
    final item = pending.removeLast();
    final row = data[item.id]!;
    visited.add(item.id);
    final type = field(row, 'Type').trim();
    final title = field(row, 'Task');
    final depth = type == planTypes[2] ? item.depth : 0;
    final treeName = depth == 0 ? title : item.name;
    final start = field(row, 'Planned Start').trim();
    final finish = field(row, 'Planned Finish').trim();
    final time = start.isEmpty && finish.isEmpty
        ? ''
        : '${start.isEmpty ? TaskNode.emptyStamp : start} - '
              '${finish.isEmpty ? TaskNode.emptyStamp : finish}';
    final values = [
      title,
      treeName,
      '',
      '$depth',
      field(row, 'Status'),
      time,
      field(row, 'Notes'),
      field(row, 'Websites'),
      field(row, 'File Links'),
      item.id,
      field(row, 'Parent ID').trim(),
      field(row, 'Owner'),
      field(row, 'Priority'),
      field(row, 'Deliverable'),
    ];
    yield (number: row.number, cells: values.asMap());
    pending.addAll(
      (children[item.id] ?? const []).reversed.map(
        (id) => (id: id, name: treeName, depth: depth + 1),
      ),
    );
  }
  if (visited.length != data.length) {
    final row = data.entries
        .firstWhere((entry) => !visited.contains(entry.key))
        .value;
    throw FormatException(
      'Row ${row.number}: The parent chain contains a cycle.',
    );
  }
}

String _formatExcelTime(
  DateTime epoch,
  double serial,
  TaskTimePrecision precision,
) {
  final minutes = (serial * 1440).round();
  final effective = precision == TaskTimePrecision.date && minutes % 1440 != 0
      ? TaskTimePrecision.minute
      : precision;
  return TaskNode.formatStamp(
    epoch.add(Duration(minutes: minutes)),
    precision: effective,
  );
}

Map<int, TaskTimePrecision> _dateStyles(Archive zip) {
  if (zip.findFile('xl/styles.xml') == null) return const {};
  final styles = _readPart(zip, 'xl/styles.xml');
  final formats = _child(styles, 'numFmts');
  final custom = {
    if (formats != null)
      for (final format in _children(formats, 'numFmt'))
        format.getAttribute('numFmtId'):
            format.getAttribute('formatCode') ?? '',
  };
  final cellStyles = _child(styles, 'cellXfs');
  if (cellStyles == null) return const {};
  final result = <int, TaskTimePrecision>{};
  for (final (index, style) in _children(cellStyles, 'xf').indexed) {
    final id = style.getAttribute('numFmtId');
    final code = custom[id]?.toLowerCase();
    final precision = switch (int.tryParse(id ?? '')) {
      14 || 15 || 16 || 17 => TaskTimePrecision.date,
      22 => TaskTimePrecision.minute,
      _ when code != null && code.contains('d') =>
        code.contains('h')
            ? code.contains(':--')
                  ? TaskTimePrecision.hour
                  : TaskTimePrecision.minute
            : TaskTimePrecision.date,
      _ => null,
    };
    if (precision != null) result[index] = precision;
  }
  return result;
}
