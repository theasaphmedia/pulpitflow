import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// An organisation working with PulpitFlow.
class Partner {
  const Partner({
    this.id = '',
    required this.name,
    required this.about,
    this.website,
  });

  final String id;
  final String name;
  final String about;
  final String? website;
}

/// Partners, kept by the PulpitFlow team
/// (20261229150000_near_me_and_partners.sql).
class PartnerService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<List<Partner>> list() async {
    if (kPulpitPreview) return List.of(_preview);
    final rows = await _client
        .from('partners')
        .select()
        .order('sort')
        .order('name');
    return [
      for (final r in rows)
        Partner(
          id: r['id'] as String,
          name: r['name'] as String,
          about: r['about'] as String,
          website: r['website'] as String?,
        ),
    ];
  }

  /// Adds [p], or changes it when it already has an id.
  Future<void> save(Partner p) async {
    if (kPulpitPreview) {
      final i = _preview.indexWhere((x) => x.id == p.id);
      i >= 0
          ? _preview[i] = p
          : _preview.add(
              Partner(
                id: 'p${_preview.length + 1}',
                name: p.name,
                about: p.about,
                website: p.website,
              ),
            );
      return;
    }
    final fields = {'name': p.name, 'about': p.about, 'website': p.website};
    final table = _client.from('partners');
    // select() makes a refused change an error rather than a quiet nothing.
    await (p.id.isEmpty
            ? table.insert(fields)
            : table.update(fields).eq('id', p.id))
        .select()
        .single();
  }

  Future<void> remove(String id) async {
    if (kPulpitPreview) return _preview.removeWhere((p) => p.id == id);
    await _client.from('partners').delete().eq('id', id);
  }

  final _preview = [
    const Partner(
      id: 'p1',
      name: 'Sample Bible Society',
      about: 'An example partner, shown in design previews only.',
      website: 'https://biblesociety.example',
    ),
  ];
}

final partnerService = PartnerService();
