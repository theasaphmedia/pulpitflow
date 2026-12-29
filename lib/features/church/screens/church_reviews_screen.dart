import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/verification_model.dart';
import '../../../data/services/verification_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/verified.dart';

/// PulpitFlow's own page for checking churches. Opens only for the people
/// listed in app_reviewers; the database refuses everyone else.
class ChurchReviewsScreen extends ConsumerWidget {
  const ChurchReviewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final reviewer = ref.watch(isReviewerProvider);
    final allowed = reviewer.value ?? false;
    final list = allowed ? ref.watch(churchReviewsProvider) : null;

    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Text(text, style: PulpitType.label(c)),
    );
    const spinner = Padding(
      padding: EdgeInsets.all(40),
      child: Center(child: CircularProgressIndicator()),
    );
    Widget failed() => Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This page didn’t load. Check your connection.',
            style: PulpitType.label(c),
          ),
          const SizedBox(height: 14),
          churchSecondaryButton(c, 'Try Again', () {
            ref.invalidate(isReviewerProvider);
            ref.invalidate(churchReviewsProvider);
          }),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () async => ref.invalidate(churchReviewsProvider),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Church verification',
                title: 'Is it',
                accent: 'really them?',
                subtitle:
                    'Call a number you find yourself, not only the one they '
                    'gave.',
                onBack: () => churchBack(context),
              ),
              if (reviewer.hasError)
                failed()
              else if (reviewer.isLoading)
                spinner
              else if (list == null)
                note('Only the PulpitFlow team can check churches.')
              else
                list.when(
                  loading: () => spinner,
                  error: (_, _) => failed(),
                  data: (all) {
                    final waiting = [
                      for (final r in all)
                        if (r.waiting) r,
                    ];
                    final done = [
                      for (final r in all)
                        if (!r.waiting) r,
                    ];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (waiting.isEmpty)
                          note('No church is waiting to be checked.'),
                        for (final r in waiting)
                          _ReviewCard(
                            key: ValueKey('${r.churchId}/${r.version}'),
                            colors: c,
                            review: r,
                          ),
                        if (done.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
                            child: Text(
                              'VERIFIED · ${done.length}',
                              style: PulpitType.eyebrow(c.textSecondary),
                            ),
                          ),
                        for (final r in done)
                          _ReviewCard(
                            key: ValueKey('${r.churchId}/${r.version}'),
                            colors: c,
                            review: r,
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewCard extends ConsumerStatefulWidget {
  const _ReviewCard({super.key, required this.colors, required this.review});

  final PulpitColors colors;
  final ChurchReview review;

  @override
  ConsumerState<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends ConsumerState<_ReviewCard> {
  bool _busy = false;

  ChurchReview get r => widget.review;

  Future<void> _approve() async {
    final c = widget.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Verify ${r.name}?', style: PulpitType.title(c, size: 20)),
        content: Text(
          'Everyone will see its badge. Only do this once you’ve spoken to '
          'the church.',
          style: PulpitType.label(c),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Verify Church'),
          ),
        ],
      ),
    );
    if (ok == true) await _decide(approve: true);
  }

  Future<void> _decline() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.colors.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ReasonSheet(colors: widget.colors, review: r),
    );
    if (reason != null) await _decide(approve: false, reason: reason);
  }

  Future<void> _decide({required bool approve, String? reason}) async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      await verificationService.decide(r, approve: approve, reason: reason);
      if (!mounted) return;
      churchSnack(
        context,
        approve
            ? '${r.name} is verified'
            : r.waiting
            ? 'Declined, and the pastor can see why'
            : 'Badge removed from ${r.name}',
      );
    } on ReviewChanged {
      if (!mounted) return;
      churchSnack(context, '${r.name} changed its details. Look at it again.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      churchSnack(
        context,
        'That didn’t go through. Check your connection and try again.',
      );
      return;
    }
    setState(() => _busy = false);
    ref.invalidate(churchReviewsProvider);
    ref.invalidate(verificationProvider(r.churchId));
    await ref.read(myChurchProvider.notifier).refresh();
  }

  Future<void> _open(Uri uri) async {
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) churchSnack(context, 'We couldn’t open that here.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final day = DateFormat.yMMMd(Localizations.localeOf(context).toString());
    final details = [
      if (r.place.isNotEmpty) r.place,
      if (r.denomination?.isNotEmpty == true) r.denomination!,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.name, style: PulpitType.title(c, size: 19)),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(details, style: PulpitType.label(c)),
            ],
            const SizedBox(height: 3),
            Text(
              '${r.members == 1 ? '1 member' : '${r.members} members'} · '
              'Set up ${day.format(r.createdAt)}',
              style: PulpitType.caption(c),
            ),
            if (r.namesakes > 0) ...[
              const SizedBox(height: 14),
              UnverifiedNote(
                colors: c,
                text: r.namesakes == 1
                    ? 'Another church here has this same name.'
                    : '${r.namesakes} other churches here have this same name.',
              ),
            ],
            if (r.contactName != null) ...[
              const SizedBox(height: 16),
              Text('ASKED BY', style: PulpitType.eyebrow(c.textSecondary)),
              const SizedBox(height: 4),
              Text(
                r.contactName!,
                style: PulpitType.body(c).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            if (r.note?.isNotEmpty == true) ...[
              const SizedBox(height: 4),
              Text('“${r.note}”', style: PulpitType.label(c)),
            ],
            if (r.phone != null) ...[
              const SizedBox(height: 8),
              _action(
                c,
                r.phone!,
                'Call ${r.phone}',
                () => _open(
                  Uri(
                    scheme: 'tel',
                    path: r.phone!.replaceAll(RegExp(r'[^0-9+]'), ''),
                  ),
                ),
              ),
            ],
            if (r.link != null)
              _action(c, r.link!, 'Open ${r.link}', () {
                final link = tidyLink(r.link!);
                if (link != null) _open(Uri.parse(link));
              }),
            const SizedBox(height: 16),
            if (r.waiting)
              Row(
                children: [
                  Expanded(
                    child: churchSecondaryButton(
                      c,
                      'Decline',
                      _busy ? () {} : _decline,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: churchPrimaryButton(
                      c,
                      'Verify',
                      _approve,
                      busy: _busy,
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(child: VerifiedBadge(color: c.accent)),
                  TextButton(
                    onPressed: _busy ? null : _decline,
                    style: TextButton.styleFrom(foregroundColor: c.error),
                    child: const Text('Remove Badge'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _action(PulpitColors c, String text, String label, VoidCallback tap) =>
      Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              text,
              style: PulpitFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: c.accent,
              ),
            ),
          ),
        ),
      );
}

/// Asks for a reason, which the lead pastor reads word for word.
class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({required this.colors, required this.review});

  final PulpitColors colors;
  final ChurchReview review;

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final r = widget.review;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          24,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              r.waiting ? 'Decline ${r.name}?' : 'Remove ${r.name}’s badge?',
              style: PulpitType.title(c, size: 20),
            ),
            const SizedBox(height: 6),
            Text(
              'Its lead pastor reads this and can ask again.',
              style: PulpitType.label(c),
            ),
            const SizedBox(height: 18),
            churchFieldLabel(c, 'WHAT THEY NEED TO KNOW'),
            churchTextField(
              c,
              _reason,
              'We called twice and nobody answered',
              error: _error,
              maxLines: 4,
              maxLength: 400,
              capitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 20),
            churchPrimaryButton(
              c,
              r.waiting ? 'Decline Request' : 'Remove Badge',
              () {
                final text = _reason.text.trim();
                if (text.isEmpty) {
                  setState(() => _error = 'Say why, so they can put it right.');
                  return;
                }
                Navigator.pop(context, text);
              },
            ),
          ],
        ),
      ),
    );
  }
}
