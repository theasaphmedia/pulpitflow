import 'dart:math';

import 'bible_books.dart';
import 'scripture_reference.dart';

/// Picks Bible references out of a preacher's speech as it's written down:
/// "turn to Romans chapter eight from verse twenty eight".
///
/// Feed it each new version of the current sentence. It remembers the last
/// chapter mentioned, so "look at verse thirty" works on its own.
class SpokenReferences {
  /// The passage in view, which "verse five" or "the next verse" belongs to.
  ScriptureRef? context;

  /// The passage in view when this sentence began. "The next verse" is
  /// counted from here however many times the sentence is read again.
  ScriptureRef? _before;
  bool _speaking = false;

  final _given = <String>{};
  List<String> _carried = const [];

  /// References not yet given for this sentence. While the preacher is still
  /// talking ([done] false) a reference is held back until the words after it
  /// show that it's complete, so "verse twenty" isn't taken for "verse
  /// twenty-eight".
  List<ScriptureRef> hear(String sentence, {required bool done}) {
    final words = [..._carried, ..._split(sentence)];
    if (!_speaking) {
      _speaking = true;
      _before = context;
    }
    final found = _findAll(words, _before);
    final fresh = <ScriptureRef>[];
    for (final f in found) {
      if (!done && !_complete(words, f.end)) break;
      if (_given.add(f.ref.label)) {
        fresh.add(f.ref);
        context = f.ref;
      }
    }
    if (done) {
      // "The book of Romans… chapter eight" often has a breath in it.
      var rest = words.sublist(found.isEmpty ? 0 : found.last.end);
      rest = rest.sublist(max(0, rest.length - 6));
      _given.clear();
      final last = found.lastOrNull;
      if (last != null && !last.ref.hasVerses && words.length - last.end <= 6) {
        // So has "Luke chapter twenty two… from forty to forty four".
        rest = words.sublist(last.start);
        _given.add(last.ref.label);
      }
      _carried = rest;
      _speaking = false;
    }
    return fresh;
  }
}

typedef _Found = ({ScriptureRef ref, int end});
typedef _Placed = ({ScriptureRef ref, int start, int end});

List<String> _split(String s) => s
    .toLowerCase()
    .replaceAll(RegExp("['\u2019]"), '')
    .split(RegExp(r'[^a-z0-9]+'))
    .where((w) => w.isNotEmpty)
    .toList();

const _verse = {'verse', 'verses', 'vers', 'versus'};
const _chapter = {'chapter', 'chapters'};
const _upTo = {'to', 'through', 'thru', 'till', 'until', 'and'};

/// What people say between the chapter and the verse.
const _between = {
  'from', 'reading', 'starting', 'beginning', 'at', 'the', 'and', 'in', //
  'we', 'read', 'let', 'us', 'lets', 'with', 'of', 'book', 'somewhere',
  'around', 'about', 'down',
};

/// Whether the words after a reference rule out more of it. The last word is
/// ignored, since it may be half written: "twenty ei" is on its way to being
/// "twenty eight".
bool _complete(List<String> words, int end) => words
    .take(words.length - 1)
    .skip(end)
    .any(
      (w) =>
          !_upTo.contains(w) &&
          !_between.contains(w) &&
          !_verse.contains(w) &&
          !_chapter.contains(w) &&
          _number([w], 0) == null &&
          w != 'hundred',
    );

List<_Placed> _findAll(List<String> w, ScriptureRef? context) {
  final out = <_Placed>[];
  var last = context;
  var i = 0;
  while (i < w.length) {
    final f = _bookFirst(w, i) ?? _chapterFirst(w, i) ?? _verseOnly(w, i, last);
    if (f == null) {
      i++;
    } else {
      out.add((ref: f.ref, start: i, end: f.end));
      last = f.ref;
      i = f.end;
    }
  }
  return out;
}

/// "Romans chapter eight verse twenty eight", "John three sixteen".
_Found? _bookFirst(List<String> w, int i) {
  final b = _book(w, i);
  if (b == null) return null;
  var j = i + b.length;
  while (_at(w, j) != 'and' && _between.contains(_at(w, j))) {
    j++;
  }

  // Jude and the other one-chapter books: "Jude verse three".
  if (b.book.chapters.length == 1 && _verse.contains(_at(w, j))) {
    return _withVerse(w, b.book, 1, j);
  }

  final said = _chapter.contains(_at(w, j));
  if (said) j++;
  final c = _number(w, j, afterCue: said);
  if (c == null) return null;
  if (b.guessed && !said && !_verse.contains(_at(w, c.end))) return null;

  final full = _withVerse(w, b.book, c.value, c.end);
  if (full != null) return full;

  // "Psalm one nineteen" is Psalm 119, not chapter 1 verse 19.
  final next = _number(w, c.end);
  if (next != null &&
      c.value < 10 &&
      next.value >= 10 &&
      next.value < 100 &&
      c.value * 100 + next.value <= b.book.chapters.length) {
    final chapter = c.value * 100 + next.value;
    return _withVerse(w, b.book, chapter, next.end) ??
        (ref: ScriptureRef(b.book, chapter: chapter), end: next.end);
  }

  // A chapter alone. "Mark one" or "numbers two" could be ordinary talk, so
  // those need the word "chapter".
  if (c.value < 1 || c.value > b.book.chapters.length) return null;
  if (!said && _everyday.contains(b.book.name)) return null;
  return (ref: ScriptureRef(b.book, chapter: c.value), end: c.end);
}

