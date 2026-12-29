import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/models/subscription_model.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';

/// Phone app stores have rules about paying outside the app, so phones show
/// where the plan stands and nothing to pay with.
bool get _canPayFromHere =>
    kIsWeb ||
    !(defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Short words for where a plan stands, for the hub and the team's page.
String planLine(ChurchPlanStatus p, DateTime now) {
  final days = p.daysLeft(now);
  final left = days == 1 ? '1 day left' : '$days days left';
  return switch (p.stateAt(now)) {
    PlanState.trial => 'Free trial · $left',
    PlanState.paid => p.endsAt == null || days > 30 ? 'Active' : left,
    PlanState.grace => 'Ended · still on for now',
    PlanState.ended => 'Ended',
  };
}

/// A church's plan: where it stands, what it covers and how to pay.
class ChurchPlanScreen extends ConsumerWidget {
  const ChurchPlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final c = PulpitColors.of(theme);
    final church = ref.watch(myChurchProvider);
    final mine = church.value;
    if (mine == null || !mine.role.leads) {
      if (church.isLoading) return _waiting(c);
      return ChurchNotice(
        colors: c,
        eyebrow: 'Church plan',
        title: 'Your church’s leaders',
        accent: 'look after this',
        body: 'Members never pay for PulpitFlow.',
        action: 'Go to My Church',
        onAction: () => churchBack(context),
      );
    }
    final plan = ref.watch(churchPlanProvider(mine.church.id));
    final settings = ref.watch(planSettingsProvider);
    if (plan.isLoading && !plan.hasValue) return _waiting(c);
    final p = plan.value;
    if (p == null) {
      return ChurchNotice(
        colors: c,
        eyebrow: 'Church plan',
        title: 'Your plan isn’t',
        accent: 'loading',
        body: 'Check your connection, then try again.',
        action: 'Try Again',
        onAction: () => ref.invalidate(churchPlanProvider(mine.church.id)),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () {
            ref.invalidate(planSettingsProvider);
            return ref.refresh(churchPlanProvider(mine.church.id).future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Plan · ${mine.church.name}',
                title: 'Everything your',
                accent: 'church runs on',
                subtitle:
                    'One plan for the whole church. Members never pay, and '
                    'writing, preaching and the Bible are always free.',
                onBack: () => churchBack(context),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: _status(context, theme.palette, p, settings.value),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WHAT THE PLAN COVERS',
                      style: PulpitType.eyebrow(c.accent),
                    ),
                    const SizedBox(height: 8),
                    for (final (icon, title, body) in const [
                      (
                        PhosphorIconsLight.broadcast,
                        'Live listening',
                        'Your sermon on every member’s phone as you preach',
                      ),
                      (
                        PhosphorIconsLight.projectorScreen,
                        'Media desk',
                        'The projector, songs, notices and scripture listening',
                      ),
                      (
                        PhosphorIconsLight.calendarBlank,
                        'Events',
                        'Sign-up, places and who’s coming',
                      ),
                      (
                        PhosphorIconsLight.bookmarkSimple,
                        'Reading plans',
                        'Sunday’s sermon, all week',
                      ),
                      (
                        PhosphorIconsLight.filmStrip,
                        'Clips',
                        'Sermon moments and notices on video',
                      ),
                      (
                        PhosphorIconsLight.treeStructure,
                        'Branches',
                        'Your other churches, joined to this one',
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(icon, size: 24, color: c.accent),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: PulpitFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(body, style: PulpitType.caption(c)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: _pay(context, c, mine.church, settings.value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _status(
    BuildContext context,
    PulpitPalette palette,
    ChurchPlanStatus p,
    PlanSettings? s,
  ) {
    final now = DateTime.now();
    final state = p.stateAt(now);
    final end = p.endsAt;
    final locale = Localizations.localeOf(context).toString();
    final day = end == null ? null : DateFormat.yMMMMd(locale).format(end);
    final days = p.daysLeft(now);
    final (eyebrow, big, body) = switch (state) {
      PlanState.trial => (
        'FREE TRIAL',
        days == 1 ? '1 day left' : '$days days left',
        'Everything is on until $day. We don’t have your card, so nothing '
            'is charged when it ends.',
      ),
      PlanState.paid => (
        'YOUR PLAN',
        'Active',
        day == null ? 'Everything is on.' : 'Everything is on until $day.',
      ),
      PlanState.grace => (
        'YOUR PLAN',
        'It ended on ${DateFormat.MMMMd(locale).format(end!)}',
        s != null && s.checkoutUrl == null
            ? 'Paying isn’t open yet, so everything stays on until it is.'
            : 'We’ve kept everything on for a few more days so Sunday isn’t '
                  'interrupted. Renew to carry on.',
      ),
      PlanState.ended => (
        'YOUR PLAN',
        'Ended',
        'Everything you’ve shared is still here and members can still use '
            'it. Renew to add more.',
      ),
    };
    return LivingLight(
      palette: palette,
      radius: 16,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(eyebrow, style: PulpitType.eyebrow(LivingLight.inkSoft)),
          const SizedBox(height: 10),
          Text(
            big,
            style: PulpitFonts.display(
              fontSize: 34,
              fontWeight: FontWeight.w300,
              height: 1.08,
              letterSpacing: -0.6,
              color: LivingLight.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: PulpitFonts.inter(
              fontSize: 15,
              height: 1.5,
              color: LivingLight.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pay(
    BuildContext context,
    PulpitColors c,
    Church church,
    PlanSettings? s,
  ) {
    if (!_canPayFromHere) {
      return Text(
        'Plans are looked after outside this app. This page updates by itself '
        'when yours changes.',
        style: PulpitType.label(c),
      );
    }
    final url = Uri.tryParse(s?.checkoutUrl ?? '');
    if (s == null || url == null || !url.isScheme('https')) {
      return Text(
        'Paying isn’t open yet. Nothing switches off until it is, and you’ll '
        'renew from here.',
        style: PulpitType.label(c),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.price?.isNotEmpty == true) ...[
          Text(s.price!, style: PulpitType.title(c, size: 22)),
          const SizedBox(height: 12),
        ],
        churchPrimaryButton(c, 'Open the Payment Page', () async {
          // The church's public code tells the partner who is paying.
          final to = url.replace(
            queryParameters: {
              ...url.queryParameters,
              'church': church.joinCode,
            },
          );
          var ok = false;
          try {
            ok = await launchUrl(to, mode: LaunchMode.externalApplication);
          } catch (_) {}
          if (!ok && context.mounted) {
            churchSnack(context, 'We couldn’t open the page. Try again.');
          }
        }),
        const SizedBox(height: 10),
        Text(
          'You pay our payments partner in your browser. PulpitFlow never sees '
          'your card.',
          style: PulpitType.caption(c),
        ),
      ],
    );
  }

  Widget _waiting(PulpitColors c) => Scaffold(
    backgroundColor: c.background,
    body: const Center(child: CircularProgressIndicator()),
  );
}
