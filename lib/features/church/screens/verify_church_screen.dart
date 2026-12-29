import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/models/event_model.dart' show isPhone;
import '../../../data/models/verification_model.dart';
import '../../../data/services/verification_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/verified.dart';

/// Where a lead pastor asks for their church's badge and follows the answer.
class VerifyChurchScreen extends ConsumerWidget {
  const VerifyChurchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mineState = ref.watch(myChurchProvider);
    final mine = mineState.value;
    if (mine == null && mineState.isLoading) return _loading(c);
    if (mine == null) {
      return ChurchNotice.join(
        context,
        c,
        eyebrow: 'Verification',
        body: 'Set up or join your church before it can be verified.',
      );
    }
    final church = mine.church;
    if (mine.role != ChurchRole.owner) {
      return ChurchNotice(
        colors: c,
        eyebrow: 'Verification · ${church.name}',
        title: 'Your lead pastor',
        accent: 'asks for this',
        body: 'Only the lead pastor can ask for a church to be verified.',
        action: 'Back to My Church',
        onAction: () => context.go('/church'),
      );
    }
    if (church.verified) return _Verified(colors: c, church: church);

    final state = ref.watch(verificationProvider(church.id));
    return state.when(
      loading: () => _loading(c),
      error: (_, _) => ChurchNotice(
        colors: c,
        eyebrow: 'Verification · ${church.name}',
        title: 'This page isn’t',
        accent: 'loading',
        body: 'Check your connection, then try again.',
        action: 'Try Again',
        onAction: () => ref.invalidate(verificationProvider(church.id)),
      ),
      data: (v) => _RequestPage(
        key: ValueKey(church.id),
        colors: c,
        church: church,
        current: v,
      ),
    );
  }

  Widget _loading(PulpitColors c) => Scaffold(
    backgroundColor: c.background,
    body: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
  );
}

class _Verified extends StatelessWidget {
  const _Verified({required this.colors, required this.church});

