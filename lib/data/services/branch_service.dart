import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/church_model.dart';
import 'church_service.dart';

/// Why a branch request or answer was turned down.
class BranchRefused implements Exception {
  const BranchRefused(this.message);

  /// Written for the person who asked.
  final String message;
}

/// How a church sits among its branches.
class BranchInfo {
  const BranchInfo({
    this.main,
    this.branches = const [],
    this.askedToJoin,
    this.requests = const [],
  });

  /// The church this one is a branch of.
  final Church? main;
  final List<Church> branches;

  /// The church this one has asked to join, waiting for an answer.
  final Church? askedToJoin;

  /// Churches asking to become branches of this one.
  final List<Church> requests;

  bool get linked => main != null || branches.isNotEmpty;
}

/// Main churches and their branches (20261229140000_church_branches.sql).
class BranchService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<BranchInfo> info(Church church) async {
    if (kPulpitPreview) return _previewInfo(church);
    final (family, requests) = await (
      _client
          .from('churches')
          .select()
          .or(
            [
              'parent_id.eq.${church.id}',
              if (church.parentId != null) 'id.eq.${church.parentId}',
            ].join(','),
          )
          .order('name'),
      // Empty for anyone who doesn't lead either church.
      _client
          .from('church_branch_requests')
          .select(
            'church_id, parent_id, '
            'asking:churches!church_branch_requests_church_id_fkey(*), '
            'main:churches!church_branch_requests_parent_id_fkey(*)',
          )
          .or('church_id.eq.${church.id},parent_id.eq.${church.id}')
          .order('requested_at'),
    ).wait;
    final branches = [
      for (final r in family)
        if (r['parent_id'] == church.id) r,
    ];
    final counts = await Future.wait([
      for (final b in branches) churchService.memberCount(b['id'] as String),
    ]);
    Church named(Map<String, dynamic> r, String as) =>
        Church.fromSupabase(r[as] as Map<String, dynamic>);
    return BranchInfo(
      main: [
        for (final r in family)
          if (r['id'] == church.parentId) Church.fromSupabase(r),
      ].firstOrNull,
      branches: [
        for (final (i, r) in branches.indexed)
          Church.fromSupabase(r, memberCount: counts[i]),
      ],
      askedToJoin: [
        for (final r in requests)
          if (r['church_id'] == church.id) named(r, 'main'),
      ].firstOrNull,
      requests: [
        for (final r in requests)
          if (r['parent_id'] == church.id) named(r, 'asking'),
      ],
    );
  }

  /// Asks to become a branch of the church with [code].
  Future<void> request(String churchId, String code) async {
    if (kPulpitPreview) {
      final main = churchService.previewAll
          .where((c) => c.joinCode == code.trim().toUpperCase())
          .firstOrNull;
      if (main == null) throw BranchRefused(_reasons['code_unknown']!);
      if (main.id == churchId) throw BranchRefused(_reasons['own_code']!);
      if (main.parentId != null) {
        throw BranchRefused(_reasons['main_is_branch']!);
      }
      _asked[churchId] = main.id;
      return;
    }
    await _call('request_church_branch', {
      'p_church': churchId,
      'p_code': code,
    });
  }

  Future<void> answer(
    Church branch,
    Church main, {
    required bool accept,
  }) async {
    if (kPulpitPreview) {
      _asked.remove(branch.id);
      if (accept) churchService.previewParent(branch.id, main.id);
      return;
    }
    await _call('answer_church_branch', {
      'p_church': branch.id,
      'p_main': main.id,
      'p_accept': accept,
    });
  }

  /// Takes back [churchId]'s request, or ends its link to its main church.
  Future<void> end(String churchId) async {
    if (kPulpitPreview) {
      _asked.remove(churchId);
      churchService.previewParent(churchId, null);
      return;
    }
    await _call('end_church_branch', {'p_church': churchId});
  }

  /// Posts one notice at the main church and every branch. Returns how many
  /// churches it reached.
  Future<int> post(String churchId, String body) async {
    if (kPulpitPreview) {
      return 1 +
          churchService.previewAll.where((c) => c.parentId == churchId).length;
    }
    final n = await _call('post_to_branches', {
      'p_church': churchId,
      'p_body': body,
    });
    return (n as num).toInt();
  }

  static const _reasons = {
    'code_unknown':
        'No church has that code. Check it with the main church’s pastor.',
    'own_code': 'That’s your own church’s code. Ask for the main church’s.',
    'already_branch': 'Your church is already a branch.',
    'has_branches':
        'Your church has branches of its own, so it can’t become one.',
    'main_is_branch':
        'That church is itself a branch. Ask for the main church’s code.',
    'needs_plan': 'Your church’s plan has ended. Renew it, then try again.',
    'request_gone': 'That request has changed. Pull down to see the latest.',
    'not_owner': 'Only the lead pastor can do that.',
    'not_leader': 'Only the lead pastor and preachers can do that.',
  };

  Future<dynamic> _call(String fn, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      for (final r in _reasons.entries) {
        if (e.message.contains(r.key)) throw BranchRefused(r.value);
      }
      rethrow;
    }
  }

  // ── Preview ──────────────────────────────────────────────────────────────

  /// Asking church, by the main church it asked.
  final _asked = <String, String>{};
  bool _seeded = false;

  BranchInfo _previewInfo(Church church) {
    final all = churchService.previewAll;
    if (!_seeded && church.createdBy == 'preview-user' && church.id != 'c1') {
      _seeded = true;
      _asked['c3'] = church.id;
    }
    Church? by(String? id) => all.where((c) => c.id == id).firstOrNull;
    return BranchInfo(
      main: by(church.parentId),
      branches: [
        for (final c in all)
          if (c.parentId == church.id) c,
      ],
      askedToJoin: by(_asked[church.id]),
      requests: [
        for (final e in _asked.entries)
          if (e.value == church.id) by(e.key)!,
      ],
    );
  }
}

final branchService = BranchService();
