import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/location_service.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_search.dart';
import '../widgets/church_ui.dart';
import '../widgets/join_church.dart';

class FindChurchScreen extends ConsumerStatefulWidget {
  const FindChurchScreen({super.key});

  @override
  ConsumerState<FindChurchScreen> createState() => _FindChurchScreenState();
}

class _FindChurchScreenState extends ConsumerState<FindChurchScreen> {
  bool _joining = false;

  Future<void> _join(Church church) async {
    if (_joining) return;
    await joinChurch(
      context,
      ref,
      church,
      onBusy: (busy) => setState(() => _joining = busy),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = PulpitColors.of(ref.watch(themeProvider));
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            PulpitPageHeader(
              colors: colors,
              eyebrow: 'Find a church',
              title: 'Find your',
              accent: 'church',
              subtitle:
                  'Search by name or city, or type the six-letter code your '
                  'pastor shares.',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: AbsorbPointer(
                absorbing: _joining,
                child: ChurchSearch(
                  colors: colors,
                  autofocus: true,
                  onPick: _join,
                ),
              ),
            ),
            if (locationService.supported)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: churchSecondaryButton(
                  colors,
                  'Churches Near Me',
                  () => context.push('/church/near'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
