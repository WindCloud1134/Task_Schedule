import 'package:flutter/widgets.dart';

import '../../model/task_details.dart';

enum NoteList { bullets, numbered }

typedef _PrefixEdit = ({int start, int length, String prefix});

/// Keeps a plain-text note and its inline formatting in sync with EditableText.
/// List markers are part of the text so the note remains readable as plain text.
class TaskNoteController extends TextEditingController {
  TaskNoteController(String text, List<NoteSpan> spans)
    : _marks = List<int>.filled(text.length, 0, growable: true),
      super(text: text) {
    for (final span in spans) {
      for (var index = span.start; index < span.end; index++) {
        _marks[index] |= span.marks;
      }
    }
  }

  static final _prefixPattern = RegExp(r'(?:• |[0-9]+\. )');
  final List<int> _marks;
  int? _typingMarks;

  List<NoteSpan> get spans {
    final spans = <NoteSpan>[];
    var start = 0;
    while (start < _marks.length) {
      final marks = _marks[start];
      var end = start + 1;
      while (end < _marks.length && _marks[end] == marks) {
        end++;
      }
      if (marks != 0) {
        spans.add((start: start, end: end, marks: marks));
      }
      start = end;
    }
    return spans;
  }

  TextSelection get _selection => selection.isValid
      ? selection
      : TextSelection.collapsed(offset: text.length);

  int _marksAtCaret(int offset) =>
      _typingMarks ?? (offset > 0 ? _marks[offset - 1] : 0);

  bool isMarked(NoteMark mark) {
    final range = _selection;
    if (range.isCollapsed) {
      return _marksAtCaret(range.start) & mark.bit != 0;
    }
    for (var index = range.start; index < range.end; index++) {
      if (_marks[index] & mark.bit == 0) {
        return false;
      }
    }
    return true;
  }

  void toggleMark(NoteMark mark) {
    final range = _selection;
    if (range.isCollapsed) {
      _typingMarks = _marksAtCaret(range.start) ^ mark.bit;
    } else {
      final remove = isMarked(mark);
      for (var index = range.start; index < range.end; index++) {
        _marks[index] = remove
            ? _marks[index] & ~mark.bit
            : _marks[index] | mark.bit;
      }
    }
    notifyListeners();
  }

  @override
  set value(TextEditingValue next) {
    final previous = value;
    if (next.text == previous.text) {
      if (next.selection != previous.selection) {
        _typingMarks = null;
      }
      super.value = next;
      return;
    }

    final oldText = previous.text;
    final newText = next.text;
    var start = 0;
    var oldEnd = oldText.length;
    var newEnd = newText.length;
    // Prefer the old selection when it explains the edit. A common-prefix
    // search alone can put inserted identical characters at the wrong end.
    final selected = previous.selection;
    final insertedEnd = selected.end + newEnd - oldEnd;
    if (selected.isValid &&
        insertedEnd >= selected.start &&
        newText.startsWith(oldText.substring(0, selected.start)) &&
        oldText.substring(selected.end) == newText.substring(insertedEnd)) {
      start = selected.start;
      oldEnd = selected.end;
      newEnd = insertedEnd;
    } else {
      while (start < oldEnd &&
          start < newEnd &&
          oldText.codeUnitAt(start) == newText.codeUnitAt(start)) {
        start++;
      }
      while (oldEnd > start &&
          newEnd > start &&
          oldText.codeUnitAt(oldEnd - 1) == newText.codeUnitAt(newEnd - 1)) {
        oldEnd--;
        newEnd--;
      }
    }
    final marks =
        _typingMarks ?? (oldEnd > start ? _marks[start] : _marksAtCaret(start));
    _marks.replaceRange(start, oldEnd, List<int>.filled(newEnd - start, marks));
    _typingMarks = null;

    final enteredLineBreak =
        selected.isValid &&
        selected.isCollapsed &&
        oldEnd == start &&
        newEnd == start + 1 &&
        newText.codeUnitAt(start) == 10 &&
        next.composing.isCollapsed;
    super.value = enteredLineBreak
        ? _continueList(previous, next, start)
        : next;
  }

  bool isList(NoteList kind) =>
      _selectedLines.every((start) => _prefixAt(text, start)?.kind == kind);

  void toggleList(NoteList kind) {
    final source = text;
    final lines = _selectedLines;
    final remove = lines.every(
      (start) => _prefixAt(source, start)?.kind == kind,
    );
    final before = lines.first == 0
        ? null
        : _prefixAt(source, _lineStart(source, lines.first - 1));
    var number = before?.number ?? 0;
    final edits = <_PrefixEdit>[
      for (final start in lines)
        (
          start: start,
          length: _prefixAt(source, start)?.length ?? 0,
          prefix: remove
              ? ''
              : _prefix(kind, kind == NoteList.numbered ? ++number : 0),
        ),
    ];
    if (kind == NoteList.numbered ||
        lines.any(
          (start) => _prefixAt(source, start)?.kind == NoteList.numbered,
        )) {
      edits.addAll(
        _renumberAfter(
          source,
          lines.last,
          !remove && kind == NoteList.numbered ? number : 0,
        ),
      );
    }
    _typingMarks = null;
    super.value = _applyEdits(value, edits);
  }