/// "Chapter eight of Romans, verse one".
_Found? _chapterFirst(List<String> w, int i) {
  if (!_chapter.contains(w[i])) return null;
  final c = _number(w, i + 1, afterCue: true);
  if (c == null || _at(w, c.end) != 'of') return null;
  var j = c.end + 1;
  while (_between.contains(_at(w, j))) {
    j++;
  }
  final b = _book(w, j);
  if (b == null || c.value < 1 || c.value > b.book.chapters.length) return null;
  j += b.length;
  return _withVerse(w, b.book, c.value, j) ??
      (ref: ScriptureRef(b.book, chapter: c.value), end: j);
}

/// "Look at verse thirty", "the next verse", "chapter nine verse one": the
/// book, and perhaps the chapter, are the ones already in view.
_Found? _verseOnly(List<String> w, int i, ScriptureRef? last) {
  final chapter = last?.chapter;
  if (last == null || chapter == null) return null;
  if (_chapter.contains(w[i])) {
    final c = _number(w, i + 1, afterCue: true);
    return c == null ? null : _withVerse(w, last.book, c.value, c.end);
  }
  if (w[i] == 'next' && _at(w, i + 1) == 'verse' && last.hasVerses) {
    final v = (last.verseEnd ?? last.verseStart!) + 1;
    return v > last.book.chapters[chapter - 1]
        ? null
        : (
            ref: ScriptureRef(last.book, chapter: chapter, verseStart: v),
            end: i + 2,
          );
  }
  return _verse.contains(w[i]) ? _withVerse(w, last.book, chapter, i) : null;
}

/// Reads the verse, or range of verses, after a chapter.
_Found? _withVerse(List<String> w, BibleBook book, int chapter, int i) {
  if (chapter < 1 || chapter > book.chapters.length) return null;
  var j = i;
  while (j < i + 6 && _between.contains(_at(w, j))) {
    j++;
  }
  final cue = _verse.contains(_at(w, j));
  var v = cue ? _number(w, j + 1, afterCue: true) : _number(w, i);
  if (v == null && !cue && w.sublist(i, min(j, w.length)).contains('from')) {
    // "From forty to forty four", with no "verse", has to be a range.
    v = _number(w, j);
    if (v != null && !const {'to', 'through'}.contains(_at(w, v.end))) {
      return null;
    }
  }
  if (v == null) return null;
  final most = book.chapters[chapter - 1];
  if (v.value > most && v.value < 100) {
    // "Luke five, four to six" comes out as "forty six", which Luke 5 hasn't.
    final from = v.value ~/ 10, to = v.value % 10;
    if (from >= to || to > most) return null;
    return (
      ref: ScriptureRef(book, chapter: chapter, verseStart: from, verseEnd: to),
      end: v.end,
    );
  }
  if (v.value < 1 || v.value > most) return null;

  int? to;
  var end = v.end;
  final joiner = _at(w, end);
  if (_upTo.contains(joiner)) {
    var k = end + 1;
    if (_verse.contains(_at(w, k))) k++;
    final e = _number(w, k);
    if (e != null &&
        e.value > v.value &&
        // "Verse four and five", but not "verse four and ten years later".
        (joiner != 'and' || e.value == v.value + 1)) {
      to = min(e.value, most);
      end = e.end;
    }
  }
  return (
    ref: ScriptureRef(
      book,
      chapter: chapter,
      verseStart: v.value,
      verseEnd: to,
    ),
    end: end,
  );
}

String? _at(List<String> w, int i) => i < w.length ? w[i] : null;

// ── Numbers ─────────────────────────────────────────────────────────────────

const _units = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
};
const _teens = {
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, //
  'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18,
  'nineteen': 19,
};
const _tens = {
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60, //
  'seventy': 70, 'eighty': 80, 'ninety': 90,
};

/// Only trusted straight after "chapter" or "verse".
const _soundsLike = {'to': 2, 'too': 2, 'for': 4, 'won': 1, 'ate': 8};

