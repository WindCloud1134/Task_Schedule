/// Optional content and appearance attached to one task.
class TaskDetails {
  const TaskDetails._(
    this.note,
    this.noteSpans,
    this.websites,
    this.fileLinks,
    this.style,
    this.owner,
    this.priority,
    this.deliverable,
  );

  factory TaskDetails({
    String note = '',
    Iterable<NoteSpan> noteSpans = const [],
    Iterable<String> websites = const [],
    Iterable<String> fileLinks = const [],
    TaskStyle style = TaskStyle.theme,
    String owner = '',
    TaskPriority? priority,
    String deliverable = '',
  }) => TaskDetails._(
    note,
    List.unmodifiable(noteSpans),
    List.unmodifiable(websites),
    List.unmodifiable(fileLinks),
    style,
    owner,
    priority,
    deliverable,
  );

  static const empty = TaskDetails._(
    '',
    [],
    [],
    [],
    TaskStyle.theme,
    '',
    null,
    '',
  );

  final String note;
  final List<NoteSpan> noteSpans;
  final List<String> websites;
  final List<String> fileLinks;
  final TaskStyle style;
  final String owner;
  final TaskPriority? priority;
  final String deliverable;

  bool get isEmpty =>
      note.isEmpty &&
      websites.isEmpty &&
      fileLinks.isEmpty &&
      style == TaskStyle.theme &&
      owner.isEmpty &&
      priority == null &&
      deliverable.isEmpty;

  TaskDetails copyWith({
    String? note,
    Iterable<NoteSpan>? noteSpans,
    Iterable<String>? websites,
    Iterable<String>? fileLinks,
    TaskStyle? style,
  }) => TaskDetails._(
    note ?? this.note,
    noteSpans == null
        ? (note == null || note == this.note ? this.noteSpans : const [])
        : List.unmodifiable(noteSpans),
    websites == null ? this.websites : List.unmodifiable(websites),
    fileLinks == null ? this.fileLinks : List.unmodifiable(fileLinks),
    style ?? this.style,
    owner,
    priority,
    deliverable,
  );

  /// Applies an undo or redo without overwriting unrelated edits in another tab.
  TaskDetails restoreChangedFields(
    TaskDetails saved,
    TaskDetails before,
    TaskDetails after,
  ) {
    final sameNote =
        before.note == after.note &&
        _sameItems(before.noteSpans, after.noteSpans);
    return TaskDetails._(
      sameNote ? note : saved.note,
      sameNote ? noteSpans : saved.noteSpans,
      _sameItems(before.websites, after.websites) ? websites : saved.websites,
      _sameItems(before.fileLinks, after.fileLinks)
          ? fileLinks
          : saved.fileLinks,
      before.style == after.style ? style : saved.style,
      before.owner == after.owner ? owner : saved.owner,
      before.priority == after.priority ? priority : saved.priority,
      before.deliverable == after.deliverable ? deliverable : saved.deliverable,
    );
  }

  Map<String, Object> toJson() => {
    if (note.isNotEmpty) 'note': note,
    if (noteSpans.isNotEmpty)
      'noteSpans': [
        for (final span in noteSpans)
          {'start': span.start, 'end': span.end, 'marks': span.marks},
      ],
    if (websites.isNotEmpty) 'websites': websites,
    if (fileLinks.isNotEmpty) 'fileLinks': fileLinks,
    if (style != TaskStyle.theme) 'style': style.name,
    if (owner.isNotEmpty) 'owner': owner,
    if (priority != null) 'priority': priority!.name,
    if (deliverable.isNotEmpty) 'deliverable': deliverable,
  };

  static TaskDetails fromJson(Object? raw) {
    if (raw is! Map) {
      return empty;
    }
    final note = raw['note'] is String ? raw['note'] as String : '';
    return TaskDetails(
      note: note,
      owner: raw['owner'] is String ? raw['owner'] as String : '',
      priority: TaskPriority.values
          .where((value) => value.name == raw['priority'])
          .firstOrNull,
      deliverable: raw['deliverable'] is String
          ? raw['deliverable'] as String
          : '',
      noteSpans: _noteSpans(raw['noteSpans'], note.length),
      websites: _links(raw['websites'])
          .where((link) => parseWebsite(link) != null),
      fileLinks: _links(raw['fileLinks']),
      style:
          TaskStyle.values
              .where((style) => style.name == raw['style'])
              .firstOrNull ??
          TaskStyle.theme,
    );
  }

  static Iterable<NoteSpan> _noteSpans(Object? raw, int length) sync* {
    if (raw is! List) {
      return;
    }
    for (final span in raw) {
      if (span
          case {
            'start': final int start,
            'end': final int end,
            'marks': final int marks,
          }
          when start >= 0 &&
              end > start &&
              end <= length &&
              marks > 0 &&
              marks <= NoteMark.all) {
        yield (start: start, end: end, marks: marks);
      }
    }
  }

  static Iterable<String> _links(Object? raw) => raw is List
      ? raw.whereType<String>().where(
          (link) => link.trim().isNotEmpty && !link.contains('\u0000'),
        )
      : const [];

  static Uri? parseWebsite(String value) {
    final input = value.trim();
    var url = Uri.tryParse(input);
    if (url != null && !url.hasScheme && input.isNotEmpty) {
      url = Uri.tryParse('https://$input');
    }
    if (url == null ||
        (!url.isScheme('http') && !url.isScheme('https')) ||
        url.host.isEmpty) {
      return null;
    }
    return url;
  }

  @override
  bool operator ==(Object other) =>
      other is TaskDetails &&
      note == other.note &&
      _sameItems(noteSpans, other.noteSpans) &&
      style == other.style &&
      owner == other.owner &&
      priority == other.priority &&
      deliverable == other.deliverable &&
      _sameItems(websites, other.websites) &&
      _sameItems(fileLinks, other.fileLinks);

  static bool _sameItems<T>(List<T> a, List<T> b) =>
      identical(a, b) ||
      (a.length == b.length &&
          a.indexed.every((item) => item.$2 == b[item.$1]));

  @override
  int get hashCode => Object.hash(
    note,
    Object.hashAll(noteSpans),
    style,
    owner,
    priority,
    deliverable,
    Object.hashAll(websites),
    Object.hashAll(fileLinks),
  );
}

typedef NoteSpan = ({int start, int end, int marks});

enum NoteMark {
  bold(1),
  italic(2),
  underline(4);

  const NoteMark(this.bit);

  final int bit;
  static const all = 7;
}

enum TaskStyle { theme, indigo, ocean, forest, terracotta, orchid }

enum TaskPriority {
  high('High'),
  medium('Medium'),
  low('Low');

  const TaskPriority(this.label);
  final String label;
}
