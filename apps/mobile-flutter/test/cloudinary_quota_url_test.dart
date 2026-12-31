import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';

void main() {
  const original =
      'https://res.cloudinary.com/dbxinpidm/video/upload/v171234/folder/clip.mov';
  test(
    'playback URL is stable when already optimized; original contract is unchanged',
    () {
      final once = CloudinaryMediaUrlBuilder.buildPlaybackUrl(original);
      expect(CloudinaryMediaUrlBuilder.buildPlaybackUrl(once), once);
      expect(original, endsWith('/v171234/folder/clip.mov'));
      expect(
        once,
        contains('/${CloudinaryMediaUrlBuilder.playbackTransform}/v171234/'),
      );
    },
  );
  test('thumbnail URL does not accumulate duplicate transformation chains', () {
    final once = CloudinaryMediaUrlBuilder.buildThumbnailUrl(original);
    expect(CloudinaryMediaUrlBuilder.buildThumbnailUrl(once), once);
    expect(once, endsWith('/folder/clip.jpg'));
  });
}
