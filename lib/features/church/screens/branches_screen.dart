import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/branch_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../widgets/church_ui.dart';
import '../widgets/plan_gate.dart';
import '../widgets/verified.dart';

/// A church's branches, or the main church it belongs to.
class BranchesScreen extends ConsumerStatefulWidget {
  const BranchesScreen({super.key});

  @override
  ConsumerState<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends ConsumerState<BranchesScreen> {
  bool _busy = false;

  /// Runs [work], then shows the latest. [done] is said when it worked.
  Future<void> _run(Future<void> Function() work, String done) async {
    if (_busy) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      await work();
      await ref.read(myChurchProvider.notifier).refresh();
      if (mounted) churchSnack(context, done);
    } on BranchRefused catch (e) {
      if (mounted) churchSnack(context, e.message);
    } catch (_) {
      if (mounted) {
        churchSnack(
          context,
          'That didn’t go through. Check your connection and try again.',
        );
      }
    }
    if (!mounted) return;
    ref.invalidate(branchInfoProvider);
    setState(() => _busy = false);
  }

  Future<void> _accept(Church branch, Church main) async {
    final c = PulpitColors.of(ref.read(themeProvider));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text(
          'Make ${branch.name} a branch?',
          style: PulpitType.title(c, size: 20),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Everyone will see it as part of ${main.name}, and your notices '
              'to all branches will reach its members.',
              style: PulpitType.label(c),
            ),
            if (!branch.verified) ...[
              const SizedBox(height: 16),
              UnverifiedNote(
                colors: c,
                text:
                    'We haven’t verified this church. Accept it only if you '
                    'know its pastor.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => branchService.answer(branch, main, accept: true),
      '${branch.name} is now a branch',
    );
  }

  Future<void> _end(Church branch, String mainName, {required bool own}) async {
    final c = PulpitColors.of(ref.read(themeProvider));
    final ok = await confirmRemove(
      context,
      c,
      title: own ? 'Leave $mainName?' : 'Remove ${branch.name}?',
      body: own
          ? 'Your church stays here with its people and everything it has '
                'shared. It’s only no longer a branch.'
          : '${branch.name} keeps its people and everything it has shared. '
                'It’s only no longer your branch.',
      action: own ? 'Leave' : 'Remove Branch',
    );
    if (!ok) return;
    await _run(
      () => branchService.end(branch.id),
      own ? 'Your church is on its own again' : '${branch.name} is removed',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mine = ref.watch(myChurchProvider).value;
    if (mine == null) {
      return ChurchNotice.join(
        context,
        c,
        eyebrow: 'Branches',
        body: 'Your church’s branches appear here once you join.',
      );
    }
    final church = mine.church;
    final owner = mine.role == ChurchRole.owner;
    final leads = mine.role.leads;
    final info = ref.watch(branchInfoProvider);

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: c.accent,
          onRefresh: () => ref.refresh(branchInfoProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PulpitPageHeader(
                colors: c,
                eyebrow: 'Branches · ${church.name}',
                title: 'One church',
                accent: 'family',
                subtitle: info.value?.main != null
                    ? 'Your church is one of its branches.'
                    : 'Each branch keeps its own code, people and giving.',
                onBack: () => churchBack(context),
              ),
              ...info.when(
                skipLoadingOnReload: true,
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  _note(
                    c,
                    'The branches didn’t load. Check your connection, then '
                    'pull down to try again.',
                  ),
                ],
                data: (b) => [
                  if (b.main case final main?) ...[
                    _heading(c, 'THE MAIN CHURCH'),
                    _ChurchRow(colors: c, church: main),
                    if (owner)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _busy
                                ? null
                                : () => _end(church, main.name, own: true),
                            style: TextButton.styleFrom(
                              foregroundColor: c.error,
                            ),
                            child: Text('Leave ${main.name}'),
                          ),
                        ),
                      ),
                  ] else ...[
                    if (b.requests.isNotEmpty) ...[
                      _heading(c, 'ASKING TO JOIN YOU'),
                      if (owner && !watchPlan(ref, church.id))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                          child: PlanEndedCard(
                            colors: c,
                            mine: mine,
                            needed: 'accept branches',
                          ),
                        ),
                      for (final r in b.requests)
                        _ChurchRow(
                          colors: c,
                          church: r,
                          actions: !owner
                              ? null
                              : Row(
                                  children: [
                                    Expanded(
                                      child: churchSecondaryButton(
                                        c,
                                        'Decline',
                                        () => _run(
                                          () => branchService.answer(
                                            r,
                                            church,
                                            accept: false,
                                          ),
                                          '${r.name} was turned down',
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: churchPrimaryButton(
                                        c,
                                        'Accept',
                                        () => _accept(r, church),
                                        busy: _busy,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                    ],
                    _heading(
                      c,
                      b.branches.isEmpty
                          ? 'BRANCHES'
                          : 'BRANCHES · ${b.branches.length}',
                    ),
                    if (b.branches.isEmpty)
                      _note(
                        c,
                        leads
                            ? 'No branches yet. Give a branch’s lead pastor '
                                  'this church’s code, ${church.joinCode}. '
                                  'They set up their church, open Branches '
                                  'and enter it.'
                            : '${church.name} has no branches here yet.',
                        top: 8,
                      ),
                    for (final br in b.branches)
                      _ChurchRow(
                        colors: c,
                        church: br,
                        code: leads,
                        onRemove: owner && !_busy
                            ? () => _end(br, church.name, own: false)
                            : null,
                      ),
                    if (leads && b.branches.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                        child: PlanGate(
                          colors: c,
                          mine: mine,
                          needed: 'write to every branch at once',
                          child: _NoticeBox(
                            key: ValueKey(church.id),
                            colors: c,
                            churchId: church.id,
                          ),
                        ),
                      ),
                    if (owner && b.branches.isEmpty) ...[
                      const SizedBox(height: 12),
                      _heading(c, 'IS YOURS A BRANCH?'),
                      if (b.askedToJoin case final asked?)
                        _ChurchRow(
                          colors: c,
                          church: asked,
                          note: 'Waiting for its lead pastor to accept',
                          actions: churchSecondaryButton(
                            c,
                            'Take Back Request',
                            () => _run(
                              () => branchService.end(church.id),
                              'Request taken back',
                            ),
                          ),
                        )
                      else
                        _AskBox(
                          key: ValueKey(church.id),
                          colors: c,
                          churchId: church.id,
                        ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(PulpitColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
    child: Text(text, style: PulpitType.eyebrow(c.accent)),
  );

  Widget _note(PulpitColors c, String text, {double top = 24}) => Padding(
    padding: EdgeInsets.fromLTRB(20, top, 20, 0),
    child: Text(text, style: PulpitType.label(c)),
  );
}

class _ChurchRow extends StatelessWidget {
  const _ChurchRow({
    required this.colors,
    required this.church,
    this.code = false,
    this.note,
    this.actions,
    this.onRemove,
  });

  final PulpitColors colors;
  final Church church;

  /// Shows the church's code, for leaders to pass on.
  final bool code;
  final String? note;
  final Widget? actions;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final members = church.memberCount;
    final details = [
      if (church.place.isNotEmpty) church.place,
      if (members != null) members == 1 ? '1 member' : '$members members',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        width: double.infinity,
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(church.name, style: PulpitType.title(c, size: 18)),
                      if (church.verified) ...[
                        const SizedBox(height: 4),
                        VerifiedBadge(color: c.accent),
                      ],
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(details, style: PulpitType.caption(c)),
                      ],
                    ],
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    tooltip: 'Remove ${church.name}',
                    onPressed: onRemove,
                    icon: Icon(
                      PhosphorIconsLight.x,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
              ],
            ),
            if (code) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Code ${church.joinCode}',
                      style: PulpitFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy ${church.name}’s code',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Clipboard.setData(ClipboardData(text: church.joinCode));
                      churchSnack(context, 'Code copied');
                    },
                    icon: Icon(
                      PhosphorIconsLight.copy,
                      size: 20,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
            ],
            if (note != null) ...[
              const SizedBox(height: 8),
              Text(note!, style: PulpitType.label(c)),
            ],
            if (actions != null) ...[const SizedBox(height: 14), actions!],
          ],
        ),
      ),
    );
  }
}

/// Asks a main church, by its code, to take this one as a branch.
class _AskBox extends ConsumerStatefulWidget {
  const _AskBox({super.key, required this.colors, required this.churchId});

  final PulpitColors colors;
  final String churchId;

  @override
  ConsumerState<_AskBox> createState() => _AskBoxState();
}

class _AskBoxState extends ConsumerState<_AskBox> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the main church’s six-letter code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await branchService.request(widget.churchId, code);
    } on BranchRefused catch (e) {
      error = e.message;
    } catch (_) {
      error = 'That didn’t send. Check your connection and try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) {
      FocusScope.of(context).unfocus();
      ref.invalidate(branchInfoProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enter the main church’s code and its lead pastor gets your '
            'request.',
            style: PulpitType.label(c),
          ),
          const SizedBox(height: 14),
          churchTextField(
            c,
            _code,
            'Main church’s code',
            error: _error,
            maxLength: 6,
            capitalization: TextCapitalization.characters,
            autocorrect: false,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          churchPrimaryButton(c, 'Ask to Join', _ask, busy: _busy),
        ],
      ),
    );
  }
}

