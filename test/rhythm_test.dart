import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/shared/state/days_with_god_provider.dart';
import 'package:pulpitflow/shared/state/rhythm_provider.dart';

void main() {
  group('RhythmSlot.at', () {
    test('morning until 11:00', () {
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 5)), RhythmSlot.morning);
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 10, 59)), RhythmSlot.morning);
    });
    test('midday from 11:00 until 17:00', () {
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 11)), RhythmSlot.midday);
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 16, 59)), RhythmSlot.midday);
    });
    test('night from 17:00', () {
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 17)), RhythmSlot.night);
      expect(RhythmSlot.at(DateTime(2026, 12, 21, 23)), RhythmSlot.night);
    });
  });

  test('passage stays fixed within a day and turns over the next', () {
    final a = RhythmSlot.morning.refFor(DateTime(2026, 12, 21, 6));
    final b = RhythmSlot.morning.refFor(DateTime(2026, 12, 21, 22));
    final c = RhythmSlot.morning.refFor(DateTime(2026, 12, 22, 6));
    expect(a, b);
    expect(a, isNot(c));
  });

  test('rhythm keys are per day and per moment', () {
    final d = DateTime(2026, 12, 21);
    expect(rhythmKey(d, RhythmSlot.night), '2026-12-21:night');
  });

  test('DaysWithGod.on reads the stored days', () {
    final g = DaysWithGod(
      total: 1,
      today: true,
      days: {dayKey(DateTime(2026, 12, 21))},
    );
    expect(g.on(DateTime(2026, 12, 21, 15)), isTrue);
    expect(g.on(DateTime(2026, 12, 20)), isFalse);
  });
}
