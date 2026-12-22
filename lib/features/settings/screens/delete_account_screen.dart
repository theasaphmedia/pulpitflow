import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/preview.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/account_service.dart';
import '../../../data/services/community_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/erase_device.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../church/widgets/church_ui.dart';
import '../../export/services/sermon_backup_service.dart';

/// Deletes the account for good. A lead pastor first decides what happens
/// to the church, so its people never lose it by surprise.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();
  String? _successor;
  bool _deleteChurch = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    try {
      await SermonBackupService.exportBackup(
        ref.read(sermonProvider).value ?? const [],
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The backup didn’t export. Try again.');
      }
    }
  }

  Future<void> _delete({required bool mustChoose}) async {
    if (mustChoose && _successor == null && !_deleteChurch) {
      setState(() => _error = 'Choose what happens to your church first.');
      return;
    }
    if (_confirm.text.trim().toUpperCase() != 'DELETE') {
      setState(() => _error = 'Type DELETE in the box to confirm.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    // Signing out replaces this screen, so hold what the rest needs.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      await accountService.delete(
        successorId: _successor,
        deleteChurch: _deleteChurch,
      );
    } on AccountError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    if (!kPulpitPreview) await eraseDevice(container);
    router.go('/auth');
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account is deleted')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final church = ref.watch(myChurchProvider);
    final mine = church.value;
    final owns = mine?.role == ChurchRole.owner;
    final people = owns
        ? ref.watch(churchMembersProvider(mine!.church.id))
        : null;
    final me = communityService.uid;
    final others = [
      for (final m in people?.value ?? const <ChurchMember>[])
        if (m.userId != me && m.role != ChurchRole.owner) m,
    ]..sort((a, b) => a.role.index.compareTo(b.role.index));
    final checking = church.isLoading || (people?.isLoading ?? false);

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            PulpitPageHeader(
              colors: c,
              eyebrow: 'Settings',
              title: 'Delete your',
              accent: 'account',
              subtitle: 'This happens straight away and can’t be undone.',
              onBack: () =>
                  context.canPop() ? context.pop() : context.go('/settings'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'WHAT’S DELETED',
                    style: PulpitType.eyebrow(c.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  for (final line in [
                    'Your sign-in and profile',
                    'Every sermon and Bible highlight, in the cloud and on '
                        'this device',
                    'Your ideas and settings on this device',
                    'Your church messages and any clips you posted',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Icon(
                              PhosphorIconsLight.minus,
                              size: 16,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              line,
                              style: PulpitFonts.inter(
                                fontSize: 15,
                                height: 1.45,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  churchSecondaryButton(c, 'Export My Sermons First', _export),
                  if (others.isNotEmpty) ..._churchChoice(c, mine!, others),
                  const SizedBox(height: 28),
                  churchFieldLabel(c, 'TYPE DELETE TO CONFIRM'),
                  churchTextField(
                    c,
                    _confirm,
                    'DELETE',
                    capitalization: TextCapitalization.characters,
                    autocorrect: false,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: PulpitFonts.inter(
                          fontSize: 14,
                          height: 1.45,
                          color: c.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.error,
                      foregroundColor: c.isDark
                          ? const Color(0xFF17130C)
                          : Colors.white,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: PulpitFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _busy || checking
                        ? null
                        : () => _delete(mustChoose: others.isNotEmpty),
                    child: Text(
                      _busy
                          ? 'Deleting…'
                          : checking
                          ? 'Checking your church…'
                          : 'Delete My Account',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _churchChoice(
    PulpitColors c,
    MyChurch mine,
    List<ChurchMember> others,
  ) => [
    const SizedBox(height: 28),
    Text(
      'WHO TAKES OVER ${mine.church.name.toUpperCase()}?',
      style: PulpitType.eyebrow(c.textSecondary),
    ),
    const SizedBox(height: 6),
    Text(
      'They become lead pastor in PulpitFlow, and can change the giving '
      'details. Members, groups and other people’s clips stay as they are.',
      style: PulpitType.label(c),
    ),
    const SizedBox(height: 10),
    Container(
      constraints: const BoxConstraints(maxHeight: 280),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: others.length,
        itemBuilder: (_, i) => _choice(
          c,
          selected: _successor == others[i].userId,
          title: others[i].name,
          body: others[i].role.label,
          onTap: () => setState(() {
            _successor = others[i].userId;
            _deleteChurch = false;
            _error = null;
          }),
        ),
      ),
    ),
    const SizedBox(height: 10),
    Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: _choice(
        c,
        selected: _deleteChurch,
        title: 'Delete the church instead',
        body: 'Its groups, messages, clips and giving details go for everyone.',
        danger: true,
        onTap: () => setState(() {
          _deleteChurch = true;
          _successor = null;
          _error = null;
        }),
      ),
    ),
  ];

  Widget _choice(
    PulpitColors c, {
    required bool selected,
    required String title,
    required String body,
    required VoidCallback onTap,
    bool danger = false,
  }) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: selected,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                selected
                    ? PhosphorIconsFill.radioButton
                    : PhosphorIconsLight.circle,
                size: 22,
                color: selected
                    ? (danger ? c.error : c.accent)
                    : c.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: PulpitFonts.inter(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: danger ? c.error : c.textPrimary,
                      ),
                    ),
                    Text(body, style: PulpitType.caption(c)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
