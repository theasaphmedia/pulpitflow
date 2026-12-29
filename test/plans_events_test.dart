import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/data/models/event_model.dart';
import 'package:pulpitflow/data/models/plan_model.dart';
import 'package:pulpitflow/data/models/sermon_model.dart';
import 'package:pulpitflow/features/church/screens/events_screen.dart';
import 'package:pulpitflow/features/home/widgets/church_next.dart';

ChurchPlan _plan(String id, int days) => ChurchPlan(
  id: id,
  churchId: 'c',
  title: id,
  days: [
    for (var i = 0; i < days; i++) const PlanDay(passages: ['John 3:16']),
  ],
);

ChurchEvent _event({int? capacity, int days = 1, bool signUp = true}) =>
    ChurchEvent(
      id: 'e',
      churchId: 'c',
      title: 'Breakfast',
      startsAt: DateTime.now().add(Duration(days: days)),
      capacity: capacity,
      registration: signUp,
    );

void main() {
  group('a plan from a sermon', () {
    test('gives each scripture a day with the words that follow it', () {
      final days = planDaysFromSermon(
        Sermon(
          title: 'Hope',
          blocks: [
            SermonBlock.text('Good morning, church.'),
            SermonBlock.scripture('Romans 8:1-4'),
            SermonBlock.text('## No condemnation\n- You are **free**.'),
            SermonBlock.scripture('Psalm 23'),
            SermonBlock.scripture('rom 8 1-4'),
            SermonBlock.text('He leads us.'),
          ],
        ),
      );
      expect(days.map((d) => d.passages), [
        ['Romans 8:1-4'],
        ['Psalm 23'],
      ]);
      expect(days.first.thought, 'No condemnation You are free.');
      expect(days.last.thought, 'He leads us.');
    });

    test('keeps whole sentences when scriptures sit inside them', () {
      final days = planDaysFromSermon(
        Sermon(
          title: 'Hope',
          blocks: [
            SermonBlock.text('We read in '),
            SermonBlock.scripture('Isaiah 40:31'),
            SermonBlock.text(
              ' that they shall renew their strength.\n\n'
              'His plans are established. He spoke through Jeremiah in ',
            ),
            SermonBlock.scripture('Jeremiah 29:11'),
            SermonBlock.text(' of peace. And as we saw in '),
            SermonBlock.scripture('Isaiah 40:31'),
            SermonBlock.text(' we wait. Hebrews joins them in '),
            SermonBlock.scripture('Hebrews 11:1'),
            SermonBlock.text(' — faith is the substance. Hope holds.'),
            SermonBlock.scripture('Psalm 23'),
            SermonBlock.text('. He leads us'),
            SermonBlock.scripture('John 3:16'),
            SermonBlock.text(' and '),
            SermonBlock.scripture('John 3:17'),
          ],
        ),
      );
      expect(days.map((d) => d.thought), [
        'His plans are established.',
        'And as we saw in Isaiah 40:31 we wait.',
        'Hope holds.',
        'He leads us',
        null,
        null,
      ]);
    });

    test('never carries over a private margin note', () {
      final days = planDaysFromSermon(
        Sermon(
          title: 'Hope',
          notes: 'secret',
          blocks: [
            SermonBlock(
              type: BlockType.scripture,
              content: 'John 3:16',
              scriptureRef: 'John 3:16',
              note: 'secret',
            ),
            SermonBlock(
              type: BlockType.text,
              content: 'Loved.',
              note: 'secret',
            ),
          ],
        ),
      );
      expect(days.single.toJson().toString(), isNot(contains('secret')));
    });

    test('ends a long thought on a whole sentence', () {
      final thought = planDaysFromSermon(
        Sermon(
          title: 'Hope',
          blocks: [
            SermonBlock.scripture('John 3:16'),
            SermonBlock.text('This is a full sentence about hope. ' * 40),
          ],
        ),
      ).single.thought!;
      expect(thought.length, lessThanOrEqualTo(420));
      expect(thought, endsWith('hope.'));
    });

    test('stops at a month and skips what is not a scripture', () {
      final days = planDaysFromSermon(
        Sermon(
          title: 'Psalms',
          blocks: [
            SermonBlock.scripture('Opening song'),
            for (var i = 1; i <= 40; i++) SermonBlock.scripture('Psalm $i'),
          ],
        ),
      );
      expect(days.length, ChurchPlan.maxDays);
      expect(days.first.passages, ['Psalm 1']);
    });
  });

  test('typed readings are tidied, and mistakes are named', () {
    final typed = parsePassages('rom 8 1-4; Psalm 23, Hezekiah 3:4');
    expect(typed.passages, ['Romans 8:1-4', 'Psalm 23']);
    expect(typed.bad, ['Hezekiah 3:4']);
  });

  test('the next day is the first one unread, even out of order', () {
    final p = _plan('p', 3);
    expect(p.nextDay({}), 1);
    expect(p.nextDay({1, 3}), 2);
    expect(p.nextDay({1, 2, 3}), null);
    // Days left over from before the plan was shortened don't count.
    expect(p.doneCount({1, 9}), 1);
  });

  test('Home offers the plan in progress, then the newest unread one', () {
    final plans = [_plan('new', 2), _plan('old', 3)];
    expect(planForHome(plans, {})?.id, 'new');
    expect(
      planForHome(plans, {
        'old': {1},
      })?.id,
      'old',
    );
    expect(
      planForHome(plans, {
        'new': {1, 2},
      }),
      null,
    );
    expect(planForHome(const [], {}), null);
  });

  test('says plainly whether there is room', () {
    String s(ChurchEvent e, int taken, [bool going = false]) =>
        eventStatus(e, taken, going: going);
    expect(s(_event(capacity: 5), 4), '1 place left');
    expect(s(_event(capacity: 5), 5), 'Full');
    expect(s(_event(capacity: 5), 9), 'Full');
    expect(s(_event(capacity: 5), 5, true), 'You’re going');
    expect(s(_event(), 50), 'Open to all');
    expect(s(_event(signUp: false), 0), 'Just come');
    expect(s(_event(days: -1), 0), 'Past');
  });

  test('an event keeps its moment through the database', () {
    final e = _event(capacity: 5);
    final back = ChurchEvent.fromSupabase({
      ...e.toSupabase(),
      'id': 'e',
      'church_id': 'c',
    });
    expect(back.startsAt.isAtSameMomentAs(e.startsAt), true);
    expect(_event(capacity: 5, signUp: false).toSupabase()['capacity'], null);
  });

  test('phone numbers', () {
    expect(isPhone('+234 801 234 5678'), true);
    expect(isPhone('(020) 7946-0000'), true);
    expect(isPhone('call me'), false);
    expect(isPhone('((((((('), false);
  });

  test('the guest list is safe to open in a spreadsheet', () {
    final csv = eventPeopleCsv(const [
      EventPerson(
        eventId: 'e',
        userId: 'u',
        name: '=HYPERLINK("x")',
        phone: '+234801',
        party: 2,
      ),
    ]);
    expect(csv, 'Name,Phone,Coming\r\n"\'=HYPERLINK(""x"")","\'+234801",2');
  });
}
