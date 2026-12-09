import 'dart:convert';

import 'package:archive/archive.dart';

import '../model/task_details.dart';
import '../model/task_document.dart';
import '../model/task_node.dart';
import '../ui/task_status_style.dart';
import 'task_excel_format.dart';

const _office =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _book = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

String _text(String value) => const HtmlEscape(HtmlEscapeMode.element).convert(
  value
      .replaceAllMapped(
        RegExp(r'_x[0-9a-fA-F]{4}_'),
        (match) => '_x005F${match[0]!.substring(1)}',
      )
      .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), ''),
);

String _row(int row, List<Object?> values, {int style = 0, double? height}) {
  final result = StringBuffer(
    '<row r="$row"${height == null ? '' : ' ht="$height" customHeight="1"'}>',
  );
  for (final (column, value) in values.indexed) {
    final ref = '${String.fromCharCode(65 + column)}$row';
    if (value case (final DateTime date, final TaskTimePrecision precision)) {
      final stamp = DateTime.utc(
        2000,
        date.month,
        date.day,
        date.hour,
        date.minute,
      );
      final serial =
          stamp.difference(DateTime.utc(1899, 12, 30)).inMinutes / 1440;
      result.write('<c r="$ref" s="${4 + precision.index}"><v>$serial</v></c>');
    } else if (value != null) {
      result.write(
        '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">'
        '${_text(value.toString())}</t></is></c>',
      );
    }
  }
  result.write('</row>');
  return result.toString();
}

String _columns(List<int> widths, {bool plan = false}) =>
    '<cols>${widths.indexed.map((item) {
      final (index, width) = item;
      final column = index + 1;
      final style = plan && (column == 8 || column == 9)
          ? ' style="4"'
          : plan && column <= 2
          ? ' style="7"'
          : '';
      return '<col min="$column" max="$column" width="$width" customWidth="1"$style/>';
    }).join()}</cols>';

String _validation(String column, Iterable<String> options) =>
    '<dataValidation type="list" allowBlank="1" showErrorMessage="1" '
    'errorTitle="Choose a listed value" error="Use the drop-down list." '
    'sqref="$column${planHeaderRow + 1}:${column}1048576">'
    '<formula1>"${options.join(',')}"</formula1></dataValidation>';

