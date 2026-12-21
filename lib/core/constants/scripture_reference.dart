import 'bible_books.dart';

/// A reference typed the way pastors type them: "rom 8 28-30",
/// "Romans 8:28–30", "1 cor 13 4", "jn 3:16", "Psalm 23" or just "Isaiah".
class ScriptureRef {
  const ScriptureRef(this.book, {this.chapter, this.verseStart, this.verseEnd});

  final BibleBook book;
  final int? chapter;
  final int? verseStart;
  final int? verseEnd;

  bool get hasVerses => chapter != null && verseStart != null;

  int get verseCount =>
      verseStart == null ? 0 : (verseEnd ?? verseStart!) - verseStart! + 1;

  /// "Romans 8:28-30", "Romans 8" or "Romans". Hyphen, not en dash, because
  /// the Bible service and stored sermons use the hyphen form.
  String get label {
    if (chapter == null) return book.name;
    if (verseStart == null) return '${book.name} $chapter';
    final end = verseEnd;
    return end == null || end == verseStart
        ? '${book.name} $chapter:$verseStart'
        : '${book.name} $chapter:$verseStart-$end';
  }
}

final _pattern = RegExp(
  r'^([1-3]?\s*[a-z][a-z .]*?)\s*(\d+)?(?:\s*[:. ]\s*(\d+)(?:\s*-\s*(\d+))?)?$',
);

/// Finds the book a typed name points to: an exact name, a listed
/// abbreviation, or (three letters or more) the first book it begins.
BibleBook? findBook(String typed) {
  final key = typed.toLowerCase().replaceAll(RegExp(r'[\s.]'), '');
  if (key.isEmpty) return null;
  String norm(String s) => s.toLowerCase().replaceAll(' ', '');
  for (final b in bibleBooks) {
    if (norm(b.name) == key) return b;
  }
  for (final b in bibleBooks) {
    if (b.abbreviations.contains(key)) return b;
  }
  final hasNumber = RegExp(r'^[1-3]').hasMatch(key);
  if (key.length >= (hasNumber ? 2 : 3)) {
    for (final b in bibleBooks) {
      if (norm(b.name).startsWith(key)) return b;
    }
  }
  return null;
}

/// Parses [input] into a reference, or null when it is not one (then the
/// sheet searches the words instead). Chapters and verses past the end of
/// the book are rejected rather than guessed.
ScriptureRef? parseScriptureRef(String input) {
  final s = input
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ');
  final m = _pattern.firstMatch(s);
  if (m == null) return null;
  final book = findBook(m.group(1)!);
  if (book == null) return null;

  final chapter = int.tryParse(m.group(2) ?? '');
  if (chapter == null) {
    return m.group(3) == null ? ScriptureRef(book) : null;
  }
  if (chapter < 1 || chapter > book.chapters.length) return null;

  final verses = book.chapters[chapter - 1];
  final start = int.tryParse(m.group(3) ?? '');
  if (start == null) return ScriptureRef(book, chapter: chapter);
  if (start < 1 || start > verses) return null;

  var end = int.tryParse(m.group(4) ?? '');
  if (end != null) {
    if (end < start) return null;
    if (end > verses) end = verses;
  }
  return ScriptureRef(
    book,
    chapter: chapter,
    verseStart: start,
    verseEnd: end,
  );
}
