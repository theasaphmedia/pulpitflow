import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/core/constants/scripture_reference.dart';
import 'package:pulpitflow/data/services/bible_api_service.dart';

void main() {
  String? label(String s) => parseScriptureRef(s)?.label;

  test('reads the ways pastors type references', () {
    expect(label('rom 8 28-30'), 'Romans 8:28-30');
    expect(label('Romans 8:28–30'), 'Romans 8:28-30');
    expect(label('romans 8:28'), 'Romans 8:28');
    expect(label('jn 3:16'), 'John 3:16');
    expect(label('john 3 16'), 'John 3:16');
    expect(label('1 cor 13 4-7'), '1 Corinthians 13:4-7');
    expect(label('1cor 13:4'), '1 Corinthians 13:4');
    expect(label('ps 23'), 'Psalm 23');
    expect(label('Isaiah'), 'Isaiah');
    expect(label('song of solomon 2:4'), 'Song of Solomon 2:4');
  });

  test('rejects words and impossible references', () {
    expect(parseScriptureRef('hope'), isNull);
    expect(parseScriptureRef('cast your cares'), isNull);
    expect(parseScriptureRef('rom 17'), isNull);
    expect(parseScriptureRef('rom 8:40'), isNull);
    expect(parseScriptureRef('rom 8:30-28'), isNull);
  });

  test('caps a range at the last verse of the chapter', () {
    expect(label('rom 8:38-45'), 'Romans 8:38-39');
  });

  test('counts verses in a range', () {
    expect(parseScriptureRef('rom 8:28-30')!.verseCount, 3);
    expect(parseScriptureRef('rom 8:28')!.verseCount, 1);
  });

  test('splits a passage into numbered verses', () {
    final v = parseMarkedVerses(
      '     [28] And we know that all things work together for good. '
      '[29] For whom he did foreknow. [30] Moreover whom he did predestinate.',
    );
    expect(v.map((x) => x.verseNumber), [28, 29, 30]);
    expect(v[1].text, 'For whom he did foreknow.');
    expect(parseMarkedVerses('No markers here'), isEmpty);
  });
}