List<int> encodeTaskExcel(TaskDocument document) {
  final rows = StringBuffer()
    ..write(_row(2, ['Project plan'], style: 1, height: 23))
    ..write(
      _row(3, [
        'Filter by owner, priority or status. Use the Guide tab before importing.',
      ], style: 3),
    )
    ..write(_row(planHeaderRow, planHeaders, style: 2, height: 23));
  final now = DateTime.now();
  var rowNumber = planHeaderRow;

  void task(
    TaskNode node,
    String type,
    String parent,
    TaskTimeRange inherited,
  ) {
    final range = node.timeRange.withFallback(inherited);
    rowNumber++;
    final id = 'T-${rowNumber - planHeaderRow}';
    final start = node.start;
    final end = node.end;
    rows.write(
      _row(rowNumber, [
        id,
        parent,
        type,
        node.title,
        node.details.owner,
        node.details.priority?.label ?? '',
        node.effectiveStatusAt(now, effectiveTimeRange: range)?.label ?? '',
        if (start != null) (start, node.startPrecision) else null,
        if (end != null) (end, node.endPrecision) else null,
        node.details.deliverable,
        node.details.note,
        node.details.websites.join('\n'),
        node.details.fileLinks.join('\n'),
      ]),
    );
    for (final child in node.children) {
      task(child, planTypes[2], id, range);
    }
  }

  void tree(TaskDocument document, String type, String parent) {
    final id = 'T-${rowNumber + 1 - planHeaderRow}';
    task(document.mainTask, type, parent, const TaskTimeRange());
    for (final related in document.dependencies) {
      tree(related, planTypes[1], id);
    }
  }

  tree(document, planTypes.first, '');
  final plan =
      '''
<worksheet xmlns="$_book" xmlns:r="$_office">
<sheetViews><sheetView workbookViewId="0"><pane xSplit="4" ySplit="$planHeaderRow" topLeftCell="E6" activePane="bottomRight" state="frozen"/><selection pane="bottomRight" activeCell="E6" sqref="E6"/></sheetView></sheetViews>
<sheetFormatPr defaultRowHeight="16"/>
${_columns([10, 12, 15, 32, 18, 12, 16, 17, 17, 28, 44, 33, 33], plan: true)}
<sheetData>$rows</sheetData>
<mergeCells count="2"><mergeCell ref="A2:M2"/><mergeCell ref="A3:M3"/></mergeCells>
<dataValidations count="3">${_validation('C', planTypes)}${_validation('F', TaskPriority.values.map((value) => value.label))}${_validation('G', TaskStatus.values.map((value) => value.label))}</dataValidations>
<pageMargins left="0.25" right="0.25" top="0.25" bottom="0.25" header="0.15" footer="0.15"/>
<pageSetup orientation="landscape"/>
<tableParts count="1"><tablePart r:id="rId1"/></tableParts>
</worksheet>''';

  final guide = StringBuffer()
    ..write(_row(2, ['Working with the project plan'], style: 1, height: 23))
    ..write(
      _row(5, ['Column or action', 'What to enter'], style: 2, height: 23),
    );
  const instructions = [
    ('Set up the project', 'Keep one Project row. Leave its Parent ID blank.'),
    (
      'Group work',
      'Use Workstream for a related plan. Its Parent ID must point to a Project or Workstream.',
    ),
    (
      'Add work items',
      'Use Task for work inside a Project, Workstream, or another Task.',
    ),
    (
      'Task ID / Parent ID',
      'Give each row a unique ID such as T-12. Copy that ID into the Parent ID of child rows.',
    ),
    (
      'Owner / Priority / Status',
      'Assign a person or team. Use the dropdowns to prioritize work and update progress.',
    ),
    (
      'Planned Start / Finish',
      'Enter Excel dates or month/day text such as 3/18. Add a time as 3/18 09:30. Task Schedule keeps month, day and time.',
    ),
    (
      'Deliverable / Notes',
      'State what the work should produce. Put context and follow-up in Notes.',
    ),
    (
      'Websites / File Links',
      'Enter one address or path per line. Leave these cells empty if there are none.',
    ),
    (
      'Review and import',
      'Sort or filter complete rows. To import, keep the Project Plan tab and column headers. Paste calculated values before importing.',
    ),
  ];
  for (final (index, (label, detail)) in instructions.indexed) {
    guide.write(_row(6 + index, [label, detail], style: 8, height: 33));
  }
  guide
    ..write(_row(17, ['Example hierarchy', ''], style: 2, height: 23))
    ..write(_row(18, ['T-1  Project', 'Website launch']))
    ..write(
      _row(19, ['T-2  Workstream', 'Content preparation. Parent ID is T-1.']),
    )
    ..write(_row(20, ['T-3  Task', 'Draft product pages. Parent ID is T-2.']));
  final guideXml =
      '''
<worksheet xmlns="$_book">
<sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>
<sheetFormatPr defaultRowHeight="16"/>${_columns([29, 90])}
<sheetData>$guide</sheetData>
<mergeCells count="1"><mergeCell ref="A2:B2"/></mergeCells>
</worksheet>''';

  final zip = Archive();
  void add(String path, String content) {
    final bytes = utf8.encode(content);
    zip.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  add('[Content_Types].xml', '''
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
<Override PartName="/xl/tables/table1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''');
  const relationshipNs =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  add('_rels/.rels', '''
<Relationships xmlns="$relationshipNs">
<Relationship Id="rId1" Type="$_office/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
  add('xl/workbook.xml', '''
<workbook xmlns="$_book" xmlns:r="$_office">
<bookViews><workbookView activeTab="0"/></bookViews>
<sheets><sheet name="$planSheetName" sheetId="1" r:id="rId1"/><sheet name="Guide" sheetId="2" r:id="rId2"/></sheets>
<calcPr calcMode="autoNoTable" iterate="1" iterateCount="100" iterateDelta="0.001"/>
</workbook>''');
  add('xl/_rels/workbook.xml.rels', '''
<Relationships xmlns="$relationshipNs">
<Relationship Id="rId1" Type="$_office/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="$_office/worksheet" Target="worksheets/sheet2.xml"/>
<Relationship Id="rId3" Type="$_office/styles" Target="styles.xml"/>
</Relationships>''');
  add('xl/styles.xml', _styles);
  add('xl/worksheets/_rels/sheet1.xml.rels', '''
<Relationships xmlns="$relationshipNs">
<Relationship Id="rId1" Type="$_office/table" Target="../tables/table1.xml"/>
</Relationships>''');
  final tableRange = 'A$planHeaderRow:M$rowNumber';
  final tableColumns = planHeaders.indexed.map((entry) {
    final (index, header) = entry;
    return '<tableColumn id="${index + 1}" name="$header"/>';
  }).join();
  add('xl/tables/table1.xml', '''
<table xmlns="$_book" id="1" name="ProjectPlan" displayName="ProjectPlan" ref="$tableRange" totalsRowShown="0">
<autoFilter ref="$tableRange"/>
<tableColumns count="${planHeaders.length}">$tableColumns</tableColumns>
<tableStyleInfo name="TableStyleMedium2" showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/>
</table>''');
  add('xl/worksheets/sheet1.xml', plan);
  add('xl/worksheets/sheet2.xml', guideXml);
  return ZipEncoder().encode(zip)!;
}

const _styles =
    '''
<styleSheet xmlns="$_book">
<numFmts count="3">
<numFmt numFmtId="164" formatCode="m/d"/>
<numFmt numFmtId="165" formatCode="m/d hh&quot;:--&quot;"/>
<numFmt numFmtId="166" formatCode="m/d hh:mm"/>
</numFmts>
<fonts count="4">
<font><sz val="10"/><color rgb="FF233B50"/><name val="Helvetica Neue"/></font>
<font><b/><sz val="14"/><color rgb="FF233B50"/><name val="Helvetica Neue"/></font>
<font><b/><sz val="10"/><color rgb="FFF8FBFD"/><name val="Helvetica Neue"/></font>
<font><i/><sz val="10"/><color rgb="FF336B87"/><name val="Helvetica Neue"/></font>
</fonts>
<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF233B50"/><bgColor indexed="64"/></patternFill></fill></fills>
<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>
<border><left/><right/><top/><bottom style="thin"><color rgb="FFB5CDD9"/></bottom><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="9">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';
