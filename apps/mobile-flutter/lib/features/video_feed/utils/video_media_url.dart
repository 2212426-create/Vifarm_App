import 'package:flutter/foundation.dart';

import '../constants/video_feed_constants.dart';
import '../models/video_model.dart';

/// Pure helpers for WP7 playback/thumbnail URL resolution and strict public-feed gating.
class VideoMediaUrl {
  VideoMediaUrl._();

  static final RegExp _cloudinaryVideoUploadPattern = RegExp(
    r'^(https?://res\.cloudinary\.com/[^/]+/video/upload/)(.+)$',
    caseSensitive: false,
  );

  /// Returns true ONLY when the video is approved and marked public.
  /// Never allows `pending_review`, `pending`, `rejected`, or `copyright_restricted`.
  static bool isPubliclyPlayable(VideoModel video) {
    return video.moderationStatus.trim().toLowerCase() == 'approved' &&
        video.isPublic;
  }

  /// Normalizes Android emulator loopback host (`10.0.2.2`) when running on non-Android platforms.
  static String normalizeLoopbackHost(String url) {
    final trimmed = url.trim();
    if (trimmed.contains('10.0.2.2') &&
        (kIsWeb || defaultTargetPlatform != TargetPlatform.android)) {
      return trimmed.replaceAll('10.0.2.2', '127.0.0.1');
    }
    return trimmed;
  }

  /// Resolves the best playback URL for a public approved video.
  /// - Returns empty string if the video is not publicly playable.
  /// - Prefers explicit `playbackUrl` when present on the Firestore document.
  /// - Falls back safely to derived Cloudinary H.264/720p (or 480p in Data Saver)
  ///   ONLY for raw `res.cloudinary.com/.../video/upload/...` URLs without existing transforms.
  /// - Leaves non-Cloudinary URLs untouched.
  static String resolvePlaybackUrl(
    VideoModel video, {
    bool dataSaver = false,
  }) {
    if (!isPubliclyPlayable(video)) {
      return '';
    }

    final explicitPlayback = video.playbackUrl?.trim() ?? '';
    if (explicitPlayback.isNotEmpty) {
      final normalized = normalizeLoopbackHost(explicitPlayback);
      if (dataSaver) {
        return _maybeDowngradeCloudinaryPlayback(normalized);
      }
      return normalized;
    }

    final rawUri = normalizeLoopbackHost(video.videoUri);
    if (rawUri.isEmpty) return '';

    final derived = deriveCloudinaryPlaybackUrl(rawUri, dataSaver: dataSaver);
    return derived ?? rawUri;
  }

  /// Returns the raw fallback URL (`videoUri`) when an optimized `playbackUrl` fails.
  static String resolveFallbackPlaybackUrl(VideoModel video) {
    if (!isPubliclyPlayable(video)) {
      return '';
    }
    return normalizeLoopbackHost(video.videoUri);
  }

  /// Resolves the best thumbnail URL for showing a poster frame before video first-frame render.
  static String resolveThumbnailUrl(VideoModel video) {
    if (!isPubliclyPlayable(video)) {
      return '';
    }

    final explicitThumb = video.thumbnailUrl?.trim() ?? '';
    if (explicitThumb.isNotEmpty) {
      return normalizeLoopbackHost(explicitThumb);
    }

    final rawUri = normalizeLoopbackHost(video.videoUri);
    if (rawUri.isEmpty) return '';

    return deriveCloudinaryThumbnailUrl(rawUri) ?? '';
  }

  /// Derives a safe Cloudinary H.264/MP4 delivery URL for raw `/video/upload/` URLs.
  /// Returns null for non-Cloudinary URLs or URLs that already contain transformations.
  static String? deriveCloudinaryPlaybackUrl(
    String rawUrl, {
    bool dataSaver = false,
  }) {
    final parsed = _splitCloudinaryVideoPath(rawUrl);
    if (parsed == null) return null;

    if (parsed.hasTransforms) {
      return dataSaver
          ? _maybeDowngradeCloudinaryPlayback(rawUrl)
          : rawUrl;
    }

    final transform = dataSaver
        ? VideoFeedConstants.dataSaverPlaybackTransform
        : VideoFeedConstants.defaultPlaybackTransform;
    final mp4Tail = _replaceVideoExtension(parsed.assetTail, '.mp4');
    return '${parsed.prefix}$transform/$mp4Tail';
  }

  /// Derives a lightweight JPG first-frame poster URL from a Cloudinary `/video/upload/` URL.
  static String? deriveCloudinaryThumbnailUrl(String rawUrl) {
    final parsed = _splitCloudinaryVideoPath(rawUrl);
    if (parsed == null) return null;

    final jpgTail = _replaceVideoExtension(parsed.assetTail, '.jpg');
    return '${parsed.prefix}${VideoFeedConstants.defaultThumbnailTransform}/$jpgTail';
  }

  static String _maybeDowngradeCloudinaryPlayback(String url) {
    if (!url.contains(VideoFeedConstants.cloudinaryHost)) return url;
    if (url.contains(VideoFeedConstants.defaultPlaybackTransform)) {
      return url.replaceFirst(
        VideoFeedConstants.defaultPlaybackTransform,
        VideoFeedConstants.dataSaverPlaybackTransform,
      );
    }
    return url;
  }

  static _CloudinaryPathParts? _splitCloudinaryVideoPath(String rawUrl) {
    final match = _cloudinaryVideoUploadPattern.firstMatch(rawUrl.trim());
    if (match == null) return null;

    final prefix = match.group(1)!;
    final rest = match.group(2)!;
    final segments = rest.split('/');
    if (segments.isEmpty) return null;

    // Cloudinary upload paths typically look like:
    // - v1234567/folder/file.mp4 (no transforms)
    // - folder/file.mp4 (no transforms)
    // - f_mp4,vc_h264,.../v1234567/folder/file.mp4 (already transformed)
    final first = segments.first;
    final isVersionSegment = RegExp(r'^v\d+$').hasMatch(first);
    final looksLikeTransform = !isVersionSegment &&
        (first.contains(',') ||
            RegExp(r'^(f|vc|q|br|w|h|c|so|eo|ar|g|ac|af|fps)_')
                .hasMatch(first));

    if (looksLikeTransform) {
      final versionOrTailIdx = segments.length > 1 ? 1 : 0;
      return _CloudinaryPathParts(
        prefix: prefix,
        hasTransforms: true,
        assetTail: segments.sublist(versionOrTailIdx).join('/'),
      );
    }

    return _CloudinaryPathParts(
      prefix: prefix,
      hasTransforms: false,
      assetTail: rest,
    );
  }

  static String _replaceVideoExtension(String path, String newExt) {
    final queryIdx = path.indexOf('?');
    final cleanPath = queryIdx >= 0 ? path.substring(0, queryIdx) : path;
    final dotIdx = cleanPath.lastIndexOf('.');
    final slashIdx = cleanPath.lastIndexOf('/');
    if (dotIdx > slashIdx && dotIdx >= 0) {
      return '${cleanPath.substring(0, dotIdx)}$newExt';
    }
    return '$cleanPath$newExt';
  }
}

class _CloudinaryPathParts {
  final String prefix;
  final bool hasTransforms;
  final String assetTail;

  const _CloudinaryPathParts({
    required this.prefix,
    required this.hasTransforms,
    required this.assetTail,
  });
}
