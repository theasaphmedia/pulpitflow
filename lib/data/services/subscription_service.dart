import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/subscription_model.dart';
import 'church_service.dart';

/// Church plans (20261229130000_church_subscriptions.sql). No money passes
/// through here: it reads until when a plan runs, and lets the PulpitFlow
/// team record a payment our partner has taken.
class SubscriptionService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<ChurchPlanStatus> plan(String churchId) async {
    if (kPulpitPreview) return _previewPlan(churchId);
    final rows =
        await _client.rpc('church_plan', params: {'p_church': churchId})
            as List;
    if (rows.isEmpty) return const ChurchPlanStatus(active: false);
    return ChurchPlanStatus.fromSupabase(rows.first as Map<String, dynamic>);
  }

  Future<PlanSettings> settings() async {
    if (kPulpitPreview) return _previewSettings;
    final row = await _client.from('plan_settings').select().maybeSingle();
    return row == null ? const PlanSettings() : PlanSettings.fromSupabase(row);
  }

  // ── The PulpitFlow team ──────────────────────────────────────────────────

  Future<void> saveSettings(PlanSettings s) async {
    if (kPulpitPreview) {
      _previewSettings = s;
      return;
    }
    // select() makes a refused change an error rather than a quiet nothing.
    await _client
        .from('plan_settings')
        .update({
          'trial_days': s.trialDays,
          'grace_days': s.graceDays,
          'price': s.price,
          'checkout_url': s.checkoutUrl,
        })
        .eq('id', true)
        .select()
        .single();
  }

  Future<List<ChurchPlanRow>> list() async {
    if (kPulpitPreview) {
      return [
        for (final c in churchService.previewAll)
          ChurchPlanRow(
            churchId: c.id,
            name: c.name,
            place: c.place,
            members: c.memberCount ?? 1,
            plan: _previewPlan(c.id),
          ),
      ]..sort((a, b) => a.plan.endsAt!.compareTo(b.plan.endsAt!));
    }
    final settings = await this.settings();
    final rows = await _client.rpc('church_plan_list') as List;
    final now = DateTime.now();
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        ChurchPlanRow(
          churchId: r['church_id'] as String,
          name: r['name'] as String,
          place: [
            r['city'],
            r['country'],
          ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', '),
          members: (r['members'] as num).toInt(),
          plan: _withActive(ChurchPlanStatus.fromSupabase(r), settings, now),
        ),
    ];
  }

  /// Records that a church has paid until [until], or takes that back.
  Future<void> setPaidUntil(String churchId, DateTime? until) async {
    if (kPulpitPreview) {
      final old = _previewPlan(churchId);
      _previewPlans[churchId] = _withActive(
        ChurchPlanStatus(
          active: true,
          trialEndsAt: old.trialEndsAt,
          paidUntil: until,
        ),
        _previewSettings,
        DateTime.now(),
      );
      return;
    }
    await _client.rpc(
      'set_church_plan',
      params: {
        'p_church': churchId,
        'p_paid_until': until?.toUtc().toIso8601String(),
      },
    );
  }

  static ChurchPlanStatus _withActive(
    ChurchPlanStatus p,
    PlanSettings settings,
    DateTime now,
  ) => ChurchPlanStatus(
    // Nothing switches off until there's a page to pay on.
    active:
        settings.checkoutUrl == null ||
        (p.endsAt?.add(Duration(days: settings.graceDays)).isAfter(now) ??
            false),
    trialEndsAt: p.trialEndsAt,
    paidUntil: p.paidUntil,
  );

  // ── Preview ──────────────────────────────────────────────────────────────

  var _previewSettings = const PlanSettings(
    price: 'Sample price a month',
    checkoutUrl: 'https://pay.example/church',
  );
  final _previewPlans = <String, ChurchPlanStatus>{};

  /// A church named "… Lapsed" opens with its plan already over.
  ChurchPlanStatus _previewPlan(String id) => _previewPlans[id] ??= () {
    final now = DateTime.now();
    final lapsed = churchService.previewAll.any(
      (c) => c.id == id && c.name.contains('Lapsed'),
    );
    return ChurchPlanStatus(
      active: !lapsed,
      trialEndsAt: now.add(Duration(days: lapsed ? -20 : 24)),
      paidUntil: id == 'c1' ? now.add(const Duration(days: 200)) : null,
    );
  }();
}

final subscriptionService = SubscriptionService();
