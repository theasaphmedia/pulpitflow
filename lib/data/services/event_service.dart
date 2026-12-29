import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/event_model.dart';

enum JoinResult { joined, full, closed }

/// Church events and who is coming (20261229110000_church_events.sql).
class EventService {
  SupabaseClient get _client => Supabase.instance.client;

  /// Upcoming events and the last few months' past ones, soonest first.
  Future<List<ChurchEvent>> list(String churchId) async {
    if (kPulpitPreview) {
      return _preview.list(churchId)
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    }
    final from = DateTime.now().subtract(const Duration(days: 90));
    final rows = await _client
        .from('church_events')
        .select()
        .eq('church_id', churchId)
        .gte('starts_at', from.toUtc().toIso8601String())
        .order('starts_at')
        .limit(200);
    return [for (final r in rows) ChurchEvent.fromSupabase(r)];
  }

  /// Places taken, by event.
  Future<Map<String, int>> places(String churchId) async {
    if (kPulpitPreview) return _preview.places();
    final rows =
        await _client.rpc('church_event_places', params: {'p_church': churchId})
            as List;
    return {
      for (final r in rows)
        r['event_id'] as String: (r['taken'] as num).toInt(),
    };
  }

  /// The signed-in person's places, by event.
  Future<Map<String, EventPerson>> mine(String churchId) async {
    if (kPulpitPreview) {
      return {
        for (final p in _preview.people)
          if (p.userId == 'preview-user') p.eventId: p,
      };
    }
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const {};
    final rows = await _client
        .from('church_event_people')
        .select()
        .eq('church_id', churchId)
        .eq('user_id', uid);
    return {
      for (final r in rows)
        r['event_id'] as String: EventPerson.fromSupabase(r),
    };
  }

  /// Everyone coming. The database gives this to leaders only.
  Future<List<EventPerson>> people(String eventId) async {
    if (kPulpitPreview) {
      return [
        for (final p in _preview.people)
          if (p.eventId == eventId) p,
      ];
    }
    final out = <EventPerson>[];
    // The server hands over 1,000 rows at most, so ask in pages.
    for (var from = 0; ; from += 1000) {
      final rows = await _client
          .from('church_event_people')
          .select()
          .eq('event_id', eventId)
          .order('name')
          .order('user_id')
          .range(from, from + 999);
      out.addAll([for (final r in rows) EventPerson.fromSupabase(r)]);
      if (rows.length < 1000) return out;
    }
  }

  Future<JoinResult> join(
    ChurchEvent event, {
    required String name,
    required String phone,
    required int party,
  }) async {
    if (kPulpitPreview) return _preview.join(event, name, phone, party);
    try {
      await _client.rpc(
        'join_church_event',
        params: {
          'p_event': event.id,
          'p_name': name.trim(),
          'p_phone': phone.trim(),
          'p_party': party,
        },
      );
      return JoinResult.joined;
    } on PostgrestException catch (e) {
      if (e.message.contains('event_full')) return JoinResult.full;
      if (e.message.contains('event_closed') ||
          e.message.contains('event_missing')) {
        return JoinResult.closed;
      }
      rethrow;
    }
  }

  Future<void> leave(ChurchEvent event) async {
    if (kPulpitPreview) {
      _preview.people.removeWhere(
        (p) => p.eventId == event.id && p.userId == 'preview-user',
      );
      return;
    }
    await _client
        .from('church_event_people')
        .delete()
        .eq('event_id', event.id!)
        .eq('user_id', _client.auth.currentUser!.id);
  }

  Future<void> save(ChurchEvent e) async {
    if (kPulpitPreview) return _preview.save(e);
    if (e.id == null) {
      await _client.from('church_events').insert({
        ...e.toSupabase(),
        'church_id': e.churchId,
      });
    } else {
      await _client
          .from('church_events')
          .update(e.toSupabase())
          .eq('id', e.id!);
    }
  }

  Future<void> remove(ChurchEvent e) async {
    if (kPulpitPreview) {
      _preview.events.removeWhere((x) => x.id == e.id);
      return;
    }
    await _client.from('church_events').delete().eq('id', e.id!);
  }

  final _preview = _PreviewEvents();
}

/// Sample events for design preview builds only (not real people).
class _PreviewEvents {
  static DateTime _in(int days, int hour) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + days, hour);
  }

  var _n = 10;
  final events = <ChurchEvent>[
    ChurchEvent(
      id: 'e1',
      churchId: 'c1',
      title: 'New Year Prayer Breakfast',
      startsAt: _in(5, 8),
      place: 'Fellowship Hall, 14 Herbert Macaulay Way, Yaba',
      about:
          'Start the year with prayer, a warm breakfast and a short word from '
          'Pastor Adaeze. Children are welcome.',
      capacity: 60,
    ),
    ChurchEvent(
      id: 'e2',
      churchId: 'c1',
      title: 'Youth Night of Worship',
      startsAt: _in(12, 18),
      place: 'Main Auditorium',
      registration: false,
    ),
    ChurchEvent(
      id: 'e3',
      churchId: 'c1',
      title: 'Marriage Class',
      startsAt: _in(19, 16),
      place: 'Room 2',
      capacity: 4,
    ),
    ChurchEvent(
      id: 'e4',
      churchId: 'c1',
      title: 'Carol Service',
      startsAt: _in(-6, 17),
      place: 'Main Auditorium',
    ),
  ];
  final people = <EventPerson>[
    for (final (e, u, name, party) in const [
      ('e1', 'u2', 'Adaeze Okafor', 2),
      ('e1', 'u5', 'Samuel Mensah', 1),
      ('e1', 'u6', 'Grace Eze', 4),
      ('e3', 'u3', 'Tunde Bakare', 2),
      ('e3', 'u4', 'Kemi Adeyemi', 2),
    ])
      EventPerson(
        eventId: e,
        userId: u,
        name: name,
        phone: '000 0000 00${u.substring(1)}0',
        party: party,
      ),
  ];

  /// The samples belong to whichever church is open.
  List<ChurchEvent> list(String churchId) => [
    for (final e in events)
      ChurchEvent(
        id: e.id,
        churchId: churchId,
        title: e.title,
        startsAt: e.startsAt,
        place: e.place,
        about: e.about,
        registration: e.registration,
        capacity: e.capacity,
      ),
  ];

  Map<String, int> places() {
    final out = <String, int>{};
    for (final p in people) {
      out[p.eventId] = (out[p.eventId] ?? 0) + p.party;
    }
    return out;
  }

  JoinResult join(ChurchEvent e, String name, String phone, int party) {
    final others = people
        .where((p) => p.eventId == e.id && p.userId != 'preview-user')
        .fold(0, (a, p) => a + p.party);
    if (e.capacity != null && others + party > e.capacity!) {
      return JoinResult.full;
    }
    people
      ..removeWhere((p) => p.eventId == e.id && p.userId == 'preview-user')
      ..add(
        EventPerson(
          eventId: e.id!,
          userId: 'preview-user',
          name: name,
          phone: phone,
          party: party,
        ),
      );
    return JoinResult.joined;
  }

  void save(ChurchEvent e) {
    final i = events.indexWhere((x) => x.id == e.id);
    if (e.id != null && i >= 0) {
      events[i] = e;
    } else {
      events.add(
        ChurchEvent(
          id: 'e${_n++}',
          churchId: e.churchId,
          title: e.title,
          startsAt: e.startsAt,
          place: e.place,
          about: e.about,
          registration: e.registration,
          capacity: e.capacity,
        ),
      );
    }
  }
}

final eventService = EventService();
