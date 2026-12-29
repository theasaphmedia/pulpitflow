import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/church_model.dart';
import '../models/verification_model.dart';

/// Churches and membership (tables from 20261222_churches_roles.sql).
/// Preview builds keep everything in memory with sample churches.
class ChurchService {
  SupabaseClient get _client => Supabase.instance.client;
  String? get _uid => _client.auth.currentUser?.id;

  static final _code = RegExp(r'^[A-Za-z0-9]{6}$');

  static const _openKey = 'openChurch';

  /// Makes [churchId] the one this person sees, when they belong to several.
  Future<void> open(String churchId) async {
    if (kPulpitPreview) return _preview.open(churchId);
    await (await SharedPreferences.getInstance()).setString(_openKey, churchId);
  }

  /// The church the signed-in user has open: the one they chose, or the
  /// first they joined.
  Future<MyChurch?> myChurch() async {
    if (kPulpitPreview) return _preview.mine;
    final uid = _uid;
    if (uid == null) return null;
    final rows = await _client
        .from('church_members')
        .select('role, churches(*)')
        .eq('user_id', uid)
        .order('joined_at')
        .limit(50);
    final all = [
      for (final r in rows)
        if (r['churches'] case final Map<String, dynamic> church)
          MyChurch(
            church: Church.fromSupabase(church),
            role: ChurchRole.parse(r['role'] as String?),
          ),
    ];
    if (all.isEmpty) return null;
    final chosen = (await SharedPreferences.getInstance()).getString(_openKey);
    final open = pickOpen(all, chosen);
    return MyChurch(
      church: open.church.copyWith(
        memberCount: await memberCount(open.church.id),
      ),
      role: open.role,
      others: open.others,
    );
  }

  /// By six-letter code (exact), otherwise by name or city.
  Future<List<Church>> search(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    if (kPulpitPreview) return _preview.search(q);

    final List<dynamic> rows;
    if (_code.hasMatch(q)) {
      final byCode = await _client
          .from('churches')
          .select()
          .eq('join_code', q.toUpperCase())
          .limit(1);
      if (byCode.isNotEmpty) {
        rows = byCode;
      } else {
        rows = await _byText(q);
      }
    } else {
      rows = await _byText(q);
    }
    final churches = <Church>[];
    for (final r in rows) {
      final row = r as Map<String, dynamic>;
      churches.add(
        Church.fromSupabase(
          row,
          memberCount: await memberCount(row['id'] as String),
        ),
      );
    }
    return churches;
  }

  Future<List<dynamic>> _byText(String q) {
    // Escape the LIKE wildcards and the filter-list separators.
    final safe = q.replaceAll(RegExp(r'[%_,()\\]'), ' ').trim();
    return _client
        .from('churches')
        .select()
        .or('name.ilike.%$safe%,city.ilike.%$safe%')
        // Checked churches first, so a copy can't sit above the real one.
        .order('verified_at', ascending: false, nullsFirst: false)
        .order('name')
        .limit(20);
  }

