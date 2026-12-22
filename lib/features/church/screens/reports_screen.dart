import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/services/clip_service.dart';
import '../../../data/services/community_service.dart';
import '../../../data/services/safety_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';

/// Posts members have reported, for the lead pastor and preachers to settle.
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mine = ref.watch(myChurchProvider).value;
    final leads = mine?.role.leads ?? false;
    final reports = leads ? ref.watch(reportsProvider(mine!.church.id)) : null;

    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Text(text, style: PulpitType.label(c)),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: mine == null
                  ? 'Reports'
                  : 'Reports · ${mine.church.name}',
              title: 'Keep your church',
              accent: 'safe',
              subtitle:
                  'Posts your members have reported. Look at each one soon, '
                  'within a day if you can.',
              onBack: () =>
                  context.canPop() ? context.pop() : context.go('/church'),
            ),
            if (reports == null)
              note('Only your church’s leaders can see reports.')
            else
              reports.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Reports didn’t load. Check your connection.',
                        style: PulpitType.label(c),
                      ),
                      const SizedBox(height: 14),
                      churchSecondaryButton(
                        c,
                        'Try Again',
                        () => ref.invalidate(reportsProvider(mine!.church.id)),
                      ),
                    ],
                  ),
                ),
                data: (list) => list.isEmpty
                    ? note('Nothing to review.')
                    : Column(
                        children: [
                          for (final r in list)
                            _ReportCard(
                              key: ValueKey(r.contentId),
                              colors: c,
                              report: r,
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

class _ReportCard extends ConsumerStatefulWidget {
  const _ReportCard({super.key, required this.colors, required this.report});

  final PulpitColors colors;
  final ReportedPost report;

  @override
  ConsumerState<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends ConsumerState<_ReportCard> {
  bool _busy = false;

  ReportedPost get r => widget.report;
  bool get _clip => r.kind == ReportKind.clip;

  Future<void> _settle({required bool remove}) async {
    final c = widget.colors;
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: c.surface,
          title: Text(_clip ? 'Remove this clip?' : 'Remove this message?'),
          content: const Text(
            'It’s deleted for everyone in the church. This can’t be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Remove', style: TextStyle(color: c.error)),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      if (remove) {
        if (_clip) {
          final clip = await clipService.byId(r.churchId, r.contentId);
          if (clip != null) await clipService.delete(clip);
          ref.invalidate(clipsProvider(r.churchId));
        } else {
          await communityService.deleteById(r.contentId);
        }
      }
      await safetyService.settle(r, removed: remove);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(remove ? 'Removed' : 'Kept in place')),
        );
      }
      ref.invalidate(reportsProvider(r.churchId));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'That didn’t go through. Check your connection and try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final when = DateFormat.MMMd(
      Localizations.localeOf(context).toString(),
    ).add_jm().format(r.latest);
    final text = (r.excerpt ?? '').trim();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_clip ? 'CLIP' : 'MESSAGE'} · ${r.count} '
              '${r.count == 1 ? 'REPORT' : 'REPORTS'} · ${when.toUpperCase()}',
              style: PulpitType.eyebrow(c.textSecondary),
            ),
            const SizedBox(height: 10),
            Text(
              r.authorName,
              style: PulpitFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              text.isEmpty ? 'A clip with no caption' : text,
              style: PulpitFonts.inter(
                fontSize: 15.5,
                height: 1.5,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Reported as: ${r.reasons.map((x) => x.label).join('; ')}',
              style: PulpitFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.45,
                color: c.textSecondary,
              ),
            ),
            for (final n in r.notes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '“$n”',
                  style: PulpitFonts.inter(
                    fontSize: 13.5,
                    height: 1.45,
                    color: c.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            if (_clip) ...[
              churchSecondaryButton(
                c,
                'Watch Clip',
                () => context.push(
                  '/church/clips?clip=${Uri.encodeComponent(r.contentId)}',
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: churchSecondaryButton(
                    c,
                    'Keep It',
                    _busy ? () {} : () => _settle(remove: false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: churchPrimaryButton(
                    c,
                    'Remove',
                    () => _settle(remove: true),
                    busy: _busy,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
