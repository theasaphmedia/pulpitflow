import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// A group inside a church: Announcements, Church Family, or one a leader
/// added (choir, youth, house fellowship…).
class ChurchGroup {
  const ChurchGroup({
    required this.id,
    required this.churchId,
    required this.name,
    this.about,
    this.announcements = false,
    this.sort = 10,
  });

  final String id;
  final String churchId;
  final String name;
  final String? about;

  /// Only the lead pastor and preachers post; everyone reads.
  final bool announcements;
  final int sort;

  factory ChurchGroup.fromSupabase(Map<String, dynamic> r) => ChurchGroup(
    id: r['id'] as String,
    churchId: r['church_id'] as String,
    name: r['name'] as String,
    about: r['about'] as String?,
    announcements: r['kind'] == 'announcements',
    sort: (r['sort'] as num?)?.toInt() ?? 10,
  );
}

class ChurchMessage {
  const ChurchMessage({
    required this.id,
    required this.groupId,
    required this.churchId,
    required this.userId,
    this.displayName,
    required this.body,
    required this.createdAt,
  });

  final String id;
  final String groupId;
  final String churchId;
  final String userId;
  final String? displayName;
  final String body;
  final DateTime createdAt;

  String get name =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : 'A member';

  factory ChurchMessage.fromSupabase(Map<String, dynamic> r) => ChurchMessage(
    id: r['id'] as String,
    groupId: r['group_id'] as String,
    churchId: r['church_id'] as String,
    userId: r['user_id'] as String,
    displayName: r['display_name'] as String?,
    body: r['body'] as String,
    createdAt:
        DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );
}

/// Church groups and chat (20261222150000_church_community.sql).
class CommunityService {
  SupabaseClient get _client => Supabase.instance.client;
  String? get uid =>
      kPulpitPreview ? 'preview-me' : _client.auth.currentUser?.id;

  /// How many recent messages a chat loads and keeps live.
  static const window = 200;

  Future<List<ChurchGroup>> groups(String churchId) async {
    if (kPulpitPreview) return _preview.groups(churchId);
    final rows = await _client
        .from('church_groups')
        .select()
        .eq('church_id', churchId)
        .order('sort')
        .order('created_at');
    return [for (final r in rows) ChurchGroup.fromSupabase(r)];
  }

  Future<void> addGroup({
    required String churchId,
    required String name,
    String? about,
    bool announcements = false,
  }) async {
    if (kPulpitPreview) {
      return _preview.addGroup(churchId, name, about, announcements);
    }
    await _client.from('church_groups').insert({
      'church_id': churchId,
      'name': name.trim(),
      'about': (about ?? '').trim().isEmpty ? null : about!.trim(),
      'kind': announcements ? 'announcements' : 'open',
    });
  }

  Future<void> removeGroup(ChurchGroup g) async {
    if (kPulpitPreview) return _preview.removeGroup(g);
    await _client.from('church_groups').delete().eq('id', g.id);
  }

  /// The latest messages in a group, oldest first, updated live.
  Stream<List<ChurchMessage>> messages(String groupId) {
    if (kPulpitPreview) return _preview.messages(groupId);
    return _client
        .from('church_messages')
        .stream(primaryKey: ['id'])
        .eq('group_id', groupId)
        .order('created_at', ascending: false)
        .limit(window)
        .map(
          (rows) => [
            for (final r in rows.reversed) ChurchMessage.fromSupabase(r),
          ],
        );
  }

  Future<void> send(ChurchGroup g, String body, {String? displayName}) async {
    final text = body.trim();
    if (text.isEmpty) return;
    if (kPulpitPreview) return _preview.send(g, text, displayName);
    await _client.from('church_messages').insert({
      'group_id': g.id,
      'church_id': g.churchId,
      'display_name': displayName,
      'body': text.length > 2000 ? text.substring(0, 2000) : text,
    });
  }

  Future<void> delete(ChurchMessage m) async {
    if (kPulpitPreview) return _preview.delete(m);
    await _client.from('church_messages').delete().eq('id', m.id);
  }

  /// For leaders settling a report, who have the id and not the message.
  Future<void> deleteById(String id) async {
    if (kPulpitPreview) return _preview.deleteById(id);
    await _client.from('church_messages').delete().eq('id', id);
  }

  final _preview = _PreviewCommunity();
}

/// Sample groups and conversations for design preview builds only.
class _PreviewCommunity {
  final _groups = <String, List<ChurchGroup>>{};
  final _messages = <String, List<ChurchMessage>>{};
  final _streams = <String, StreamController<List<ChurchMessage>>>{};
  var _n = 100;

