import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/share_origin.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/models/verification_model.dart';
import '../../../data/services/church_service.dart';
import '../../../data/services/live_service.dart';
import '../../../data/services/location_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_switcher.dart';
import '../widgets/live_now_card.dart';
import '../widgets/church_ui.dart';
import '../widgets/verified.dart';
import 'church_plan_screen.dart';

/// Your church: who it is, how to invite people, and its team.
class ChurchHubScreen extends ConsumerWidget {
  const ChurchHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final colors = PulpitColors.of(theme);
    final palette = theme.palette;
    final mine = ref.watch(myChurchProvider);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: mine.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.accent,
            ),
          ),
          error: (_, _) => _Unavailable(colors: colors),
          data: (m) => m == null
              ? _NoChurch(colors: colors, palette: palette)
              : _Hub(colors: colors, palette: palette, mine: m),
        ),
      ),
    );
  }
}

void _back(BuildContext context) {
  HapticFeedback.lightImpact();
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/');
  }
}

// ── No church yet ────────────────────────────────────────────────────────────

class _NoChurch extends ConsumerWidget {
  const _NoChurch({required this.colors, required this.palette});

  final PulpitColors colors;
  final PulpitPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(profileProvider).value?.isMember ?? false;
    final glow = LivingLight.tones(palette).glow;
    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        PulpitPageHeader(
          colors: colors,
          eyebrow: 'Your church',
          title: member ? 'Find your' : 'Bring your church',
          accent: member ? 'church family' : 'with you',
          subtitle: member
              ? 'Join your church to follow its sermons and its people.'
              : 'Set up your church so members can find it, follow your '
                    'sermons and stay close through the week.',
          onBack: () => _back(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: LivingLight(
            palette: palette,
            radius: 16,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'HOW IT WORKS',
                  style: PulpitType.eyebrow(LivingLight.inkSoft),
                ),
                const SizedBox(height: 14),
                for (final (i, line) in [
                  member
                      ? 'Search for your church, or type the code your pastor shares.'
                      : 'Set up your church in a minute: its name, place and service times.',
                  member
                      ? 'Join, and your church appears here.'
                      : 'Share its six-letter code from the pulpit or the church group.',
                  member
                      ? 'Sermons, live listening and church life follow as they arrive.'
                      : 'Members join with the code, and you choose who is on the team.',
                ].indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 34,
                          child: Text(
                            '0${i + 1}',
                            style: PulpitFonts.display(
                              fontSize: 20,
                              fontWeight: FontWeight.w300,
                              height: 1.2,
                              color: glow,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            line,
                            style: PulpitFonts.inter(
                              fontSize: 15,
                              height: 1.5,
                              color: LivingLight.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (member)
                churchPrimaryButton(
                  colors,
                  'Find My Church',
                  () => context.push('/church/find'),
                )
              else ...[
                churchPrimaryButton(
                  colors,
                  'Set Up My Church',
                  () => context.push('/church/setup'),
                ),
                const SizedBox(height: 10),
                churchSecondaryButton(
                  colors,
                  'Join an Existing Church',
                  () => context.push('/church/find'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ── Couldn't load ────────────────────────────────────────────────────────────

class _Unavailable extends ConsumerWidget {
  const _Unavailable({required this.colors});
  final PulpitColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      children: [
        PulpitPageHeader(
          colors: colors,
          eyebrow: 'Your church',
          title: 'Your church isn’t',
          accent: 'loading',
          subtitle:
              'We couldn’t reach your church’s page. Check your connection, '
              'then try again.',
          onBack: () => _back(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: churchPrimaryButton(
            colors,
            'Try Again',
            () => ref.read(myChurchProvider.notifier).refresh(),
          ),
        ),
      ],
    );
  }
}

// ── The hub ──────────────────────────────────────────────────────────────────

class _Hub extends ConsumerWidget {
  const _Hub({required this.colors, required this.palette, required this.mine});

  final PulpitColors colors;
  final PulpitPalette palette;
  final MyChurch mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final church = mine.church;
    final members = ref.watch(churchMembersProvider(church.id));
    final live = ref.watch(churchLiveProvider).value;
    final t = BlockTones.of(palette);
    final glow = LivingLight.tones(palette).glow;
    final branches = ref.watch(branchInfoProvider).value;
    final plan = mine.role.leads
        ? ref.watch(churchPlanProvider(church.id)).value
        : null;
    final details = [
      if (church.place.isNotEmpty) church.place,
      if (church.denomination?.isNotEmpty == true) church.denomination!,
    ].join(' · ');

    return RefreshIndicator(
      color: colors.accent,
      onRefresh: () {
        ref.invalidate(reportsProvider);
        ref.invalidate(verificationProvider);
        ref.invalidate(branchInfoProvider);
        ref.invalidate(churchPlanProvider);
        return ref.read(myChurchProvider.notifier).refresh();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => _back(context),
                    icon: Icon(
                      PhosphorIconsLight.caretLeft,
                      size: 22,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'YOUR CHURCH · ${mine.role.label.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitType.eyebrow(colors.textSecondary),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Switch church',
                    onPressed: () => showChurchSwitcher(
                      context,
                      ref,
                      colors,
                      mine,
                      member: ref.read(profileProvider).value?.isMember ?? false,
                    ),
                    icon: Icon(
                      PhosphorIconsLight.arrowsLeftRight,
                      size: 22,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (mine.role.leads)
                    IconButton(
                      tooltip: 'Edit church details',
                      onPressed: () => context.push('/church/setup?edit=1'),
                      icon: Icon(
                        PhosphorIconsLight.pencilSimple,
                        size: 22,
                        color: colors.textPrimary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (live != null && live.startedBy != liveService.uid)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: LiveNowCard(
                colors: colors,
                live: live,
                churchName: church.name,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: LivingLight(
              palette: palette,
              radius: 16,
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (details.isNotEmpty)
                    Text(
                      details.toUpperCase(),
                      style: PulpitType.eyebrow(LivingLight.inkSoft),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    church.name,
                    style: PulpitFonts.display(
                      fontSize: 34,
                      fontWeight: FontWeight.w300,
                      height: 1.08,
                      letterSpacing: -0.6,
                      color: LivingLight.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (church.verified)
                    VerifiedBadge(color: glow)
                  else
                    Text(
                      'Not verified yet',
                      style: PulpitFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: LivingLight.inkSoft,
                      ),
                    ),
                  if (branches?.main case final main?) ...[
                    const SizedBox(height: 6),
                    Text(
                      'A branch of ${main.name}',
                      style: PulpitFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: LivingLight.ink,
                      ),
                    ),
                  ],
                  if (church.about?.isNotEmpty == true) ...[
                    const SizedBox(height: 14),
                    Text(
                      church.about!,
                      style: PulpitFonts.scripture(
                        fontSize: 17,
                        height: 1.5,
                        color: LivingLight.ink,
                      ),
                    ),
                  ],
                  if (church.serviceTimes?.isNotEmpty == true) ...[
                    const SizedBox(height: 16),
                    Container(
                      height: 1,
                      color: LivingLight.ink.withValues(alpha: 0.15),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'WHEN WE GATHER',
                      style: PulpitType.eyebrow(LivingLight.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      church.serviceTimes!,
                      style: PulpitFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                        color: glow,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (mine.role == ChurchRole.owner && !church.verified)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: _HubTile(
                colors: colors,
                icon: PhosphorIconsLight.sealCheck,
                title: 'Get Verified',
                body: switch (ref
                    .watch(verificationProvider(church.id))
                    .value
                    ?.status) {
                  VerificationStatus.pending => 'We’re checking your church',
                  VerificationStatus.declined => 'We need something from you',
                  VerificationStatus.changed => 'Your details need a new check',
                  _ => 'Show people it’s really you',
                },
                onTap: () => context.push('/church/verify'),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: _HubTile(
                    colors: colors,
                    icon: PhosphorIconsLight.bookmarkSimple,
                    title: 'Plans',
                    body: 'Daily readings',
                    onTap: () => context.push('/church/plans'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _HubTile(
                    colors: colors,
                    icon: PhosphorIconsLight.calendarBlank,
                    title: 'Events',
                    body: 'Save your place',
                    onTap: () => context.push('/church/events'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: _HubTile(
                    colors: colors,
                    icon: PhosphorIconsLight.chatsCircle,
                    title: 'Community',
                    body: 'Notices and groups',
                    onTap: () => context.push('/church/community'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _HubTile(
                    colors: colors,
                    icon: PhosphorIconsLight.handHeart,
                    title: 'Give',
                    body: 'Tithes and offerings',
                    onTap: () => context.push('/church/give'),
                  ),
                ),
              ],
            ),
          ),
          for (final row in _pairs([
            _HubTile(
              colors: colors,
              icon: PhosphorIconsLight.filmStrip,
              title: 'Clips',
              body: 'Sermon moments',
              onTap: () => context.push('/church/clips'),
            ),
            if (mine.role.leads || branches?.linked == true)
              _HubTile(
                colors: colors,
                icon: PhosphorIconsLight.treeStructure,
                title: 'Branches',
                body: switch (branches) {
                  final b? when b.requests.isNotEmpty =>
                    b.requests.length == 1
                        ? '1 church is asking'
                        : '${b.requests.length} churches are asking',
                  final b? when b.branches.isNotEmpty =>
                    b.branches.length == 1
                        ? '1 branch'
                        : '${b.branches.length} branches',
                  final b? when b.main != null => 'Your main church',
                  _ => 'Your other churches',
                },
                onTap: () => context.push('/church/branches'),
              ),
            if (mine.role.leads) ...[
              _HubTile(
                colors: colors,
                icon: PhosphorIconsLight.receipt,
                title: 'Church Plan',
                body: plan == null
                    ? 'What’s switched on'
                    : planLine(plan, DateTime.now()),
                onTap: () => context.push('/church/plan'),
              ),
              _HubTile(
                colors: colors,
                icon: PhosphorIconsLight.flag,
                title: 'Reports',
                body: switch (ref
                    .watch(reportsProvider(church.id))
                    .value
                    ?.length) {
                  null => 'Reported posts',
                  0 => 'Nothing to review',
                  1 => '1 post to review',
                  final n => '$n posts to review',
                },
                onTap: () => context.push('/church/reports'),
              ),
              if (!church.onMap && locationService.supported)
                _HubTile(
                  colors: colors,
                  icon: PhosphorIconsLight.mapPin,
                  title: 'Put Your Church on the Map',
                  body: 'So people nearby can find it',
                  onTap: () => context.push('/church/setup?edit=1'),
                ),
            ],
          ]))
            row,
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: _InviteBlock(church: church, tones: t),
          ),
          const SizedBox(height: 28),
          members.when(
            loading: () => const SizedBox(height: 40),
            error: (_, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'We couldn’t load your church’s people. Pull down to try again.',
                style: PulpitType.label(colors),
              ),
            ),
            data: (people) => _People(
              colors: colors,
              people: people,
              canManage: mine.role == ChurchRole.owner,
              total: church.memberCount ?? people.length,
            ),
          ),
          if (mine.role != ChurchRole.owner)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Center(
                child: TextButton(
                  onPressed: () => _confirmLeave(context, ref, church),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                  ),
                  child: Text(
                    'Leave ${church.name}',
                    style: PulpitFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Tiles two to a row, the last on its own when they're odd.
  List<Widget> _pairs(List<Widget> tiles) => [
    for (var i = 0; i < tiles.length; i += 2)
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: i + 1 == tiles.length
            ? tiles[i]
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: tiles[i]),
                    const SizedBox(width: 12),
                    Expanded(child: tiles[i + 1]),
                  ],
                ),
              ),
      ),
  ];

  Future<void> _confirmLeave(
    BuildContext context,
    WidgetRef ref,
    Church church,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Leave ${church.name}?',
          style: PulpitFonts.display(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
        content: Text(
          'You can join again any time with its code.',
          style: PulpitType.label(colors),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: colors.error),
            child: const Text('Leave Church'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await churchService.leave(church.id);
      await ref.read(myChurchProvider.notifier).refresh();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('We couldn’t leave just now. Try again in a moment.'),
        ),
      );
    }
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.colors,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final PulpitColors colors;
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Semantics(
      button: true,
      label: '$title. $body',
      excludeSemantics: true,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 24, color: c.accent),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: PulpitFonts.display(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.caption(c),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteBlock extends StatelessWidget {
  const _InviteBlock({required this.church, required this.tones});

  final Church church;
  final BlockTones tones;

  @override
  Widget build(BuildContext context) {
    final t = tones;
    final message =
        'Join ${church.name} on PulpitFlow. Open the app, tap Find My '
        'Church and enter the code ${church.joinCode}.';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.block,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'INVITE YOUR CHURCH',
              style: PulpitType.eyebrow(t.onBlock),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: BoxDecoration(
              color: t.tile,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: 'Church code ${church.joinCode.split('').join(' ')}',
                  child: ExcludeSemantics(
                    child: Text(
                      church.joinCode,
                      style: PulpitFonts.display(
                        fontSize: 36,
                        fontWeight: FontWeight.w300,
                        letterSpacing: 8,
                        color: t.tileText,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Members type this code in PulpitFlow to join.',
                  style: PulpitFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: t.tileSoft,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _blockButton(
                        t,
                        PhosphorIconsLight.copy,
                        'Copy',
                        () {
                          HapticFeedback.selectionClick();
                          Clipboard.setData(
                            ClipboardData(text: church.joinCode),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Church code copied')),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _blockButton(
                        t,
                        PhosphorIconsLight.shareNetwork,
                        'Share',
                        () {
                          HapticFeedback.selectionClick();
                          SharePlus.instance.share(
                            ShareParams(
                              sharePositionOrigin: shareOrigin(),
                              text: message,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _blockButton(
    BlockTones t,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: t.tileText,
        minimumSize: const Size.fromHeight(44),
        side: BorderSide(color: t.tileSoft.withValues(alpha: 0.4)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: PulpitFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _People extends ConsumerWidget {
  const _People({
    required this.colors,
    required this.people,
    required this.canManage,
    required this.total,
  });

  final PulpitColors colors;
  final List<ChurchMember> people;
  final bool canManage;
  final int total;

  static const _shown = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = people.where((p) => p.role != ChurchRole.member).toList();
    final congregation = people
        .where((p) => p.role == ChurchRole.member)
        .toList();
    // [total] counts everyone, the team included.
    final memberTotal = (total - team.length) < congregation.length
        ? congregation.length
        : total - team.length;
    final rest = memberTotal - congregation.length.clamp(0, _shown);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('THE TEAM', style: PulpitType.eyebrow(colors.accent)),
          const SizedBox(height: 4),
          for (final p in team) _row(context, ref, p),
          const SizedBox(height: 22),
          Text(
            memberTotal == 1
                ? 'MEMBERS · 1 PERSON'
                : 'MEMBERS · $memberTotal PEOPLE',
            style: PulpitType.eyebrow(colors.accent),
          ),
          const SizedBox(height: 4),
          if (congregation.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No members yet. Share the code above and they’ll appear here.',
                style: PulpitType.label(colors),
              ),
            )
          else ...[
            for (final p in congregation.take(_shown)) _row(context, ref, p),
            if (rest > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  rest == 1 ? 'and 1 more' : 'and $rest more',
                  style: PulpitType.caption(colors),
                ),
              ),
          ],
          if (canManage) ...[
            const SizedBox(height: 14),
            Text(
              'Tap a person to make them a preacher or part of the media team.',
              style: PulpitType.caption(colors),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, ChurchMember p) {
    final manageable = canManage && p.role != ChurchRole.owner;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: manageable ? () => _pickRole(context, ref, p) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            PersonInitial(colors: colors, name: p.name),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PulpitFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (p.role != ChurchRole.member)
              Text(
                p.role.label.toUpperCase(),
                style: PulpitType.eyebrow(colors.textSecondary),
              ),
            if (manageable) ...[
              const SizedBox(width: 6),
              Icon(
                PhosphorIconsLight.caretRight,
                size: 14,
                color: colors.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pickRole(
    BuildContext context,
    WidgetRef ref,
    ChurchMember p,
  ) async {
    HapticFeedback.selectionClick();
    final role = await showModalBottomSheet<ChurchRole>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.name,
                style: PulpitFonts.display(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose their place on the team.',
                style: PulpitType.label(colors),
              ),
              const SizedBox(height: 12),
              for (final (r, note) in const [
                (ChurchRole.preacher, 'Can edit the church and preach to it.'),
                (ChurchRole.media, 'Runs the screens during the service.'),
                (ChurchRole.member, 'Part of the congregation.'),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => Navigator.pop(ctx, r),
                  title: Text(
                    r.label,
                    style: PulpitFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  subtitle: Text(note, style: PulpitType.caption(colors)),
                  trailing: p.role == r
                      ? Icon(
                          PhosphorIconsFill.checkCircle,
                          color: colors.accent,
                        )
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
    if (role == null || role == p.role) return;
    try {
      await churchService.setRole(p, role);
      ref.invalidate(churchMembersProvider(p.churchId));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('We couldn’t change their role. Try again.'),
        ),
      );
    }
  }
}
