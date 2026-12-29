import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/constants/scripture_data.dart';
import '../../../data/models/sermon_model.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/sermon_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../../../shared/widgets/brand.dart';
import '../../../shared/widgets/theme_picker.dart';
import '../../../shared/widgets/pulpit_ui.dart'
    show
        PulpitCard,
        PulpitSermonSkeleton,
        pulpitFlameRefreshSliver,
        PulpitEmptyState,
        PulpitEmptyStateType;

class SermonListScreen extends ConsumerStatefulWidget {
  const SermonListScreen({super.key});

  @override
  ConsumerState<SermonListScreen> createState() => _SermonListScreenState();
}

class _SermonListScreenState extends ConsumerState<SermonListScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isSearching = false;
  SermonStatus? _statusFilter; // null = All

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Sermon> _filterSermons(List<Sermon> all) {
    final sermons = _statusFilter == null
        ? all
        : all.where((s) => s.status == _statusFilter).toList();
    if (_searchQuery.isEmpty) return sermons;
    final q = _searchQuery.toLowerCase();
    return sermons.where((s) {
      if (s.title.toLowerCase().contains(q)) return true;
      if (s.scriptureRefs.any((r) => r.toLowerCase().contains(q))) return true;
      if (s.series?.toLowerCase().contains(q) ?? false) return true;
      for (final block in s.blocks) {
        if (block.content.toLowerCase().contains(q)) return true;
      }
      return false;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final sermonsAsync = ref.watch(sermonProvider);
    final pulpitTheme = ref.watch(themeProvider);
    final colors = PulpitColors.of(pulpitTheme);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, colors, pulpitTheme),
            if (_isSearching) _buildSearchBar(colors),
            _buildStatusChips(colors, sermonsAsync.value ?? const []),
            Expanded(
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  // Pull-to-refresh re-runs SermonNotifier.refresh() (local
                  // reload + cloud re-sync) — the notifier already exposed
                  // this specifically "for pull-to-refresh" but nothing in
                  // the UI ever actually triggered it until now.
                  pulpitFlameRefreshSliver(
                    colors: colors,
                    onRefresh: () =>
                        ref.read(sermonProvider.notifier).refresh(),
                  ),
                  ...sermonsAsync.when(
                    // PulpitSermonSkeleton already existed for exactly this
                    // moment but was never actually wired in — this screen
                    // was showing a bare spinner instead of the shaped
                    // skeleton every other polished list-loading state in
                    // the app uses.
                    loading: () => [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        sliver: SliverList.builder(
                          itemCount: 4,
                          itemBuilder: (_, _) => const PulpitSermonSkeleton(),
                        ),
                      ),
                    ],
                    error: (e, _) => [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Text(
                            'Something went wrong',
                            style: PulpitFonts.inter(color: colors.accent),
                          ),
                        ),
                      ),
                    ],
                    data: (sermons) {
                      final filtered = _filterSermons(sermons);
                      return filtered.isEmpty &&
                              (_searchQuery.isNotEmpty || _statusFilter != null)
                          ? [
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: _buildEmptySearch(colors),
                              ),
                            ]
                          : _buildSermonListSlivers(
                              context,
                              filtered,
                              colors,
                              pulpitTheme,
                              sermons.isEmpty,
                            );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: _buildFAB(context, colors),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    PulpitColors colors,
    PulpitTheme pulpitTheme,
  ) {
    Widget round(
      IconData icon,
      String tip,
      VoidCallback onTap, {
      bool active = false,
    }) {
      return Tooltip(
        message: tip,
        child: Material(
          color: active ? colors.textPrimary : colors.card,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                icon,
                size: 20,
                color: active ? colors.background : colors.textPrimary,
              ),
            ),
          ),
        ),
      );
    }

    final total = ref.watch(sermonProvider).value?.length ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  total == 0 ? 'SERMONS' : 'SERMONS · $total',
                  style: PulpitType.eyebrow(colors.textSecondary),
                ),
                const SizedBox(height: 6),
                Semantics(
                  header: true,
                  label: 'Your sermons',
                  child: ExcludeSemantics(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Your '),
                          TextSpan(
                            text: 'sermons',
                            style: PulpitType.accentItalic(colors, size: 36),
                          ),
                        ],
                      ),
                      style: PulpitType.headline(colors, size: 36),
                    ),
                  ),
                ),
              ],
            ),
          ),
          round(
            _isSearching
                ? PhosphorIconsLight.x
                : PhosphorIconsLight.magnifyingGlass,
            _isSearching ? 'Close search' : 'Search sermons',
            () => setState(() {
              _isSearching = !_isSearching;
              if (!_isSearching) {
                _searchQuery = '';
                _searchController.clear();
              }
            }),
            active: _isSearching,
          ),
          const SizedBox(width: 8),
          round(
            colors.isDark ? PhosphorIconsLight.sun : PhosphorIconsLight.moon,
            'Change theme',
            () => showPulpitThemePicker(context),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.1, end: 0);
  }

  /// Pill filters, the pattern readers already know from Bible apps:
  /// the active pill is filled, the rest sit quietly on the card colour.
  Widget _buildStatusChips(PulpitColors colors, List<Sermon> sermons) {
    int count(SermonStatus? st) => st == null
        ? sermons.length
        : sermons.where((s) => s.status == st).length;
    const options = [
      (null, 'All'),
      (SermonStatus.draft, 'Drafts'),
      (SermonStatus.ready, 'Ready'),
      (SermonStatus.preached, 'Preached'),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        children: [
          for (final (status, label) in options) ...[
            Builder(
              builder: (context) {
                final selected = _statusFilter == status;
                final n = count(status);
                return Semantics(
                  button: true,
                  selected: selected,
                  label: '$label, $n',
                  excludeSemantics: true,
                  child: Material(
                    color: selected ? colors.textPrimary : colors.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _statusFilter = status);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Center(
                          child: Text(
                            n > 0 && status != null ? '$label  $n' : label,
                            style: PulpitFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? colors.background
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchBar(PulpitColors colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.accent.withValues(alpha: 0.3)),
      ),
      child: TextField(
        controller: _searchController,
        autofocus: true,
        style: PulpitFonts.inter(fontSize: 15, color: colors.textPrimary),
        decoration: InputDecoration(
          hintText: 'Search sermons, scriptures...',
          hintStyle: PulpitFonts.inter(
            color: colors.textSecondary,
            fontSize: 15,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: colors.accent,
            size: 20,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(
                    Icons.clear_rounded,
                    color: colors.textSecondary,
                    size: 18,
                  ),
                  tooltip: 'Clear search',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
        onChanged: (v) => setState(() => _searchQuery = v),
      ),
    ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.2, end: 0);
  }

  List<Widget> _buildSermonListSlivers(
    BuildContext context,
    List<Sermon> sermons,
    PulpitColors colors,
    PulpitTheme pulpitTheme,
    bool isEmpty,
  ) {
    if (sermons.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _buildEmptyState(context, colors),
        ),
      ];
    }
    final next = _upNext(sermons);
    final showNext =
        next != null && _searchQuery.isEmpty && _statusFilter == null;
    if (showNext) sermons = [...sermons]..remove(next);
    return [
      if (showNext)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          sliver: SliverToBoxAdapter(
            child: _UpNextBlock(
              sermon: next,
              palette: pulpitTheme.palette,
              onOpen: () => context.push('/sermons/${next.id}/edit'),
              onPreach: () => context.push('/sermons/${next.id}/preach'),
            ).animate().fadeIn(duration: 400.ms),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 140),
        sliver: SliverList.builder(
          itemCount: sermons.length,
          itemBuilder: (context, index) {
            final sermonIndex = index;

            final sermon = sermons[sermonIndex];
            return SermonCard(
              sermon: sermon,
              colors: colors,
              index: sermonIndex,
              onTap: () => context.push('/sermons/${sermon.id}/edit'),
              onPreach: () => context.push('/sermons/${sermon.id}/preach'),
              onPlan:
                  sermon.scriptureCount > 0 &&
                      (ref.watch(myChurchProvider).value?.role.leads ?? false)
                  ? () => context.push('/church/plans/edit?sermon=${sermon.id}')
                  : null,
              onDuplicate: () =>
                  ref.read(sermonProvider.notifier).duplicateSermon(sermon),
              onDelete: () => _confirmDelete(context, sermon, colors),
              onStatusChange: (status) => _changeStatus(sermon, status),
            );
          },
        ),
      ),
    ];
  }

  /// The next sermon scheduled for today or later that is not yet preached.
  Sermon? _upNext(List<Sermon> sermons) {
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming =
        sermons
            .where(
              (s) =>
                  s.scheduledDate != null &&
                  s.status != SermonStatus.preached &&
                  !DateUtils.dateOnly(s.scheduledDate!).isBefore(today),
            )
            .toList()
          ..sort((a, b) => a.scheduledDate!.compareTo(b.scheduledDate!));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  // Was a hand-rolled Column with a plain fadeIn — meanwhile a fully-built
  // PulpitEmptyState widget (illustrated icon + staggered fade/slide-in) sat
  // unused in pulpit_ui.dart. Same "duplicate path, only one half wired up"
  // shape as the backspace bug — wiring the real thing in instead of
  // hand-animating a second copy.
  Widget _buildEmptyState(BuildContext context, PulpitColors colors) {
    return const PulpitEmptyState(type: PulpitEmptyStateType.sermons);
  }

  Widget _buildEmptySearch(PulpitColors colors) {
    return const PulpitEmptyState(type: PulpitEmptyStateType.search);
  }

  Widget _buildFAB(BuildContext context, PulpitColors colors) {
    return FloatingActionButton.extended(
      onPressed: () => _showCreateSermonSheet(context, colors),
      backgroundColor: colors.accent,
      foregroundColor: colors.onAccent,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: const Icon(PhosphorIconsLight.plus),
      label: Text(
        'New Sermon',
        style: PulpitFonts.inter(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.5, end: 0);
  }

  void _changeStatus(Sermon sermon, SermonStatus status) async {
    HapticFeedback.selectionClick();
    final updated = sermon.copyWith(status: status);
    await ref.read(sermonProvider.notifier).updateSermon(updated);
  }

  void _showCreateSermonSheet(BuildContext context, PulpitColors colors) {
    final titleController = TextEditingController();
    String selectedTranslation = 'KJV';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            // autofocus:true below guarantees the keyboard opens the
            // instant this sheet appears — on a small device (SM-A125F,
            // 360x640dp) the keyboard alone can eat close to half the
            // screen, and this sheet's content (title, translation picker,
            // button) doesn't reliably fit in what's left. Without this
            // scroll wrapper it's a silent RenderFlex overflow, not just a
            // cramped layout.
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'New Sermon',
                  style: PulpitFonts.cormorantGaramond(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: titleController,
                  autofocus: true,
                  style: PulpitFonts.inter(color: colors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Sermon Title',
                    hintText: 'e.g. The Power of Grace',
                    filled: true,
                    fillColor: colors.card,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.accent, width: 1.5),
                    ),
                    labelStyle: PulpitFonts.inter(color: colors.textSecondary),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Default Translation',
                  style: PulpitFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: availableTranslations.map((t) {
                    final isSelected = selectedTranslation == t.code;
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setModalState(() => selectedTranslation = t.code);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected ? colors.accent : colors.card,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? colors.accent : colors.border,
                          ),
                        ),
                        child: Text(
                          t.shortName,
                          style: PulpitFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? colors.background
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (titleController.text.trim().isEmpty) return;
                      HapticFeedback.mediumImpact();
                      final sermon = await ref
                          .read(sermonProvider.notifier)
                          .addSermon(
                            titleController.text.trim(),
                            selectedTranslation,
                          );
                      if (context.mounted) {
                        Navigator.pop(context);
                        context.push('/sermons/${sermon.id}/edit');
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.background,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Create Sermon',
                      style: PulpitFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    Sermon sermon,
    PulpitColors colors,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Sermon',
          style: PulpitFonts.cormorantGaramond(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
        content: Text(
          'Are you sure you want to delete "${sermon.title}"? This cannot be undone.',
          style: PulpitFonts.inter(fontSize: 14, color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: PulpitFonts.inter(color: colors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () {
              HapticFeedback.mediumImpact();
              ref.read(sermonProvider.notifier).deleteSermon(sermon.id);
              Navigator.pop(context);
            },
            child: Text(
              'Delete',
              style: PulpitFonts.inter(
                color: Colors.red,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sermon Card ─────────────────────────────
class SermonCard extends StatelessWidget {
  final Sermon sermon;
  final PulpitColors colors;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onPreach;
  final VoidCallback onDuplicate;

  /// Makes a church reading plan; null when there's nothing to make it from.
  final VoidCallback? onPlan;
  final VoidCallback onDelete;
  final Function(SermonStatus) onStatusChange;

  const SermonCard({
    super.key,
    required this.sermon,
    required this.colors,
    required this.index,
    required this.onTap,
    required this.onPreach,
    required this.onDuplicate,
    this.onPlan,
    required this.onDelete,
    required this.onStatusChange,
  });

  @override
  Widget build(BuildContext context) {
    return PulpitCard(
          colors: colors,
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        sermon.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PulpitFonts.display(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (value) {
                        // Delete itself still lands on the confirm
                        // dialog's own mediumImpact when actually
                        // confirmed — this is just "an option was
                        // picked", same tier as every other menu/chip
                        // selection in the app.
                        HapticFeedback.selectionClick();
                        if (value == 'duplicate') onDuplicate();
                        if (value == 'plan') onPlan?.call();
                        if (value == 'delete') onDelete();
                        if (value == 'draft') {
                          onStatusChange(SermonStatus.draft);
                        }
                        if (value == 'ready') {
                          onStatusChange(SermonStatus.ready);
                        }
                        if (value == 'preached') {
                          onStatusChange(SermonStatus.preached);
                        }
                      },
                      color: colors.card,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: colors.textSecondary,
                        size: 20,
                      ),
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'duplicate',
                          child: _menuItem(
                            Icons.copy_rounded,
                            'Duplicate',
                            colors.accent,
                            colors,
                          ),
                        ),
                        if (onPlan != null)
                          PopupMenuItem(
                            value: 'plan',
                            child: _menuItem(
                              PhosphorIconsLight.bookmarkSimple,
                              'Make a Reading Plan',
                              colors.accent,
                              colors,
                            ),
                          ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'draft',
                          child: _menuItem(
                            Icons.edit_outlined,
                            'Mark as Draft',
                            sermon.status == SermonStatus.draft
                                ? colors.accent
                                : colors.textSecondary,
                            colors,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'ready',
                          child: _menuItem(
                            Icons.check_circle_outline,
                            'Mark as Ready',
                            sermon.status == SermonStatus.ready
                                ? Colors.green
                                : colors.textSecondary,
                            colors,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'preached',
                          child: _menuItem(
                            Icons.mic_rounded,
                            'Mark as Preached',
                            sermon.status == SermonStatus.preached
                                ? colors.accent
                                : colors.textSecondary,
                            colors,
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: _menuItem(
                            Icons.delete_outline_rounded,
                            'Delete',
                            Colors.red,
                            colors,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    _statusLabel(sermon.status),
                    sermon.defaultTranslation,
                    '${sermon.scriptureCount} scripture${sermon.scriptureCount == 1 ? '' : 's'}',
                  ].join(' · ').toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.eyebrow(
                    sermon.status == SermonStatus.ready
                        ? colors.accent
                        : colors.textSecondary,
                  ).copyWith(fontSize: 10.5),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Edited ${_formatDate(sermon.updatedAt)}',
                      style: PulpitType.caption(colors),
                    ),
                    Semantics(
                      button: true,
                      label: 'Preach ${sermon.title}',
                      excludeSemantics: true,
                      child: Material(
                        color: colors.textPrimary,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            onPreach();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  PhosphorIconsFill.play,
                                  size: 12,
                                  color: colors.background,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Preach',
                                  style: PulpitFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: colors.background,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        )
        .animate()
        .fadeIn(
          duration: 400.ms,
          delay: Duration(milliseconds: index * 60),
        )
        .slideY(begin: 0.08, end: 0);
  }

  String _statusLabel(SermonStatus s) => switch (s) {
    SermonStatus.draft => 'Draft',
    SermonStatus.ready => 'Ready',
    SermonStatus.preached => 'Preached',
  };

  Widget _menuItem(
    IconData icon,
    String label,
    Color iconColor,
    PulpitColors colors,
  ) {
    return Row(
      children: [
        Icon(icon, size: 16, color: iconColor),
        const SizedBox(width: 8),
        Text(
          label,
          style: PulpitFonts.inter(fontSize: 13, color: colors.textPrimary),
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inDays == 0) return 'today';
    if (diff.inDays == 1) return 'yesterday';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return DateFormat('MMM d').format(date);
  }
}

// ── Up next ─────────────────────────────────────────────────────────────────

/// The next scheduled sermon, set in the old-gold block with one dark tile.
class _UpNextBlock extends StatelessWidget {
  const _UpNextBlock({
    required this.sermon,
    required this.palette,
    required this.onOpen,
    required this.onPreach,
  });

  final Sermon sermon;
  final PulpitPalette palette;
  final VoidCallback onOpen;
  final VoidCallback onPreach;

  String _when(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final today = DateUtils.dateOnly(DateTime.now());
    final d = DateUtils.dateOnly(sermon.scheduledDate!);
    final days = d.difference(today).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    if (days < 7) return 'This ${DateFormat('EEEE', locale).format(d)}';
    return DateFormat('EEE d MMM', locale).format(d);
  }

  @override
  Widget build(BuildContext context) {
    final t = BlockTones.of(palette);
    final when = _when(context);
    final meta = [
      switch (sermon.status) {
        SermonStatus.draft => 'Draft',
        SermonStatus.ready => 'Ready',
        SermonStatus.preached => 'Preached',
      },
      sermon.defaultTranslation,
      '${sermon.scriptureCount} scripture${sermon.scriptureCount == 1 ? '' : 's'}',
    ].join(' · ');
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
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Text(
              'UP NEXT · ${when.toUpperCase()}',
              style: PulpitType.eyebrow(t.onBlock),
            ),
          ),
          Material(
            color: t.tile,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sermon.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitFonts.display(
                        fontSize: 24,
                        fontWeight: FontWeight.w300,
                        height: 1.12,
                        letterSpacing: -0.5,
                        color: t.tileText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      meta.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PulpitType.eyebrow(t.tileSoft),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Open to keep writing',
                            style: PulpitFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: t.tileSoft,
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Preach ${sermon.title}',
                          excludeSemantics: true,
                          child: Material(
                            color: t.tileText,
                            borderRadius: BorderRadius.circular(10),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                HapticFeedback.mediumImpact();
                                onPreach();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      PhosphorIconsFill.play,
                                      size: 12,
                                      color: t.tile,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Preach',
                                      style: PulpitFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: t.tile,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
