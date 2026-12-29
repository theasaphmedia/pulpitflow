import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pulpitflow/data/models/church_model.dart';
import 'package:pulpitflow/data/models/subscription_model.dart';
import 'package:pulpitflow/data/services/church_service.dart';
import 'package:pulpitflow/data/services/notification_service.dart';
import 'package:pulpitflow/features/church/screens/church_plan_screen.dart';
import 'package:pulpitflow/features/church/screens/near_churches_screen.dart';
import 'package:pulpitflow/features/notifications/notifications_screen.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final now = DateTime(2026, 12, 29, 10);

  group('a church plan', () {
    ChurchPlanStatus plan({bool active = true, int? trial, int? paid}) =>
        ChurchPlanStatus(
          active: active,
          trialEndsAt: trial == null ? null : now.add(Duration(days: trial)),
          paidUntil: paid == null ? null : now.add(Duration(days: paid)),
        );

    test('says where it stands', () {
      expect(plan(trial: 10).stateAt(now), PlanState.trial);
      expect(plan(trial: -40, paid: 5).stateAt(now), PlanState.paid);
      expect(plan(trial: 5, paid: 60).stateAt(now), PlanState.paid);
      expect(plan(trial: -2).stateAt(now), PlanState.grace);
      expect(plan(active: false, trial: -20).stateAt(now), PlanState.ended);
      // Members are only told whether it's on.
      expect(plan().stateAt(now), PlanState.paid);
    });

    test('counts the last day', () {
      final p = ChurchPlanStatus(
        active: true,
        trialEndsAt: now.add(const Duration(hours: 3)),
      );
      expect(p.daysLeft(now), 1);
      expect(planLine(p, now), 'Free trial · 1 day left');
      expect(plan(trial: 30).daysLeft(now), 30);
      expect(plan(trial: -1).daysLeft(now), 0);
    });

    test('never loses days when it is extended', () {
      expect(extendPlan(plan(trial: 10), 1, now), DateTime(2027, 2, 8, 10));
      expect(
        extendPlan(plan(active: false, trial: -50), 1, now),
        DateTime(2027, 1, 29, 10),
      );
      expect(
        extendPlan(
          ChurchPlanStatus(active: true, paidUntil: DateTime(2027, 1, 31, 8)),
          1,
          now,
        ),
        DateTime(2027, 2, 28, 8),
      );
      expect(
        extendPlan(
          ChurchPlanStatus(active: true, paidUntil: DateTime(2028, 2, 29)),
          12,
          now,
        ),
        DateTime(2029, 2, 28),
      );
    });
  });

  group('several churches', () {
    MyChurch at(String id) => MyChurch(
      church: Church(id: id, name: id, joinCode: 'ABCDEF', createdBy: 'x'),
      role: ChurchRole.member,
    );
    final all = [at('a'), at('b'), at('c')];

    test('opens the chosen one and keeps the rest', () {
      final open = pickOpen(all, 'b');
      expect(open.church.id, 'b');
      expect([for (final m in open.others) m.church.id], ['a', 'c']);
    });

    test('falls back to the first when the choice is gone', () {
      expect(pickOpen(all, 'left').church.id, 'a');
      expect(pickOpen(all, null).others.length, 2);
    });
  });

  test('a church keeps its place and main church when it is edited', () {
    final c = Church.fromSupabase({
      'id': 'a',
      'name': 'Grace',
      'join_code': 'ABCDEF',
      'created_by': 'x',
      'parent_id': 'm',
      'latitude': 6,
      'longitude': 3.37,
    }).copyWith(name: 'Grace Chapel');
    expect(c.parentId, 'm');
    expect(c.latitude, 6.0);
    expect(c.onMap, isTrue);
  });

  test('distances read the way people say them', () {
    expect(distanceLabel(0.04, 'en'), 'Right here');
    expect(distanceLabel(0.34, 'en'), '300 m away');
    expect(distanceLabel(0.97, 'en'), '1 km away');
    expect(distanceLabel(1.24, 'en'), '1.2 km away');
    expect(distanceLabel(43.7, 'en'), '44 km away');
  });

  group('notifications', () {
    test('say when they came', () {
      String at(DateTime t) => notificationTime(t, now, 'en');
      expect(at(now), 'Just now');
      expect(at(now.subtract(const Duration(minutes: 5))), '5 min ago');
      expect(at(now.subtract(const Duration(hours: 3))), '3 h ago');
      expect(at(DateTime(2026, 12, 28, 23)), 'Yesterday');
      expect(at(DateTime(2026, 12, 20)), 'Dec 20');
    });

    test('read what the database sends', () {
      final n = AppNotification.fromSupabase({
        'id': 'n',
        'kind': 'live',
        'title': 'Grace is live',
        'body': null,
        'link': '/church',
        'church_id': 'c',
        'created_at': '2026-12-29T09:00:00Z',
        'read_at': null,
      });
      expect(n.read, isFalse);
      expect(n.body, '');
      expect(n.churchId, 'c');
    });
  });
}
