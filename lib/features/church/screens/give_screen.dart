import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/models/giving_model.dart';
import '../../../data/services/giving_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/verified.dart';

/// How to give to the user's church. Members copy bank details or open the
/// church's own giving page; PulpitFlow never handles the money. The lead
/// pastor adds and edits the options here.
class GiveScreen extends ConsumerWidget {
  const GiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mine = ref.watch(myChurchProvider).value;
    void back() => context.canPop() ? context.pop() : context.go('/');

    if (mine == null) {
      return Scaffold(
        backgroundColor: c.background,
        body: SafeArea(
          child: ListView(
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Giving',
                title: 'Give to your',
                accent: 'church',
                subtitle:
                    'Join your church first to see how it receives '
                    'tithes and offerings.',
                onBack: back,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: churchPrimaryButton(
                  c,
                  'Find My Church',
                  () => context.push('/church/find'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final church = mine.church;
    final owner = mine.role == ChurchRole.owner;
    final options = ref.watch(givingProvider(church.id));

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () => ref.refresh(givingProvider(church.id).future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Giving · ${church.name}',
                title: 'Give with a',
                accent: 'glad heart',
                subtitle: '“God loves a cheerful giver.” 2 Corinthians 9:7',
                onBack: back,
              ),
              const SizedBox(height: 20),
              ...options.when(
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  _Message(
                    colors: c,
                    title: 'Giving details didn’t load',
                    body: 'Check your connection and pull down to try again.',
                  ),
                ],
                data: (list) => [
                  if (list.isEmpty)
                    _Message(
                      colors: c,
                      title: owner
                          ? 'Show your church how to give'
                          : '${church.name} hasn’t added giving details yet',
                      body: owner
                          ? 'Add your church’s bank account or its online '
                                'giving page. Members copy the details or open '
                                'the page; the money goes straight to your '
                                'church.'
                          : 'Ask your church office how to give for now.',
                    ),
                  if (list.isNotEmpty && !church.verified)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: UnverifiedNote(
                        colors: c,
                        text: owner
                            ? 'Your church isn’t verified yet, so members see '
                                  'a note here asking them to check these '
                                  'details with you.'
                            : 'We haven’t verified this church. Check these '
                                  'details with your pastor in person before '
                                  'you give.',
                      ),
                    ),
                  for (final o in list)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _OptionCard(
                        colors: c,
                        option: o,
                        churchName: church.name,
                        onEdit: owner
                            ? () => _edit(context, ref, c, church, o)
                            : null,
                      ),
                    ),
                  if (owner)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: list.isEmpty
                          ? churchPrimaryButton(
                              c,
                              'Add a Way to Give',
                              () => _edit(context, ref, c, church, null),
                            )
                          : churchSecondaryButton(
                              c,
                              'Add Another Way to Give',
                              () => _edit(context, ref, c, church, null),
                            ),
                    ),
                  if (list.isNotEmpty) _Footer(colors: c, options: list),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    Church church,
    GivingOption? existing,
  ) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GivingEditor(
        colors: c,
        church: church,
        existing: existing,
        nextSort: ref.read(givingProvider(church.id)).value?.length ?? 0,
      ),
    );
    if (changed == true) ref.invalidate(givingProvider(church.id));
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.colors,
    required this.option,
    required this.churchName,
    this.onEdit,
  });

