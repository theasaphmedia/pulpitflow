import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/scripture_reference.dart';
import '../../data/models/scripture_model.dart';
import '../../data/services/bible_api_service.dart';
import '../../data/services/preach_session_service.dart';
import 'screen_frame.dart';

/// Something the media team can put up: a passage, words, a picture or a
/// video, as one or more slides.
class DeskItem {
  const DeskItem(this.title, this.slides, {this.id = '', this.ref});

  /// Set for things saved in the library.
  final String id;
  final String title;
  final List<ScreenFrame> slides;

  /// Set for scripture, so Next can carry on to the following verse.
  final ScriptureRef? ref;
}

/// A song, notice, picture or video kept on this computer.
class SavedItem {
  const SavedItem({
    required this.id,
    required this.title,
    required this.kind,
    this.text = '',
    this.path = '',
  });

  final String id;
  final String title;
  final FrameKind kind;
  final String text;
  final String path;

  DeskItem toDesk() => DeskItem(
    title,
    kind == FrameKind.words
        ? wordSlides(text)
        : [ScreenFrame(kind, path: path)],
    id: id,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'text': text,
    'path': path,
  };

  factory SavedItem.fromJson(Map<String, dynamic> j) => SavedItem(
    id: j['id'] as String,
    title: j['title'] as String,
    kind: FrameKind.values.byName(j['kind'] as String),
    text: j['text'] as String? ?? '',
    path: j['path'] as String? ?? '',
  );
}

/// What's on the big screen, and who decides it. By default the screen
/// follows the pastor. The media team can put up anything else at any time;
/// the pastor's place is still tracked underneath, so going back is instant.
class MediaDesk extends ChangeNotifier {
  MediaDesk({BibleApiService? bible}) : _bible = bible ?? scriptureService {
    _loaded;
  }

  final BibleApiService _bible;
  static const _libraryKey = 'pf_media_desk_v1';
  static const _translationKey = 'pf_media_desk_translation';

  PreachPayload? _pastor;
  ScreenFrame _pastorFrame = ScreenFrame.blank;
  DeskItem? _live;
  int _index = 0;
  bool _blank = false;
  bool _closed = false;
  int _runs = 0;
  int _asked = 0;

  String translation = 'KJV';
  List<SavedItem> library = const [];

  /// Passages already shown, newest first, for "read that one again".
  final List<ScriptureRef> recent = [];

  PreachPayload? get pastor => _pastor;
  ScreenFrame get pastorFrame => _pastorFrame;
  DeskItem? get live => _live;
  int get index => _index;
  bool get blank => _blank;
  bool get following => _live == null;

  ScreenFrame get frame => _blank
      ? ScreenFrame.blank
      : _live == null
      ? _pastorFrame
      : _live!.slides[_index];

  /// What the pastor's own screen is on, in a few words.
  String? get pastorNow {
    final p = _pastor;
    if (p == null) return null;
    final what = p.isScripture
        ? (p.scriptureRef ?? '')
        : p.blockText.replaceAll(RegExp(r'\s+'), ' ').trim();
    return what.isEmpty ? p.sermonTitle : what;
  }

  // ── The pastor ────────────────────────────────────────────────────────────

  Future<void> followed(PreachPayload p) async {
    _pastor = p;
    if (!p.isScripture) {
      _pastorFrame = ScreenFrame(
        FrameKind.words,
        heading: p.sermonTitle,
        text: p.blockText.trim(),
      );
      return _changed();
    }
    final ref = p.scriptureRef ?? '';
    final version = p.translation ?? 'KJV';
    _pastorFrame = ScreenFrame(FrameKind.scripture, text: ref);
    _changed();
    final found = await _bible.getPassage(ref, version);
    // The pastor may have moved on while this loaded.
    if (found == null || !identical(_pastor, p)) return;
    _pastorFrame = ScreenFrame(
      FrameKind.scripture,
      heading: '$ref · $version',
      verses: _numbered(found.verses),
    );
    _changed();
  }

  void pastorLeft() {
    _pastor = null;
    _pastorFrame = ScreenFrame.blank;
    _changed();
  }

  void backToPastor() {
    _asked++;
    _live = null;
    _index = 0;
    _blank = false;
    _changed();
  }

  // ── The media team ────────────────────────────────────────────────────────

  void show(DeskItem item, {int slide = 0}) {
    if (item.slides.isEmpty) return;
    _asked++;
    _live = item;
    _index = slide.clamp(0, item.slides.length - 1);
    _blank = false;
    if (item.slides[_index].kind == FrameKind.video) _replay();
    final ref = item.ref;
    if (ref != null) {
      recent
        ..removeWhere((r) => r.label == ref.label)
        ..insert(0, ref);
      if (recent.length > 12) recent.removeLast();
    }
    _changed();
  }

  void toggleBlank() {
    _blank = !_blank;
    _changed();
  }

  /// Pauses or resumes the video on screen.
  void togglePlaying() {
    final item = _live;
    if (item == null) return;
    final f = item.slides[_index];
    _swap(f.copyWith(playing: !f.playing));
    _changed();
  }