  List<ChurchGroup> groups(String churchId) => List.of(
    _groups.putIfAbsent(churchId, () {
      final list = [
        ChurchGroup(
          id: '$churchId-ann',
          churchId: churchId,
          name: 'Announcements',
          about: 'News and notices from the church leaders.',
          announcements: true,
          sort: 0,
        ),
        ChurchGroup(
          id: '$churchId-fam',
          churchId: churchId,
          name: 'Church Family',
          about: 'Everyone at church. Say hello.',
          sort: 1,
        ),
        ChurchGroup(
          id: '$churchId-choir',
          churchId: churchId,
          name: 'Choir',
          about: 'Rehearsals, song lists and lifts to church.',
        ),
      ];
      final now = DateTime.now();
      ChurchMessage m(
        String g,
        String who,
        String name,
        String body,
        int ago,
      ) => ChurchMessage(
        id: 'm${_n++}',
        groupId: g,
        churchId: churchId,
        userId: who,
        displayName: name,
        body: body,
        createdAt: now.subtract(Duration(minutes: ago)),
      );
      _messages['$churchId-ann'] = [
        m(
          '$churchId-ann',
          'u-pastor',
          'Pastor Adaeze Okafor',
          'Our end-of-year thanksgiving service is on Sunday 28 December at '
              '9:00. Come early, bring a friend, and wear something bright.',
          60 * 26,
        ),
        m(
          '$churchId-ann',
          'u-pastor',
          'Pastor Adaeze Okafor',
          'Midweek service moves to Thursday this week only.',
          95,
        ),
      ];
      _messages['$churchId-fam'] = [
        m(
          '$churchId-fam',
          'u-kemi',
          'Kemi Adeyemi',
          'Good morning family! Who is going to the outreach on Saturday?',
          180,
        ),
        m(
          '$churchId-fam',
          'u-sam',
          'Samuel Mensah',
          'I’ll be there. Can bring 2 people in my car from Surulere.',
          172,
        ),
        m(
          '$churchId-fam',
          'u-pastor',
          'Pastor Adaeze Okafor',
          'Thank you Samuel. We meet at the church gate at 8:00.',
          150,
        ),
        m(
          '$churchId-fam',
          'u-grace',
          'Grace Eze',
          'Please keep my mum in prayer, she has surgery on Friday 🙏',
          40,
        ),
      ];
      _messages['$churchId-choir'] = [
        m(
          '$churchId-choir',
          'u-tunde',
          'Tunde Bakare',
          'Rehearsal Saturday 4 pm. We’re learning “Great Are You Lord”.',
          300,
        ),
      ];
      return list;
    }),
  );

  void addGroup(String churchId, String name, String? about, bool ann) {
    groups(churchId);
    _groups[churchId]!.add(
      ChurchGroup(
        id: 'g${_n++}',
        churchId: churchId,
        name: name.trim(),
        about: about,
        announcements: ann,
      ),
    );
  }

  void removeGroup(ChurchGroup g) =>
      _groups[g.churchId]?.removeWhere((x) => x.id == g.id);

  Stream<List<ChurchMessage>> messages(String groupId) {
    final c = _streams.putIfAbsent(
      groupId,
      () => StreamController<List<ChurchMessage>>.broadcast(),
    );
    return Stream<List<ChurchMessage>>.multi((out) {
      out.add(List.of(_messages[groupId] ?? const []));
      final sub = c.stream.listen(out.add);
      out.onCancel = sub.cancel;
    });
  }

  void _emit(String groupId) =>
      _streams[groupId]?.add(List.of(_messages[groupId] ?? const []));

  void send(ChurchGroup g, String body, String? name) {
    (_messages[g.id] ??= []).add(
      ChurchMessage(
        id: 'm${_n++}',
        groupId: g.id,
        churchId: g.churchId,
        userId: 'preview-me',
        displayName: name ?? 'You',
        body: body,
        createdAt: DateTime.now(),
      ),
    );
    _emit(g.id);
  }

  void deleteById(String id) {
    for (final list in _messages.values) {
      final m = list.where((x) => x.id == id).firstOrNull;
      if (m != null) return delete(m);
    }
  }

  void delete(ChurchMessage m) {
    _messages[m.groupId]?.removeWhere((x) => x.id == m.id);
    _emit(m.groupId);
  }
}

final communityService = CommunityService();
