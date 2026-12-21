import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/data/services/lexicon_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final lex = LexiconService();

  Future<List<String>> ids(String q) async =>
      (await lex.search(q)).map((e) => e.strongs).toList();

  test('transliteration finds the word', () async {
    expect((await ids('agape')).first, 'G26');
    expect((await ids('agapē')).first, 'G26');
    expect(await ids('chesed'), contains('H2617'));
    expect(await ids('hesed'), contains('H2617'));
    expect((await lex.search('hesed')).first.gloss, 'kindness');
    expect((await ids('shalom')).first, 'H7965');
    expect((await ids('logos')).first, 'G3056');
  });

  test('English word ranks the central sense first', () async {
    expect(await ids('grace'), contains('G5485'));
    expect(await ids('love'), containsAll(['G26', 'H157']));
    expect(await ids('faith'), contains('G4102'));
    expect((await lex.search('to love')).first.gloss, startsWith('to love'));
  });

  test('Strong\'s number and original script', () async {
    expect((await ids('G26')).first, 'G26');
    expect((await ids('h2617')).first, 'H2617');
    expect((await ids('ἀγάπη')).first, 'G26');
    expect(await ids('חסד'), contains('H2617'));
  });

  test('a verse phrase looks up the word', () async {
    expect(await ids('world in John 3:16'), contains('G2889'));
  });

  test('entry details read well', () async {
    final e = (await lex.search('G26')).first;
    expect(e.language, 'Greek');
    expect(e.partOfSpeech, 'Noun');
    expect(e.transliteration, 'agapē');
  });
}