  void restartVideo() {
    _replay();
    _changed();
  }

  void _replay() {
    _swap(_live!.slides[_index].copyWith(playing: true, run: ++_runs));
  }

  void _swap(ScreenFrame f) {
    final item = _live!;
    _live = DeskItem(
      item.title,
      [...item.slides]..[_index] = f,
      id: item.id,
      ref: item.ref,
    );
  }

  /// The next slide, or for scripture the verse after the last one shown.
  Future<bool> next() => _step(1);
  Future<bool> previous() => _step(-1);

  bool get canNext => _canStep(1);
  bool get canPrevious => _canStep(-1);

  bool _canStep(int by) {
    final item = _live;
    if (item == null) return false;
    final to = _index + by;
    return (to >= 0 && to < item.slides.length) || _verseBeside(by) != null;
  }

  ScriptureRef? _verseBeside(int by) {
    final ref = _live?.ref;
    if (ref == null || !ref.hasVerses) return null;
    final verse = by > 0
        ? (ref.verseEnd ?? ref.verseStart!) + 1
        : ref.verseStart! - 1;
    if (verse < 1 || verse > ref.book.chapters[ref.chapter! - 1]) return null;
    return ScriptureRef(ref.book, chapter: ref.chapter, verseStart: verse);
  }

  Future<bool> _step(int by) async {
    final item = _live;
    if (item == null) return true;
    final to = _index + by;
    if (to >= 0 && to < item.slides.length) {
      _index = to;
      _blank = false;
      _changed();
      return true;
    }
    final ref = _verseBeside(by);
    return ref == null ? true : showScripture(ref);
  }

  // ── Scripture ─────────────────────────────────────────────────────────────

  /// Reads "rom 8 28", and "29" or "29-31" as verses of the last chapter
  /// shown, which is how pastors carry on through a passage.
  ScriptureRef? read(String typed) {
    final only = RegExp(
      r'^(?:v|vs|verse|verses)?\s*(\d+(?:\s*[-\u2013]\s*\d+)?)$',
      caseSensitive: false,
    ).firstMatch(typed.trim());
    final last = recent.firstOrNull;
    if (only != null && last?.chapter != null) {
      return parseScriptureRef(
        '${last!.book.name} ${last.chapter}:${only.group(1)}',
      );
    }
    final ref = parseScriptureRef(typed);
    return ref?.chapter == null ? null : ref;
  }

  /// Null when the passage can't be loaded.
  Future<DeskItem?> find(ScriptureRef ref, [String? version]) async {
    final v = version ?? translation;
    final verses = ref.hasVerses
        ? (await _bible.getPassage(ref.label, v))?.verses
        : await _bible.getChapter(ref.book.name, ref.chapter!, v);
    if (verses == null || verses.isEmpty) return null;
    return DeskItem(
      ref.label,
      scriptureSlides('${ref.label} · $v', _numbered(verses)),
      ref: ref,
    );
  }

  /// Puts a passage up. False when it couldn't be loaded, in which case the
  /// screen is left alone.
  Future<bool> showScripture(ScriptureRef ref, {int slide = 0}) async {
    final ask = ++_asked;
    final item = await find(ref);
    if (item == null) return false;
    // Something else was put up while this loaded.
    if (ask != _asked || _closed) return true;
    show(item, slide: slide);
    return true;
  }

  /// "Read that in the NLT": also changes a passage that's already up.
  Future<bool> setTranslation(String version) async {
    translation = version;
    _changed();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_translationKey, version);
    final ref = _live?.ref;
    return ref == null ? true : showScripture(ref, slide: _index);
  }

  Future<List<ScriptureSearchHit>> search(String words) =>
      _bible.searchScripture(words, translation, limit: 12);

  // A lone verse is named by its heading, so it needs no number.
  static List<ScriptureVerse> _numbered(List<ScriptureVerse> verses) =>
      verses.length == 1
      ? [ScriptureVerse(verseNumber: 0, text: verses.first.text)]
      : verses;

  // ── Library ───────────────────────────────────────────────────────────────

  /// Changes wait for the saved library, or loading it would undo them.
  late final Future<void> _loaded = _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    translation = prefs.getString(_translationKey) ?? translation;
    try {
      library = [
        for (final j
            in jsonDecode(prefs.getString(_libraryKey) ?? '[]') as List)
          SavedItem.fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      library = const [];
    }
    _changed();
  }

  Future<void> save(SavedItem item) async {
    await _loaded;
    final at = library.indexWhere((x) => x.id == item.id);
    library = at < 0 ? [item, ...library] : ([...library]..[at] = item);
    return _store();
  }

  /// Puts a removed item back where it was.
  Future<void> restore(SavedItem item, int at) async {
    await _loaded;
    library = [...library]..insert(at.clamp(0, library.length), item);
    return _store();
  }

  Future<void> remove(SavedItem item) async {
    await _loaded;
    library = [
      for (final x in library)
        if (x.id != item.id) x,
    ];
    return _store();
  }

  Future<void> _store() async {
    _changed();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _libraryKey,
      jsonEncode([for (final x in library) x.toJson()]),
    );
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
