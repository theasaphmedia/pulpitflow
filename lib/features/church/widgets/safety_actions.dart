import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/services/safety_service.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import 'church_ui.dart';

const _team = 'pulpitflow@gmail.com';

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Asks what's wrong with a post and sends it to the church's leaders.
Future<void> reportPost(
  BuildContext context, {
  required ReportKind kind,
  required String contentId,
  required String churchId,
  required String authorName,
  String? excerpt,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ReportSheet(
      colors: PulpitColors.of(container.read(themeProvider)),
      clip: kind == ReportKind.clip,
      onSend: (reason, note) => safetyService.report(
        kind: kind,
        contentId: contentId,
        churchId: churchId,
        authorName: authorName,
        excerpt: excerpt,
        reason: reason,
        note: note,
      ),
    ),
  );
  if (sent == true) {
    container.invalidate(reportsProvider(churchId));
    if (context.mounted) {
      _say(context, 'Report sent. Your church’s leaders can now review it.');
    }
  }
}

/// Confirms, then hides everything [name] posts. True when they were blocked.
Future<bool> blockAuthor(
  BuildContext context, {
  required String userId,
  required String name,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final c = PulpitColors.of(container.read(themeProvider));
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      title: Text('Block $name?'),
      content: const Text(
        'You won’t see their messages or clips, including any notices they '
        'post. They aren’t told. You can unblock them in Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('Block', style: TextStyle(color: c.error)),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await container
        .read(blockedProvider.notifier)
        .block(BlockedPerson(userId: userId, name: name));
    if (context.mounted) _say(context, '$name is blocked');
    return true;
  } catch (_) {
    if (context.mounted) {
      _say(
        context,
        '$name wasn’t blocked. Check your connection and try again.',
      );
    }
    return false;
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.colors,
    required this.clip,
    required this.onSend,
  });

  final PulpitColors colors;
  final bool clip;
  final Future<void> Function(ReportReason reason, String? note) onSend;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) {
      setState(() => _error = 'Choose what’s wrong first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSend(reason, _note.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Your report didn’t send. Check your connection and try '
              'again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.clip ? 'Report this clip' : 'Report this message',
                  style: PulpitFonts.display(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Your church’s leaders review reports. They aren’t shown '
                  'your name.',
                  style: PulpitType.label(c),
                ),
                const SizedBox(height: 14),
                for (final r in ReportReason.values)
                  Semantics(
                    inMutuallyExclusiveGroup: true,
                    checked: _reason == r,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _busy
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _reason = r;
                                _error = null;
                              });
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            Icon(
                              _reason == r
                                  ? PhosphorIconsFill.radioButton
                                  : PhosphorIconsLight.circle,
                              size: 22,
                              color: _reason == r ? c.accent : c.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                r.label,
                                style: PulpitFonts.inter(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w500,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                churchTextField(
                  c,
                  _note,
                  'Anything else they should know (optional)',
                  maxLines: 3,
                  maxLength: 500,
                  capitalization: TextCapitalization.sentences,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: PulpitFonts.inter(fontSize: 13.5, color: c.error),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                churchPrimaryButton(c, 'Send Report', _send, busy: _busy),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri(
                      scheme: 'mailto',
                      path: _team,
                      query: 'subject=Safety%20concern',
                    ),
                  ),
                  child: Text(
                    'About a church leader? Email $_team',
                    textAlign: TextAlign.center,
                    style: PulpitFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
