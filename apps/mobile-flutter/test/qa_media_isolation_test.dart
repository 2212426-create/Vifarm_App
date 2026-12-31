import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';

void main() {
  test(
    'QA blocks external image/video upload before reading media or making requests',
    () async {
      var requests = 0;
      final service = CloudinaryMediaService(
        blockExternalUploads: true,
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );
      final file = XFile('qa-file-intentionally-absent');
      await expectLater(service.uploadImage(file: file), throwsStateError);
      await expectLater(service.uploadVideo(file: file), throwsStateError);
      expect(requests, 0);
    },
  );
}
