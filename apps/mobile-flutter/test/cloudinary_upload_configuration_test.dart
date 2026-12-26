import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';

void main() {
  test('default upload configuration comes from public Dart defines', () {
    final service = CloudinaryMediaService();
    const shared = String.fromEnvironment('CLOUDINARY_UPLOAD_PRESET');
    expect(
      service.cloudName,
      const String.fromEnvironment('CLOUDINARY_CLOUD_NAME'),
    );
    expect(
      service.videoUploadPreset,
      const String.fromEnvironment(
        'CLOUDINARY_VIDEO_UPLOAD_PRESET',
        defaultValue: shared,
      ),
    );
    expect(
      service.imageUploadPreset,
      const String.fromEnvironment(
        'CLOUDINARY_IMAGE_UPLOAD_PRESET',
        defaultValue: shared,
      ),
    );
  });
  final file = XFile.fromData(
    Uint8List.fromList([1, 2, 3]),
    name: 'test.webm',
    mimeType: 'video/webm',
  );
  test(
    'new upload uses selected cloud, resource-specific preset and original bytes without eager derivatives',
    () async {
      final bytes = <int>[1, 2, 3];
      final client = MockClient((request) async {
        expect(request.url.host, 'api.cloudinary.com');
        final type = request.url.path.contains('/video/') ? 'video' : 'image';
        expect(request.url.path, '/v1_1/qa-new-cloud/$type/upload');
        expect(request.body, contains('qa_${type}_preset'));
        expect(request.body, isNot(contains('name="eager"')));
        expect(request.body, isNot(contains('name="transformation"')));
        expect(request.bodyBytes, containsAllInOrder(bytes));
        return http.Response(
          '{"secure_url":"https://res.cloudinary.com/qa-new-cloud/$type/upload/v1/test.${type == 'video' ? 'webm' : 'png'}"}',
          200,
        );
      });
      final service = CloudinaryMediaService(
        cloudName: 'qa-new-cloud',
        videoUploadPreset: 'qa_video_preset',
        imageUploadPreset: 'qa_image_preset',
        client: client,
      );
      expect(
        await service.uploadVideo(file: file),
        contains('/qa-new-cloud/video/upload/'),
      );
      expect(
        await service.uploadImage(
          file: XFile.fromData(
            Uint8List.fromList(bytes),
            name: 'test.png',
            mimeType: 'image/png',
          ),
        ),
        contains('/qa-new-cloud/image/upload/'),
      );
    },
  );
  test(
    'missing or malformed configuration fails before sending any request',
    () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 500);
      });
      for (final config in [
        ('', 'preset'),
        ('../other', 'preset'),
        ('cloud', ''),
      ]) {
        final service = CloudinaryMediaService(
          cloudName: config.$1,
          uploadPreset: config.$2,
          client: client,
        );
        await expectLater(service.uploadVideo(file: file), throwsStateError);
      }
      expect(calls, 0);
    },
  );
  test('switching upload account never rewrites an old cloud delivery URL', () {
    const source =
        'https://res.cloudinary.com/old-cloud/video/upload/v123/folder/original.webm';
    final playback = CloudinaryMediaUrlBuilder.buildPlaybackUrl(source);
    final thumbnail = CloudinaryMediaUrlBuilder.buildThumbnailUrl(source);
    expect(playback, startsWith('https://res.cloudinary.com/old-cloud/'));
    expect(thumbnail, startsWith('https://res.cloudinary.com/old-cloud/'));
    expect(CloudinaryMediaUrlBuilder.buildThumbnailUrl(playback), thumbnail);
    expect(CloudinaryMediaUrlBuilder.buildPlaybackUrl(thumbnail), playback);
  });
}
