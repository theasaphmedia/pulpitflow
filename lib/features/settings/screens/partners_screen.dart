import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/services/partner_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../church/widgets/church_ui.dart';

/// Organisations working with PulpitFlow. The team adds and edits them here.
class PartnersScreen extends ConsumerWidget {
  const PartnersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final team = ref.watch(isReviewerProvider).value ?? false;
    final partners = ref.watch(partnersProvider);

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Partners',
              title: 'Built',
              accent: 'together',
              subtitle: 'Organisations who help PulpitFlow serve the church.',
              onBack: () => churchBack(context),
            ),
            const SizedBox(height: 20),
            if (team)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: churchPrimaryButton(
                  c,
                  'Add a Partner',
                  () => _edit(context, c, null),
                ),
              ),
            ...partners.when(
              loading: () => [
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (_, _) => [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: churchSecondaryButton(
                    c,
                    'Try Again',
                    () => ref.invalidate(partnersProvider),
                  ),
                ),
              ],
              data: (list) => [
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Text(
                      team
                          ? 'None yet. Add a partner once they’ve agreed to be '
                                'named here.'
                          : 'We’ll introduce our partners here soon.',
                      style: PulpitType.body(c),
                    ),
                  ),
                for (final p in list) _card(context, c, p, team),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, PulpitColors c, Partner p, bool team) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(p.name, style: PulpitType.title(c, size: 19)),
                  ),
                  if (team)
                    IconButton(
                      tooltip: 'Edit ${p.name}',
                      onPressed: () => _edit(context, c, p),
                      icon: Icon(
                        PhosphorIconsLight.pencilSimple,
                        size: 20,
                        color: c.textPrimary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(p.about, style: PulpitType.body(c)),
              if (p.website case final site?) ...[
                const SizedBox(height: 14),
                churchSecondaryButton(c, 'Visit Website', () async {
                  final uri = Uri.tryParse(site);
                  var ok = false;
                  try {
                    ok =
                        uri != null &&
                        uri.isScheme('https') &&
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                  } catch (_) {}
                  if (!ok && context.mounted) {
                    churchSnack(context, 'We couldn’t open that here.');
                  }
                }),
              ],
            ],
          ),
        ),
      );

  Future<void> _edit(BuildContext context, PulpitColors c, Partner? p) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: c.surface,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => _PartnerSheet(colors: c, partner: p),
      );
}

class _PartnerSheet extends ConsumerStatefulWidget {
  const _PartnerSheet({required this.colors, this.partner});

  final PulpitColors colors;
  final Partner? partner;

  @override
  ConsumerState<_PartnerSheet> createState() => _PartnerSheetState();
}

class _PartnerSheetState extends ConsumerState<_PartnerSheet> {
  late final _name = TextEditingController(text: widget.partner?.name);
  late final _about = TextEditingController(text: widget.partner?.about);
  late final _site = TextEditingController(text: widget.partner?.website);
  String? _nameError;
  String? _aboutError;
  String? _siteError;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    _site.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final about = _about.text.trim();
    var site = _site.text.trim();
    if (site.isNotEmpty && !site.contains('://')) site = 'https://$site';
    final uri = Uri.tryParse(site);
    setState(() {
      _nameError = name.length < 2 ? 'Enter the partner’s name.' : null;
      _aboutError = about.length < 2 ? 'Say what they do.' : null;
      _siteError =
          site.isEmpty ||
              (uri != null &&
                  uri.isScheme('https') &&
                  uri.host.contains('.') &&
                  !site.contains(' '))
          ? null
          : 'Paste an address that starts with https://';
    });
    if (_nameError != null || _aboutError != null || _siteError != null) return;
    await _run(
      () => partnerService.save(
        Partner(
          id: widget.partner?.id ?? '',
          name: name,
          about: about,
          website: site.isEmpty ? null : site,
        ),
      ),
    );
  }

  Future<void> _remove() async {
    final p = widget.partner!;
    final ok = await confirmRemove(
      context,
      widget.colors,
      title: 'Remove ${p.name}?',
      body: 'Nobody will see it on this page any more.',
      action: 'Remove Partner',
    );
    if (ok) await _run(() => partnerService.remove(p.id));
  }

  Future<void> _run(Future<void> Function() work) async {
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      ref.invalidate(partnersProvider);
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
            Text(
              widget.partner == null ? 'Add a partner' : 'Edit partner',
              style: PulpitType.title(c, size: 20),
            ),
            const SizedBox(height: 18),
            churchFieldLabel(c, 'NAME'),
            churchTextField(
              c,
              _name,
              'Organisation',
              error: _nameError,
              maxLength: 100,
              capitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'WHAT THEY DO'),
            churchTextField(
              c,
              _about,
              'One or two sentences',
              error: _aboutError,
              maxLines: 4,
              maxLength: 400,
              capitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'WEBSITE'),
            churchTextField(
              c,
              _site,
              'https://',
              error: _siteError,
              maxLength: 300,
              keyboardType: TextInputType.url,
              autocorrect: false,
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
            churchPrimaryButton(c, 'Save Partner', _save, busy: _busy),
            if (widget.partner != null) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: _busy ? null : _remove,
                style: TextButton.styleFrom(foregroundColor: c.error),
                child: const Text('Remove Partner'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
