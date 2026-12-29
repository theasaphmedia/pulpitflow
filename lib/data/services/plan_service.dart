import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/plan_model.dart';

/// Reading plans a church's leaders write, and the signed-in reader's own
/// progress (20261229100000_church_plans.sql).
class PlanService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<List<ChurchPlan>> list(String churchId) async {
    if (kPulpitPreview) return _preview.list(churchId);
    final rows = await _client
        .from('church_plans')
        .select()
        .eq('church_id', churchId)
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) ChurchPlan.fromSupabase(r)];
  }

  /// The days this reader has finished, by plan.
  Future<Map<String, Set<int>>> progress(String churchId) async {
    if (kPulpitPreview) {
      return {
        for (final e in _preview.done.entries) e.key: {...e.value},
      };
    }
    // Row-level security returns only the reader's own days.
    final rows = await _client
        .from('church_plan_progress')
        .select('plan_id, day')
        .eq('church_id', churchId);
    final out = <String, Set<int>>{};
    for (final r in rows) {
      out
          .putIfAbsent(r['plan_id'] as String, () => {})
          .add((r['day'] as num).toInt());
    }
    return out;
  }

  /// How many people have started each plan. Empty for anyone but leaders.
  Future<Map<String, int>> readers(String churchId) async {
    if (kPulpitPreview) return const {'p1': 38, 'p2': 112};
    final rows =
        await _client.rpc('church_plan_readers', params: {'p_church': churchId})
            as List;
    return {
      for (final r in rows)
        r['plan_id'] as String: (r['readers'] as num).toInt(),
    };
  }

  Future<void> setDone(ChurchPlan plan, int day, bool done) async {
    final id = plan.id!;
    if (kPulpitPreview) {
      final days = _preview.done.putIfAbsent(id, () => {});
      done ? days.add(day) : days.remove(day);
      return;
    }
    final table = _client.from('church_plan_progress');
    if (!done) {
      await table
          .delete()
          .eq('plan_id', id)
          .eq('user_id', _client.auth.currentUser!.id)
          .eq('day', day);
      return;
    }
    try {
      await table.insert({
        'plan_id': id,
        'church_id': plan.churchId,
        'day': day,
      });
    } on PostgrestException catch (e) {
      // Already marked, on another device: that's what was wanted.
      if (e.code != '23505') rethrow;
    }
  }

  Future<void> save(ChurchPlan plan) async {
    if (kPulpitPreview) return _preview.save(plan);
    final intro = plan.intro?.trim() ?? '';
    final fields = {
      'title': plan.title.trim(),
      'intro': intro.isEmpty ? null : intro,
      'days': [for (final d in plan.days) d.toJson()],
    };
    if (plan.id == null) {
      await _client.from('church_plans').insert({
        ...fields,
        'church_id': plan.churchId,
        'author_name': plan.author,
      });
    } else {
      await _client.from('church_plans').update(fields).eq('id', plan.id!);
    }
  }

  Future<void> remove(ChurchPlan plan) async {
    if (kPulpitPreview) {
      _preview.plans.removeWhere((p) => p.id == plan.id);
      return;
    }
    await _client.from('church_plans').delete().eq('id', plan.id!);
  }

  final _preview = _PreviewPlans();
}

/// Sample plans for design preview builds only.
class _PreviewPlans {
  var _n = 10;
  final done = <String, Set<int>>{
    'p1': {1, 2},
    'p2': {1, 2, 3},
  };
  final plans = <ChurchPlan>[
    ChurchPlan(
      id: 'p1',
      churchId: 'c1',
      title: 'Hope That Holds',
      intro:
          'Five days with the scriptures from Sunday’s message. Read slowly, '
          'and bring what you find to midweek.',
      author: 'Pastor Adaeze Okafor',
      createdAt: DateTime(2026, 12, 27),
      days: const [
        PlanDay(
          title: 'No condemnation',
          passages: ['Romans 8:1-4'],
          thought:
              'Paul begins where many of us hope to end. Before any command, '
              'you hear what is already true of you.',
        ),
        PlanDay(
          title: 'The God who sees',
          passages: ['Psalm 121'],
          thought: 'Read this one aloud. It was written for a road.',
        ),
        PlanDay(
          title: 'Hope and patience',
          passages: ['Romans 8:24-28', 'Isaiah 40:31'],
          thought:
              'Hope is not a guess about tomorrow. It rests on someone who '
              'has already kept his word. Where are you being asked to wait '
              'this week, and what would it look like to wait with him?',
        ),
        PlanDay(title: 'Held', passages: ['John 10:27-30']),
        PlanDay(
          title: 'Nothing can separate',
          passages: ['Romans 8:35-39'],
          thought: 'Write down the thing you fear most, then read the list.',
        ),
      ],
    ),
    ChurchPlan(
      id: 'p2',
      churchId: 'c1',
      title: 'The Shepherd Psalm',
      author: 'Pastor Adaeze Okafor',
      createdAt: DateTime(2026, 12, 6),
      days: const [
        PlanDay(passages: ['Psalm 23:1-3']),
        PlanDay(passages: ['Psalm 23:4']),
        PlanDay(passages: ['Psalm 23:5-6']),
      ],
    ),
  ];

  /// The samples belong to whichever church is open.
  List<ChurchPlan> list(String churchId) => [
    for (final p in plans)
      ChurchPlan(
        id: p.id,
        churchId: churchId,
        title: p.title,
        intro: p.intro,
        author: p.author,
        days: p.days,
        createdAt: p.createdAt,
      ),
  ];

  void save(ChurchPlan p) {
    final i = plans.indexWhere((x) => x.id == p.id);
    if (p.id != null && i >= 0) {
      plans[i] = p;
    } else {
      plans.insert(
        0,
        ChurchPlan(
          id: 'p${_n++}',
          churchId: p.churchId,
          title: p.title,
          intro: p.intro,
          author: p.author,
          days: p.days,
          createdAt: DateTime.now(),
        ),
      );
    }
  }
}

final planService = PlanService();