  Future<int?> memberCount(String churchId) async {
    try {
      final n = await _client.rpc(
        'church_member_count',
        params: {'p_church': churchId},
      );
      return (n as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// Sets up a church; the database makes the creator its owner.
  Future<Church> create({
    required String name,
    String? city,
    String? country,
    String? denomination,
    String? about,
    String? serviceTimes,
  }) async {
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final fields = {
      'name': name.trim(),
      'city': clean(city),
      'country': clean(country),
      'denomination': clean(denomination),
      'about': clean(about),
      'service_times': clean(serviceTimes),
    };
    if (kPulpitPreview) return _preview.create(fields);
    final row = await _client.from('churches').insert(fields).select().single();
    await open(row['id'] as String);
    return Church.fromSupabase(row, memberCount: 1);
  }

  Future<Church> update(Church c) async {
    final fields = {
      'name': c.name,
      'city': c.city,
      'country': c.country,
      'denomination': c.denomination,
      'about': c.about,
      'service_times': c.serviceTimes,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (kPulpitPreview) return _preview.update(c);
    final row = await _client
        .from('churches')
        .update(fields)
        .eq('id', c.id)
        .select()
        .single();
    return Church.fromSupabase(row, memberCount: c.memberCount);
  }

  Future<void> join(Church church, {String? displayName}) async {
    if (kPulpitPreview) return _preview.join(church);
    await _client.from('church_members').insert({
      'church_id': church.id,
      'display_name': displayName,
    });
    await open(church.id);
  }

  /// Up to 30 churches within 100 km that have put themselves on the map,
  /// nearest first. The position is used for this search and never kept.
  Future<List<(Church, double)>> near(double latitude, double longitude) async {
    if (kPulpitPreview) return _preview.near();
    final rows =
        await _client.rpc(
              'churches_near',
              params: {'p_lat': latitude, 'p_lng': longitude},
            )
            as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (
          Church.fromSupabase(
            r['church'] as Map<String, dynamic>,
            memberCount: (r['members'] as num?)?.toInt(),
          ),
          (r['distance_km'] as num).toDouble(),
        ),
    ];
  }

  /// Puts a church on the map, or takes it off with nulls.
  Future<void> setLocation(
    String churchId,
    double? latitude,
    double? longitude,
  ) async {
    if (kPulpitPreview) {
      return _preview.locate(churchId, latitude, longitude);
    }
    await _client
        .from('churches')
        .update({'latitude': latitude, 'longitude': longitude})
        .eq('id', churchId)
        .select('id')
        .single();
  }

  Future<void> leave(String churchId) async {
    if (kPulpitPreview) return _preview.leave(churchId);
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('church_members')
        .delete()
        .eq('church_id', churchId)
        .eq('user_id', uid);
  }

  Future<List<ChurchMember>> members(String churchId) async {
    if (kPulpitPreview) return _preview.members(churchId);
    final rows = await _client
        .from('church_members')
        .select()
        .eq('church_id', churchId)
        .order('joined_at');
    return [for (final r in rows) ChurchMember.fromSupabase(r)];
  }

  Future<void> setRole(ChurchMember m, ChurchRole role) async {
    if (kPulpitPreview) return _preview.setRole(m, role);
    await _client
        .from('church_members')
        .update({'role': role.name})
        .eq('church_id', m.churchId)
        .eq('user_id', m.userId);
  }

  void previewVerify(String churchId, bool on) => _preview.verify(churchId, on);
  List<Church> get previewAll => List.unmodifiable(_preview._all);
  void previewParent(String churchId, String? parentId) => _preview.replace(
    churchId,
    (c) => _with(
      c,
      parentId: parentId,
      latitude: c.latitude,
      longitude: c.longitude,
    ),
  );

  final _preview = _PreviewChurches();
}

/// The church to show out of [all]: the [chosen] one if they still belong to
/// it, otherwise the first. The rest go in its `others`.
MyChurch pickOpen(List<MyChurch> all, String? chosen) {
  final open = all.firstWhere(
    (m) => m.church.id == chosen,
    orElse: () => all.first,
  );
  return MyChurch(
    church: open.church,
    role: open.role,
    others: [
      for (final m in all)
        if (m.church.id != open.church.id) m,
    ],
  );
}

/// [c] with the links copyWith leaves alone.
Church _with(
  Church c, {
  required String? parentId,
  required double? latitude,
  required double? longitude,
}) => Church(
  id: c.id,
  name: c.name,
  joinCode: c.joinCode,
  city: c.city,
  country: c.country,
  denomination: c.denomination,
  about: c.about,
  serviceTimes: c.serviceTimes,
  createdBy: c.createdBy,
  memberCount: c.memberCount,
  verified: c.verified,
  parentId: parentId,
  latitude: latitude,
  longitude: longitude,
);

/// In-memory churches for design preview builds only.
class _PreviewChurches {
  final List<Church> _all = [
    Church(
      id: 'c1',
      name: 'Grace Chapel',
      joinCode: 'GRC7KQ',
      city: 'Lagos',
      country: 'Nigeria',
      denomination: 'Pentecostal',
      about:
          'A family of believers in Yaba, gathered around the Word, the '
          'table and each other.',
      serviceTimes: 'Sundays 8:00 and 10:30 · Wednesdays 6:00 pm',
      createdBy: 'preview-user',
      memberCount: 214,
      verified: true,
    ),
    const Church(
      id: 'c2',
      name: 'Covenant House',
      joinCode: 'CVH42P',
      city: 'Abuja',
      country: 'Nigeria',
      denomination: 'Baptist',
      createdBy: 'other',
      memberCount: 86,
    ),
    const Church(
      id: 'c3',
      name: 'Living Waters Assembly',
      joinCode: 'LWA9MX',
      city: 'Accra',
      country: 'Ghana',
      denomination: 'Assemblies of God',
      createdBy: 'other',
      memberCount: 340,
    ),
    const Church(
      id: 'c4',
      name: 'Grace Chapel, Ikorodu',
      joinCode: 'GRK3TN',
      city: 'Lagos',
      country: 'Nigeria',
      denomination: 'Pentecostal',
      createdBy: 'other',
      memberCount: 97,
      parentId: 'c1',
    ),
  ];

  /// Churches the preview's person belongs to, in the order they joined.
  final Map<String, ChurchRole> _joined = {};
  String? _open;
  final Map<String, ChurchRole> _roles = {};

  MyChurch? get mine {
    final all = [
      for (final e in _joined.entries)
        MyChurch(church: _all.firstWhere((c) => c.id == e.key), role: e.value),
    ];
    return all.isEmpty ? null : pickOpen(all, _open);
  }

  void open(String id) => _open = id;

  void replace(String id, Church Function(Church) change) {
    final i = _all.indexWhere((c) => c.id == id);
    if (i >= 0) _all[i] = change(_all[i]);
  }

  void locate(String id, double? latitude, double? longitude) => replace(
    id,
    (c) => _with(
      c,
      parentId: c.parentId,
      latitude: latitude,
      longitude: longitude,
    ),
  );

  List<(Church, double)> near() => [
    (_all[0], 0.8),
    for (final c in _all)
      if (c.id != 'c1' && c.createdBy == 'preview-user' && c.onMap) (c, 1.4),
    (_all[3], 12.6),
  ];

  List<Church> search(String q) {
    final l = q.toLowerCase();
    return [
      for (final c in _all)
        if (c.joinCode.toLowerCase() == l ||
            c.name.toLowerCase().contains(l) ||
            (c.city ?? '').toLowerCase().contains(l))
          c,
    ];
  }

  Church create(Map<String, String?> f) {
    final c = Church(
      id: 'c${_all.length + 1}',
      name: f['name']!,
      joinCode: 'NEW${_all.length}AB'.substring(0, 6),
      city: f['city'],
      country: f['country'],
      denomination: f['denomination'],
      about: f['about'],
      serviceTimes: f['service_times'],
      createdBy: 'preview-user',
      memberCount: 1,
    );
    _all.add(c);
    _joined[c.id] = ChurchRole.owner;
    _open = c.id;
    return c;
  }

  void verify(String id, bool on) =>
      replace(id, (c) => c.copyWith(verified: on));

  Church update(Church c) {
    final i = _all.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      if (changesIdentity(_all[i], c)) c = c.copyWith(verified: false);
      _all[i] = c;
    }
    return c;
  }

  void join(Church c) {
    _joined.putIfAbsent(c.id, () => ChurchRole.member);
    _open = c.id;
  }

  void leave(String id) => _joined.remove(id);

  List<ChurchMember> members(String churchId) {
    final now = DateTime.now();
    final people = [
      ('preview-user', 'You', mine?.role ?? ChurchRole.member),
      ('u2', 'Adaeze Okafor', ChurchRole.preacher),
      ('u3', 'Tunde Bakare', ChurchRole.media),
      ('u4', 'Kemi Adeyemi', ChurchRole.member),
      ('u5', 'Samuel Mensah', ChurchRole.member),
      ('u6', 'Grace Eze', ChurchRole.member),
    ];
    return [
      for (var i = 0; i < people.length; i++)
        ChurchMember(
          churchId: churchId,
          userId: people[i].$1,
          role: _roles[people[i].$1] ?? people[i].$3,
          displayName: people[i].$2,
          joinedAt: now.subtract(Duration(days: 40 * i)),
        ),
    ];
  }

  void setRole(ChurchMember m, ChurchRole role) => _roles[m.userId] = role;
}

final churchService = ChurchService();
