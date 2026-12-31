import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/preview.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/onboarding_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../church/widgets/church_search.dart';
import '../../church/widgets/verified.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageController = PageController();
  int _currentPage = 0;
  bool _saving = false;

  // Welcome: preachers prepare and preach; members follow their church.
  String _accountType = 'preacher';
  bool get _member => _accountType == 'member';

  // Step 1
  final _nameCtrl = TextEditingController();
  String _ministryTitle = 'Pastor';

  // Step 2
  final _churchCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  String _denomination = 'Non-denominational';

  Church? _church; // members: the church they picked

  // Step 3
  String _translation = 'KJV';

  @override
  void dispose() {
    _pageController.dispose();
    _nameCtrl.dispose();
    _churchCtrl.dispose();
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  void _nextPage() {
    HapticFeedback.lightImpact();
    if (_currentPage < 3) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _prevPage() {
    HapticFeedback.lightImpact();
    if (_currentPage > 1) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _finish({bool skip = false}) async {
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();

    try {
      if (!skip) {
        final profileAsync = ref.read(profileProvider);
        final current = profileAsync.value;
        if (current != null) {
          final updated = current.copyWith(
            fullName: _nameCtrl.text.trim().isEmpty
                ? null
                : _nameCtrl.text.trim(),
            ministryTitle: _member ? 'Member' : _ministryTitle,
            accountType: _accountType,
            churchName: _member
                ? _church?.name
                : _churchCtrl.text.trim().isEmpty
                ? null
                : _churchCtrl.text.trim(),
            denomination: _member
                ? (_church?.denomination ?? current.denomination)
                : _denomination,
            city: _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
            country: _countryCtrl.text.trim().isEmpty
                ? null
                : _countryCtrl.text.trim(),
            defaultTranslation: _translation,
          );
          final synced = await ref
              .read(profileProvider.notifier)
              .updateProfile(updated);
          if (!synced && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Saved on this device, but couldn\'t reach the server — it will sync next time you\'re online.',
                ),
                duration: Duration(seconds: 4),
              ),
            );
          }
        }
        if (_member && _church != null) await _joinChurch(_church!);
      }

      // Mark onboarding done — router will redirect to '/'
      await ref.read(onboardingNotifierProvider).complete();
      // Preview builds let this page stay open by URL, so the router won't
      // leave it for us.
      if (kPulpitPreview && mounted) context.go('/');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _joinChurch(Church church) async {
    try {
      final name = _nameCtrl.text.trim();
      await churchService.join(church, displayName: name.isEmpty ? null : name);
      ref.invalidate(myChurchProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'We couldn’t join ${church.name} just now. You can join it '
            'later from Your Church.',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final colors = PulpitColors.of(theme);
    final palette = theme.palette;
    final step = _currentPage; // 0 = welcome, 1-3 = setup

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            // ── Top bar: mark, step, skip ─────────────────────────────
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
                child: Row(
                  children: [
                    if (step > 0)
                      Transform.translate(
                        offset: const Offset(-12, 0),
                        child: IconButton(
                          tooltip: 'Back',
                          onPressed: _saving
                              ? null
                              : step == 1
                              ? () => _pageController.previousPage(
                                  duration: const Duration(milliseconds: 400),
                                  curve: Curves.easeOutCubic,
                                )
                              : _prevPage,
                          icon: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 18,
                            color: colors.textPrimary,
                          ),
                        ),
                      )
                    else ...[
                      FlameMark(size: 22, palette: palette),
                      const SizedBox(width: 10),
                      Text(
                        'PulpitFlow',
                        style: PulpitFonts.display(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (step > 0)
                      Text(
                        'STEP $step OF 3',
                        style: PulpitType.eyebrow(colors.textSecondary),
                      ),
                    if (step > 0) const SizedBox(width: 4),
                    TextButton(
                      onPressed: _saving ? null : () => _finish(skip: true),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                      ),
                      child: Text(
                        step == 0 ? 'Skip for now' : 'Skip',
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Thin progress line for the three setup steps.
            AnimatedOpacity(
              opacity: step > 0 ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    for (var i = 1; i <= 3; i++) ...[
                      if (i > 1) const SizedBox(width: 6),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: 3,
                          decoration: BoxDecoration(
                            color: i <= step ? colors.accent : colors.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _currentPage = i),
                children: [
                  _StepWelcome(
                    colors: colors,
                    palette: palette,
                    onChoose: (type) {
                      setState(() => _accountType = type);
                      _nextPage();
                    },
                  ),
                  _StepPage(
                    colors: colors,
                    eyebrow: 'You',
                    title: 'What should we',
                    accent: 'call you?',
                    subtitle: _member
                        ? 'This is how your church family will see you.'
                        : 'This is how your sermons and profile are signed.',
                    button: _primaryBtn(colors, 'Continue', _nextPage),
                    children: [
                      _label(colors, 'YOUR NAME'),
                      _textField(
                        colors,
                        controller: _nameCtrl,
                        hint: 'e.g. Solomon Stephen',
                        autofill: AutofillHints.name,
                        capitalization: TextCapitalization.words,
                      ),
                      if (!_member) ...[
                        const SizedBox(height: 24),
                        _label(colors, 'HOW PEOPLE ADDRESS YOU'),
                        _choiceWrap(
                          colors,
                          options: kMinistryTitles,
                          selected: _ministryTitle,
                          onSelect: (v) => setState(() => _ministryTitle = v),
                        ),
                      ],
                    ],
                  ),
                  if (_member)
                    _StepPage(
                      colors: colors,
                      eyebrow: 'Your church',
                      title: 'Find your',
                      accent: 'church',
                      subtitle:
                          'Search by name or city, or type the six-letter '
                          'code your pastor shares.',
                      button: _primaryBtn(
                        colors,
                        _church == null
                            ? 'Skip for Now'
                            : 'Join ${_church!.name}',
                        _nextPage,
                      ),
                      children: [
                        ChurchSearch(
                          colors: colors,
                          selectedId: _church?.id,
                          actionLabel: 'Choose',
                          onPick: (c) => setState(
                            () => _church = _church?.id == c.id ? null : c,
                          ),
                        ),
                        if (_church?.verified == false) ...[
                          const SizedBox(height: 8),
                          UnverifiedNote(
                            colors: colors,
                            text:
                                'We haven’t verified this church. Join if '
                                'your pastor gave you its code or told you '
                                'about it.',
                          ),
                        ],
                      ],
                    )
                  else
                    _StepPage(
                      colors: colors,
                      eyebrow: 'Your church',
                      title: 'Where do you',
                      accent: 'serve?',
                      subtitle:
                          'Your church will matter more here soon: members will '
                          'be able to find it.',
                      button: _primaryBtn(colors, 'Continue', _nextPage),
                      children: [
                        _label(colors, 'CHURCH NAME'),
                        _textField(
                          colors,
                          controller: _churchCtrl,
                          hint: 'e.g. Grace Chapel',
                          autofill: AutofillHints.organizationName,
                          capitalization: TextCapitalization.words,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label(colors, 'CITY'),
                                  _textField(
                                    colors,
                                    controller: _cityCtrl,
                                    hint: 'Lagos',
                                    autofill: AutofillHints.addressCity,
                                    capitalization: TextCapitalization.words,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label(colors, 'COUNTRY'),
                                  _textField(
                                    colors,
                                    controller: _countryCtrl,
                                    hint: 'Nigeria',
                                    autofill: AutofillHints.countryName,
                                    capitalization: TextCapitalization.words,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        _label(colors, 'TRADITION'),
                        _choiceWrap(
                          colors,
                          options: kDenominations,
                          selected: _denomination,
                          onSelect: (v) => setState(() => _denomination = v),
                        ),
                      ],
                    ),
                  _StepPage(
                    colors: colors,
                    eyebrow: 'Your Bible',
                    title: 'Which Bible do you',
                    accent: _member ? 'read?' : 'preach from?',
                    subtitle: _member
                        ? 'Your Bible opens in this translation. You can '
                              'change it any time.'
                        : 'New sermons start in this translation. You can '
                              'change it for any passage.',
                    button: _primaryBtn(
                      colors,
                      _member ? 'Enter PulpitFlow' : 'Start Preparing',
                      _finish,
                      busy: _saving,
                    ),
                    children: [
                      for (final t in kOnboardingTranslations)
                        _translationRow(
                          colors,
                          code: t.$1,
                          name: t.$2,
                          note: t.$3,
                          selected: _translation == t.$1,
                          onTap: () => setState(() => _translation = t.$1),
                        ),
                    ],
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

// ── Welcome ──────────────────────────────────────────────────────────────────

class _StepWelcome extends StatelessWidget {
  const _StepWelcome({
    required this.colors,
    required this.palette,
    required this.onChoose,
  });

  final PulpitColors colors;
  final PulpitPalette palette;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final glow = LivingLight.tones(palette).glow;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        LivingLight(
          palette: palette,
          radius: 16,
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FOR THOSE WHO CARRY THE WORD',
                style: PulpitType.eyebrow(LivingLight.inkSoft),
              ),
              const SizedBox(height: 14),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'From the study\nto the '),
                    TextSpan(
                      text: 'pulpit',
                      style: PulpitFonts.scripture(
                        fontSize: 40,
                        fontStyle: FontStyle.italic,
                        color: glow,
                      ),
                    ),
                  ],
                ),
                style: PulpitFonts.display(
                  fontSize: 40,
                  fontWeight: FontWeight.w300,
                  height: 1.06,
                  letterSpacing: -1,
                  color: LivingLight.ink,
                ),
              ),
              const SizedBox(height: 22),
              Container(
                height: 1,
                color: LivingLight.ink.withValues(alpha: 0.15),
              ),
              const SizedBox(height: 16),
              Text(
                '“Preach the word; be instant in season, out of season.”',
                style: PulpitFonts.scripture(
                  fontSize: 17,
                  height: 1.45,
                  color: LivingLight.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '2 TIMOTHY 4:2 · KJV',
                style: PulpitType.eyebrow(LivingLight.inkSoft),
              ),
            ],
          ),
        ).animate().fadeIn(duration: 500.ms),
        const SizedBox(height: 28),
        Text(
          'HOW WILL YOU USE PULPITFLOW?',
          style: PulpitType.eyebrow(colors.textSecondary),
        ),
        const SizedBox(height: 12),
        _roleCard(
          colors,
          title: 'I preach',
          body:
              'Prepare messages, preach with your notes and scripture, '
              'study the Hebrew and Greek, and set up your church.',
          onTap: () => onChoose('preacher'),
        ).animate().fadeIn(delay: 200.ms, duration: 400.ms),
        const SizedBox(height: 10),
        _roleCard(
          colors,
          title: 'I’m a church member',
          body:
              'Find your church, follow its sermons, and read the Bible '
              'with your church family.',
          onTap: () => onChoose('member'),
        ).animate().fadeIn(delay: 290.ms, duration: 400.ms),
        const SizedBox(height: 14),
        Text(
          'Three short questions. You can change any answer later in Settings.',
          textAlign: TextAlign.center,
          style: PulpitType.caption(colors),
        ),
      ],
    );
  }

  Widget _roleCard(
    PulpitColors colors, {
    required String title,
    required String body,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: PulpitFonts.display(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(body, style: PulpitType.label(colors)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  PhosphorIconsLight.arrowRight,
                  size: 20,
                  color: colors.accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── One setup step ───────────────────────────────────────────────────────────

class _StepPage extends StatelessWidget {
  const _StepPage({
    required this.colors,
    required this.eyebrow,
    required this.title,
    required this.accent,
    required this.subtitle,
    required this.children,
    required this.button,
  });

  final PulpitColors colors;
  final String eyebrow;
  final String title;
  final String accent;
  final String subtitle;
  final List<Widget> children;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(20, 24, 20, 32 + inset),
      children: [
        Text(eyebrow.toUpperCase(), style: PulpitType.eyebrow(colors.accent)),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$title '),
              TextSpan(
                text: accent,
                style: PulpitType.accentItalic(colors, size: 34),
              ),
            ],
          ),
          style: PulpitType.headline(colors, size: 34),
        ),
        const SizedBox(height: 10),
        Text(subtitle, style: PulpitType.label(colors)),
        const SizedBox(height: 28),
        ...children,
        const SizedBox(height: 32),
        button,
      ],
    );
  }
}

// ── Shared pieces ────────────────────────────────────────────────────────────

const kMinistryTitles = [
  'Pastor',
  'Bishop',
  'Reverend',
  'Elder',
  'Evangelist',
  'Apostle',
  'Prophet',
  'Deacon',
  'Minister',
  'Chaplain',
];

const kDenominations = [
  'Non-denominational',
  'Baptist',
  'Pentecostal',
  'Methodist',
  'Presbyterian',
  'Anglican',
  'Catholic',
  'Lutheran',
  'Reformed',
  'Assemblies of God',
  'Church of God',
  'Seventh-day Adventist',
  'Other',
];

const kOnboardingTranslations = [
  ('KJV', 'King James Version', 'The classic, and in the public domain'),
  ('NKJV', 'New King James Version', 'KJV in modern English'),
  ('NIV', 'New International Version', 'Clear and contemporary'),
  ('ESV', 'English Standard Version', 'Word for word'),
  ('NLT', 'New Living Translation', 'Easy to read aloud'),
  ('AMP', 'Amplified Bible', 'Expanded meanings'),
];

Color _cream(PulpitColors c) =>
    c.isDark ? const Color(0xFFF1EBDF) : c.textPrimary;
Color _ink(PulpitColors c) => c.isDark ? const Color(0xFF17130C) : c.background;

Widget _label(PulpitColors colors, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Text(text, style: PulpitType.eyebrow(colors.textSecondary)),
);

Widget _textField(
  PulpitColors colors, {
  required TextEditingController controller,
  required String hint,
  String? autofill,
  TextCapitalization capitalization = TextCapitalization.none,
}) {
  return TextField(
    controller: controller,
    textCapitalization: capitalization,
    autofillHints: autofill == null ? null : [autofill],
    textInputAction: TextInputAction.next,
    style: PulpitFonts.inter(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: colors.textPrimary,
    ),
    decoration: InputDecoration(
      hintText: '$hint…',
      hintStyle: PulpitFonts.inter(fontSize: 16, color: colors.textSecondary),
      filled: true,
      fillColor: colors.card,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.accent, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
  );
}

Widget _choiceWrap(
  PulpitColors colors, {
  required List<String> options,
  required String selected,
  required ValueChanged<String> onSelect,
}) {
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final o in options)
        Semantics(
          button: true,
          selected: o == selected,
          child: Material(
            color: o == selected ? _cream(colors) : colors.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: o == selected ? _cream(colors) : colors.border,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(o);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Text(
                  o,
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: o == selected ? _ink(colors) : colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

Widget _translationRow(
  PulpitColors colors, {
  required String code,
  required String name,
  required String note,
  required bool selected,
  required VoidCallback onTap,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.accent : colors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    code,
                    style: PulpitFonts.scripture(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.accent : colors.textPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(note, style: PulpitType.caption(colors)),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? PhosphorIconsFill.checkCircle
                      : PhosphorIconsLight.circle,
                  size: 22,
                  color: selected ? colors.accent : colors.border,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _primaryBtn(
  PulpitColors colors,
  String label,
  VoidCallback onTap, {
  bool busy = false,
}) {
  return FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: _cream(colors),
      foregroundColor: _ink(colors),
      disabledBackgroundColor: _cream(colors).withValues(alpha: 0.6),
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: PulpitFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    onPressed: busy
        ? null
        : () {
            HapticFeedback.lightImpact();
            onTap();
          },
    child: busy
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _ink(colors),
            ),
          )
        : Text(label),
  );
}
