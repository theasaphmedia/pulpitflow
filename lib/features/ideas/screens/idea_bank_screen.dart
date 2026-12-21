import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/idea_model.dart';
import '../../../shared/state/idea_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../../shared/widgets/pulpit_ui.dart' show PulpitCard;

class IdeaBankScreen extends ConsumerStatefulWidget {
  const IdeaBankScreen({super.key});

  @override
  ConsumerState<IdeaBankScreen> createState() => _IdeaBankScreenState();
}

class _IdeaBankScreenState extends ConsumerState<IdeaBankScreen> {
  String _search = '';
  IdeaTag? _filterTag;

  // ── Tag metadata ───────────────────────────────────────────────────────────────

  static const _tagLabels = {
    IdeaTag.sermon: 'Sermon',
    IdeaTag.illustration: 'Illustration',
    IdeaTag.scripture: 'Scripture',
    IdeaTag.story: 'Story',
    IdeaTag.quote: 'Quote',
    IdeaTag.outline: 'Outline',
    IdeaTag.other: 'Other',
  };

  static const _tagIcons = {
    IdeaTag.sermon: Icons.mic_rounded,
    IdeaTag.illustration: Icons.lightbulb_rounded,
    IdeaTag.scripture: Icons.menu_book_rounded,
    IdeaTag.story: Icons.auto_stories_rounded,
    IdeaTag.quote: Icons.format_quote_rounded,
    IdeaTag.outline: Icons.format_list_bulleted_rounded,
    IdeaTag.other: Icons.label_outline_rounded,
  };

