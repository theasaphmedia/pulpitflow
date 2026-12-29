import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/core/constants/scripture_reference.dart';
import 'package:pulpitflow/core/constants/spoken_reference.dart';

List<String> heard(String s, {String? context}) {
  final ears = SpokenReferences();
  if (context != null) ears.context = parseScriptureRef(context);
  return [for (final r in ears.hear(s, done: true)) r.label];
}

/// Written exactly as the recogniser wrote them down from spoken samples.
final said = {
  'TURNED WITH ME TO ROMANS CHAPTER EIGHT VERSE TWENTY EIGHT AND WE KNOW': [
    'Romans 8:28',
  ],
  'IN FIRST CORINTHIANS CHAPTER THIRTEEN VERSES FOUR TO SEVEN THAT LOVE': [
    '1 Corinthians 13:4-7',
  ],
  'LET US READ SOME TWENTY THREE VERSE ONE THE LORD IS MY SHEPHERD': [
    'Psalm 23:1',
  ],
  'JOHN THREE SIXTEEN FOR GOD SO LOVED THE WORLD': ['John 3:16'],
  'SECOND TIMOTHY CHAPTER TWO VERSE FIFTEEN SAYS LOOK AT VERSE TWENTY TWO': [
    '2 Timothy 2:15',
    '2 Timothy 2:22',
  ],
  'THE BOOK OF ISAIAH CHAPTER FORTY VERSE THIRTY ONE THEY SHALL': [
    'Isaiah 40:31',
  ],
  'IN PHILIPPIANS FOUR THIRTEEN PAUL SAYS THEN HEBREWS ELEVEN ONE NOW': [
    'Philippians 4:13',
    'Hebrews 11:1',
  ],
  'GO TO SOME ONE HUNDRED AND NINETEEN VERSE ONE HUNDRED AND FIVE THY': [
    'Psalm 119:105',
  ],
  'DORONOMY CHAPTER TWENTY EIGHT FROM VERSE ONE TO VERSE FOURTEEN SPEAKS': [
    'Deuteronomy 28:1-14',
  ],
  "HABAKUCK TWO VERS TOO WRITE EPHESIAN SIX TEN THROUGH EIGHTEEN "
      "ECCLESIASTIC'S THREE ONE": [
    'Habakkuk 2:2',
    'Ephesians 6:10-18',
    'Ecclesiastes 3:1',
  ],

  // From real sermons.
  'Can you read with me one Chronicles chapter twelve verse thirty two': [
    '1 Chronicles 12:32',
  ],
  'If you dare say I\'m there Genesis eight verse twenty two': ['Genesis 8:22'],
  'Oh yes, can you check for me first king chapter twenty two verse one': [
    '1 Kings 22:1',
  ],
  'but with God no wonder Psalm one forty four says what a lady': ['Psalm 144'],
  'you see in Luke chapter five verse forty six Jesus is talking': [
    'Luke 5:4-6',
  ],
  'Psalms chapter ninety six and in verse eleven I will read it': [
    'Psalm 96:11',
  ],
  'Mark chapter fourteen from somewhere around twenty eight to thirty eight '
      'together': [
    'Mark 14:28-38',
  ],
  'if you right look chapter twenty two from forty to forty four you can': [
    'Luke 22:40-44',
  ],
};

void main() {
  test('finds references in recognised speech', () {
    said.forEach((words, refs) => expect(heard(words), refs, reason: words));
  });

  test('understands other ways of saying it', () {
    expect(heard('psalm one nineteen verse eleven'), ['Psalm 119:11']);
    expect(heard('psalm ninety one'), ['Psalm 91']);
    expect(heard('romans eight one'), ['Romans 8:1']);
    expect(heard('chapter eight of the book of romans verse one'), [
      'Romans 8:1',
    ]);
    expect(heard('first john chapter four and verse eight'), ['1 John 4:8']);
    expect(heard('romans chapter eight reading from verse thirty one'), [
      'Romans 8:31',
    ]);
    expect(heard('matthew five verse three and four'), ['Matthew 5:3-4']);
    expect(heard('jude verse three'), ['Jude 1:3']);
    expect(heard('mark chapter one'), ['Mark 1']);
  });

  test('leaves ordinary talk alone', () {
    for (final s in [
      'i was talking to john and three of his friends came at eight',
      "the act of love in mark's life was plain and the numbers of judges was two",
      'mark one thing down',
      'some twenty three people came',
      'james ten years later',
      'romans chapter ninety',
      'verse five',
      'he had two sons and the first job three days later',
      'He locked up James and did what',
      'he took Peter and the church rose and did what? There was a record of '
          'events he took James he killed Peter the church now pray',
    ]) {
      expect(heard(s), isEmpty, reason: s);
    }
  });

  test('follows the passage in view', () {
    expect(heard('look at verse thirty', context: 'Romans 8:28'), [
      'Romans 8:30',
    ]);
    expect(heard('the next verse says', context: 'Romans 8:28-29'), [
      'Romans 8:30',
    ]);
    expect(heard('chapter nine verse one', context: 'Romans 8'), [
      'Romans 9:1',
    ]);
    expect(heard('verse ninety', context: 'Romans 8'), isEmpty);
  });

  test('waits until a reference is complete, and gives it once', () {
    final ears = SpokenReferences();
    List<String> say(String s, {bool done = false}) => [
      for (final r in ears.hear(s, done: done)) r.label,
    ];
    expect(say('romans eight verse twenty'), isEmpty);
    expect(say('romans eight verse twenty eight'), isEmpty);
    expect(say('romans eight verse twenty eight to'), isEmpty);
    expect(say('romans eight verse twenty eight to thirty'), isEmpty);
    expect(say('romans eight verse twenty eight to thirty paul'), isEmpty);
    expect(say('romans eight verse twenty eight to thirty paul sa'), [
      'Romans 8:28-30',
    ]);
    expect(
      say('romans eight verse twenty eight to thirty paul said', done: true),
      isEmpty,
    );
  });

  test('gives the same references while the words are still being written', () {
    for (final MapEntry(key: words, value: refs) in {
      ...said,
      'romans eight one and the next verse says there is': [
        'Romans 8:1',
        'Romans 8:2',
      ],
    }.entries) {
      final ears = SpokenReferences();
      final got = [
        for (var n = 1; n <= words.length; n++)
          for (final r in ears.hear(words.substring(0, n), done: false))
            r.label,
        for (final r in ears.hear(words, done: true)) r.label,
      ];
      expect(got, refs, reason: words);
    }
  });

  test('joins a reference broken by a breath', () {
    final ears = SpokenReferences();
    expect(ears.hear('open to the book of romans', done: true), isEmpty);
    expect(
      ears.hear('chapter eight verse one', done: true).single.label,
      'Romans 8:1',
    );
  });

  test('joins the verses to a chapter said a breath earlier', () {
    final ears = SpokenReferences();
    List<String> say(String s) => [
      for (final r in ears.hear(s, done: true)) r.label,
    ];
    expect(say('if you write Luke chapter twenty two'), ['Luke 22']);
    expect(say('from forty to forty four you can read it later'), [
      'Luke 22:40-44',
    ]);
    // Only straight after the chapter.
    expect(say('open to Romans chapter eight'), ['Romans 8']);
    expect(say('this is a letter that has changed the world'), isEmpty);
    expect(say('from four to six people came'), isEmpty);
  });
}
