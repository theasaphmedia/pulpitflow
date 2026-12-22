import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/church_model.dart';
import '../../../data/services/community_service.dart';
import '../../../data/services/safety_service.dart';
import '../../../shared/state/church_provider.dart';
import '../../../shared/state/profile_provider.dart';
import '../../../shared/state/safety_provider.dart';
import '../../../shared/state/theme_provider.dart';
import '../widgets/safety_actions.dart';

/// One group's conversation.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.groupId, this.embedded = false});

  final String groupId;

  /// True beside the group list on desktop, where Back has nowhere to go.
  final bool embedded;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send(ChurchGroup g) async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await communityService.send(
        g,
        text,
        displayName: ref.read(profileProvider).value?.fullName,
      );
      _input.clear();
      HapticFeedback.lightImpact();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Your message didn’t send. Check your connection '
              'and tap send again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PulpitColors.of(ref.watch(themeProvider));
    final mine = ref.watch(myChurchProvider).value;
    final groups = mine == null
        ? null
        : ref.watch(churchGroupsProvider(mine.church.id)).value;
    final group = groups?.where((g) => g.id == widget.groupId).firstOrNull;
    void back() =>
        context.canPop() ? context.pop() : context.go('/church/community');

    if (mine == null || group == null) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: c.background,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: back,
            icon: Icon(PhosphorIconsLight.caretLeft, color: c.textPrimary),
          ),
        ),
        body: Center(
          child: groups == null
              ? const CircularProgressIndicator()
              : Text(
                  'This group is no longer here.',
                  style: PulpitType.label(c),
                ),
        ),
      );
    }

    final leads = mine.role.leads;
    final canPost = !group.announcements || leads;
    final me = communityService.uid;
    final roles = {
      for (final m
          in ref.watch(churchMembersProvider(mine.church.id)).value ??
              const <ChurchMember>[])
        m.userId: m.role,
    };
    final blocked = ref.watch(blockedIdsProvider);
    final messages = ref
        .watch(groupMessagesProvider(group.id))
        .whenData(
          (list) => [
            for (final m in list)
              if (!blocked.contains(m.userId)) m,
          ],
        );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              colors: c,
              group: group,
              church: mine.church,
              onBack: widget.embedded ? null : back,
            ),
            Divider(height: 1, color: c.border),
            Expanded(
              child: messages.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Messages didn’t load. Check your connection and open '
                      'the group again.',
                      textAlign: TextAlign.center,
                      style: PulpitType.label(c),
                    ),
                  ),
                ),
                data: (list) => list.isEmpty
                    ? _Empty(colors: c, group: group, canPost: canPost)
                    : _MessageList(
                        colors: c,
                        messages: list,
                        me: me,
                        roles: roles,
                        canModerate: leads,
                      ),
              ),
            ),
            if (canPost)
              _Composer(
                colors: c,
                controller: _input,
                sending: _sending,
                hint: group.announcements
                    ? 'Write a notice for everyone'
                    : 'Message ${group.name}',
                onSend: () => _send(group),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsLight.lockSimple,
                      size: 16,
                      color: c.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Only your church leaders post here.',
                        style: PulpitFonts.inter(
                          fontSize: 13,
                          color: c.textSecondary,
                        ),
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
}

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.group,
    required this.church,
    required this.onBack,
  });

  final PulpitColors colors;
  final ChurchGroup group;
  final Church church;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 16, 10),
      child: Row(
        children: [
          if (onBack == null)
            const SizedBox(width: 16)
          else
            IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: Icon(PhosphorIconsLight.caretLeft, color: c.textPrimary),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  church.name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitType.eyebrow(c.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulpitFonts.display(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (group.announcements)
            Icon(PhosphorIconsLight.megaphoneSimple, size: 20, color: c.accent),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.colors,
    required this.group,
    required this.canPost,
  });

  final PulpitColors colors;
  final ChurchGroup group;
  final bool canPost;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PhosphorIconsLight.chatsCircle,
              size: 40,
              color: colors.accent,
            ),
            const SizedBox(height: 12),
            Text(
              group.announcements ? 'No notices yet' : 'Nothing here yet',
              style: PulpitFonts.display(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              canPost
                  ? (group.announcements
                        ? 'Notices you post here reach everyone in the church.'
                        : 'Start the conversation: a greeting, a prayer '
                              'request or a plan for the week.')
                  : 'Your leaders’ notices will appear here.',
              textAlign: TextAlign.center,
              style: PulpitFonts.inter(
                fontSize: 14,
                height: 1.5,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.colors,
    required this.messages,
    required this.me,
    required this.roles,
    required this.canModerate,
  });

  final PulpitColors colors;
  final List<ChurchMessage> messages;
  final String? me;
  final Map<String, ChurchRole> roles;
  final bool canModerate;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    // Reversed so the list starts at the newest message, at the bottom.
    return ListView.builder(
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      itemCount: messages.length,
      itemBuilder: (context, i) {
        final idx = messages.length - 1 - i;
        final m = messages[idx];
        final prev = idx > 0 ? messages[idx - 1] : null;
        final newDay = prev == null || !_sameDay(prev.createdAt, m.createdAt);
        final grouped =
            !newDay &&
            prev.userId == m.userId &&
            m.createdAt.difference(prev.createdAt).inMinutes < 5;
        return Column(
          children: [
            if (newDay)
              _DayLabel(colors: colors, day: m.createdAt, locale: locale),
            _Bubble(
              colors: colors,
              message: m,
              mine: m.userId == me,
              showName: !grouped,
              role: roles[m.userId],
              canDelete: m.userId == me || canModerate,
              locale: locale,
            ),
          ],
        );
      },
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel({
    required this.colors,
    required this.day,
    required this.locale,
  });

  final PulpitColors colors;
  final DateTime day;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final diff = today.difference(d).inDays;
    final label = diff == 0
        ? 'Today'
        : diff == 1
        ? 'Yesterday'
        : DateFormat.MMMMEEEEd(locale).format(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        label.toUpperCase(),
        style: PulpitType.eyebrow(colors.textSecondary),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.colors,
    required this.message,
    required this.mine,
    required this.showName,
    required this.role,
    required this.canDelete,
    required this.locale,
  });

  final PulpitColors colors;
  final ChurchMessage message;
  final bool mine;
  final bool showName;
  final ChurchRole? role;
  final bool canDelete;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final m = message;
    final cream = c.isDark ? const Color(0xFFF1EBDF) : c.textPrimary;
    final ink = c.isDark ? const Color(0xFF17130C) : c.background;
    final bg = mine ? cream : c.card;
    final fg = mine ? ink : c.textPrimary;
    final time = DateFormat.jm(locale).format(m.createdAt);
    final tag = role != null && role != ChurchRole.member ? role!.label : null;

    return Padding(
      padding: EdgeInsets.only(top: showName ? 10 : 3),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.8,
          ),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (showName && !mine)
                Padding(
                  padding: const EdgeInsets.only(left: 6, bottom: 4),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: m.name),
                        if (tag != null)
                          TextSpan(
                            text: '  ·  $tag',
                            style: PulpitFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    style: PulpitFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                ),
              Semantics(
                label: '${mine ? 'You' : m.name}, $time: ${m.body}',
                excludeSemantics: true,
                onLongPress: () => _actions(context),
                child: Material(
                  color: bg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: mine ? BorderSide.none : BorderSide(color: c.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onLongPress: () => _actions(context),
                    onSecondaryTap: () => _actions(context),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            m.body,
                            style: PulpitFonts.inter(
                              fontSize: 15,
                              height: 1.45,
                              color: fg,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            time,
                            style: PulpitFonts.inter(
                              fontSize: 11,
                              color: fg.withValues(alpha: 0.6),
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
        ),
      ),
    );
  }

  Future<void> _actions(BuildContext context) async {
    HapticFeedback.selectionClick();
    final c = colors;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(PhosphorIconsLight.copy, color: c.textPrimary),
              title: const Text('Copy Message'),
              onTap: () => Navigator.pop(ctx, 'copy'),
            ),
            if (!mine) ...[
              ListTile(
                leading: Icon(PhosphorIconsLight.flag, color: c.textPrimary),
                title: const Text('Report Message'),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
              ListTile(
                leading: Icon(
                  PhosphorIconsLight.prohibit,
                  color: c.textPrimary,
                ),
                title: Text('Block ${message.name}'),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            ],
            if (canDelete)
              ListTile(
                leading: Icon(PhosphorIconsLight.trash, color: c.error),
                title: Text(
                  mine ? 'Delete Message' : 'Remove for Everyone',
                  style: TextStyle(color: c.error),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.body));
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Message copied')));
      }
    } else if (choice == 'report') {
      await reportPost(
        context,
        kind: ReportKind.message,
        contentId: message.id,
        churchId: message.churchId,
        authorName: message.name,
        excerpt: message.body,
      );
    } else if (choice == 'block') {
      await blockAuthor(context, userId: message.userId, name: message.name);
    } else if (choice == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: c.surface,
          title: Text(mine ? 'Delete your message?' : 'Remove this message?'),
          content: const Text('It disappears for everyone in the group.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep It'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Delete', style: TextStyle(color: c.error)),
            ),
          ],
        ),
      );
      if (ok == true) {
        try {
          await communityService.delete(message);
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('That didn’t delete. Try again.')),
            );
          }
        }
      }
    }
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.colors,
    required this.controller,
    required this.sending,
    required this.hint,
    required this.onSend,
  });

  final PulpitColors colors;
  final TextEditingController controller;
  final bool sending;
  final String hint;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
      decoration: BoxDecoration(
        color: c.background,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 5,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              style: PulpitFonts.inter(fontSize: 15.5, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: '$hint…',
                hintStyle: PulpitFonts.inter(
                  fontSize: 15.5,
                  color: c.textSecondary,
                ),
                counterText: '',
                filled: true,
                fillColor: c.card,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(color: c.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(color: c.accent, width: 1.3),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, v, _) {
              final ready = v.text.trim().isNotEmpty && !sending;
              return IconButton.filled(
                tooltip: 'Send',
                onPressed: ready ? onSend : null,
                style: IconButton.styleFrom(
                  backgroundColor: c.accent,
                  disabledBackgroundColor: c.card,
                  minimumSize: const Size(46, 46),
                ),
                icon: sending
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.textPrimary,
                        ),
                      )
                    : Icon(
                        PhosphorIconsFill.paperPlaneRight,
                        size: 20,
                        color: ready ? c.background : c.textSecondary,
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}
