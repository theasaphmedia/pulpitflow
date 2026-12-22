import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../../core/preview.dart';

/// A short video posted to a church (20261222160000_church_clips.sql).
class ChurchClip {
  const ChurchClip({
    required this.id,
    required this.churchId,
    required this.postedBy,
    this.displayName,
    this.caption,
    this.scriptureRef,
    required this.videoPath,
    required this.durationSeconds,
    required this.createdAt,
  });

  final String id;
  final String churchId;
  final String postedBy;
  final String? displayName;
  final String? caption;
  final String? scriptureRef;

  /// "church_id/file_name" in the church-clips bucket, or a full URL in
  /// preview builds.
  final String videoPath;
  final int durationSeconds;
  final DateTime createdAt;

  String get name => displayName?.trim().isNotEmpty == true
      ? displayName!.trim()
      : 'Your church';

  factory ChurchClip.fromSupabase(Map<String, dynamic> r) => ChurchClip(
    id: r['id'] as String,
    churchId: r['church_id'] as String,
    postedBy: r['posted_by'] as String,
    displayName: r['display_name'] as String?,
    caption: r['caption'] as String?,
    scriptureRef: r['scripture_ref'] as String?,
    videoPath: r['video_path'] as String,
    durationSeconds: (r['duration_seconds'] as num).toInt(),
    createdAt:
        DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );
}

/// Why a clip couldn't be posted, in words for the poster.
class ClipError implements Exception {
  const ClipError(this.message);
  final String message;
  @override
  String toString() => message;
}

class ClipService {
  SupabaseClient get _client => Supabase.instance.client;
  String? get uid =>
      kPulpitPreview ? 'preview-me' : _client.auth.currentUser?.id;

  static const bucket = 'church-clips';
  static const maxBytes = 50 * 1024 * 1024;
  static const maxSeconds = 180;

  static const _types = {
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
    '3gp': 'video/3gpp',
  };

  final _urls = <String, (String, DateTime)>{};

  Future<List<ChurchClip>> list(String churchId) async {
    if (kPulpitPreview) return _preview.list(churchId);
    final rows = await _client
        .from('church_clips')
        .select()
        .eq('church_id', churchId)
        .order('created_at', ascending: false)
        .limit(60);
    return [for (final r in rows) ChurchClip.fromSupabase(r)];
  }

  /// One clip, or null once it's gone.
  Future<ChurchClip?> byId(String churchId, String id) async {
    if (kPulpitPreview) {
      return _preview.list(churchId).where((c) => c.id == id).firstOrNull;
    }
    final row = await _client
        .from('church_clips')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : ChurchClip.fromSupabase(row);
  }

  /// A playable link to [clip]. Signed for an hour and reused for 50 min.
  Future<String> url(ChurchClip clip) async {
    if (kPulpitPreview) return clip.videoPath;
    final cached = _urls[clip.videoPath];
    if (cached != null && DateTime.now().isBefore(cached.$2)) return cached.$1;
    final signed = await _client.storage
        .from(bucket)
        .createSignedUrl(clip.videoPath, 3600);
    _urls[clip.videoPath] = (
      signed,
      DateTime.now().add(const Duration(minutes: 50)),
    );
    return signed;
  }