/// One notice to the main church and every branch.
class _NoticeBox extends StatefulWidget {
  const _NoticeBox({super.key, required this.colors, required this.churchId});

  final PulpitColors colors;
  final String churchId;

  @override
  State<_NoticeBox> createState() => _NoticeBoxState();
}

class _NoticeBoxState extends State<_NoticeBox> {
  final _body = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _body.text.trim();
    if (body.isEmpty) {
      setState(() => _error = 'Write the notice first.');
      return;
    }
    final c = widget.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text(
          'Send this to every branch?',
          style: PulpitType.title(c, size: 20),
        ),
        content: Text(
          'It goes into Announcements here and at each branch, and members '
          'are notified.',
          style: PulpitType.label(c),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send Notice'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final n = await branchService.post(widget.churchId, body);
      if (!mounted) return;
      _body.clear();
      churchSnack(context, n == 1 ? 'Sent to 1 church' : 'Sent to $n churches');
    } on BranchRefused catch (e) {
      _error = e.message;
    } catch (_) {
      _error =
          'The notice wasn’t sent. Check your connection and try again. '
          'What you wrote is still here.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        churchFieldLabel(c, 'A NOTICE FOR EVERY BRANCH'),
        churchTextField(
          c,
          _body,
          'Write to all your churches at once',
          error: _error,
          maxLines: 5,
          maxLength: 2000,
          keyboardType: TextInputType.multiline,
          capitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 12),
        churchPrimaryButton(c, 'Send to Every Branch', _send, busy: _busy),
      ],
    );
  }
}
