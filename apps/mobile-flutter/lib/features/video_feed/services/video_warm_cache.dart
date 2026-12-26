import 'dart:async';
import 'package:video_player/video_player.dart';
import '../models/video_model.dart';
import '../utils/video_media_url.dart';

class WarmVideo {
  WarmVideo(this.controller) : ready = controller.initialize();
  final VideoPlayerController controller;
  final Future<void> ready;
}

/// At most two paused upcoming players; mounted widgets own acquired players.
class VideoWarmCache {
  static final _pending = <String, WarmVideo>{};
  static WarmVideo acquire(VideoModel video) {
    final url = VideoMediaUrl.resolvePlaybackUrl(video);
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw StateError('Video chưa sẵn sàng để phát.');
    }
    return _pending.remove(url) ??
        WarmVideo(VideoPlayerController.networkUrl(uri));
  }

  static Future<void> preload(VideoModel video) async {
    final url = VideoMediaUrl.resolvePlaybackUrl(video);
    if (url.isEmpty || _pending.containsKey(url)) return;
    while (_pending.length >= 2) {
      final first = _pending.keys.first;
      final removed = _pending.remove(first)!;
      unawaited(removed.controller.dispose());
    }
    final warm = acquire(video);
    _pending[url] = warm;
    try {
      await warm.ready;
      if (_pending[url] == warm) {
        await warm.controller.setVolume(0);
        await warm.controller.pause();
      }
    } catch (_) {
      if (_pending[url] == warm) {
        _pending.remove(url);
        await warm.controller.dispose();
      }
    }
  }

  static void clear() {
    for (final warm in _pending.values) {
      unawaited(warm.controller.dispose());
    }
    _pending.clear();
  }
}