  /// Uploads a video and posts it to [churchId].
  ///
  /// The file is checked for size before uploading and for length after
  /// (by opening it as the members' phones will), so nothing unplayable or
  /// too long ever reaches the feed.
  Future<void> post({
    required String churchId,
    required Uint8List bytes,
    required String fileName,
    String? caption,
    String? scriptureRef,
    String? displayName,
  }) async {
    if (bytes.lengthInBytes > maxBytes) {
      throw const ClipError(
        'That video is over 50 MB. Trim it or export it at a smaller size, '
        'then try again.',
      );
    }
    final ext = fileName.split('.').last.toLowerCase();
    final type = _types[ext];
    if (type == null) {
      throw const ClipError(
        'Choose an MP4, MOV or WebM video. Most phones record MP4.',
      );
    }
    if (kPulpitPreview) {
      return _preview.add(churchId, caption, scriptureRef, displayName);
    }

    final path = '$churchId/${const Uuid().v4()}.$ext';
    final store = _client.storage.from(bucket);
    try {
      await store.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: type, upsert: false),
      );
    } on StorageException catch (e) {
      throw ClipError(
        e.statusCode == '413'
            ? 'That video is too large to upload. Keep it under 50 MB.'
            : 'The upload didn’t finish. Check your connection and try again.',
      );
    }

    var keep = false;
    try {
      final seconds = await _probeSeconds(
        await store.createSignedUrl(path, 600),
      );
      if (seconds == null) {
        throw const ClipError(
          'That video wouldn’t play. Try exporting it as MP4.',
        );
      }
      if (seconds > maxSeconds) {
        throw const ClipError(
          'Clips can be up to 3 minutes. Trim this one and post it again.',
        );
      }
      await _client.from('church_clips').insert({
        'church_id': churchId,
        'display_name': _clip(displayName, 120),
        'caption': _clip(caption, 300),
        'scripture_ref': _clip(scriptureRef, 60),
        'video_path': path,
        'duration_seconds': seconds < 1 ? 1 : seconds,
      });
      keep = true;
    } on ClipError {
      rethrow;
    } catch (_) {
      throw const ClipError(
        'The clip didn’t post. Check your connection and try again.',
      );
    } finally {
      if (!keep) {
        await store.remove([path]).catchError((_) => <FileObject>[]);
      }
    }
  }

  Future<void> delete(ChurchClip clip) async {
    if (kPulpitPreview) return _preview.delete(clip);
    await _client.from('church_clips').delete().eq('id', clip.id);
    await _client.storage
        .from(bucket)
        .remove([clip.videoPath])
        .catchError((_) => <FileObject>[]);
    _urls.remove(clip.videoPath);
  }

  static Future<int?> _probeSeconds(String url) async {
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await c.initialize().timeout(const Duration(seconds: 45));
      final d = c.value.duration;
      return d == Duration.zero ? null : (d.inMilliseconds / 1000).ceil();
    } catch (_) {
      return null;
    } finally {
      await c.dispose();
    }
  }

  static String? _clip(String? s, int max) {
    final t = s?.trim() ?? '';
    if (t.isEmpty) return null;
    return t.length > max ? t.substring(0, max) : t;
  }

  final _preview = _PreviewClips();
}

/// Sample clips for design preview builds only. On web the preview plays
/// build/web/preview-clip.mp4 when one has been put there; elsewhere it uses
/// Flutter's own documentation samples.
class _PreviewClips {
  static final _butterfly = kIsWeb
      ? Uri.base.resolve('/preview-clip.mp4').toString()
      : 'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4';
  static final _bee = kIsWeb
      ? _butterfly
      : 'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4';

  final _byChurch = <String, List<ChurchClip>>{};
  var _n = 1;

  List<ChurchClip> list(String churchId) => List.of(
    _byChurch.putIfAbsent(churchId, () {
      final now = DateTime.now();
      return [
        ChurchClip(
          id: 'k${_n++}',
          churchId: churchId,
          postedBy: 'u-media',
          displayName: 'Tunde Bakare',
          caption:
              'He sees you in the wilderness, not only in the temple. From '
              'Sunday’s message.',
          scriptureRef: 'Genesis 16:13',
          videoPath: _butterfly,
          durationSeconds: 7,
          createdAt: now.subtract(const Duration(hours: 20)),
        ),
        ChurchClip(
          id: 'k${_n++}',
          churchId: churchId,
          postedBy: 'u-pastor',
          displayName: 'Pastor Adaeze Okafor',
          caption: 'Thanksgiving service, Sunday 28 December at 9:00.',
          videoPath: _bee,
          durationSeconds: 5,
          createdAt: now.subtract(const Duration(days: 3)),
        ),
      ];
    }),
  );

  void add(String churchId, String? caption, String? ref, String? name) {
    list(churchId);
    _byChurch[churchId]!.insert(
      0,
      ChurchClip(
        id: 'k${_n++}',
        churchId: churchId,
        postedBy: 'preview-me',
        displayName: name ?? 'You',
        caption: caption,
        scriptureRef: ref,
        videoPath: _butterfly,
        durationSeconds: 7,
        createdAt: DateTime.now(),
      ),
    );
  }

  void delete(ChurchClip c) =>
      _byChurch[c.churchId]?.removeWhere((x) => x.id == c.id);
}

final clipService = ClipService();
