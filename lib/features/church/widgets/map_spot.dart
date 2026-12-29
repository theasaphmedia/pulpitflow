import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import '../../../data/services/location_service.dart';
import '../../../shared/state/church_provider.dart';
import 'church_ui.dart';

/// Puts the church on the map, for "Churches near me", or takes it off.
/// Saved the moment it's chosen, apart from the rest of the form.
class MapSpot extends ConsumerStatefulWidget {
  const MapSpot({super.key, required this.colors, required this.church});

  final PulpitColors colors;
  final Church church;

  @override
  ConsumerState<MapSpot> createState() => _MapSpotState();
}

class _MapSpotState extends ConsumerState<MapSpot> {
  bool _busy = false;
  String? _error;
  bool _openSettings = false;

  Future<void> _run(Future<void> Function() work) async {
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
      _openSettings = false;
    });
    try {
      await work();
      await ref.read(myChurchProvider.notifier).refresh();
    } on LocationUnavailable catch (e) {
      _error = e.message;
      _openSettings = e.openSettings;
    } catch (_) {
      _error = 'That didn’t save. Check your connection and try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _place() => _run(() async {
    final at = await locationService.here(exact: true);
    await churchService.setLocation(
      widget.church.id,
      at.latitude,
      at.longitude,
    );
  });

  Future<void> _remove() async {
    final ok = await confirmRemove(
      context,
      widget.colors,
      title: 'Take your church off the map?',
      body:
          'People nearby won’t come across it. They can still find it by '
          'name or code.',
      action: 'Take It Off',
    );
    if (ok) {
      await _run(() => churchService.setLocation(widget.church.id, null, null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final on = widget.church.onMap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          on
              ? 'People nearby can find your church.'
              : 'Do this when you’re at the church. Its location becomes '
                    'public, so people nearby can find it.',
          style: PulpitType.label(c),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: PulpitFonts.inter(fontSize: 14, color: c.error),
            ),
          ),
          const SizedBox(height: 12),
          if (_openSettings) ...[
            churchSecondaryButton(
              c,
              'Open Phone Settings',
              locationService.openSettings,
            ),
            const SizedBox(height: 10),
          ],
        ],
        churchSecondaryButton(
          c,
          _busy
              ? 'One Moment…'
              : on
              ? 'Move It to Where I Am Now'
              : 'I’m at the Church Now',
          _busy ? () {} : _place,
        ),
        if (on)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy ? null : _remove,
              style: TextButton.styleFrom(
                foregroundColor: c.error,
                padding: EdgeInsets.zero,
              ),
              child: const Text('Take It Off the Map'),
            ),
          ),
      ],
    );
  }
}
