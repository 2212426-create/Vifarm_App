import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/video_upload/repositories/upload_repository.dart';
import '../../support/memory_firestore.dart';

void main() {
  group('Video Upload Permission & Metadata Rules Test', () {
    late MemoryFirestore fakeFirestore;
    late UploadRepository repository;

    setUp(() {
      fakeFirestore = MemoryFirestore({});
      repository = UploadRepository(
        firestore: fakeFirestore,
        currentUid: () => 'user_abc_456',
      );
    });

    test(
      'saveVideoToFirestore creates document with isPublic: false and moderationStatus: pending',
      () async {
        final videoId = 'test_vid_123';
        final authorId = 'user_abc_456';
        final videoUrl =
            'https://res.cloudinary.com/demo/video/upload/v12345/test.mp4';

        await repository.saveVideoToFirestore(
          videoId: videoId,
          videoUrl: videoUrl,
          description: 'Check video upload permission',
          authorId: authorId,
          username: 'testuser',
          hashtags: ['nongnghiep', 'vifarm'],
          moderationStatus: 'pending',
        );

        final doc = fakeFirestore.documents['videos/$videoId'];
        expect(doc, isNotNull);
        expect(doc!['videoId'], equals(videoId));
        expect(doc['authorId'], equals(authorId));
        expect(doc['moderationStatus'], equals('pending_review'));
        expect(
          fakeFirestore.documents['analysis_requests/${videoId}_v1']?['status'],
          'requested',
        );
        expect(
          doc['isPublic'],
          isFalse,
          reason:
              'Newly created videos must start with isPublic == false to comply with Firestore Security Rules',
        );
        expect(doc['status'], equals('active'));
        expect(doc['mediaState'], equals('pending_analysis'));
        expect(doc['analysisStatus'], equals('queued'));
        expect(doc['copyrightProtectionStatus'], equals('none'));
        expect(doc['appealStatus'], equals('none'));
        expect(doc['activeAppealId'], isNull);
        expect(doc['copyrightExemptionGranted'], isFalse);
      },
    );
  });
}
