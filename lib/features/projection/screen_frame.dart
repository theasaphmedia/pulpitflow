import 'dart:convert';

import '../../core/theme/app_theme.dart';
import '../../data/models/scripture_model.dart';

enum FrameKind { blank, words, scripture, picture, video }

/// Exactly what the congregation sees at one moment. The media desk sends
/// one of these to the projector window each time something changes, with
/// everything in it, so that window needs no internet or sign-in.
class ScreenFrame {
  const ScreenFrame(
    this.kind, {
    this.heading = '',
    this.text = '',
    this.verses = const [],
    this.centered = false,
    this.path = '',
    this.playing = true,
    this.run = 0,
    this.theme = PulpitTheme.gloryDark,
  });

  static const blank = ScreenFrame(FrameKind.blank);

  final FrameKind kind;
  final String heading;
  final String text;
  final List<ScriptureVerse> verses;
  final bool centered;

  /// Picture or video file on this computer.
  final String path;
  final bool playing;

  /// Goes up each time a video is started again from the beginning.
  final int run;

  /// The desk's theme, so the big screen matches it.
  final PulpitTheme theme;

  ScreenFrame copyWith({bool? playing, int? run, PulpitTheme? theme}) =>
      ScreenFrame(
        kind,
        heading: heading,
        text: text,
        verses: verses,
        centered: centered,
        path: path,
        playing: playing ?? this.playing,
        run: run ?? this.run,
        theme: theme ?? this.theme,
      );

  /// The same for two frames that show the same thing, so pausing a video
  /// doesn't fade the screen.
  String get id =>
      '${kind.name}|$heading|$text|$path|'
      '${verses.map((v) => v.verseNumber).join(',')}';

  String encode() => jsonEncode({
    'kind': kind.name,
    'heading': heading,
    'text': text,
    'verses': [for (final v in verses) v.toJson()],
    'centered': centered,
    'path': path,
    'playing': playing,
    'run': run,
    'theme': theme.name,
  });

  factory ScreenFrame.decode(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    return ScreenFrame(
      FrameKind.values.byName(j['kind'] as String),
      heading: j['heading'] as String,
      text: j['text'] as String,
      verses: [
        for (final v in j['verses'] as List)
          ScriptureVerse.fromJson(v as Map<String, dynamic>),
      ],
      centered: j['centered'] as bool,
      path: j['path'] as String,
      playing: j['playing'] as bool,
      run: j['run'] as int,
      theme: PulpitTheme.values.byName(j['theme'] as String),
    );
  }
}

/// Splits a passage into slides a room can read: whole verses, up to about
/// [limit] characters each.
List<ScreenFrame> scriptureSlides(
  String heading,
  List<ScriptureVerse> verses, {
  int limit = 260,
}) {
  final slides = <List<ScriptureVerse>>[];
  var length = 0;
  for (final v in verses) {
    if (slides.isEmpty || length + v.text.length > limit) {
      slides.add([]);
      length = 0;
    }
    slides.last.add(v);
    length += v.text.length;
  }
  return [
    for (final s in slides)
      ScreenFrame(FrameKind.scripture, heading: heading, verses: s),
  ];
}

/// Lyrics and notices: an empty line starts a new slide.
List<ScreenFrame> wordSlides(String text) => [
  for (final part
      in text.replaceAll('\r\n', '\n').split(RegExp(r'\n[ \t]*\n+')))
    if (part.trim().isNotEmpty)
      ScreenFrame(FrameKind.words, text: part.trim(), centered: true),
];