({int value, int end})? _number(
  List<String> w,
  int i, {
  bool afterCue = false,
}) {
  final first = _at(w, i);
  if (first == null) return null;
  final digits = int.tryParse(first);
  if (digits != null) return (value: digits, end: i + 1);

  if (_at(w, i + 1) == 'hundred' && (first == 'a' || _units[first] != null)) {
    final hundreds = (_units[first] ?? 1) * 100;
    var j = i + 2;
    if (_at(w, j) == 'and') j++;
    final rest = _underHundred(w, j);
    return rest == null
        ? (value: hundreds, end: i + 2)
        : (value: hundreds + rest.value, end: rest.end);
  }
  final small = _underHundred(w, i);
  if (small != null) return small;
  final alike = afterCue ? _soundsLike[first] : null;
  return alike == null ? null : (value: alike, end: i + 1);
}

({int value, int end})? _underHundred(List<String> w, int i) {
  final x = _at(w, i);
  final one = _units[x] ?? _teens[x];
  if (one != null) return (value: one, end: i + 1);
  final ten = _tens[x];
  if (ten == null) return null;
  final unit = _units[_at(w, i + 1)];
  return unit == null
      ? (value: ten, end: i + 1)
      : (value: ten + unit, end: i + 2);
}

// ── Books ───────────────────────────────────────────────────────────────────

/// Books whose names are also everyday words or people.
const _everyday = {
  'Numbers', 'Joshua', 'Judges', 'Ruth', 'Ezra', 'Esther', 'Job', //
  'Daniel', 'Hosea', 'Joel', 'Amos', 'Jonah', 'Micah', 'Matthew', 'Mark',
  'Luke', 'John', 'Acts', 'Titus', 'James', 'Jude', 'Jeremiah', 'Isaiah',
};

const _ordinals = {
  '1': ['first', '1st', 'one', '1'],
  '2': ['second', '2nd', 'two', '2'],
  '3': ['third', '3rd', 'three', '3'],
};

/// Every way a book's name is said, as words.
final Map<String, BibleBook> _said = () {
  final out = <String, BibleBook>{};
  void add(String name, BibleBook b) {
    final number = RegExp(r'^([123]) (.+)$').firstMatch(name);
    final starts = number == null
        ? const ['']
        : [for (final o in _ordinals[number.group(1)]!) '$o '];
    final rest = number?.group(2) ?? name;
    for (final s in starts) {
      out['$s$rest'] = b;
      // "Ephesian six" is what a dropped S sounds like.
      if (rest.endsWith('ians') ||
          const {
            'romans',
            'hebrews',
            'proverbs',
            'kings',
            'chronicles',
          }.contains(rest)) {
        out['$s${rest.substring(0, rest.length - 1)}'] = b;
      }
    }
  }

  for (final b in bibleBooks) {
    add(b.name.toLowerCase(), b);
  }
  void also(String said, String name) {
    final b = findBook(name);
    if (b != null) out[said] = b;
  }

  also('psalms', 'Psalm');
  also('psalm', 'Psalm');
  also('song of songs', 'Song of Solomon');
  also('songs of solomon', 'Song of Solomon');
  also('revelations', 'Revelation');
  return out;
}();

({BibleBook book, int length, bool guessed})? _book(List<String> w, int i) {
  for (var n = min(3, w.length - i); n > 0; n--) {
    final b = _said[w.sublist(i, i + n).join(' ')];
    if (b != null) return (book: b, length: n, guessed: false);
  }

  // "Psalm" is often written down as "some".
  if (const {'some', 'sum', 'sam', 'palm', 'palms'}.contains(w[i]) &&
      _number(w, i + 1) != null) {
    return (book: findBook('Psalm')!, length: 1, guessed: true);
  }

  // So is "Luke" as "look".
  if (w[i] == 'look' && _chapter.contains(_at(w, i + 1))) {
    return (book: findBook('Luke')!, length: 1, guessed: true);
  }

  // A long name that came out slightly wrong, with a number after it.
  final numbered = _ordinals.values.any((o) => o.contains(w[i]));
  final n = numbered ? 2 : 1;
  if (i + n >= w.length || w[i + n - 1].length < 6) return null;
  final said = w.sublist(i, i + n).join(' ');
  final cue = _chapter.contains(w[i + n]);
  if (!cue && _number(w, i + n) == null) return null;
  BibleBook? best;
  var closest = 1.0;
  _said.forEach((name, book) {
    if (name.length < 7 || name.contains(' ') != numbered) return;
    if (numbered && !name.startsWith('${w[i]} ')) return;
    final off = _distance(said, name) / max(said.length, name.length);
    if (off < closest) {
      closest = off;
      best = book;
    }
  });
  if (best == null || closest > (cue ? 0.37 : 0.25)) return null;
  return (book: best!, length: n, guessed: false);
}

/// How many letters differ between two words.
int _distance(String a, String b) {
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final next = [i + 1];
    for (var j = 0; j < b.length; j++) {
      next.add(
        min(min(next[j], row[j + 1]) + 1, row[j] + (a[i] == b[j] ? 0 : 1)),
      );
    }
    row = next;
  }
  return row.last;
}
