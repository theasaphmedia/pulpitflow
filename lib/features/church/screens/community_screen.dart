import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/community_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';

/// The groups inside the user's church. Leaders can add new ones.
class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key});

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
                eyebrow: 'Community',
                title: 'Your church',
                accent: 'family',
                subtitle: 'Join your church to talk with its people.',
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
    final leads = mine.role.leads;
    final groups = ref.watch(churchGroupsProvider(church.id));

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () => ref.refresh(churchGroupsProvider(church.id).future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Community · ${church.name}',
                title: 'Your church',
                accent: 'family',
                subtitle:
                    'Notices from your leaders, and room to pray, plan '
                    'and encourage one another.',
                onBack: back,
              ),
              const SizedBox(height: 16),
              ...groups.when(
                loading: () => const [
                  Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Groups didn’t load. Check your connection and pull '
                      'down to try again.',
                      style: PulpitType.label(c),
                    ),
                  ),
                ],
                data: (list) => [
                  for (final (i, g) in list.indexed) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 76),
                        child: Divider(height: 1, color: c.border),
                      ),
                    _GroupRow(
                      colors: c,
                      group: g,
                      onTap: () => context.push(
                        '/church/community/${Uri.encodeComponent(g.id)}',
                      ),
                      onLongPress: leads && i > 1
                          ? () => _confirmRemove(context, ref, c, church, g)
                          : null,
                    ),
                  ],
                  if (leads)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                      child: churchSecondaryButton(
                        c,
                        'Start a Group',
                        () => _addGroup(context, ref, c, church),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addGroup(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    Church church,
  ) async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NewGroupSheet(colors: c, church: church),
    );
    if (added == true) ref.invalidate(churchGroupsProvider(church.id));
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    PulpitColors c,
    Church church,
    ChurchGroup g,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Remove ${g.name}?'),
        content: const Text(
          'Its messages are deleted for everyone. This can’t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Group'),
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
      await communityService.removeGroup(g);
      ref.invalidate(churchGroupsProvider(church.id));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That group didn’t remove. Try again.')),
        );
      }
    }
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.colors,
    required this.group,
    required this.onTap,
    this.onLongPress,
  });

  final PulpitColors colors;
  final ChurchGroup group;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final g = group;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                g.announcements
                    ? PhosphorIconsLight.megaphoneSimple
                    : PhosphorIconsLight.chatsCircle,
                size: 22,
                color: c.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitFonts.display(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    g.announcements
                        ? 'Leaders post · everyone reads'
                        : (g.about?.trim().isNotEmpty == true
                              ? g.about!.trim()
                              : 'Everyone can post'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PulpitType.caption(c),
                  ),
                ],
              ),
            ),
            Icon(
              PhosphorIconsLight.caretRight,
              size: 16,
              color: c.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _NewGroupSheet extends StatefulWidget {
  const _NewGroupSheet({required this.colors, required this.church});

  final PulpitColors colors;
  final Church church;

  @override
  State<_NewGroupSheet> createState() => _NewGroupSheetState();
}

class _NewGroupSheetState extends State<_NewGroupSheet> {
  final _name = TextEditingController();
  final _about = TextEditingController();
  bool _leadersOnly = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2) {
      setState(
        () => _error = 'Give the group a name, like “Youth” or “Choir”.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await communityService.addGroup(
        churchId: widget.church.id,
        name: _name.text,
        about: _about.text,
        announcements: _leadersOnly,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'That group didn’t save. Check your connection and try '
              'again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
              'Start a group',
              style: PulpitFonts.display(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Everyone at ${widget.church.name} can see and join it.',
              style: PulpitFonts.inter(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 20),
            churchFieldLabel(c, 'NAME'),
            churchTextField(
              c,
              _name,
              'Youth, Choir, Ushers',
              error: _error,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              capitalization: TextCapitalization.words,
              maxLength: 60,
            ),
            const SizedBox(height: 16),
            churchFieldLabel(c, 'WHAT IT’S FOR (OPTIONAL)'),
            churchTextField(
              c,
              _about,
              'Rehearsals, song lists and lifts',
              capitalization: TextCapitalization.sentences,
              maxLength: 200,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _leadersOnly,
              onChanged: (v) => setState(() => _leadersOnly = v),
              title: Text(
                'Only leaders post',
                style: PulpitFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              subtitle: Text(
                'For notices. Members read but can’t reply.',
                style: PulpitFonts.inter(
                  fontSize: 12.5,
                  color: c.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            churchPrimaryButton(c, 'Start Group', _save, busy: _saving),
          ],
        ),
      ),
    );
  }
}
