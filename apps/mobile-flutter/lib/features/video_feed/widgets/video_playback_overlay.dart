import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Playback truth comes from the controller. User intent only distinguishes an
/// intentional pause from initialization, buffering or a route/lifecycle pause.
class VideoPlaybackOverlay extends StatelessWidget {
  final VideoPlayerValue value;
  final bool pausedByUser;
  const VideoPlaybackOverlay({
    super.key,
    required this.value,
    required this.pausedByUser,
  });
  @override
  Widget build(BuildContext context) {
    if (!value.isInitialized || value.hasError) return const SizedBox.shrink();
    if (value.isBuffering) {
      return const IgnorePointer(
        child: Center(child: CircularProgressIndicator(color: Colors.white70)),
      );
    }
    if (pausedByUser && !value.isPlaying) {
      return IgnorePointer(
        child: Center(
          child: Semantics(
            label: 'Phát video',
            button: true,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow,
                size: 50,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
