import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// A sermon being preached right now in a church (listening mode).
class LiveSession {
  final String churchId;
  final String code;
  final String? sermonTitle;
  final String? seriesName;
  final String? startedBy;
  final DateTime startedAt;

  const LiveSession({
    required this.churchId,
    required this.code,
    this.sermonTitle,
    this.seriesName,
    this.startedBy,
    required this.startedAt,
  });

  /// A preacher whose phone died never clears their row; after this long a
  /// session is treated as over.
  static const maxLength = Duration(hours: 5);

  bool get isStale => DateTime.now().difference(startedAt) > maxLength;

  String get title {
    final t = sermonTitle?.trim() ?? '';
    return t.isEmpty ? 'Today’s message' : t;
  }

  factory LiveSession.fromSupabase(Map<String, dynamic> row) => LiveSession(
    churchId: row['church_id'] as String,
    code: row['code'] as String,
    sermonTitle: row['sermon_title'] as String?,
    seriesName: row['series_name'] as String?,
    startedBy: row['started_by'] as String?,
    startedAt:
        DateTime.tryParse(row['started_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );
}

/// Tells a church when its sermon is live (20261222130000 migration).
class LiveService {
  SupabaseClient get _client => Supabase.instance.client;
  String? get uid =>
      kPulpitPreview ? 'preview-me' : _client.auth.currentUser?.id;

  /// Goes live to [churchId] with the projection session [code].
  Future<void> goLive({
    required String churchId,
    required String code,
    String? sermonTitle,
    String? seriesName,
  }) async {
    if (kPulpitPreview) return;
    await _client.from('church_live_sessions').upsert({
      'church_id': churchId,
      'code': code,
      'sermon_title': _clip(sermonTitle),
      'series_name': _clip(seriesName),
      'started_by': uid,
      'started_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> end(String churchId) async {
    if (kPulpitPreview) return;
    await _client
        .from('church_live_sessions')
        .delete()
        .eq('church_id', churchId);
  }

  /// The church's live sermon, updated the moment it starts or ends.
  Stream<LiveSession?> watch(String churchId) {
    if (kPulpitPreview) {
      return Stream.value(
        LiveSession(
          churchId: churchId,
          code: 'PRV7EW',
          sermonTitle: 'The God Who Sees',
          seriesName: 'Names of God',
          startedAt: DateTime.now().subtract(const Duration(minutes: 12)),
        ),
      );
    }
    return _client
        .from('church_live_sessions')
        .stream(primaryKey: ['church_id'])
        .eq('church_id', churchId)
        .map((rows) {
          if (rows.isEmpty) return null;
          final live = LiveSession.fromSupabase(rows.first);
          return live.isStale ? null : live;
        });
  }

  static String? _clip(String? s) {
    final t = s?.trim() ?? '';
    if (t.isEmpty) return null;
    return t.length > 200 ? t.substring(0, 200) : t;
  }
}

final liveService = LiveService();
