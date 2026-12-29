import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import '../../../data/services/location_service.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_search.dart';
import '../widgets/church_ui.dart';
import '../widgets/join_church.dart';

/// "300 m away" or "12.6 km away".
String distanceLabel(double km, String locale) {
  if (km < 0.1) return 'Right here';
  if (km < 0.95) return '${(km * 10).round() * 100} m away';
  final n = NumberFormat(km < 20 ? '0.#' : '0', locale).format(km);
  return '$n km away';
}

/// Churches close to where someone is standing, nearest first. Their place is
/// asked for once, on a tap, and never kept.
class NearChurchesScreen extends ConsumerStatefulWidget {
  const NearChurchesScreen({super.key});

  @override
  ConsumerState<NearChurchesScreen> createState() => _NearChurchesScreenState();
}

class _NearChurchesScreenState extends ConsumerState<NearChurchesScreen> {
  List<(Church, double)>? _found;
  bool _busy = false;
  bool _joining = false;
  String? _error;
  bool _openSettings = false;

  Future<void> _look() async {
    setState(() {
      _busy = true;
      _error = null;
      _openSettings = false;
    });
    try {
      final at = await locationService.here();
      final found = await churchService.near(at.latitude, at.longitude);
      if (mounted) setState(() => _found = found);
    } on LocationUnavailable catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _openSettings = e.openSettings;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'We couldn’t look just now. Check your connection, then try '
              'again.',
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final found = _found;
    final locale = Localizations.localeOf(context).toString();
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Churches near me',
              title: 'Somewhere to',
              accent: 'belong',
              subtitle: found == null
                  ? 'We’ll ask your phone where you are, look once, and not '
                        'keep it.'
                  : 'Within 100 km of you, nearest first.',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: PulpitType.label(c)),
                    ),
                    const SizedBox(height: 16),
                    if (_openSettings) ...[
                      churchSecondaryButton(
                        c,
                        'Open Phone Settings',
                        locationService.openSettings,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (found == null)
                    churchPrimaryButton(
                      c,
                      'Find Churches Near Me',
                      _look,
                      busy: _busy,
                    )
                  else if (found.isEmpty)
                    Text(
                      'No church near you is on the map yet. Search by name '
                      'or city, or ask your pastor for the church’s code.',
                      style: PulpitType.body(c),
                    )
                  else
                    AbsorbPointer(
                      absorbing: _joining,
                      child: Column(
                        children: [
                          for (final (church, km) in found)
                            ChurchResult(
                              colors: c,
                              church: church,
                              distance: distanceLabel(km, locale),
                              onTap: () => joinChurch(
                                context,
                                ref,
                                church,
                                onBusy: (b) => setState(() => _joining = b),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  churchSecondaryButton(
                    c,
                    'Search by Name or City',
                    () => context.canPop()
                        ? context.pop()
                        : context.go('/church/find'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
