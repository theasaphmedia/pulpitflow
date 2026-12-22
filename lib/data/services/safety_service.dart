import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

enum ReportKind { message, clip }

enum ReportReason {
  abuse('Bullying or hateful'),
  sexual('Sexual or indecent'),
  violence('Violent or threatening'),
  scam('Scam, or asking for money'),
  other('Something else');

  const ReportReason(this.label);
  final String label;

  static ReportReason parse(String? s) =>
      values.firstWhere((r) => r.name == s, orElse: () => other);
}

class BlockedPerson {
  const BlockedPerson({required this.userId, required this.name});
  final String userId;
  final String name;
}

/// One reported post, with every open report about it.
class ReportedPost {
  const ReportedPost({
    required this.kind,
    required this.contentId,
    required this.churchId,
    required this.authorName,
    this.excerpt,
    required this.reasons,
    required this.notes,
    required this.count,
    required this.latest,
  });

  final ReportKind kind;
  final String contentId;
  final String churchId;
  final String authorName;
  final String? excerpt;
  final Set<ReportReason> reasons;
  final List<String> notes;
  final int count;
  final DateTime latest;

  /// Groups rows (newest first) by the post they're about.
  static List<ReportedPost> group(List<Map<String, dynamic>> rows) {
    final byPost = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      (byPost[r['content_id'] as String] ??= []).add(r);
    }
    return [
      for (final list in byPost.values)
        ReportedPost(
          kind: list.first['kind'] == 'clip'
              ? ReportKind.clip
              : ReportKind.message,
          contentId: list.first['content_id'] as String,
          churchId: list.first['church_id'] as String,
          authorName:
              (list.first['reported_name'] as String?)?.trim().isNotEmpty ==
                  true
              ? (list.first['reported_name'] as String).trim()
              : 'A member',
          excerpt: list.first['excerpt'] as String?,
          reasons: {
            for (final r in list) ReportReason.parse(r['reason'] as String?),
          },
          notes: [
            for (final r in list)
              if ((r['note'] as String?)?.trim().isNotEmpty == true)
                (r['note'] as String).trim(),
          ],
          count: list.length,
          latest:
              DateTime.tryParse(
                list.first['created_at'] as String? ?? '',
              )?.toLocal() ??
              DateTime.now(),
        ),
    ];
  }
}

/// Reports and blocks (20261222170000_safety_and_account_deletion.sql).
class SafetyService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<void> report({
    required ReportKind kind,
    required String contentId,
    required String churchId,
    required String authorName,
    String? excerpt,
    required ReportReason reason,
    String? note,
  }) async {
    if (kPulpitPreview) {
      _previewReports.insert(0, {
        'kind': kind.name,
        'content_id': contentId,
        'church_id': churchId,
        'reported_name': authorName,
        'excerpt': excerpt,
        'reason': reason.name,
        'note': note,
        'created_at': DateTime.now().toIso8601String(),
      });
      return;
    }
    await _client.rpc(
      'report_content',
      params: {
        'p_kind': kind.name,
        'p_content': contentId,
        'p_reason': reason.name,
        'p_note': note,
      },
    );
  }

  /// Open reports for a church's leaders, newest first.
  Future<List<ReportedPost>> openReports(String churchId) async {
    if (kPulpitPreview) {
      return ReportedPost.group([
        for (final r in _previewReports)
          if (r['church_id'] == churchId) r,
      ]);
    }
    final rows = await _client
        .from('church_reports')
        .select(
          'kind, content_id, church_id, reported_name, excerpt, reason, '
          'note, created_at',
        )
        .eq('church_id', churchId)
        .eq('status', 'open')
        .order('created_at', ascending: false)
        .limit(200);
    return ReportedPost.group(rows);
  }

  Future<void> settle(ReportedPost p, {required bool removed}) async {
    if (kPulpitPreview) {
      _previewReports.removeWhere((r) => r['content_id'] == p.contentId);
      return;
    }
    await _client
        .from('church_reports')
        .update({'status': removed ? 'removed' : 'kept'})
        .eq('content_id', p.contentId)
        .eq('status', 'open');
  }

  Future<List<BlockedPerson>> blocked() async {
    if (kPulpitPreview) return List.of(_previewBlocks);
    if (_client.auth.currentUser == null) return const [];
    final rows = await _client
        .from('user_blocks')
        .select('blocked_id, display_name')
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        BlockedPerson(
          userId: r['blocked_id'] as String,
          name: (r['display_name'] as String?) ?? 'A member',
        ),
    ];
  }

  Future<void> block(BlockedPerson p) async {
    if (kPulpitPreview) {
      _previewBlocks.insert(0, p);
      return;
    }
    await _client.from('user_blocks').upsert({
      'blocked_id': p.userId,
      'display_name': p.name,
    }, ignoreDuplicates: true);
  }

  Future<void> unblock(BlockedPerson p) async {
    if (kPulpitPreview) {
      _previewBlocks.removeWhere((b) => b.userId == p.userId);
      return;
    }
    await _client.from('user_blocks').delete().eq('blocked_id', p.userId);
  }

  final _previewReports = <Map<String, dynamic>>[];
  final _previewBlocks = <BlockedPerson>[];
}

final safetyService = SafetyService();