  final PulpitColors colors;
  final GivingOption option;
  final String churchName;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final o = option;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 18),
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
              Icon(
                o.kind == GivingKind.bank
                    ? PhosphorIconsLight.bank
                    : PhosphorIconsLight.globeSimple,
                size: 18,
                color: c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  o.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.eyebrow(c.accent),
                ),
              ),
              if (onEdit != null)
                IconButton(
                  tooltip: 'Edit ${o.label}',
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: Icon(
                    PhosphorIconsLight.pencilSimple,
                    size: 18,
                    color: c.textSecondary,
                  ),
                )
              else
                const SizedBox(height: 40),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: o.kind == GivingKind.bank
                ? _bank(context, c, o)
                : _link(context, c, o),
          ),
          if ((o.note ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                o.note!,
                style: PulpitFonts.inter(
                  fontSize: 13,
                  height: 1.45,
                  color: c.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bank(BuildContext context, PulpitColors c, GivingOption o) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              // One line always: a number split across lines is easy to
              // misread when typing it into a banking app.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  o.accountNumber ?? '',
                  maxLines: 1,
                  softWrap: false,
                  style:
                      PulpitFonts.display(
                        fontSize: 26,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 1.2,
                        color: c.textPrimary,
                      ).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                HapticFeedback.lightImpact();
                final digits = (o.accountNumber ?? '').replaceAll(' ', '');
                Clipboard.setData(ClipboardData(text: digits));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Account number copied')),
                );
              },
              icon: Icon(PhosphorIconsLight.copy, size: 16, color: c.accent),
              label: Text(
                'Copy',
                style: PulpitFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          [
            o.accountName ?? '',
            if ((o.bankName ?? '').isNotEmpty) o.bankName!,
          ].join(' · '),
          style: PulpitFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _link(BuildContext context, PulpitColors c, GivingOption o) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        churchPrimaryButton(c, 'Give Online', () => _open(context, o)),
        const SizedBox(height: 8),
        Text(
          'Opens ${o.host ?? 'the church’s giving page'} in your browser',
          style: PulpitFonts.inter(fontSize: 12, color: c.textSecondary),
        ),
      ],
    );
  }

  Future<void> _open(BuildContext context, GivingOption o) async {
    final uri = Uri.tryParse(o.url ?? '');
    final ok =
        uri != null &&
        uri.scheme == 'https' &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That giving page wouldn’t open. Ask your church '
            'office to check the link.',
          ),
        ),
      );
    }
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.colors, required this.options});

  final PulpitColors colors;
  final List<GivingOption> options;

  @override
  Widget build(BuildContext context) {
    final dates = [for (final o in options) ?o.updatedAt]..sort();
    final last = dates.isEmpty ? null : dates.last;
    final when = last == null
        ? ''
        : ' Details last updated ${DateFormat.yMMMMd(Localizations.localeOf(context).toString()).format(last)} by the lead pastor.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            PhosphorIconsLight.shieldCheck,
            size: 18,
            color: colors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Your gift goes straight to your church. PulpitFlow never '
              'sees or holds your money.$when',
              style: PulpitFonts.inter(
                fontSize: 12.5,
                height: 1.5,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.colors,
    required this.title,
    required this.body,
  });

  final PulpitColors colors;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: PulpitFonts.display(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: PulpitFonts.inter(
                fontSize: 14,
                height: 1.5,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Add or edit one way to give (lead pastor only).
class _GivingEditor extends StatefulWidget {
  const _GivingEditor({
    required this.colors,
    required this.church,
    required this.existing,
    required this.nextSort,
  });

  final PulpitColors colors;
  final Church church;
  final GivingOption? existing;
  final int nextSort;

  @override
  State<_GivingEditor> createState() => _GivingEditorState();
}

class _GivingEditorState extends State<_GivingEditor> {
  late GivingKind _kind = widget.existing?.kind ?? GivingKind.bank;
  late final _label = TextEditingController(text: widget.existing?.label ?? '');
  late final _bank = TextEditingController(
    text: widget.existing?.bankName ?? '',
  );
  late final _accName = TextEditingController(
    text: widget.existing?.accountName ?? widget.church.name,
  );
  late final _accNo = TextEditingController(
    text: widget.existing?.accountNumber ?? '',
  );
  late final _url = TextEditingController(text: widget.existing?.url ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  final _errors = <String, String>{};
  bool _saving = false;

  static const _suggestions = [
    'Tithes and Offerings',
    'Building Fund',
    'Missions',
    'Welfare',
  ];

  @override
  void dispose() {
    for (final t in [_label, _bank, _accName, _accNo, _url, _note]) {
      t.dispose();
    }
    super.dispose();
  }

  bool _validate() {
    _errors.clear();
    if (_label.text.trim().length < 2) {
      _errors['label'] = 'Name this, for example “Tithes and Offerings”.';
    }
    if (_kind == GivingKind.bank) {
      if (_accName.text.trim().isEmpty) {
        _errors['accName'] = 'Add the name on the account.';
      }
      final no = _accNo.text.trim();
      if (!RegExp(r'^[0-9A-Za-z -]{4,40}$').hasMatch(no)) {
        _errors['accNo'] = 'Use digits and letters only, 4 to 40 characters.';
      }
    } else {
      var u = _url.text.trim();
      if (u.isNotEmpty && !u.contains('://')) u = 'https://$u';
      final uri = Uri.tryParse(u);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        _errors['url'] = 'Paste the full https:// link to your giving page.';
      } else {
        _url.text = u;
      }
    }
    setState(() {});
    return _errors.isEmpty;
  }

  Future<void> _save() async {
    if (!_validate()) return;
    setState(() => _saving = true);
    final e = widget.existing;
    try {
      await givingService.save(
        GivingOption(
          id: e?.id,
          churchId: widget.church.id,
          label: _label.text,
          kind: _kind,
          bankName: _bank.text,
          accountName: _accName.text,
          accountNumber: _accNo.text,
          url: _url.text,
          note: _note.text,
          sort: e?.sort ?? widget.nextSort,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors['save'] =
            'That didn’t save. Check your connection and try '
            'again.';
      });
    }
  }

  Future<void> _remove() async {
    final c = widget.colors;
    final e = widget.existing!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Remove ${e.label}?'),
        content: const Text('Members will no longer see these details.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep It'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove', style: TextStyle(color: c.error)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await givingService.remove(e);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => _errors['save'] = 'That didn’t remove. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final editing = widget.existing != null;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              editing ? 'Edit ${widget.existing!.label}' : 'Add a way to give',
              style: PulpitFonts.display(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Check every digit: members send money to exactly what you '
              'enter here.',
              style: PulpitFonts.inter(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 20),
            churchFieldLabel(c, 'WHAT IS IT FOR'),
            churchTextField(
              c,
              _label,
              'Tithes and Offerings',
              error: _errors['label'],
              capitalization: TextCapitalization.words,
              maxLength: 60,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in _suggestions)
                  ActionChip(
                    label: Text(s),
                    labelStyle: PulpitFonts.inter(
                      fontSize: 13,
                      color: c.textPrimary,
                    ),
                    backgroundColor: c.card,
                    side: BorderSide(color: c.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    onPressed: () => setState(() => _label.text = s),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            churchFieldLabel(c, 'HOW MEMBERS GIVE'),
            SegmentedButton<GivingKind>(
              segments: const [
                ButtonSegment(
                  value: GivingKind.bank,
                  label: Text('Bank Transfer'),
                ),
                ButtonSegment(
                  value: GivingKind.link,
                  label: Text('Online Page'),
                ),
              ],
              selected: {_kind},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _kind = s.first;
                _errors.clear();
              }),
            ),
            const SizedBox(height: 20),
            if (_kind == GivingKind.bank) ...[
              churchFieldLabel(c, 'ACCOUNT NUMBER'),
              churchTextField(
                c,
                _accNo,
                '0123456789',
                error: _errors['accNo'],
                keyboardType: TextInputType.number,
                autocorrect: false,
                maxLength: 40,
              ),
              const SizedBox(height: 16),
              churchFieldLabel(c, 'ACCOUNT NAME'),
              churchTextField(
                c,
                _accName,
                'Grace Chapel Yaba',
                error: _errors['accName'],
                capitalization: TextCapitalization.words,
                maxLength: 120,
              ),
              const SizedBox(height: 16),
              churchFieldLabel(c, 'BANK'),
              churchTextField(
                c,
                _bank,
                'Name of the bank',
                capitalization: TextCapitalization.words,
                maxLength: 80,
              ),
            ] else ...[
              churchFieldLabel(c, 'GIVING PAGE LINK'),
              churchTextField(
                c,
                _url,
                'https://',
                error: _errors['url'],
                keyboardType: TextInputType.url,
                autocorrect: false,
                maxLength: 500,
              ),
              const SizedBox(height: 6),
              Text(
                'Your church’s own page with Paystack, Flutterwave, PayPal or '
                'your bank.',
                style: PulpitFonts.inter(fontSize: 12, color: c.textSecondary),
              ),
            ],
            const SizedBox(height: 16),
            churchFieldLabel(c, 'NOTE FOR MEMBERS (OPTIONAL)'),
            churchTextField(
              c,
              _note,
              'Add your name and “tithe” to the transfer',
              capitalization: TextCapitalization.sentences,
              maxLines: 3,
              maxLength: 200,
            ),
            if (_errors['save'] != null) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  _errors['save']!,
                  style: PulpitFonts.inter(fontSize: 13, color: c.error),
                ),
              ),
            ],
            const SizedBox(height: 22),
            churchPrimaryButton(
              c,
              editing ? 'Save Changes' : 'Add for Members',
              _save,
              busy: _saving,
            ),
            if (editing) ...[
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _saving ? null : _remove,
                  child: Text(
                    'Remove This Way to Give',
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.error,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
