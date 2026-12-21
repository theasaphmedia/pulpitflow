import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// "Days with God": how many distinct days you have met with the Word in
/// PulpitFlow. Grace, not guilt: the count only grows, it never resets
/// when a day is missed. Stored on the device as a list of yyyy-mm-dd keys.
class DaysWithGod {
  const DaysWithGod({
    required this.total,
    required this.today,
    this.days = const <String>{},
  });
  final int total;
  final bool today;

  /// Every day met with God, as [dayKey] strings, for the week strip.
  final Set<String> days;

  bool on(DateTime d) => days.contains(dayKey(d));
}

const _key = 'pulpitDaysWithGod';

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Adds [now]'s day to [days] if missing. Pure, for tests.
List<String> recordDay(List<String> days, DateTime now) {
  final k = dayKey(now);
  return days.contains(k) ? days : [...days, k];
}

class DaysWithGodNotifier extends AsyncNotifier<DaysWithGod> {
  @override
  Future<DaysWithGod> build() async {
    final prefs = await SharedPreferences.getInstance();
    final days = prefs.getStringList(_key) ?? const <String>[];
    return DaysWithGod(
      total: days.length,
      today: days.contains(dayKey(DateTime.now())),
      days: days.toSet(),
    );
  }

  /// Marks today as a day with God (called when the verse of the day shows).
  Future<void> markToday() async {
    final prefs = await SharedPreferences.getInstance();
    final days = prefs.getStringList(_key) ?? const <String>[];
    final next = recordDay(days, DateTime.now());
    if (!identical(next, days)) await prefs.setStringList(_key, next);
    state = AsyncData(
      DaysWithGod(total: next.length, today: true, days: next.toSet()),
    );
  }
}

final daysWithGodProvider =
    AsyncNotifierProvider<DaysWithGodNotifier, DaysWithGod>(
      DaysWithGodNotifier.new,
    );
