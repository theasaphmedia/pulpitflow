import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_search.dart';
import '../widgets/verified.dart';

class FindChurchScreen extends ConsumerStatefulWidget {
  const FindChurchScreen({super.key});

  @override
  ConsumerState<FindChurchScreen> createState() => _FindChurchScreenState();
}

class _FindChurchScreenState extends ConsumerState<FindChurchScreen> {
  bool _joining = false;

  Future<void> _join(Church church) async {
    if (_joining) return;
    final colors = PulpitColors.of(ref.read(themeProvider));
    final current = ref.read(myChurchProvider).value?.church;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Join ${church.name}?',
          style: PulpitFonts.display(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              current != null && current.id != church.id
                  ? 'You’re part of ${current.name}. ${church.name} will be '
                        'added alongside it.'
                  : 'Its team will see your name in the members list.',
              style: PulpitType.label(colors),
            ),
            if (!church.verified) ...[
              const SizedBox(height: 16),
              UnverifiedNote(
                colors: colors,
                text:
                    'We haven’t verified this church. Join if your pastor '
                    'gave you its code or told you about it.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Now'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Join Church'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _joining = true);
    try {
      final name = ref.read(profileProvider).value?.fullName;
      await churchService.join(church, displayName: name);
      await ref.read(myChurchProvider.notifier).refresh();
      if (!mounted) return;
      context.go('/church');
    } catch (_) {
      if (!mounted) return;
      setState(() => _joining = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'We couldn’t join ${church.name} just now. Try again in a moment.',
          ),
        ),
      );
    }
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
          ],
        ),
      ),
    );
  }
}
