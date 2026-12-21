import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'days_with_god_provider.dart';

/// "Your day with God": three short moments across the day. Morning Word,
/// Midday Prayer and Night Watch follow how many believers already pray
/// (morning devotion, a pause at noon, the night watch). Times are fixed on
/// the device for now; a church will be able to set them later.
enum RhythmSlot {
  morning('Morning', 'Morning Word', 6, [
    'Psalm 5:3',
    'Lamentations 3:22-23',
    'Psalm 143:8',
    'Isaiah 50:4',
    'Psalm 90:14',
    'Mark 1:35',
    'Psalm 59:16',
  ]),
  midday('Midday', 'Midday Prayer', 12, [
    'Psalm 55:17',
    'Philippians 4:6-7',
    'Matthew 11:28',
    'Isaiah 40:31',
    'Psalm 121:1-2',
    'Hebrews 4:16',
    '1 Peter 5:7',
  ]),
  night('Night', 'Night Watch', 21, [
    'Psalm 4:8',
    'Psalm 63:6-7',
    'Psalm 91:1-2',
    'Psalm 121:3-4',
    'Matthew 6:34',
    'Psalm 16:7-8',
    'Psalm 134:1-2',
  ]);

  const RhythmSlot(this.label, this.title, this.hour, this.refs);

  /// Short tile label (shown in capitals).
  final String label;
  final String title;

  /// Hour of the day this moment begins (24-hour clock).
  final int hour;
  final List<String> refs;

  /// Today's passage: the list turns over once a day.
  String refFor(DateTime d) {
    final dayOfYear = d.difference(DateTime(d.year)).inDays;
    return refs[dayOfYear % refs.length];
  }

  /// The moment that is current at [now].
  static RhythmSlot at(DateTime now) {
    if (now.hour < 11) return RhythmSlot.morning;
    if (now.hour < 17) return RhythmSlot.midday;
    return RhythmSlot.night;
  }
}

const _key = 'pulpitRhythmDone';

String rhythmKey(DateTime d, RhythmSlot s) => '${dayKey(d)}:${s.name}';

/// The moments kept today.
class RhythmNotifier extends AsyncNotifier<Set<RhythmSlot>> {
  @override
  Future<Set<RhythmSlot>> build() async {
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getStringList(_key) ?? const <String>[];
    final now = DateTime.now();
    return {
      for (final s in RhythmSlot.values)
        if (done.contains(rhythmKey(now, s))) s,
    };
  }

  /// Marks [slot] kept for today. Old days are dropped so the list stays small.
  Future<void> keep(RhythmSlot slot) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = dayKey(now);
    final kept =
        (prefs.getStringList(_key) ?? const <String>[])
            .where((k) => k.startsWith(today))
            .toSet()
          ..add(rhythmKey(now, slot));
    await prefs.setStringList(_key, kept.toList());
    state = AsyncData({...?state.value, slot});
  }
}

final rhythmProvider = AsyncNotifierProvider<RhythmNotifier, Set<RhythmSlot>>(
  RhythmNotifier.new,
);
