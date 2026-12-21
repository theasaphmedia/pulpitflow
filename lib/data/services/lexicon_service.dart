import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One entry from the STEPBible brief lexicons (Tyndale House, Cambridge;
/// CC BY 4.0): Hebrew/Aramaic from an abridged BDB, Greek from Abbott-Smith.
/// Bundled with the app, so it works offline and costs nothing per look-up.
class LexiconEntry {
  const LexiconEntry({
    required this.id,
    required this.lemma,
    required this.transliteration,
    required this.morph,
    required this.gloss,
    required this.definition,
    required this.isName,
  });

  /// Extended Strong's number, e.g. `G0026` or `H0157G`.
  final String id;
  final String lemma;
  final String transliteration;
  final String morph;
  final String gloss;
  final String definition;
  final bool isName;

  /// Plain Strong's number, as most Bibles print it: `G26`, `H157`.
  String get strongs {
    final m = RegExp(r'^([HG])0*(\d+)').firstMatch(id);
    return m == null ? id : '${m.group(1)}${m.group(2)}';
  }

  String get language {
    if (id.startsWith('G')) return 'Greek';
    return morph.startsWith('A:') ? 'Aramaic' : 'Hebrew';
  }

  String get partOfSpeech {
    if (isName) {
      if (morph.contains('-L')) return 'Place';
      return 'Name';
    }
    final kind = morph.contains(':') ? morph.split(':')[1] : morph;
    final head = kind.split('-').first;
    return switch (head) {
      'V' => 'Verb',
      'N' => 'Noun',
      'A' => 'Adjective',
      'ADV' => 'Adverb',
      'PREP' => 'Preposition',
      'CONJ' => 'Conjunction',
      'PRT' => 'Particle',
      'INJ' => 'Interjection',
      'P' || 'R' || 'D' || 'F' || 'C' || 'S' || 'Q' || 'X' => 'Pronoun',
      _ => '',
    };
  }
}

class _Indexed {
  _Indexed(this.entry)
    : translit = _foldLatin(entry.transliteration),
      lemma = _foldScript(entry.lemma),
      glossLower = entry.gloss.toLowerCase(),
      glossTokens = entry.gloss
          .toLowerCase()
          .split(RegExp(r'[^a-z]+'))
          .where((t) => t.isNotEmpty)
          .toSet(),
      head = _definitionHead(entry.definition);

  final LexiconEntry entry;
  final String translit;
  final String lemma;
  final String glossLower;
  final Set<String> glossTokens;
  final String head;
}

/// First lines of a definition, lower-cased, for the weakest English match.
String _definitionHead(String d) {
  final s = d.length > 260 ? d.substring(0, 260) : d;
  return ' ${s.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), ' ')} ';
}

const _latinFold = {
  'ā': 'a',
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ă': 'a',
  'ē': 'e',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ĕ': 'e',
  'ī': 'i',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ō': 'o',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'ū': 'u',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ȳ': 'y',
  'š': 'sh',
  'ṣ': 's',
  'ś': 's',
  'ṭ': 't',
  'ḥ': 'h',
  'ḵ': 'k',
  'ḇ': 'b',
  'ḡ': 'g',
  'ḏ': 'd',
  'ṯ': 't',
  'ṗ': 'p',
};

/// "agapē", "che.sed", "Sha'lom" → "agape", "hesed", "shalom".
String _foldLatin(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_latinFold[ch] ?? ch);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^a-z]'), '')
      .replaceAll('ch', 'h')
      .replaceAll('kh', 'h');
}

/// Strips Hebrew points/accents and Greek breathing/accents so a typed or
/// pasted word matches its dictionary form.
String _foldScript(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0591 && r <= 0x05C7 && r != 0x05BE) continue; // Hebrew marks
    if (r >= 0x0300 && r <= 0x036F) continue; // combining marks
    b.writeCharCode(_greekBase[r] ?? r);
  }
  return b.toString().toLowerCase().split(',').first.trim();
}

// Accented Greek vowels (Greek Extended + tonos) → plain letters.
final Map<int, int> _greekBase = () {
  final m = <int, int>{};
  void range(int from, int to, int base) {
    for (var r = from; r <= to; r++) {
      m[r] = base;
    }
  }

  range(0x1F00, 0x1F0F, 0x03B1); // alpha
  range(0x1F10, 0x1F1D, 0x03B5); // epsilon
  range(0x1F20, 0x1F2F, 0x03B7); // eta
  range(0x1F30, 0x1F3F, 0x03B9); // iota
  range(0x1F40, 0x1F4D, 0x03BF); // omicron
  range(0x1F50, 0x1F5F, 0x03C5); // upsilon
  range(0x1F60, 0x1F6F, 0x03C9); // omega
  for (final (r, b) in const [
    (0x1F70, 0x03B1),
    (0x1F71, 0x03B1),
    (0x1F72, 0x03B5),
    (0x1F73, 0x03B5),
    (0x1F74, 0x03B7),
    (0x1F75, 0x03B7),
    (0x1F76, 0x03B9),
    (0x1F77, 0x03B9),
    (0x1F78, 0x03BF),
    (0x1F79, 0x03BF),
    (0x1F7A, 0x03C5),
    (0x1F7B, 0x03C5),
    (0x1F7C, 0x03C9),
    (0x1F7D, 0x03C9),
    (0x03AC, 0x03B1),
    (0x03AD, 0x03B5),
    (0x03AE, 0x03B7),
    (0x03AF, 0x03B9),
    (0x03CC, 0x03BF),
    (0x03CD, 0x03C5),
    (0x03CE, 0x03C9),
    (0x03C2, 0x03C3),
    (0x1FE5, 0x03C1),
    (0x1FE4, 0x03C1),
  ]) {
    m[r] = b;
  }
  range(0x1F80, 0x1F8F, 0x03B1);
  range(0x1F90, 0x1F9F, 0x03B7);
  range(0x1FA0, 0x1FAF, 0x03C9);
  range(0x1FB0, 0x1FB7, 0x03B1);
  range(0x1FC2, 0x1FC7, 0x03B7);
  range(0x1FD0, 0x1FD7, 0x03B9);
  range(0x1FE0, 0x1FE3, 0x03C5);
  range(0x1FE6, 0x1FE7, 0x03C5);
  range(0x1FF2, 0x1FF7, 0x03C9);
  return m;
}();