  final PulpitColors colors;
  final Church church;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: colors.background,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PulpitPageHeader(
            colors: colors,
            eyebrow: 'Verification · ${church.name}',
            title: 'Your church is',
            accent: 'verified',
            subtitle:
                'People see the badge when they search and on your church’s '
                'page.',
            onBack: () => churchBack(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VerifiedBadge(color: colors.accent),
                const SizedBox(height: 14),
                Text(
                  'If you change your church’s name, city or country, the '
                  'badge comes off until we check the new details.',
                  style: PulpitType.body(colors),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _RequestPage extends ConsumerStatefulWidget {
  const _RequestPage({
    super.key,
    required this.colors,
    required this.church,
    required this.current,
  });

  final PulpitColors colors;
  final Church church;
  final ChurchVerification current;

  @override
  ConsumerState<_RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends ConsumerState<_RequestPage> {
  late final _name = TextEditingController(
    text: widget.current.contactName.isNotEmpty
        ? widget.current.contactName
        : ref.read(profileProvider).value?.fullName ?? '',
  );
  late final _phone = TextEditingController(text: widget.current.phone);
  late final _link = TextEditingController(text: widget.current.link ?? '');
  late final _note = TextEditingController(text: widget.current.note ?? '');
  String? _nameError;
  String? _phoneError;
  String? _linkError;
  String? _error;
  bool _busy = false;
  bool _editing = false;

  @override
  void dispose() {
    for (final t in [_name, _phone, _link, _note]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final typed = _link.text.trim();
    final link = typed.isEmpty ? null : tidyLink(typed);
    setState(() {
      _error = null;
      _nameError = name.length < 2 ? 'Enter your full name.' : null;
      _phoneError = isPhone(phone)
          ? null
          : 'Enter a phone number, like 0801 234 5678.';
      _linkError = typed.isNotEmpty && link == null
          ? 'Enter a web address, like gracechapel.org.'
          : null;
    });
    if (_nameError != null || _phoneError != null || _linkError != null) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      await verificationService.request(
        widget.church.id,
        contactName: name,
        phone: phone,
        link: link,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      ref.invalidate(verificationProvider(widget.church.id));
      ref.invalidate(churchReviewsProvider);
      // Settles here if the answer came while the form was open.
      await ref.read(myChurchProvider.notifier).refresh();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _editing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            'We couldn’t send your request. Check your connection, then try '
            'again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final v = widget.current;
    final waiting = v.status == VerificationStatus.pending && !_editing;
    final (title, accent, subtitle) = switch (v.status) {
      VerificationStatus.pending => (
        waiting ? 'We’re checking' : 'Change your',
        waiting ? 'your church' : 'details',
        waiting
            ? 'We may call the number you gave. Your church works as normal '
                  'while you wait.'
            : 'We’ll check the new details instead.',
      ),
      VerificationStatus.declined => (
        'We couldn’t verify',
        'your church yet',
        'Put right what we ask for, then send it again.',
      ),
      VerificationStatus.changed => (
        'Your church’s details',
        'changed',
        'The badge came off because its name or place is different. Ask us '
            'to check again.',
      ),
      _ => (
        'Show people it’s',
        'really you',
        'We check who you are, then your church gets a badge people can '
            'trust.',
      ),
    };

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(
            bottom: 40 + MediaQuery.of(context).viewInsets.bottom,
          ),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Verification · ${widget.church.name}',
              title: title,
              accent: accent,
              subtitle: subtitle,
              onBack: () => churchBack(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (v.status == VerificationStatus.declined &&
                      v.reason?.isNotEmpty == true) ...[
                    UnverifiedNote(colors: c, text: v.reason!),
                    const SizedBox(height: 22),
                  ],
                  if (waiting) ..._summary(c, v) else ..._form(c),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _summary(PulpitColors c, ChurchVerification v) => [
    for (final (label, value) in [
      ('YOUR NAME', v.contactName),
      ('PHONE NUMBER', v.phone),
      if (v.link != null) ('WEBSITE OR PAGE', v.link!),
      if (v.note != null) ('YOUR NOTE', v.note!),
    ])
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            churchFieldLabel(c, label),
            Text(value, style: PulpitType.body(c)),
          ],
        ),
      ),
    const SizedBox(height: 6),
    churchSecondaryButton(
      c,
      'Change Details',
      () => setState(() => _editing = true),
    ),
  ];

  List<Widget> _form(PulpitColors c) => [
    churchFieldLabel(c, 'YOUR NAME'),
    churchTextField(
      c,
      _name,
      'First and last name',
      error: _nameError,
      maxLength: 120,
      capitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      onChanged: (_) => _clear(() => _nameError = null, _nameError),
    ),
    const SizedBox(height: 18),
    churchFieldLabel(c, 'CHURCH PHONE NUMBER'),
    churchTextField(
      c,
      _phone,
      '0801 234 5678',
      error: _phoneError,
      maxLength: 24,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumber],
      onChanged: (_) => _clear(() => _phoneError = null, _phoneError),
    ),
    const SizedBox(height: 6),
    Text(
      'Best if it’s the number on your website, page or signboard.',
      style: PulpitType.caption(c),
    ),
    const SizedBox(height: 18),
    churchFieldLabel(c, 'WEBSITE OR SOCIAL PAGE (OPTIONAL)'),
    churchTextField(
      c,
      _link,
      'facebook.com/gracechapel',
      error: _linkError,
      maxLength: 290,
      keyboardType: TextInputType.url,
      autocorrect: false,
      onChanged: (_) => _clear(() => _linkError = null, _linkError),
    ),
    const SizedBox(height: 18),
    churchFieldLabel(c, 'ANYTHING ELSE THAT HELPS (OPTIONAL)'),
    churchTextField(
      c,
      _note,
      'Your denomination’s office, or when to call',
      maxLines: 4,
      maxLength: 600,
      capitalization: TextCapitalization.sentences,
    ),
    const SizedBox(height: 18),
    Text(
      'Only PulpitFlow sees these details, to check your church.',
      style: PulpitType.label(c),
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
    const SizedBox(height: 22),
    churchPrimaryButton(c, 'Ask to Be Verified', _send, busy: _busy),
  ];

  void _clear(VoidCallback change, String? error) {
    if (error != null) setState(change);
  }
}
