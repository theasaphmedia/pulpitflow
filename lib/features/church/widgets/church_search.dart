import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/church_service.dart';
import 'verified.dart';

/// Search field plus results, for onboarding and the Find a Church screen.
/// Finds by name, city or the church's six-letter code.
class ChurchSearch extends StatefulWidget {
  const ChurchSearch({
    super.key,
    required this.colors,
    required this.onPick,
    this.selectedId,
    this.actionLabel = 'Join',
    this.autofocus = false,
  });

  final PulpitColors colors;
  final ValueChanged<Church> onPick;
  final String? selectedId;
  final String actionLabel;
  final bool autofocus;

  @override
  State<ChurchSearch> createState() => _ChurchSearchState();
}

class _ChurchSearchState extends State<ChurchSearch> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Church> _results = const [];
  bool _busy = false;
  String? _error;
  String _lastQuery = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
  }

  Future<void> _run(String q) async {
    final query = q.trim();
    if (query == _lastQuery) return;
    _lastQuery = query;
    if (query.length < 2) {
      setState(() {
        _results = const [];
        _error = null;
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await churchService.search(query);
      if (!mounted || query != _lastQuery) return;
      setState(() {
        _results = r;
        _error = null;
        _busy = false;
      });
    } catch (e) {
      if (!mounted || query != _lastQuery) return;
      setState(() {
        _results = const [];
        _busy = false;
        _error =
            'We couldn’t search churches just now. Check your connection, '
            'then try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final q = _ctrl.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _ctrl,
          autofocus: widget.autofocus,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _run,
          style: PulpitFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: c.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: 'Church name, city or code…',
            hintStyle: PulpitFonts.inter(fontSize: 16, color: c.textSecondary),
            prefixIcon: Icon(
              PhosphorIconsLight.magnifyingGlass,
              size: 20,
              color: c.textPrimary,
            ),
            suffixIcon: _busy
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.accent,
                      ),
                    ),
                  )
                : null,
            filled: true,
            fillColor: c.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.accent, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (_error != null)
          Text(_error!, style: PulpitFonts.inter(fontSize: 14, color: c.error))
        else if (q.length >= 2 && !_busy && _results.isEmpty)
          Text(
            'No church called “$q” yet. Check the spelling, or ask your '
            'pastor for the six-letter code.',
            style: PulpitType.label(c),
          )
        else
          for (final church in _results)
            ChurchResult(
              colors: c,
              church: church,
              selected: church.id == widget.selectedId,
              actionLabel: widget.actionLabel,
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onPick(church);
              },
            ),
      ],
    );
  }
}

/// A church someone can join, in search results and nearby.
class ChurchResult extends StatelessWidget {
  const ChurchResult({
    super.key,
    required this.colors,
    required this.church,
    this.selected = false,
    this.actionLabel = 'Join',
    this.distance,
    required this.onTap,
  });

  final PulpitColors colors;
  final Church church;
  final bool selected;
  final String actionLabel;

  /// How far away it is, when that's known.
  final String? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final details = [
      if (church.place.isNotEmpty) church.place,
      if (church.denomination?.isNotEmpty == true) church.denomination!,
    ].join(' · ');
    final members = church.memberCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: selected ? c.accent : c.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          church.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PulpitFonts.display(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        if (church.verified) ...[
                          const SizedBox(height: 4),
                          VerifiedBadge(color: c.accent),
                        ],
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PulpitType.caption(c),
                          ),
                        ],
                        if (members != null || distance != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              ?distance,
                              if (members != null)
                                members == 1 ? '1 member' : '$members members',
                            ].join(' · '),
                            style: PulpitType.caption(c),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (selected)
                    Icon(
                      PhosphorIconsFill.checkCircle,
                      size: 24,
                      color: c.accent,
                    )
                  else
                    Text(
                      actionLabel,
                      style: PulpitFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
