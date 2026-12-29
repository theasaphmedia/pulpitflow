import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/verification_model.dart';
import 'church_service.dart';

/// The details changed after the reviewer opened them.
class ReviewChanged implements Exception {
  const ReviewChanged();
}

/// Church verification (20261229120000_church_verification.sql).
class VerificationService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<ChurchVerification> status(String churchId) async {
    if (kPulpitPreview) {
      await _previewSync();
      return _preview[churchId] ?? const ChurchVerification();
    }
    final row = await _client
        .from('church_verifications')
        .select('status, contact_name, phone, link, note, reason')
        .eq('church_id', churchId)
        .maybeSingle();
    return row == null
        ? const ChurchVerification()
        : ChurchVerification.fromSupabase(row);
  }

  Future<void> request(
    String churchId, {
    required String contactName,
    required String phone,
    String? link,
    String? note,
  }) async {
    if (kPulpitPreview) {
      _preview[churchId] = ChurchVerification(
        status: VerificationStatus.pending,
        contactName: contactName,
        phone: phone,
        link: link,
        note: note,
      );
      final church = (await churchService.myChurch())?.church;
      if (church?.id == churchId) {
        _previewList.removeWhere((r) => r.churchId == churchId);
        _previewList.add(
          ChurchReview(
            churchId: churchId,
            name: church!.name,
            place: church.place,
            denomination: church.denomination,
            members: 1,
            createdAt: DateTime.now(),
            version: 1,
            contactName: contactName,
            phone: phone,
            link: link,
            note: note,
          ),
        );
      }
      return;
    }
    await _client.rpc(
      'request_church_verification',
      params: {
        'p_church': churchId,
        'p_contact': contactName,
        'p_phone': phone,
        'p_link': link,
        'p_note': note,
      },
    );
  }

  /// Whether the signed-in person checks churches for PulpitFlow.
  Future<bool> isReviewer() async {
    if (kPulpitPreview) return true;
    if (_client.auth.currentUser == null) return false;
    return await _client.rpc('is_app_reviewer') == true;
  }

  Future<List<ChurchReview>> reviewList() async {
    if (kPulpitPreview) {
      await _previewSync();
      return List.of(_previewList);
    }
    final rows = await _client.rpc('church_review_list') as List<dynamic>;
    return [
      for (final r in rows)
        ChurchReview.fromSupabase(r as Map<String, dynamic>),
    ];
  }

  /// Approves, declines, or takes a badge back. Throws [ReviewChanged] when
  /// the church has changed since the list was loaded.
  Future<void> decide(
    ChurchReview r, {
    required bool approve,
    String? reason,
  }) async {
    if (kPulpitPreview) {
      final i = _previewList.indexWhere((x) => x.churchId == r.churchId);
      if (i >= 0) _previewList.removeAt(i);
      final old = _preview[r.churchId];
      _preview[r.churchId] = ChurchVerification(
        status: approve
            ? VerificationStatus.approved
            : VerificationStatus.declined,
        contactName: old?.contactName ?? '',
        phone: old?.phone ?? '',
        link: old?.link,
        note: old?.note,
        reason: approve ? null : reason,
      );
      churchService.previewVerify(r.churchId, approve);
      if (approve) {
        _previewList.add(
          ChurchReview(
            churchId: r.churchId,
            name: r.name,
            place: r.place,
            denomination: r.denomination,
            members: r.members,
            createdAt: r.createdAt,
            verifiedAt: DateTime.now(),
            version: r.version + 1,
            contactName: r.contactName,
            phone: r.phone,
            link: r.link,
          ),
        );
      }
      return;
    }
    try {
      await _client.rpc(
        'decide_church_verification',
        params: {
          'p_church': r.churchId,
          'p_version': r.version,
          'p_approve': approve,
          'p_reason': reason,
        },
      );
    } on PostgrestException catch (e) {
      if (e.message.contains('request_changed') ||
          e.message.contains('church_missing')) {
        throw const ReviewChanged();
      }
      rethrow;
    }
  }

  /// The preview's stand-in for the database noticing a new name or place.
  Future<void> _previewSync() async {
    final church = (await churchService.myChurch())?.church;
    final old = _preview[church?.id];
    if (church == null ||
        church.verified ||
        old?.status != VerificationStatus.approved) {
      return;
    }
    _previewList.removeWhere((r) => r.churchId == church.id);
    _preview[church.id] = ChurchVerification(
      status: VerificationStatus.changed,
      contactName: old!.contactName,
      phone: old.phone,
      link: old.link,
      note: old.note,
    );
  }

  final _preview = <String, ChurchVerification>{};
  final _previewList = <ChurchReview>[
    ChurchReview(
      churchId: 'c2',
      name: 'Covenant House',
      place: 'Abuja, Nigeria',
      denomination: 'Baptist',
      members: 86,
      createdAt: DateTime.now().subtract(const Duration(days: 9)),
      namesakes: 1,
      version: 1,
      contactName: 'Daniel Musa',
      phone: '000 0000 0010',
      link: 'https://covenanthouse.example',
      note: 'I’m the associate pastor. Our office is open on weekdays.',
    ),
    ChurchReview(
      churchId: 'c1',
      name: 'Grace Chapel',
      place: 'Lagos, Nigeria',
      denomination: 'Pentecostal',
      members: 214,
      createdAt: DateTime.now().subtract(const Duration(days: 60)),
      verifiedAt: DateTime.now().subtract(const Duration(days: 50)),
      version: 2,
    ),
  ];
}

final verificationService = VerificationService();
