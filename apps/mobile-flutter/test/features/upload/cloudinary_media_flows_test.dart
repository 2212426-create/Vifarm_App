import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';

void main() {
  group('Cloudinary Media Flows & Folder Strategy Tests', () {
    test(
      'uploadImage correctly sends custom folder parameters to Cloudinary API',
      () async {
        String? capturedFolder;
        String? capturedPreset;
        String? capturedResourceType;

        final mockClient = MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/image/upload')) {
            capturedResourceType = 'image';
          } else if (path.contains('/video/upload')) {
            capturedResourceType = 'video';
          }

          final body = request.body;
          final folderMatch = RegExp(
            r'name="folder"\r\n\r\n([^\r\n]+)',
          ).firstMatch(body);
          if (folderMatch != null) {
            capturedFolder = folderMatch.group(1);
          }

          final presetMatch = RegExp(
            r'name="upload_preset"\r\n\r\n([^\r\n]+)',
          ).firstMatch(body);
          if (presetMatch != null) {
            capturedPreset = presetMatch.group(1);
          }

          return http.Response(
            '{"secure_url": "https://res.cloudinary.com/dbxinpidm/image/upload/v12345/vifarm/products/seller_1/sample.jpg"}',
            200,
          );
        });

        final service = CloudinaryMediaService(
          cloudName: 'dbxinpidm',
          uploadPreset: 'toptopclone',
          client: mockClient,
        );
        final sampleFile = XFile.fromData(
          Uint8List.fromList([1, 2, 3, 4]),
          name: 'product.jpg',
        );

        final url = await service.uploadImage(
          file: sampleFile,
          folder: 'vifarm/products/seller_1',
        );

        expect(
          url,
          equals(
            'https://res.cloudinary.com/dbxinpidm/image/upload/v12345/vifarm/products/seller_1/sample.jpg',
          ),
        );
        expect(capturedResourceType, equals('image'));
        expect(capturedPreset, equals('toptopclone'));
        expect(capturedFolder, equals('vifarm/products/seller_1'));
      },
    );

    test('User avatar upload folder strategy (vifarm/avatars/uid)', () async {
      String? capturedFolder;

      final mockClient = MockClient((request) async {
        final body = request.body;
        final folderMatch = RegExp(
          r'name="folder"\r\n\r\n([^\r\n]+)',
        ).firstMatch(body);
        if (folderMatch != null) {
          capturedFolder = folderMatch.group(1);
        }

        return http.Response(
          '{"secure_url": "https://res.cloudinary.com/dbxinpidm/image/upload/v12345/vifarm/avatars/user_999/avatar.jpg"}',
          200,
        );
      });

      final service = CloudinaryMediaService(
        cloudName: 'dbxinpidm',
        uploadPreset: 'toptopclone',
        client: mockClient,
      );
      final sampleFile = XFile.fromData(
        Uint8List.fromList([10, 20, 30]),
        name: 'avatar.jpg',
      );

      final url = await service.uploadImage(
        file: sampleFile,
        folder: 'vifarm/avatars/user_999',
      );

      expect(url, contains('vifarm/avatars/user_999'));
      expect(capturedFolder, equals('vifarm/avatars/user_999'));
    });

    test(
      'Store avatar and cover folder strategy (vifarm/stores/ownerId)',
      () async {
        String? capturedFolder;

        final mockClient = MockClient((request) async {
          final body = request.body;
          final folderMatch = RegExp(
            r'name="folder"\r\n\r\n([^\r\n]+)',
          ).firstMatch(body);
          if (folderMatch != null) {
            capturedFolder = folderMatch.group(1);
          }

          return http.Response(
            '{"secure_url": "https://res.cloudinary.com/dbxinpidm/image/upload/v12345/vifarm/stores/owner_888/cover.jpg"}',
            200,
          );
        });

        final service = CloudinaryMediaService(
          cloudName: 'dbxinpidm',
          uploadPreset: 'toptopclone',
          client: mockClient,
        );
        final sampleFile = XFile.fromData(
          Uint8List.fromList([5, 6, 7]),
          name: 'cover.jpg',
        );

        final url = await service.uploadImage(
          file: sampleFile,
          folder: 'vifarm/stores/owner_888',
        );

        expect(url, contains('vifarm/stores/owner_888'));
        expect(capturedFolder, equals('vifarm/stores/owner_888'));
      },
    );

    test('Group chat avatar folder strategy (vifarm/groups)', () async {
      String? capturedFolder;

      final mockClient = MockClient((request) async {
        final body = request.body;
        final folderMatch = RegExp(
          r'name="folder"\r\n\r\n([^\r\n]+)',
        ).firstMatch(body);
        if (folderMatch != null) {
          capturedFolder = folderMatch.group(1);
        }

        return http.Response(
          '{"secure_url": "https://res.cloudinary.com/dbxinpidm/image/upload/v12345/vifarm/groups/group_pic.jpg"}',
          200,
        );
      });

      final service = CloudinaryMediaService(
        cloudName: 'dbxinpidm',
        uploadPreset: 'toptopclone',
        client: mockClient,
      );
      final sampleFile = XFile.fromData(
        Uint8List.fromList([8, 9, 10]),
        name: 'group.jpg',
      );

      final url = await service.uploadImage(
        file: sampleFile,
        folder: 'vifarm/groups',
      );

      expect(url, contains('vifarm/groups'));
      expect(capturedFolder, equals('vifarm/groups'));
    });

    test(
      'Video upload folder strategy (vifarm/videos) and video endpoint',
      () async {
        String? capturedFolder;
        String? capturedResourceType;

        final mockClient = MockClient((request) async {
          if (request.url.path.contains('/video/upload')) {
            capturedResourceType = 'video';
          }

          final body = request.body;
          final folderMatch = RegExp(
            r'name="folder"\r\n\r\n([^\r\n]+)',
          ).firstMatch(body);
          if (folderMatch != null) {
            capturedFolder = folderMatch.group(1);
          }

          return http.Response(
            '{"secure_url": "https://res.cloudinary.com/dbxinpidm/video/upload/v12345/vifarm/videos/farm.mp4"}',
            200,
          );
        });

        final service = CloudinaryMediaService(
          cloudName: 'dbxinpidm',
          uploadPreset: 'toptopclone',
          client: mockClient,
        );
        final sampleFile = XFile.fromData(
          Uint8List.fromList([1, 2, 3, 4, 5, 6]),
          name: 'farm.mp4',
        );

        final url = await service.uploadVideo(
          file: sampleFile,
          folder: 'vifarm/videos',
        );

        expect(
          url,
          equals(
            'https://res.cloudinary.com/dbxinpidm/video/upload/v12345/vifarm/videos/farm.mp4',
          ),
        );
        expect(capturedResourceType, equals('video'));
        expect(capturedFolder, equals('vifarm/videos'));
      },
    );

    test('Error handling when Cloudinary API returns non-200 status', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          '{"error": {"message": "Invalid upload preset"}}',
          400,
        );
      });

      final service = CloudinaryMediaService(
        cloudName: 'dbxinpidm',
        uploadPreset: 'toptopclone',
        client: mockClient,
      );
      final sampleFile = XFile.fromData(
        Uint8List.fromList([1, 2]),
        name: 'test.jpg',
      );

      expect(
        () => service.uploadImage(file: sampleFile),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'description',
            contains('400'),
          ),
        ),
      );
    });
  });
}
