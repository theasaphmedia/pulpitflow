import '../../core/constants/scripture_reference.dart';
import 'sermon_model.dart';

/// One day of a reading plan: what to read, and a short thought from the
/// pastor to go with it.
class PlanDay {
  const PlanDay({this.title, this.passages = const [], this.thought});

  final String? title;

  /// References the Bible service understands, e.g. "Romans 8:1-4".
  final List<String> passages;
  final String? thought;

  /// The day's own title, or what is read that day.
  String get label =>
      title?.trim().isNotEmpty == true ? title!.trim() : passages.join(', ');

  factory PlanDay.fromJson(Map<String, dynamic> j) => PlanDay(
    title: j['title'] as String?,
    passages: [
      for (final p in j['passages'] as List? ?? const [])
        if (p is String) p,
    ],
    thought: j['thought'] as String?,
  );

  Map<String, dynamic> toJson() => {
    if (title?.trim().isNotEmpty == true) 'title': title!.trim(),
    'passages': passages,
    if (thought?.trim().isNotEmpty == true) 'thought': thought!.trim(),
  };
}

class ChurchPlan {
  const ChurchPlan({
    this.id,
    required this.churchId,
    required this.title,
    this.intro,
    this.author,
    required this.days,
    this.createdAt,
  });

  static const maxDays = 31;

  final String? id;
  final String churchId;
  final String title;
  final String? intro;
  final String? author;
  final List<PlanDay> days;
  final DateTime? createdAt;

  factory ChurchPlan.fromSupabase(Map<String, dynamic> r) => ChurchPlan(
    id: r['id'] as String,
    churchId: r['church_id'] as String,
    title: r['title'] as String,
    intro: r['intro'] as String?,
    author: r['author_name'] as String?,
    days: [
      for (final d in r['days'] as List)
        PlanDay.fromJson(Map<String, dynamic>.from(d as Map)),
    ],
    createdAt: DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal(),
  );

  /// The first day not yet read, or null once every day is done. There is
  /// no "behind": a missed week simply waits.
  int? nextDay(Set<int> done) {
    for (var d = 1; d <= days.length; d++) {
      if (!done.contains(d)) return d;
    }
    return null;
  }

  int doneCount(Set<int> done) =>
      done.where((d) => d >= 1 && d <= days.length).length;
}

/// A first draft of a plan from a sermon: a day for each scripture in it, in
/// order, with the words that follow that scripture as the day's thought.
/// Margin notes are private and never used. The pastor reads and edits the
/// draft before anyone else sees it.
List<PlanDay> planDaysFromSermon(Sermon sermon) {
  final days = <PlanDay>[];
  final seen = <String>{};
  String? passage;
  final after = StringBuffer();

  void close() {
    if (passage != null && days.length < ChurchPlan.maxDays) {
      days.add(
        PlanDay(
          passages: [passage!],
          thought: _excerpt(_wholeSentences(after.toString())),
        ),
      );
    }
    passage = null;
    after.clear();
  }

  var lastWasText = false;
  for (final b in sermon.blocks) {
    if (b.type == BlockType.text) {
      if (lastWasText) after.writeln();
      after.write(b.content);
      lastWasText = true;
      continue;
    }
    lastWasText = false;
    final ref = parseScriptureRef(b.scriptureRef ?? b.content);
    // Going back to a scripture already read isn't another day's reading.
    if (ref?.chapter == null || !seen.add(ref!.label)) {
      // Named inside a sentence, it stays so the sentence still reads.
      after.write(
        RegExp(r'[^\S\n]$').hasMatch(after.toString())
            ? ref?.label ?? b.content
            : '\n',
      );
      continue;
    }
    close();
    passage = ref.label;
  }
  close();
  return days;
}

final _sentenceEnd = RegExp(r'[.!?][”"’)]*(?=\s|$)');

/// [text] without the half sentences left at its ends when a scripture was
/// named inside a sentence. A space or punctuation next to the scripture is
/// what shows the sentence ran through it; short notes on their own stay.
String _wholeSentences(String text) {
  var t = text.replaceFirst(RegExp(r'^\s*[.!?]+(?=\s|$)'), '\n');
  if (RegExp(r'^[^\S\n]*[,;:—–)]|^[^\S\n]+[a-z]').hasMatch(t)) {
    final line = t.indexOf('\n');
    final end = _sentenceEnd.firstMatch(t)?.end ?? t.length;
    t = t.substring(line >= 0 && line < end ? line : end);
  }
  if (RegExp(r'\S[^\S\n]+$').hasMatch(t) &&
      !RegExp(r'[.!?][”"’)]*\s*$').hasMatch(t)) {
    final line = t.lastIndexOf('\n') + 1;
    final ends = _sentenceEnd.allMatches(t);
    final end = ends.isEmpty ? 0 : ends.last.end;
    t = t.substring(0, end > line ? end : line);
  }
  return t;
}

/// The opening of [text] as plain words, ending on a whole sentence where
/// one fits.
String? _excerpt(String text, {int max = 420}) {
  final plain = text
      .replaceAll(
        RegExp(r'^\s*(?:#{1,6}|[-*•>]|\d+[.)])\s+', multiLine: true),
        '',
      )
      .replaceAll(RegExp(r'[*_`]{1,3}'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (plain.isEmpty) return null;
  if (plain.length <= max) return plain;
  final cut = plain.substring(0, max);
  final sentence = cut.lastIndexOf(RegExp(r'[.!?][”"’]?\s'));
  if (sentence > max ~/ 3) return cut.substring(0, sentence + 1).trim();
  final space = cut.lastIndexOf(' ');
  return '${cut.substring(0, space < 0 ? max : space)}…';
}

/// Splits "Romans 8:1-4; Psalm 23" as typed by a pastor into references.
/// [bad] holds the pieces that aren't scripture references.
({List<String> passages, List<String> bad}) parsePassages(String typed) {
  final passages = <String>[];
  final bad = <String>[];
  for (final piece in typed.split(RegExp(r'[;,\n]'))) {
    final p = piece.trim();
    if (p.isEmpty) continue;
    final ref = parseScriptureRef(p);
    if (ref?.chapter == null) {
      bad.add(p);
    } else {
      passages.add(ref!.label);
    }
  }
  return (passages: passages, bad: bad);
}
