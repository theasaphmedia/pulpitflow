import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/subscription_model.dart';
import '../../../data/services/subscription_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import 'church_plan_screen.dart';

/// PulpitFlow's own page for church plans: the price and trial, and recording
/// what a church has paid. The database refuses anyone else.
class TeamPlansScreen extends ConsumerWidget {
  const TeamPlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final reviewer = ref.watch(isReviewerProvider);
    final allowed = reviewer.value ?? false;
    final list = allowed ? ref.watch(churchPlanListProvider) : null;
    final settings = ref.watch(planSettingsProvider).value;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () async {
            ref
              ..invalidate(planSettingsProvider)
              ..invalidate(churchPlanListProvider);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 40),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Church plans',
                title: 'Who’s',
                accent: 'on a plan',
                subtitle:
                    'Record a payment once our partner says it has arrived.',
                onBack: () => churchBack(context),
              ),
              if (reviewer.isLoading)
                _spinner
              else if (list == null)
                _note(
                  c,
                  reviewer.hasError
                      ? 'This page didn’t load. Check your connection.'
                      : 'Only the PulpitFlow team can see plans.',
                )
              else ...[
                if (settings != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    child: ChurchCard(
                      colors: c,
                      onTap: () => _editSettings(context, ref, c, settings),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PRICE AND TRIAL',
                            style: PulpitType.eyebrow(c.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            settings.price ?? 'No price yet',
                            style: PulpitType.title(c, size: 19),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${settings.trialDays}-day free trial · '
                            '${settings.checkoutUrl == null ? 'No payment page yet' : 'Payment page set'}',
                            style: PulpitType.caption(c),
                          ),
                        ],
                      ),
                    ),
                  ),
                ...list.when(
                  loading: () => [_spinner],
                  error: (_, _) => [
                    _note(c, 'The churches didn’t load. Pull down to retry.'),
                  ],
                  data: (all) => [
                    if (all.isEmpty) _note(c, 'No churches yet.'),
                    for (final r in all) _PlanRow(colors: c, row: r),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static const _spinner = Padding(
    padding: EdgeInsets.all(40),
    child: Center(child: CircularProgressIndicator()),
  );

  Widget _note(PulpitColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
    child: Text(text, style: PulpitType.label(c)),
  );

  Future<void> _editSettings(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    PlanSettings settings,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _SettingsSheet(colors: c, settings: settings),
  );
}

class _PlanRow extends ConsumerStatefulWidget {
  const _PlanRow({required this.colors, required this.row});

  final PulpitColors colors;
  final ChurchPlanRow row;

  @override
  ConsumerState<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends ConsumerState<_PlanRow> {
  bool _busy = false;

  Future<void> _add(int months) async {
    final c = widget.colors;
    final r = widget.row;
    final until = extendPlan(r.plan, months, DateTime.now());
    final day = DateFormat.yMMMMd(
      Localizations.localeOf(context).toString(),
    ).format(until);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text(
          'Add ${months == 12 ? '1 year' : '1 month'} for ${r.name}?',
          style: PulpitType.title(c, size: 20),
        ),
        content: Text(
          'Its plan will run until $day.',
          style: PulpitType.label(c),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add It'),
          ),
        ],
      ),
    );
    if (ok == true) await _set(until, '${r.name} runs until $day');
  }

  Future<void> _stop() async {
    final r = widget.row;
    final ok = await confirmRemove(
      context,
      widget.colors,
      title: 'Take back ${r.name}’s payment?',
      body: 'It goes back to its free trial, if any is left.',
      action: 'Take It Back',
    );
    if (ok) await _set(null, '${r.name}’s paid plan is off');
  }

  Future<void> _set(DateTime? until, String done) async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      await subscriptionService.setPaidUntil(widget.row.churchId, until);
      ref
        ..invalidate(churchPlanListProvider)
        ..invalidate(churchPlanProvider(widget.row.churchId));
      if (mounted) churchSnack(context, done);
    } catch (_) {
      if (mounted) {
        churchSnack(context, 'That didn’t save. Check your connection.');
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final r = widget.row;
    final end = r.plan.endsAt;
    final locale = Localizations.localeOf(context).toString();
    Widget action(String label, VoidCallback tap, {Color? color}) => TextButton(
      onPressed: _busy ? null : tap,
      style: TextButton.styleFrom(
        foregroundColor: color ?? c.accent,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.name, style: PulpitType.title(c, size: 18)),
            const SizedBox(height: 3),
            Text(
              [
                if (r.place.isNotEmpty) r.place,
                r.members == 1 ? '1 member' : '${r.members} members',
              ].join(' · '),
              style: PulpitType.caption(c),
            ),
            const SizedBox(height: 8),
            Text(
              [
                planLine(r.plan, DateTime.now()),
                if (end != null) DateFormat.yMMMd(locale).format(end),
              ].join(' · '),
              style: PulpitFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: r.plan.active ? c.textPrimary : c.error,
              ),
            ),
            const SizedBox(height: 4),
            Transform.translate(
              offset: const Offset(-12, 0),
              child: Wrap(
                children: [
                  action('Add 1 Month', () => _add(1)),
                  action('Add 1 Year', () => _add(12)),
                  if (r.plan.paidUntil != null)
                    action('Take Back', _stop, color: c.error),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSheet extends ConsumerStatefulWidget {
  const _SettingsSheet({required this.colors, required this.settings});

  final PulpitColors colors;
  final PlanSettings settings;

  @override
  ConsumerState<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<_SettingsSheet> {
  late final _price = TextEditingController(text: widget.settings.price);
  late final _url = TextEditingController(text: widget.settings.checkoutUrl);
  late final _trial = TextEditingController(
    text: '${widget.settings.trialDays}',
  );
  String? _urlError;
  String? _trialError;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _url.dispose();
    _trial.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _url.text.trim();
    final parsed = Uri.tryParse(url);
    final trial = int.tryParse(_trial.text.trim());
    setState(() {
      _error = null;
      _urlError =
          url.isEmpty ||
              (parsed != null &&
                  parsed.isScheme('https') &&
                  parsed.host.contains('.') &&
                  !url.contains(' '))
          ? null
          : 'Paste the whole address, starting with https://';
      _trialError = trial != null && trial >= 0 && trial <= 365
          ? null
          : 'Enter a number of days from 0 to 365.';
    });
    if (_urlError != null || _trialError != null) return;
    setState(() => _busy = true);
    final price = _price.text.trim();
    try {
      await subscriptionService.saveSettings(
        PlanSettings(
          trialDays: trial!,
          graceDays: widget.settings.graceDays,
          price: price.isEmpty ? null : price,
          checkoutUrl: url.isEmpty ? null : url,
        ),
      );
      ref.invalidate(planSettingsProvider);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'That didn’t save. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          24,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Price and trial', style: PulpitType.title(c, size: 20)),
            const SizedBox(height: 18),
            churchFieldLabel(c, 'PRICE, AS CHURCHES SEE IT'),
            churchTextField(c, _price, 'e.g. ₦5,000 a month', maxLength: 80),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'PARTNER’S PAYMENT PAGE'),
            churchTextField(
              c,
              _url,
              'https://',
              error: _urlError,
              maxLength: 300,
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'FREE TRIAL, IN DAYS'),
            churchTextField(
              c,
              _trial,
              '30',
              error: _trialError,
              maxLength: 3,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 8),
            Text(
              'A new trial length is for churches set up from now on.',
              style: PulpitType.caption(c),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: PulpitFonts.inter(fontSize: 14, color: c.error),
                ),
              ),
            ],
            const SizedBox(height: 20),
            churchPrimaryButton(c, 'Save', _save, busy: _busy),
          ],
        ),
      ),
    );
  }
}
