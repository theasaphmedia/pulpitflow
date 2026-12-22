import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/services/live_service.dart';

/// The colour of "live" across the app: a warm ember, not alarm red.
const Color kLiveEmber = Color(0xFFE8664A);

/// Opens listening mode for [live].
void openListening(BuildContext context, LiveSession live, String churchName) {
  context.push(
    Uri(
      path: '/listen',
      queryParameters: {
        'code': live.code,
        'title': live.title,
        'church': churchName,
      },
    ).toString(),
  );
}

/// "Live now" card shown on Home and the church hub while a sermon is
/// being preached in the user's church.
class LiveNowCard extends StatelessWidget {
  const LiveNowCard({
    super.key,
    required this.colors,
    required this.live,
    required this.churchName,
  });

  final PulpitColors colors;
  final LiveSession live;
  final String churchName;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final minutes = DateTime.now().difference(live.startedAt).inMinutes;
    final since = minutes < 1
        ? 'Just started'
        : minutes == 1
        ? 'Started 1 minute ago'
        : 'Started $minutes minutes ago';
    return Semantics(
      button: true,
      label: 'Live now at $churchName: ${live.title}. Follow along.',
      excludeSemantics: true,
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openListening(context, live, churchName),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kLiveEmber.withValues(alpha: 0.55)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const LiveDot(),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'LIVE NOW · ${churchName.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitType.eyebrow(kLiveEmber),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  live.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitFonts.display(
                    fontSize: 22,
                    fontWeight: FontWeight.w400,
                    height: 1.2,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if ((live.seriesName ?? '').trim().isNotEmpty)
                      live.seriesName!.trim(),
                    since,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitFonts.inter(
                    fontSize: 12.5,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      'Follow Along',
                      style: PulpitFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      PhosphorIconsLight.arrowRight,
                      size: 16,
                      color: c.textPrimary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A softly breathing ember dot. Holds still when the system asks for
/// reduced motion.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, this.size = 8, this.color = kLiveEmber});

  final double size;
  final Color color;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
      _c.value = 1;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(
        begin: 0.35,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
      ),
    );
  }
}