  List<SermonIdea> _filtered(List<SermonIdea> all) {
    var result = all;
    if (_filterTag != null) {
      result = result.where((i) => i.tag == _filterTag).toList();
    }
    if (_search.trim().isNotEmpty) {
      final q = _search.toLowerCase();
      result = result
          .where((i) => i.content.toLowerCase().contains(q))
          .toList();
    }
    // Pinned first
    result.sort((a, b) {
      if (a.isPinned == b.isPinned) return b.createdAt.compareTo(a.createdAt);
      return a.isPinned ? -1 : 1;
    });
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);
    final ideas = ref.watch(ideaProvider);
    final filtered = _filtered(ideas);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, colors, ideas.length),
            _buildSearchBar(colors),
            _buildTagFilter(colors),
            Expanded(
              child: filtered.isEmpty
                  ? _buildEmptyState(colors)
                  : _buildIdeaList(filtered, colors),
            ),
          ],
        ),
      ),
      floatingActionButton: _buildCaptureFAB(context, colors),
    );
  }

  Widget _buildHeader(BuildContext context, PulpitColors colors, int total) {
    return PulpitPageHeader(
      colors: colors,
      eyebrow: total == 0
          ? 'Idea bank'
          : 'Idea bank · $total idea${total == 1 ? '' : 's'}',
      title: 'Seeds for',
      accent: 'Sunday',
      onBack: Navigator.of(context).canPop()
          ? () {
              HapticFeedback.lightImpact();
              Navigator.of(context).pop();
            }
          : null,
    );
  }

  Widget _buildSearchBar(PulpitColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: TextField(
        style: PulpitFonts.inter(color: colors.textPrimary, fontSize: 15),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search your ideas…',
          hintStyle: PulpitFonts.inter(
            color: colors.textSecondary,
            fontSize: 15,
          ),
          prefixIcon: Icon(
            PhosphorIconsLight.magnifyingGlass,
            color: colors.textPrimary,
            size: 20,
          ),
          filled: true,
          fillColor: colors.card,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.accent, width: 1.4),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
        onChanged: (v) => setState(() => _search = v),
      ),
    );
  }

  Widget _buildTagFilter(PulpitColors colors) {
    return SizedBox(
      height: 48,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        scrollDirection: Axis.horizontal,
        children: [
          _FilterChip(
            label: 'All',
            selected: _filterTag == null,
            colors: colors,
            onTap: () => setState(() => _filterTag = null),
          ),
          ...IdeaTag.values.map(
            (tag) => _FilterChip(
              label: _tagLabels[tag]!,
              selected: _filterTag == tag,
              colors: colors,
              onTap: () =>
                  setState(() => _filterTag = _filterTag == tag ? null : tag),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(PulpitColors colors) {
    final filtering = _search.isNotEmpty || _filterTag != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
      children: [
        Text(
          filtering ? 'NOTHING MATCHES' : 'NOTHING HERE YET',
          style: PulpitType.eyebrow(colors.textSecondary),
        ),
        const SizedBox(height: 10),
        Text(
          filtering
              ? 'Try another word, or tap All to see every idea.'
              : 'Catch the thought before it goes: a line from prayer, a story '
                    'from the week, a verse that won’t let you go.',
          style: PulpitFonts.inter(
            fontSize: 16,
            height: 1.55,
            color: colors.textPrimary,
          ),
        ),
        if (!filtering) ...[
          const SizedBox(height: 22),
          for (final (label, example) in const [
            ('ILLUSTRATION', 'The farmer who kept planting in the drought'),
            ('SERMON', 'Waiting as worship: Psalm 27:14'),
            ('QUOTE', '“Faith is taking the first step…”'),
          ])
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: PulpitType.eyebrow(colors.accent)),
                  const SizedBox(height: 6),
                  Text(
                    example,
                    style: PulpitFonts.scripture(
                      fontSize: 16,
                      fontStyle: FontStyle.italic,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildIdeaList(List<SermonIdea> ideas, PulpitColors colors) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
      itemCount: ideas.length,
      itemBuilder: (context, i) {
        return _IdeaCard(
          key: ValueKey(ideas[i].id),
          idea: ideas[i],
          colors: colors,
          tagLabels: _tagLabels,
          tagIcons: _tagIcons,
          onPin: () => ref.read(ideaProvider.notifier).togglePin(ideas[i].id),
          onDelete: () =>
              ref.read(ideaProvider.notifier).deleteIdea(ideas[i].id),
          onEdit: () => _showCaptureSheet(context, colors, existing: ideas[i]),
          onCopy: () {
            Clipboard.setData(ClipboardData(text: ideas[i].content));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Idea copied to clipboard',
                  style: PulpitFonts.inter(fontSize: 13),
                ),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 2),
              ),
            );
          },
        ).animate().fadeIn(delay: (i * 30).ms).slideY(begin: 0.04, end: 0);
      },
    );
  }

  Widget _buildCaptureFAB(BuildContext context, PulpitColors colors) {
    return FloatingActionButton.extended(
      onPressed: () {
        HapticFeedback.lightImpact();
        _showCaptureSheet(context, colors);
      },
      backgroundColor: colors.accent,
      foregroundColor: colors.onAccent,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: const Icon(PhosphorIconsLight.plus),
      label: Text(
        'Capture Idea',
        style: PulpitFonts.inter(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    );
  }

  void _showCaptureSheet(
    BuildContext context,
    PulpitColors colors, {
    SermonIdea? existing,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CaptureSheet(
        colors: colors,
        existing: existing,
        tagLabels: _tagLabels,
        tagIcons: _tagIcons,
        onSave: (content, tag) {
          if (existing != null) {
            ref
                .read(ideaProvider.notifier)
                .updateIdea(existing.copyWith(content: content, tag: tag));
          } else {
            ref.read(ideaProvider.notifier).addIdea(content, tag);
          }
        },
      ),
    );
  }
}

// ── Filter Chip ───────────────────────────────────────────────────────────────

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final PulpitColors colors;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? colors.textPrimary : colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Text(
                  label,
                  style: PulpitFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? colors.background : colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Idea Card ─────────────────────────────────────────────────────────────────

class _IdeaCard extends StatelessWidget {
  final SermonIdea idea;
  final PulpitColors colors;
  final Map<IdeaTag, String> tagLabels;
  final Map<IdeaTag, IconData> tagIcons;
  final VoidCallback onPin;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final VoidCallback onCopy;

  const _IdeaCard({
    super.key,
    required this.idea,
    required this.colors,
    required this.tagLabels,
    required this.tagIcons,
    required this.onPin,
    required this.onDelete,
    required this.onEdit,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final age = DateTime.now().difference(idea.createdAt);
    final ageLabel = age.inDays >= 1
        ? '${age.inDays}d ago'
        : age.inHours >= 1
        ? '${age.inHours}h ago'
        : 'Just now';

    return PulpitCard(
      colors: colors,
      margin: const EdgeInsets.only(bottom: 10),
      onTap: onEdit,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _showActions(context);
      },
      border: Border.all(
        color: idea.isPinned
            ? colors.accent.withValues(alpha: 0.5)
            : colors.border,
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tagLabels[idea.tag]!.toUpperCase(),
                    style: PulpitType.eyebrow(colors.accent),
                  ),
                ),
                if (idea.isPinned) ...[
                  Icon(
                    PhosphorIconsLight.pushPin,
                    size: 14,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(ageLabel, style: PulpitType.caption(colors)),
              ],
            ),
            const SizedBox(height: 10),
            // Content
            Text(
              idea.content,
              style: PulpitFonts.inter(
                fontSize: 15,
                height: 1.55,
                color: colors.textPrimary,
              ),
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            _ActionTile(
              icon: Icons.edit_rounded,
              label: 'Edit idea',
              colors: colors,
              onTap: () {
                Navigator.pop(ctx);
                onEdit();
              },
            ),
            _ActionTile(
              icon: idea.isPinned
                  ? Icons.push_pin_outlined
                  : Icons.push_pin_rounded,
              label: idea.isPinned ? 'Unpin' : 'Pin to top',
              colors: colors,
              onTap: () {
                Navigator.pop(ctx);
                onPin();
              },
            ),
            _ActionTile(
              icon: Icons.copy_rounded,
              label: 'Copy text',
              colors: colors,
              onTap: () {
                Navigator.pop(ctx);
                onCopy();
              },
            ),
            _ActionTile(
              icon: Icons.delete_rounded,
              label: 'Delete',
              colors: colors,
              destructive: true,
              onTap: () {
                Navigator.pop(ctx);
                onDelete();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final PulpitColors colors;
  final bool destructive;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive ? const Color(0xFFEF4444) : colors.textPrimary;
    return ListTile(
      leading: Icon(icon, color: color, size: 20),
      title: Text(
        label,
        style: PulpitFonts.inter(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
      onTap: () {
        // Generalized here so Edit/Pin/Copy/Delete all get consistent
        // haptics in one place — destructive (Delete) gets the heavier
        // tier, everything else gets the standard confirm tier.
        HapticFeedback.lightImpact();
        if (destructive) HapticFeedback.mediumImpact();
        onTap();
      },
    );
  }
}

// ── Capture / Edit Sheet ──────────────────────────────────────────────────────

class _CaptureSheet extends StatefulWidget {
  final PulpitColors colors;
  final SermonIdea? existing;
  final Map<IdeaTag, String> tagLabels;
  final Map<IdeaTag, IconData> tagIcons;
  final void Function(String content, IdeaTag tag) onSave;

  const _CaptureSheet({
    required this.colors,
    required this.tagLabels,
    required this.tagIcons,
    required this.onSave,
    this.existing,
  });

  @override
  State<_CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends State<_CaptureSheet> {
  late final TextEditingController _controller;
  late IdeaTag _selectedTag;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.existing?.content ?? '');
    _selectedTag = widget.existing?.tag ?? IdeaTag.sermon;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isEdit = widget.existing != null;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            Text(
              isEdit ? 'Edit Idea' : 'Capture Idea',
              style: PulpitFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            // Tag picker
            SizedBox(
              height: 36,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                scrollDirection: Axis.horizontal,
                children: IdeaTag.values.map((tag) {
                  final sel = _selectedTag == tag;
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedTag = tag);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: sel ? colors.accent : colors.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: sel ? colors.accent : colors.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.tagIcons[tag]!,
                            size: 13,
                            color: sel
                                ? colors.background
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            widget.tagLabels[tag]!,
                            style: PulpitFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: sel
                                  ? colors.background
                                  : colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            // Text field
            TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 6,
              minLines: 3,
              style: PulpitFonts.inter(
                fontSize: 15,
                height: 1.6,
                color: colors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: "What's on your mind? Jot it down…",
                hintStyle: PulpitFonts.inter(
                  fontSize: 15,
                  color: colors.textSecondary.withValues(alpha: 0.6),
                ),
                filled: true,
                fillColor: colors.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colors.accent, width: 1.5),
                ),
                contentPadding: const EdgeInsets.all(14),
              ),
            ),
            const SizedBox(height: 16),
            // Save button
            GestureDetector(
              onTap: () {
                final text = _controller.text.trim();
                if (text.isEmpty) return;
                HapticFeedback.mediumImpact();
                widget.onSave(text, _selectedTag);
                Navigator.pop(context);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  isEdit ? 'Save Changes' : 'Save Idea',
                  style: PulpitFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.background,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
