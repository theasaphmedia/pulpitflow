class ChurchEvent {
  const ChurchEvent({
    this.id,
    required this.churchId,
    required this.title,
    required this.startsAt,
    this.place,
    this.about,
    this.registration = true,
    this.capacity,
  });

  final String? id;
  final String churchId;
  final String title;
  final DateTime startsAt;
  final String? place;
  final String? about;

  /// Whether people sign up, or simply turn up.
  final bool registration;

  /// Most people who can come; null when there's no limit.
  final int? capacity;

  bool get started => startsAt.isBefore(DateTime.now());

  /// Places left, or null when there's no limit.
  int? left(int taken) =>
      capacity == null ? null : (capacity! - taken).clamp(0, capacity!);

  factory ChurchEvent.fromSupabase(Map<String, dynamic> r) => ChurchEvent(
    id: r['id'] as String,
    churchId: r['church_id'] as String,
    title: r['title'] as String,
    startsAt: DateTime.parse(r['starts_at'] as String).toLocal(),
    place: r['place'] as String?,
    about: r['about'] as String?,
    registration: r['registration'] as bool? ?? true,
    capacity: (r['capacity'] as num?)?.toInt(),
  );

  Map<String, dynamic> toSupabase() => {
    'title': title.trim(),
    'starts_at': startsAt.toUtc().toIso8601String(),
    'place': _t(place),
    'about': _t(about),
    'registration': registration,
    'capacity': registration ? capacity : null,
  };

  static String? _t(String? s) {
    final v = s?.trim() ?? '';
    return v.isEmpty ? null : v;
  }
}

/// Someone coming to an event, with who they're bringing.
class EventPerson {
  const EventPerson({
    required this.eventId,
    required this.userId,
    required this.name,
    required this.phone,
    this.party = 1,
  });

  final String eventId;
  final String userId;
  final String name;
  final String phone;

  /// How many are coming, this person included.
  final int party;

  factory EventPerson.fromSupabase(Map<String, dynamic> r) => EventPerson(
    eventId: r['event_id'] as String,
    userId: r['user_id'] as String,
    name: r['name'] as String,
    phone: r['phone'] as String,
    party: (r['party'] as num?)?.toInt() ?? 1,
  );
}

final _phone = RegExp(r'^[0-9+() -]{6,24}$');

/// Matches the check the database makes.
bool isPhone(String s) =>
    _phone.hasMatch(s.trim()) && RegExp(r'\d').allMatches(s).length >= 6;

/// The guest list as a spreadsheet file. Text that a spreadsheet could take
/// for a formula is written as plain text.
String eventPeopleCsv(List<EventPerson> people) {
  String cell(String s) {
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s;
    return '"${safe.replaceAll('"', '""')}"';
  }

  return [
    'Name,Phone,Coming',
    for (final p in people) '${cell(p.name)},${cell(p.phone)},${p.party}',
  ].join('\r\n');
}
