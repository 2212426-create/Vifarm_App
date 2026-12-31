import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/media/cloudinary_image.dart';
import 'package:toptop_flutter/core/media/media_thumbnail.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';
import 'package:toptop_flutter/features/video_feed/services/video_controller_pool.dart';

void main() {
  const raw =
      'https://res.cloudinary.com/kept-cloud/image/upload/v123/folder/avatar.jpg';
  test(
    'image sizes use only three reusable buckets and preserve source cloud/path',
    () {
      expect(
        cloudinaryImageDelivery(raw, displayWidth: 40),
        contains('/c_limit,w_160/q_auto/f_auto/v123/folder/avatar.jpg'),
      );
      expect(
        cloudinaryImageDelivery(raw, displayWidth: 200),
        contains('/c_limit,w_480/'),
      );
      expect(
        cloudinaryImageDelivery(raw, displayWidth: 600),
        contains('/c_limit,w_960/'),
      );
      final once = cloudinaryImageDelivery(raw);
      expect(cloudinaryImageDelivery(once), once);
      expect(once, startsWith('https://res.cloudinary.com/kept-cloud/'));
    },
  );
  test(
    'non-Cloudinary, signed, explicit transforms and query URLs are untouched',
    () {
      for (final url in [
        'https://example.test/avatar.jpg',
        '$raw?token=keep',
        raw.replaceFirst('/upload/', '/upload/s--signature--/'),
        raw.replaceFirst('/upload/', '/upload/t_existing/'),
      ]) {
        expect(cloudinaryImageDelivery(url), url);
      }
    },
  );
  test('all video thumbnail surfaces reuse the same existing derivative', () {
    const source =
        'https://res.cloudinary.com/kept-cloud/video/upload/v123/folder/clip.mp4';
    expect(
      cloudinaryVideoThumbnail(source),
      CloudinaryMediaUrlBuilder.buildThumbnailUrl(source),
    );
    expect(
      cloudinaryVideoThumbnail(cloudinaryVideoThumbnail(source)),
      cloudinaryVideoThumbnail(source),
    );
  });
  test('bandwidth conserving pool does not initialize future pages', () {
    final pool = VideoControllerPool(conserveBandwidth: true);
    expect(pool.effectivePreloadAhead, 0);
    pool.dispose();
  });
}