List<LexiconEntry> _decode(String raw) {
  final rows = jsonDecode(raw) as List;
  return [
    for (final r in rows)
      LexiconEntry(
        id: r[0] as String,
        lemma: r[1] as String,
        transliteration: r[2] as String,
        morph: r[3] as String,
        gloss: r[4] as String,
        definition: r[5] as String,
        isName: r[6] == 1,
      ),
  ];
}

class LexiconService {
  static const asset = 'assets/lexicon/stepbible_brief.json';
  static const credit =
      'Lexicon: STEPBible.org, Tyndale House Cambridge (CC BY 4.0).';

  Future<List<_Indexed>>? _index;

  Future<List<_Indexed>> _load() => _index ??= () async {
    final raw = await rootBundle.loadString(asset);
    final entries = await compute(_decode, raw);
    return [for (final e in entries) _Indexed(e)];
  }();

  /// Warm the index in the background (first open of Word Study).
  void preload() => _load().ignore();

  /// What a pastor types → the best dictionary entries, best first.
  /// Accepts an English word ("grace"), a transliteration ("agape",
  /// "chesed"), the word itself ("ἀγάπη", "חסד") or a Strong's number
  /// ("G26", "h2617"). "world in John 3:16" looks up "world".
  Future<List<LexiconEntry>> search(String query, {int limit = 8}) async {
    var q = query.trim();
    final inVerse = RegExp(
      r'^(.+?)\s+in\s+.*\d',
      caseSensitive: false,
    ).firstMatch(q);
    if (inVerse != null) q = inVerse.group(1)!.trim();
    if (q.isEmpty) return const [];

    final index = await _load();

    final strongs = RegExp(
      r'^([hg])\s*0*(\d{1,4})([a-z])?$',
      caseSensitive: false,
    ).firstMatch(q);
    if (strongs != null) {
      final prefix =
          '${strongs.group(1)!.toUpperCase()}${strongs.group(2)!.padLeft(4, '0')}';
      final suffix = strongs.group(3)?.toUpperCase();
      return [
        for (final i in index)
          if (i.entry.id.startsWith(prefix) &&
              (suffix == null || i.entry.id == '$prefix$suffix'))
            i.entry,
      ].take(limit).toList();
    }

    final isScript = RegExp(
      r'[\u0370-\u03FF\u1F00-\u1FFF\u0590-\u05FF]',
    ).hasMatch(q);
    final scored = <(int, _Indexed)>[];

    if (isScript) {
      final f = _foldScript(q);
      for (final i in index) {
        if (i.lemma == f) scored.add((100, i));
      }
    } else {
      final asVerb = q.toLowerCase().startsWith('to ');
      final lower = q.toLowerCase().replaceFirst(RegExp(r'^to\s+'), '');
      final folded = _foldLatin(q);
      final word = RegExp(r'^[a-z]+$').hasMatch(lower);
      for (final i in index) {
        var s = 0;
        if (folded.length > 2 && i.translit == folded) {
          s = 120;
        } else if (i.glossLower == lower || i.glossLower == 'to $lower') {
          s = 100;
        } else if (i.glossLower.startsWith('$lower:') ||
            i.glossLower.startsWith('to $lower:') ||
            i.glossLower.startsWith('$lower,')) {
          s = 85;
        } else if (word && i.glossTokens.contains(lower)) {
          s = 60;
        } else if (word && lower.length > 3 && i.head.contains(' $lower ')) {
          s = 20;
        }
        if (s == 0) continue;
        if (asVerb && i.glossLower.startsWith('to ')) s += 10;
        if (i.entry.isName) s -= 45;
        scored.add((s, i));
      }
    }

    scored.sort((a, b) {
      final c = b.$1.compareTo(a.$1);
      if (c != 0) return c;
      // Same spelling: keep the lexicon's own order (sense A first).
      if (a.$1 >= 120) return a.$2.entry.id.compareTo(b.$2.entry.id);
      // Shorter glosses are the more central sense of a word.
      final g = a.$2.glossLower.length.compareTo(b.$2.glossLower.length);
      return g != 0 ? g : a.$2.entry.id.compareTo(b.$2.entry.id);
    });
    return [for (final s in scored.take(limit)) s.$2.entry];
  }
}

final lexiconService = LexiconService();
