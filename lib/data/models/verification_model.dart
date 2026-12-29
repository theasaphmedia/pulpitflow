import 'church_model.dart';

enum VerificationStatus {
  none,
  pending,
  approved,
  declined,

  /// Was verified, then changed its name or place.
  changed;

  static VerificationStatus parse(String? s) => values.firstWhere(
    (v) => v.name == s,
    orElse: () => VerificationStatus.none,
  );
}

/// A church's latest request for its badge, as its lead pastor sees it.
class ChurchVerification {
  const ChurchVerification({
    this.status = VerificationStatus.none,
    this.contactName = '',
    this.phone = '',
    this.link,
    this.note,
    this.reason,
  });

  final VerificationStatus status;
  final String contactName;
  final String phone;
  final String? link;
  final String? note;

  /// Why it was declined, in the reviewer's words.
  final String? reason;

  factory ChurchVerification.fromSupabase(Map<String, dynamic> r) =>
      ChurchVerification(
        status: VerificationStatus.parse(r['status'] as String?),
        contactName: r['contact_name'] as String? ?? '',
        phone: r['phone'] as String? ?? '',
        link: r['link'] as String?,
        note: r['note'] as String?,
        reason: r['reason'] as String?,
      );
}

/// A church on the reviewer's list: waiting for an answer, or verified.
class ChurchReview {
  const ChurchReview({
    required this.churchId,
    required this.name,
    this.place = '',
    this.denomination,
    this.members = 0,
    required this.createdAt,
    this.verifiedAt,
    this.namesakes = 0,
    this.version = 0,
    this.contactName,
    this.phone,
    this.link,
    this.note,
  });

  final String churchId;
  final String name;
  final String place;
  final String? denomination;
  final int members;
  final DateTime createdAt;
  final DateTime? verifiedAt;

  /// How many other churches use this exact name.
  final int namesakes;

  /// Sent back with the answer, so it can't land on details that changed.
  final int version;
  final String? contactName;
  final String? phone;
  final String? link;
  final String? note;

  bool get waiting => verifiedAt == null;

  factory ChurchReview.fromSupabase(Map<String, dynamic> r) => ChurchReview(
    churchId: r['church_id'] as String,
    name: r['name'] as String,
    place: [
      r['city'] as String?,
      r['country'] as String?,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', '),
    denomination: r['denomination'] as String?,
    members: (r['members'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    verifiedAt: r['verified_at'] == null
        ? null
        : DateTime.parse(r['verified_at'] as String).toLocal(),
    namesakes: (r['namesakes'] as num?)?.toInt() ?? 0,
    version: (r['version'] as num?)?.toInt() ?? 0,
    contactName: r['contact_name'] as String?,
    phone: r['phone'] as String?,
    link: r['link'] as String?,
    note: r['note'] as String?,
  );
}

final _tick = RegExp('[✓✔☑✅🗸🗹]', unicode: true);

/// A tick in a church's name would look like the badge.
bool nameHasTick(String name) => _tick.hasMatch(name);

/// Whether an edit makes this a different church to anyone looking for it,
/// so its badge has to be checked again. Matches recheck_church_identity in
/// the database: capitals and spacing don't count.
bool changesIdentity(Church before, Church after) {
  String key(Church c) => '${c.name}|${c.city ?? ''}|${c.country ?? ''}'
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();
  return key(before) != key(after);
}

/// "gracechapel.org" as typed becomes "https://gracechapel.org". Null when it
/// isn't a web address.
String? tidyLink(String typed) {
  final t = typed.trim();
  if (t.isEmpty || t.contains(RegExp(r'\s'))) return null;
  final full =
      RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(t)
      ? t
      : 'https://$t';
  final uri = Uri.tryParse(full);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return null;
  }
  // "real-church.org@other.site" opens other.site.
  if (uri.userInfo.isNotEmpty) return null;
  final host = uri.host;
  if (!host.contains('.') || host.startsWith('.') || host.endsWith('.')) {
    return null;
  }
  return full;
}
