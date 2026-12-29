class Church {
  const Church({
    required this.id,
    required this.name,
    required this.joinCode,
    this.city,
    this.country,
    this.denomination,
    this.about,
    this.serviceTimes,
    required this.createdBy,
    this.memberCount,
    this.verified = false,
  });

  final String id;
  final String name;

  /// Six letters a member types to find this church.
  final String joinCode;
  final String? city;
  final String? country;
  final String? denomination;
  final String? about;
  final String? serviceTimes;
  final String createdBy;
  final int? memberCount;

  /// PulpitFlow has checked that this is the church it says it is.
  final bool verified;

  /// "Lagos, Nigeria", or whichever half is known.
  String get place => [
    city,
    country,
  ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');

  factory Church.fromSupabase(Map<String, dynamic> row, {int? memberCount}) =>
      Church(
        id: row['id'] as String,
        name: row['name'] as String,
        joinCode: row['join_code'] as String,
        city: row['city'] as String?,
        country: row['country'] as String?,
        denomination: row['denomination'] as String?,
        about: row['about'] as String?,
        serviceTimes: row['service_times'] as String?,
        createdBy: row['created_by'] as String,
        memberCount: memberCount,
        verified: row['verified_at'] != null,
      );

  Church copyWith({
    String? name,
    String? city,
    String? country,
    String? denomination,
    String? about,
    String? serviceTimes,
    int? memberCount,
    bool? verified,
  }) => Church(
    id: id,
    name: name ?? this.name,
    joinCode: joinCode,
    city: city ?? this.city,
    country: country ?? this.country,
    denomination: denomination ?? this.denomination,
    about: about ?? this.about,
    serviceTimes: serviceTimes ?? this.serviceTimes,
    createdBy: createdBy,
    memberCount: memberCount ?? this.memberCount,
    verified: verified ?? this.verified,
  );
}

enum ChurchRole {
  owner('Lead Pastor'),
  preacher('Preacher'),
  media('Media Team'),
  member('Member');

  const ChurchRole(this.label);
  final String label;

  static ChurchRole parse(String? s) => ChurchRole.values.firstWhere(
    (r) => r.name == s,
    orElse: () => ChurchRole.member,
  );

  bool get leads => this == owner || this == preacher;
}

class ChurchMember {
  const ChurchMember({
    required this.churchId,
    required this.userId,
    required this.role,
    this.displayName,
    required this.joinedAt,
  });

  final String churchId;
  final String userId;
  final ChurchRole role;
  final String? displayName;
  final DateTime joinedAt;

  String get name =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : 'A member';

  factory ChurchMember.fromSupabase(Map<String, dynamic> row) => ChurchMember(
    churchId: row['church_id'] as String,
    userId: row['user_id'] as String,
    role: ChurchRole.parse(row['role'] as String?),
    displayName: row['display_name'] as String?,
    joinedAt: DateTime.parse(row['joined_at'] as String),
  );
}

/// The signed-in user's church and their place in it.
class MyChurch {
  const MyChurch({required this.church, required this.role});
  final Church church;
  final ChurchRole role;
}
