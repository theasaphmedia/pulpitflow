import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';
import '../models/giving_model.dart';

/// Ways to give to a church (20261222140000_church_giving.sql). Only the
/// lead pastor can change them; the database enforces that too.
class GivingService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<List<GivingOption>> list(String churchId) async {
    if (kPulpitPreview) return _preview.list(churchId);
    final rows = await _client
        .from('church_giving')
        .select()
        .eq('church_id', churchId)
        .order('sort')
        .order('updated_at');
    return [for (final r in rows) GivingOption.fromSupabase(r)];
  }

  Future<void> save(GivingOption o) async {
    if (kPulpitPreview) return _preview.save(o);
    final data = o.toSupabase();
    if (o.id == null) {
      await _client.from('church_giving').insert(data);
    } else {
      await _client.from('church_giving').update(data).eq('id', o.id!);
    }
  }

  Future<void> remove(GivingOption o) async {
    if (o.id == null) return;
    if (kPulpitPreview) return _preview.remove(o);
    await _client.from('church_giving').delete().eq('id', o.id!);
  }

  final _preview = _PreviewGiving();
}

/// Sample giving details for design preview builds only (not real accounts).
class _PreviewGiving {
  final _byChurch = <String, List<GivingOption>>{
    'c1': [
      GivingOption(
        id: 'g1',
        churchId: 'c1',
        label: 'Tithes and Offerings',
        kind: GivingKind.bank,
        bankName: 'Sample Bank',
        accountName: 'Grace Chapel Yaba',
        accountNumber: '0000 123 456',
        note: 'Add your name and “tithe” or “offering” to the transfer.',
        sort: 0,
        updatedAt: DateTime(2026, 12, 14),
      ),
      GivingOption(
        id: 'g2',
        churchId: 'c1',
        label: 'Building Fund',
        kind: GivingKind.link,
        url: 'https://example.org/give/grace-chapel',
        note: 'Card, transfer or USSD through the church’s giving page.',
        sort: 1,
        updatedAt: DateTime(2026, 12, 14),
      ),
    ],
  };
  var _n = 10;

  List<GivingOption> list(String churchId) =>
      List.of(_byChurch[churchId] ?? const <GivingOption>[]);

  void save(GivingOption o) {
    final list = _byChurch.putIfAbsent(o.churchId, () => []);
    final stamped = o.copyWith(updatedAt: DateTime.now());
    final i = list.indexWhere((x) => x.id == o.id);
    if (o.id != null && i >= 0) {
      list[i] = stamped;
    } else {
      list.add(stamped.copyWith(id: 'g${_n++}', sort: list.length));
    }
  }

  void remove(GivingOption o) =>
      _byChurch[o.churchId]?.removeWhere((x) => x.id == o.id);
}

final givingService = GivingService();
