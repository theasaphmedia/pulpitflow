/// Where a church's plan stands.
enum PlanState { trial, paid, grace, ended }

/// A church's plan, which pays for its live listening, events, reading plans,
/// clips, branches and media desk. Preaching and the Bible are always free.
class ChurchPlanStatus {
  const ChurchPlanStatus({
    required this.active,
    this.trialEndsAt,
    this.paidUntil,
  });

  /// The server's answer, which already allows for the days of grace.
  final bool active;

  /// Null for anyone who doesn't lead the church.
  final DateTime? trialEndsAt;
  final DateTime? paidUntil;

  /// The day it runs to, whichever is later.
  DateTime? get endsAt {
    final t = trialEndsAt, p = paidUntil;
    if (t == null || p == null) return t ?? p;
    return p.isAfter(t) ? p : t;
  }

  PlanState stateAt(DateTime now) {
    if (!active) return PlanState.ended;
    final end = endsAt;
    if (end == null) return PlanState.paid;
    if (!end.isAfter(now)) return PlanState.grace;
    return paidUntil?.isAfter(now) == true ? PlanState.paid : PlanState.trial;
  }

  /// Whole days left, counting today: the last day still says 1.
  int daysLeft(DateTime now) {
    final end = endsAt;
    if (end == null || !end.isAfter(now)) return 0;
    return (end.difference(now).inMinutes / Duration.minutesPerDay).ceil();
  }

  factory ChurchPlanStatus.fromSupabase(Map<String, dynamic> r) =>
      ChurchPlanStatus(
        active: r['active'] == true,
        trialEndsAt: _date(r['trial_ends_at']),
        paidUntil: _date(r['paid_until']),
      );
}

DateTime? _date(Object? s) =>
    s is String ? DateTime.tryParse(s)?.toLocal() : null;

/// The new end date when a church pays for more months. Time it already has,
/// trial included, is never lost.
DateTime extendPlan(ChurchPlanStatus plan, int months, DateTime now) {
  final end = plan.endsAt;
  final from = end != null && end.isAfter(now) ? end : now;
  final day = DateTime(from.year, from.month + months + 1, 0).day;
  return DateTime(
    from.year,
    from.month + months,
    // 31 January plus a month is the last day of February.
    from.day > day ? day : from.day,
    from.hour,
    from.minute,
  );
}

/// What the PulpitFlow team can change without an app update.
class PlanSettings {
  const PlanSettings({
    this.trialDays = 30,
    this.graceDays = 7,
    this.price,
    this.checkoutUrl,
  });

  final int trialDays;
  final int graceDays;
  final String? price;
  final String? checkoutUrl;

  factory PlanSettings.fromSupabase(Map<String, dynamic> r) => PlanSettings(
    trialDays: (r['trial_days'] as num).toInt(),
    graceDays: (r['grace_days'] as num).toInt(),
    price: r['price'] as String?,
    checkoutUrl: r['checkout_url'] as String?,
  );
}

/// A church on the team's plans page.
class ChurchPlanRow {
  const ChurchPlanRow({
    required this.churchId,
    required this.name,
    required this.place,
    required this.members,
    required this.plan,
  });

  final String churchId;
  final String name;
  final String place;
  final int members;
  final ChurchPlanStatus plan;
}
