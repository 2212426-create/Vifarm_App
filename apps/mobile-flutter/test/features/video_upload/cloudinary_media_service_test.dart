import 'dart:typed_data';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';

void main() {
  test(
    'upload timeout does not retry or claim that the file was rejected',
    () async {
      var calls = 0;
      final client = MockClient((_) {
        calls++;
        return Completer<http.Response>().future;
      });
      final service = CloudinaryMediaService(
        cloudName: 'local',
        uploadPreset: 'local',
        client: client,
        uploadTimeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        service.uploadImage(
          file: XFile.fromData(Uint8List.fromList([1]), name: 'local.jpg'),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Chưa nhận được xác nhận'),
          ),
        ),
      );
      expect(calls, 1);
      client.close();
    },
  );
  test('upload errors never expose upstream response bodies', () async {
    final client = MockClient(
      (_) async => http.Response('PRIVATE-UPSTREAM-TEXT', 403),
    );
    final service = CloudinaryMediaService(
      cloudName: 'local',
      uploadPreset: 'local',
      client: client,
    );
    await expectLater(
      service.uploadImage(
        file: XFile.fromData(Uint8List.fromList([1]), name: 'local.jpg'),
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          isNot(contains('PRIVATE-UPSTREAM-TEXT')),
        ),
      ),
    );
    client.close();
  });
  group('CloudinaryMediaService Tests', () {
    test('uploadImage successfully returns secure_url', () async {
      final mockClient = MockClient((request) async {
        expect(
          request.url.toString(),
          contains('api.cloudinary.com/v1_1/dbxinpidm/image/upload'),
        );
        expect(request.body, contains('toptopclone'));
        return http.Response(
          '{"secure_url": "https://res.cloudinary.com/dbxinpidm/image/upload/v12345/sample.jpg"}',
          200,
        );
      });

      final service = CloudinaryMediaService(
        cloudName: 'dbxinpidm',
        uploadPreset: 'toptopclone',
        client: mockClient,
      );
      final file = XFile.fromData(
        Uint8List.fromList([1, 2, 3, 4]),
        name: 'sample.jpg',
        mimeType: 'image/jpeg',
      );

      final url = await service.uploadImage(file: file, folder: 'vifarm/test');
      expect(
        url,
        equals(
          'https://res.cloudinary.com/dbxinpidm/image/upload/v12345/sample.jpg',
        ),
      );
    });

    test('uploadVideo successfully returns secure_url', () async {
      final mockClient = MockClient((request) async {
        expect(
          request.url.toString(),
          contains('api.cloudinary.com/v1_1/dbxinpidm/video/upload'),
        );
        expect(request.body, contains('toptopclone'));
        return http.Response(
          '{"secure_url": "https://res.cloudinary.com/dbxinpidm/video/upload/v12345/sample.mp4"}',
          200,
        );
      });

      final service = CloudinaryMediaService(
        cloudName: 'dbxinpidm',
        uploadPreset: 'toptopclone',
        client: mockClient,
      );
      final file = XFile.fromData(
        Uint8List.fromList([1, 2, 3, 4, 5]),
        name: 'sample.mp4',
        mimeType: 'video/mp4',
      );

      final url = await service.uploadVideo(
        file: file,
        folder: 'vifarm/videos',
      );
      expect(
        url,
        equals(
          'https://res.cloudinary.com/dbxinpidm/video/upload/v12345/sample.mp4',
        ),
      );
    });

    test('uploadImage throws exception when file size exceeds limit', () async {
      final service = CloudinaryMediaService();
      final largeBytes = Uint8List(100);
      final file = XFile.fromData(largeBytes, name: 'large.jpg');

      expect(
        () => service.uploadImage(file: file, maxSizeBytes: 50),
        throwsA(isA<Exception>()),
      );
    });
  });
}
