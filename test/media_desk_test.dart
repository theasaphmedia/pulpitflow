import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/core/theme/app_theme.dart';
import 'package:pulpitflow/data/models/scripture_model.dart';
import 'package:pulpitflow/data/services/bible_api_service.dart';
import 'package:pulpitflow/data/services/preach_session_service.dart';
import 'package:pulpitflow/features/projection/media_desk.dart';
import 'package:pulpitflow/features/projection/screen_frame.dart';
import 'package:pulpitflow/features/projection/screen_window.dart';
import 'package:pulpitflow/features/projection/widgets/media_desk_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Bible implements BibleApiService {
  bool offline = false;

  @override
  Future<ScripturePassage?> getPassage(String ref, String translation) async =>
      offline
      ? null
      : ScripturePassage(
          reference: ref,
          translation: translation,
          book: 'Romans',
          chapter: 8,
          verseStart: 1,
          verseEnd: 1,
          verses: [ScriptureVerse(verseNumber: 1, text: '$ref $translation')],
        );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

PreachPayload _pastor(String text, {String? ref}) => PreachPayload(
  sermonId: 's',
  sermonTitle: 'Hope',
  blockIndex: 0,
  totalBlocks: 3,
  blockText: text,
  scriptureRef: ref,
  isScripture: ref != null,
  fontSize: 30,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Bible bible;
  late MediaDesk desk;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    bible = _Bible();
    desk = MediaDesk(bible: bible);
  });

  test('follows the pastor until something else is put up', () async {
    await desk.followed(_pastor('First point'));
    expect(desk.frame.text, 'First point');

    desk.show(DeskItem('Notice', wordSlides('Welcome')));
    await desk.followed(_pastor('Second point'));
    expect(desk.frame.text, 'Welcome');
    expect(desk.pastorNow, 'Second point');

    desk.backToPastor();
    expect(desk.frame.text, 'Second point');
  });

  test('shows a typed scripture, then other verses by number', () async {
    expect(await desk.showScripture(desk.read('rom 8 28')!), isTrue);
    expect(desk.frame.heading, 'Romans 8:28 · KJV');
    expect(desk.read('30-31')!.label, 'Romans 8:30-31');
    expect(desk.read('verse 5')!.label, 'Romans 8:5');
    expect(desk.read('40'), isNull);

    await desk.next();
    expect(desk.frame.heading, 'Romans 8:29 · KJV');
    await desk.setTranslation('NIV');
    expect(desk.frame.heading, 'Romans 8:29 · NIV');
  });

  test('stops at the end of the chapter', () async {
    await desk.showScripture(desk.read('rom 8 39')!);
    expect(desk.canNext, isFalse);
    expect(desk.canPrevious, isTrue);
  });

  test('keeps the screen as it was when a passage will not load', () async {
    desk.show(DeskItem('Notice', wordSlides('Welcome')));
    bible.offline = true;
    expect(await desk.showScripture(desk.read('rom 8 28')!), isFalse);
    expect(desk.frame.text, 'Welcome');
  });

  test('a passage that loads late does not replace a newer choice', () async {
    final slow = desk.showScripture(desk.read('rom 8 28')!);
    desk.backToPastor();
    await slow;
    expect(desk.following, isTrue);
  });

  test('blank hides the screen and brings the same thing back', () {
    desk.show(DeskItem('Song', wordSlides('One\n\nTwo')), slide: 1);
    desk.toggleBlank();
    expect(desk.frame.kind, FrameKind.blank);
    desk.toggleBlank();
    expect(desk.frame.text, 'Two');
  });

  test('empty lines split words, long passages split by verse', () {
    expect(wordSlides('a\nb\r\n\r\n\r\nc\n \nd').map((s) => s.text), [
      'a\nb',
      'c',
      'd',
    ]);
    final verses = [
      for (var i = 1; i <= 5; i++)
        ScriptureVerse(verseNumber: i, text: 'x' * 100),
    ];
    expect(scriptureSlides('h', verses).map((s) => s.verses.length), [2, 2, 1]);
  });

  test('a frame survives the trip to the projector window', () {
    final f = ScreenFrame.decode(
      const ScreenFrame(
        FrameKind.scripture,
        heading: 'John 3:16 · KJV',
        verses: [ScriptureVerse(verseNumber: 16, text: 'For “God”\nso')],
      ).encode(),
    );
    expect(f.heading, 'John 3:16 · KJV');
    expect(f.verses.single.text, 'For “God”\nso');
  });

  test('puts the verse being quoted first', () {
    ScriptureSearchHit hit(String ref, String text) =>
        ScriptureSearchHit(reference: ref, text: text, translation: 'KJV');
    final ranked = closestFirst('Wings as eagles', [
      hit('Deuteronomy 32:11', 'As an eagle stirreth up her nest'),
      hit('Exodus 19:4', 'how I bare you on eagles\u2019 wings'),
      hit('Isaiah 40:31', 'they shall mount up with wings as eagles;'),
    ]);
    expect(ranked.first.reference, 'Isaiah 40:31');
    expect(ranked[1].reference, 'Deuteronomy 32:11');
  });

  test('songs are still there next time', () async {
    await desk.save(
      const SavedItem(id: '1', title: 'Song', kind: FrameKind.words, text: 'a'),
    );
    final again = MediaDesk(bible: bible);
    await pumpEventQueue();
    expect(again.library.single.title, 'Song');
  });

  for (final size in const [Size(360, 640), Size(1366, 768)]) {
    testWidgets('a clicker changes slides at ${size.width}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var left = false;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaDeskView(
              desk: desk,
              window: ScreenWindow(),
              colors: PulpitColors.of(PulpitTheme.gloryLight),
              code: '',
              connected: false,
              connecting: false,
              onConnect: () {},
              onDisconnect: () {},
              onFill: () {},
              onBack: () => left = true,
            ),
          ),
        ),
      );
      desk.show(DeskItem('Song', wordSlides('One\n\nTwo\n\nThree')));
      await t.pumpAndSettle();
      await t.tap(find.text('Words'));
      await t.pumpAndSettle();

      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(desk.frame.text, 'Three');

      // The arrow didn't leave a button waiting to be pressed.
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      expect(left, isFalse);
      expect(desk.frame.text, 'Three');

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(desk.following, isTrue);
      expect(t.takeException(), isNull);
    });
  }
}
