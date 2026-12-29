import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// One line in the inbox.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.link,
    this.churchId,
    required this.at,
    this.read = false,
  });

  final String id;

  /// 'live', 'notice', 'chat', 'event', 'plan', 'clip', 'report' or 'team'.
  final String kind;
  final String title;
  final String body;

  /// The page it opens, always one of ours.
  final String link;
  final String? churchId;
  final DateTime at;
  final bool read;

  factory AppNotification.fromSupabase(Map<String, dynamic> r) =>
      AppNotification(
        id: r['id'] as String,
        kind: r['kind'] as String,
        title: r['title'] as String,
        body: r['body'] as String? ?? '',
        link: r['link'] as String,
        churchId: r['church_id'] as String?,
        at: DateTime.parse(r['created_at'] as String).toLocal(),
        read: r['read_at'] != null,
      );
}

/// What a person can switch off, as stored in notification_settings.
const notificationKinds = [
  ('live', 'Live sermons', 'When your pastor starts preaching'),
  ('notice', 'Announcements', 'Notices from your church’s leaders'),
  ('chat', 'Group messages', 'One for each group until you open it'),
  ('event', 'Events', 'New events, and changes to ones you’ve joined'),
  ('plan', 'Reading plans', 'When your pastor shares a new plan'),
  ('clip', 'Clips', 'New sermon moments and notices'),
];

/// The inbox (20261229160000_notifications.sql). The database fills it.
class NotificationService {
  SupabaseClient get _client => Supabase.instance.client;
  String? get _uid => _client.auth.currentUser?.id;

  /// The latest 50, newest first, updated as they arrive.
  Stream<List<AppNotification>> watch() {
    if (kPulpitPreview) return _previewStream();
    final uid = _uid;
    if (uid == null) return Stream.value(const []);
    return _client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', uid)
        .order('created_at')
        .limit(50)
        .map((rows) => [for (final r in rows) AppNotification.fromSupabase(r)]);
  }

  /// Marks one read, or everything when [id] is null.
  Future<void> markRead([String? id]) async {
    if (kPulpitPreview) {
      _preview = [
        for (final n in _preview)
          AppNotification(
            id: n.id,
            kind: n.kind,
            title: n.title,
            body: n.body,
            link: n.link,
            churchId: n.churchId,
            at: n.at,
            read: n.read || id == null || n.id == id,
          ),
      ];
      _previewChanged?.call();
      return;
    }
    final uid = _uid;
    if (uid == null) return;
    var q = _client
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', uid)
        .isFilter('read_at', null);
    if (id != null) q = q.eq('id', id);
    await q;
  }

  /// Clears what's older than two months.
  Future<void> tidy() async {
    final uid = kPulpitPreview ? null : _uid;
    if (uid == null) return;
    final before = DateTime.now().subtract(const Duration(days: 60));
    await _client
        .from('notifications')
        .delete()
        .eq('user_id', uid)
        .lt('created_at', before.toUtc().toIso8601String());
  }

  /// The kinds this person has switched off.
  Future<Set<String>> off() async {
    if (kPulpitPreview) return {..._previewOff};
    final uid = _uid;
    if (uid == null) return const {};
    final row = await _client
        .from('notification_settings')
        .select('off')
        .eq('user_id', uid)
        .maybeSingle();
    return {...?(row?['off'] as List?)?.cast<String>()};
  }

  Future<void> setOff(Set<String> kinds) async {
    if (kPulpitPreview) {
      _previewOff = {...kinds};
      return;
    }
    await _client.from('notification_settings').upsert({
      'user_id': _uid,
      'off': kinds.toList(),
    });
  }

  // ── Preview ──────────────────────────────────────────────────────────────

  var _previewOff = <String>{};
  void Function()? _previewChanged;

  Stream<List<AppNotification>> _previewStream() => Stream.multi((c) {
    void send() => c.add(_preview);
    _previewChanged = send;
    send();
  });

  late List<AppNotification> _preview = () {
    final now = DateTime.now();
    AppNotification n(
      String kind,
      String title,
      String body,
      String link,
      Duration ago, {
      bool read = false,
    }) => AppNotification(
      id: '$kind$title',
      kind: kind,
      title: title,
      body: body,
      link: link,
      at: now.subtract(ago),
      read: read,
    );
    return [
      n(
        'live',
        'Grace Chapel is live',
        'The God Who Sees',
        '/church',
        const Duration(minutes: 12),
      ),
      n(
        'chat',
        'Church Family',
        'Kemi Adeyemi: Good morning, everyone. Who’s bringing the drinks?',
        '/church/community',
        const Duration(hours: 2),
      ),
      n(
        'event',
        'New event at Grace Chapel',
        'New Year Prayer Night',
        '/church/events',
        const Duration(hours: 26),
      ),
      n(
        'plan',
        'New reading plan at Grace Chapel',
        'Names of God: a week with the One who sees',
        '/church/plans',
        const Duration(days: 3),
        read: true,
      ),
      n(
        'team',
        'Grace Chapel is verified',
        'Everyone can see its badge.',
        '/church/verify',
        const Duration(days: 9),
        read: true,
      ),
    ];
  }();
}

final notificationService = NotificationService();
