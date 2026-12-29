import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/verification_model.dart';
import '../../../data/services/church_service.dart';
import '../../../data/services/location_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/map_spot.dart';

/// Set up a church, or edit its details ([editing]).
class ChurchSetupScreen extends ConsumerStatefulWidget {
  const ChurchSetupScreen({super.key, this.editing = false});

  final bool editing;

  @override
  ConsumerState<ChurchSetupScreen> createState() => _ChurchSetupScreenState();
}

class _ChurchSetupScreenState extends ConsumerState<ChurchSetupScreen> {
  final _name = TextEditingController();
  final _city = TextEditingController();
  final _country = TextEditingController();
  final _about = TextEditingController();
  final _times = TextEditingController();
  String? _denomination;
  bool _saving = false;
  String? _nameError;
  String? _error;

  static const _traditions = [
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

  @override
  void initState() {
    super.initState();
    final church = widget.editing
        ? ref.read(myChurchProvider).value?.church
        : null;
    if (church != null) {
      _name.text = church.name;
      _city.text = church.city ?? '';
      _country.text = church.country ?? '';
      _about.text = church.about ?? '';
      _times.text = church.serviceTimes ?? '';
      _denomination = church.denomination;
    } else {
      final p = ref.read(profileProvider).value;
      _name.text = p?.churchName ?? '';
      _city.text = p?.city ?? '';
      _country.text = p?.country ?? '';
      _denomination = p?.denomination;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _city, _country, _about, _times]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) {
      setState(() => _nameError = 'Enter your church’s name.');
      return;
    }
    if (nameHasTick(name)) {
      setState(() => _nameError = 'Take the tick out of the name.');
      return;
    }
    final before = widget.editing
        ? ref.read(myChurchProvider).value?.church
        : null;
    if (before != null &&
        before.verified &&
        changesIdentity(
          before,
          before.copyWith(
            name: name,
            city: _city.text.trim(),
            country: _country.text.trim(),
          ),
        )) {
      final ok = await _confirmLosingBadge();
      if (!ok || !mounted) return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _saving = true;
      _nameError = null;
      _error = null;
    });
    try {
      final existing = ref.read(myChurchProvider).value?.church;
      if (widget.editing && existing != null) {
        await churchService.update(
          existing.copyWith(
            name: name,
            city: _city.text.trim(),
            country: _country.text.trim(),
            denomination: _denomination,
            about: _about.text.trim(),
            serviceTimes: _times.text.trim(),
          ),
        );
      } else {
        await churchService.create(
          name: name,
          city: _city.text,
          country: _country.text,
          denomination: _denomination,
          about: _about.text,
          serviceTimes: _times.text,
        );
      }
      ref.invalidate(verificationProvider);
      await ref.read(myChurchProvider.notifier).refresh();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/church');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'We couldn’t save your church just now. Check your connection, '
            'then try again.';
      });
    }
  }

  Future<bool> _confirmLosingBadge() async {
    final c = PulpitColors.of(ref.read(themeProvider));
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: c.surface,
            title: Text(
              'Your badge will come off',
              style: PulpitType.title(c, size: 20),
            ),
            content: Text(
              'We verified your church under its current name and place. '
              'After this change, ask us to check it again.',
              style: PulpitType.label(c),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Go Back'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Anyway'),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PulpitColors.of(ref.watch(themeProvider));
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final mine = ref.watch(myChurchProvider).value;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: 40 + inset),
          children: [
            PulpitPageHeader(
              colors: colors,
              eyebrow: widget.editing ? 'Church details' : 'Set up your church',
              title: widget.editing ? 'Keep it' : 'Tell people about',
              accent: widget.editing ? 'current' : 'your church',
              subtitle: widget.editing
                  ? 'Changes show to everyone who has joined.'
                  : 'Members will see this when they search and when they join.',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(colors, 'CHURCH NAME'),
                  _field(
                    colors,
                    _name,
                    'e.g. Grace Chapel',
                    error: _nameError,
                    capitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label(colors, 'CITY'),
                            _field(
                              colors,
                              _city,
                              'Lagos',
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
                            _field(
                              colors,
                              _country,
                              'Nigeria',
                              capitalization: TextCapitalization.words,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _label(colors, 'WHEN YOU GATHER'),
                  _field(
                    colors,
                    _times,
                    'Sundays 8:00 and 10:30',
                    maxLength: 300,
                  ),
                  const SizedBox(height: 18),
                  _label(colors, 'ABOUT YOUR CHURCH'),
                  _field(
                    colors,
                    _about,
                    'A sentence or two members will recognise',
                    maxLines: 4,
                    maxLength: 1000,
                    capitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 18),
                  _label(colors, 'TRADITION'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final d in _traditions) _chip(colors, d)],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 18),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          color: colors.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  churchPrimaryButton(
                    colors,
                    widget.editing ? 'Save Changes' : 'Set Up My Church',
                    _save,
                    busy: _saving,
                  ),
                  if (widget.editing && mine != null && mine.role.leads) ...[
                    if (locationService.supported) ...[
                      const SizedBox(height: 32),
                      _label(colors, 'ON THE MAP'),
                      MapSpot(colors: colors, church: mine.church),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(PulpitColors c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: PulpitType.eyebrow(c.textSecondary)),
  );

  Widget _field(
    PulpitColors c,
    TextEditingController ctrl,
    String hint, {
    String? error,
    int maxLines = 1,
    int? maxLength,
    TextCapitalization capitalization = TextCapitalization.none,
  }) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      minLines: 1,
      maxLength: maxLength,
      textCapitalization: capitalization,
      onChanged: error == null
          ? null
          : (_) => setState(() => _nameError = null),
      style: PulpitFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: c.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: '$hint…',
        hintStyle: PulpitFonts.inter(fontSize: 16, color: c.textSecondary),
        errorText: error,
        counterText: '',
        filled: true,
        fillColor: c.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.error, width: 1.4),
        ),
      ),
    );
  }

  Widget _chip(PulpitColors c, String d) {
    final on = _denomination == d;
    final cream = c.isDark ? const Color(0xFFF1EBDF) : c.textPrimary;
    final ink = c.isDark ? const Color(0xFF17130C) : c.background;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? cream : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: on ? cream : c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _denomination = on ? null : d);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(
              d,
              style: PulpitFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: on ? ink : c.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