  List<int> get _selectedLines {
    final range = _selection;
    final last = _lineStart(
      text,
      range.isCollapsed ? range.end : range.end - 1,
    );
    return [
      for (
        var start = _lineStart(text, range.start);
        start <= last;
        start = _lineEnd(text, start) + 1
      )
        start,
    ];
  }

  TextEditingValue _continueList(
    TextEditingValue previous,
    TextEditingValue next,
    int split,
  ) {
    final start = _lineStart(previous.text, split);
    final prefix = _prefixAt(previous.text, start);
    if (prefix == null || split < start + prefix.length) {
      return next;
    }
    if (_lineEnd(previous.text, start) == start + prefix.length) {
      final withoutMarker = _applyEdits(next, [
        (start: start, length: prefix.length + 1, prefix: ''),
      ]);
      return prefix.kind == NoteList.numbered
          ? _applyEdits(
              withoutMarker,
              _renumberAfter(withoutMarker.text, start, 0),
            )
          : withoutMarker;
    }
    final number = prefix.number + 1;
    final withMarker = _applyEdits(next, [
      (start: split + 1, length: 0, prefix: _prefix(prefix.kind, number)),
    ]);
    return prefix.kind == NoteList.numbered
        ? _applyEdits(
            withMarker,
            _renumberAfter(withMarker.text, split + 1, number),
          )
        : withMarker;
  }

  static Iterable<_PrefixEdit> _renumberAfter(
    String source,
    int line,
    int number,
  ) sync* {
    for (
      var start = _lineEnd(source, line) + 1;
      start <= source.length;
      start = _lineEnd(source, start) + 1
    ) {
      final prefix = _prefixAt(source, start);
      if (prefix == null || prefix.kind != NoteList.numbered) {
        break;
      }
      number++;
      if (number != prefix.number) {
        yield (
          start: start,
          length: prefix.length,
          prefix: _prefix(NoteList.numbered, number),
        );
      }
    }
  }

  TextEditingValue _applyEdits(
    TextEditingValue input,
    Iterable<_PrefixEdit> edits,
  ) {
    var result = input;
    for (final edit in edits.toList().reversed) {
      final start = edit.start;
      final end = start + edit.length;
      final inserted = edit.prefix.length;
      if (result.text.substring(start, end) == edit.prefix) {
        continue;
      }
      int adjust(int offset) => offset < start
          ? offset
          : offset <= end
          ? start + inserted
          : offset + inserted - edit.length;
      _marks.replaceRange(start, end, List<int>.filled(inserted, 0));
      result = TextEditingValue(
        text: result.text.replaceRange(start, end, edit.prefix),
        selection: result.selection.isValid
            ? result.selection.copyWith(
                baseOffset: adjust(result.selection.baseOffset),
                extentOffset: adjust(result.selection.extentOffset),
              )
            : TextSelection.collapsed(offset: start + inserted),
      );
    }
    return result;
  }

  static int _lineStart(String source, int position) =>
      position <= 0 ? 0 : source.lastIndexOf('\n', position - 1) + 1;

  static int _lineEnd(String source, int position) {
    final end = source.indexOf('\n', position);
    return end < 0 ? source.length : end;
  }

  static String _prefix(NoteList kind, int number) =>
      kind == NoteList.bullets ? '• ' : '$number. ';

  static ({NoteList kind, int length, int number})? _prefixAt(
    String source,
    int offset,
  ) {
    final prefix = _prefixPattern.matchAsPrefix(source, offset)?.group(0);
    if (prefix == null) {
      return null;
    }
    if (prefix.startsWith('•')) {
      return (kind: NoteList.bullets, length: prefix.length, number: 0);
    }
    final number = int.tryParse(prefix.substring(0, prefix.length - 2));
    return number == null
        ? null
        : (kind: NoteList.numbered, length: prefix.length, number: number);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final children = <TextSpan>[];
    var start = 0;
    bool isComposing(int index) =>
        index >= composing.start && index < composing.end;
    while (start < text.length) {
      final marks = _marks[start];
      final composingRun = isComposing(start);
      var end = start + 1;
      while (end < text.length &&
          _marks[end] == marks &&
          isComposing(end) == composingRun) {
        end++;
      }
      children.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
            fontWeight: marks & NoteMark.bold.bit != 0 ? FontWeight.bold : null,
            fontStyle: marks & NoteMark.italic.bit != 0
                ? FontStyle.italic
                : null,
            decoration: composingRun || marks & NoteMark.underline.bit != 0
                ? TextDecoration.underline
                : null,
          ),
        ),
      );
      start = end;
    }
    return TextSpan(style: style, children: children);
  }
}
