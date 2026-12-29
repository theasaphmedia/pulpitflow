import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/constants/scripture_reference.dart';
import '../../../core/theme/app_theme.dart';
import '../media_desk.dart';
import '../scripture_listener.dart';
import 'desk_widgets.dart';

/// Scriptures the computer hears the pastor mention, ready to put up. Its
/// height doesn't change while listening, so nothing below it jumps.
class ListenPanel extends StatelessWidget {
  const ListenPanel({
    super.key,
    required this.colors,
    required this.listener,
    required this.heard,
    required this.onShow,
    required this.onSearch,
  });

  final PulpitColors colors;
  final ScriptureListener listener;

  /// Newest first.
  final List<DeskItem> heard;
  final void Function(ScriptureRef ref) onShow;

  /// Looks for the verse the latest words came from.
  final void Function(String words) onSearch;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: listener.state == ListenState.listening
            ? _listening(context)
            : _idle(),
      ),
    );
  }

  List<Widget> _idle() {
    final c = colors;
    final l = listener;
    final settingUp = l.state == ListenState.settingUp;
    return [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Listen for scriptures',
                  style: PulpitFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(switch (l.state) {
                  ListenState.needsSetup =>
                    'Hears the references your pastor mentions. One '
                        '${ScriptureListener.setupSize} download, then it '
                        'works offline.',
                  ListenState.settingUp when l.progress >= 0.999 =>
                    'Checking the download…',
                  ListenState.settingUp =>
                    'Downloading… ${(l.progress * 100).round()}%',
                  _ =>
                    'Uses this computer’s microphone. The sound never '
                        'leaves this computer.',
                }, style: PulpitType.caption(c)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          switch (l.state) {
            ListenState.needsSetup => DeskButton(
              colors: c,
              icon: PhosphorIconsLight.downloadSimple,
              label: 'Set Up',
              onTap: l.setUp,
            ),
            ListenState.settingUp => DeskButton(
              colors: c,
              icon: PhosphorIconsLight.x,
              label: 'Cancel',
              onTap: l.cancelSetUp,
            ),
            _ => DeskButton(
              colors: c,
              icon: PhosphorIconsLight.microphone,
              label: l.state == ListenState.starting ? 'Starting…' : 'Listen',
              onTap: l.state == ListenState.starting ? null : l.start,
            ),
          },
        ],
      ),
      if (settingUp) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: l.progress,
          minHeight: 4,
          borderRadius: BorderRadius.circular(2),
          color: c.accent,
          backgroundColor: c.border,
        ),
      ],
      if (l.problem != null) ...[
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            l.problem!,
            style: PulpitType.caption(c).copyWith(color: c.error),
          ),
        ),
      ],
    ];
  }

  List<Widget> _listening(BuildContext context) {
    final c = colors;
    final l = listener;
    final newest = heard.firstOrNull;
    final trouble = l.silent || l.behind;
    return [
      Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: trouble ? c.error : c.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l.silent
                  ? 'NO SOUND COMING IN'
                  : l.behind
                  ? 'THIS COMPUTER CAN’T KEEP UP'
                  : 'LISTENING',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PulpitType.eyebrow(trouble ? c.error : c.textSecondary),
            ),
          ),
          if (l.microphones.length > 1)
            PopupMenuButton<int>(
              tooltip: 'Choose the microphone',
              icon: Icon(
                PhosphorIconsLight.microphone,
                size: 20,
                color: c.textSecondary,
              ),
              onSelected: (i) => l.useMicrophone(l.microphones[i]),
              itemBuilder: (_) => [
                for (final (i, d) in l.microphones.indexed)
                  CheckedPopupMenuItem(
                    value: i,
                    checked: d.id == l.microphone,
                    child: Text(d.label),
                  ),
              ],
            ),
          TextButton(onPressed: l.stop, child: const Text('Stop')),
        ],
      ),
      SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: Text(
                l.words.isEmpty ? 'Waiting for the pastor to speak…' : _tail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PulpitType.label(c),
              ),
            ),
            IconButton(
              tooltip: 'Find the verse with these words',
              onPressed: l.words.isEmpty ? null : () => onSearch(_tail),
              icon: Icon(
                PhosphorIconsLight.magnifyingGlass,
                size: 20,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      SizedBox(
        height: 76,
        child: newest == null
            ? Center(
                child: Text(
                  'Scriptures you can put up appear here.',
                  style: PulpitType.caption(c),
                ),
              )
            : Semantics(
                liveRegion: true,
                child: DeskRow(
                  colors: c,
                  title: newest.title,
                  body: newest.slides.first.verses
                      .map((v) => v.text.trim())
                      .join(' '),
                  trailing: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text('F2', style: PulpitType.caption(c)),
                  ),
                  selected: true,
                  onTap: () => onShow(newest.ref!),
                ),
              ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 36,
        child: ListView(
          primary: false,
          scrollDirection: Axis.horizontal,
          children: [
            for (final h in heard.skip(1))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  label: Text(h.title),
                  labelStyle: PulpitFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                  backgroundColor: c.surface,
                  side: BorderSide(color: c.border),
                  onPressed: () => onShow(h.ref!),
                ),
              ),
          ],
        ),
      ),
      MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Put them up without a click',
                style: PulpitType.caption(c),
              ),
            ),
            Switch(value: l.automatic, onChanged: l.setAutomatic),
          ],
        ),
      ),
    ];
  }

  /// The end of the sentence, which is the part just said.
  String get _tail {
    final w = listener.words.split(' ');
    return w.skip(w.length > 9 ? w.length - 9 : 0).join(' ');
  }
}
