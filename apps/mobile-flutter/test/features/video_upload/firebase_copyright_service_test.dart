import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/core/constants/app_constants.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/auth/providers/local_demo_auth_provider.dart';
import 'package:toptop_flutter/features/video_upload/providers/upload_provider.dart';
import 'package:toptop_flutter/features/video_upload/repositories/upload_repository.dart';
import 'package:toptop_flutter/features/video_upload/services/copyright_coordinator_service.dart';
import 'package:toptop_flutter/features/video_upload/services/firebase_copyright_service.dart';

class _NoopUploadRepository implements UploadRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseCopyrightService extends FirebaseCopyrightService {
  final StreamController<CoordinatorVideoStatus> _controller =
      StreamController<CoordinatorVideoStatus>.broadcast();
  bool submitted = false;
  bool? lastProtectedFlag;

  _FakeFirebaseCopyrightService()
      : super(
          firestore: _FakeFirestore(),
          storage: _FakeStorage(),
          uploadRepository: _NoopUploadRepository(),
        );

  @override
  Future<CoordinatorUploadCompleteResult> submitVideoForCopyrightAnalysis({
    required XFile file,
    required String videoId,
    required String authorId,
    required String username,
    required String title,
    required String description,
    required List<String> hashtags,
    required bool isCopyrightProtected,
    required void Function(double progress) onProgress,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
    void Function()? onFinalizingMetadata,
    String? location,
    bool allowDownload = true,
    bool allowDuet = true,
    String? topic,
    bool isSponsored = false,
    String? crop,
    String? growthStage,
    String? region,
    String? relatedJournalId,
    List<String>? taggedProductIds,
    int? durationSeconds,
    int assetVersion = 1,
  }) async {
    submitted = true;
    lastProtectedFlag = isCopyrightProtected;
    onProgress(1.0);
    return CoordinatorUploadCompleteResult(
      videoId: videoId,
      assetVersion: assetVersion,
      analysisGeneration: 1,
      jobId: '',
      createdNewJob: true,
      jobStatus: 'queued',
      mediaState: 'pending_analysis',
      moderationStatus: 'pending_review',
      isPublic: false,
      copyrightProtectionRequested: isCopyrightProtected,
      copyrightProtectionStatus:
          isCopyrightProtected ? 'pending_approval' : 'none',
    );
  }

  @override
  Stream<CoordinatorVideoStatus> watchVideoStatus(String videoId) {
    return _controller.stream;
  }

  void emitStatus(CoordinatorVideoStatus status) {
    _controller.add(status);
  }

  Future<void> dispose() => _controller.close();
}

class _FakeFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage implements FirebaseStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('UploadNotifier official Firebase mode (VF-AI-006)', () {
    test('submits pending video without Local Demo Mode and updates via Firestore stream', () async {
      final fakeService = _FakeFirebaseCopyrightService();
      final notifier = UploadNotifier(
        _NoopUploadRepository(),
        firebaseCopyright: fakeService,
        isLocalDemoMode: false,
        maxPollDuration: const Duration(seconds: 5),
      );

      final fakeFile = XFile.fromData(
        Uint8List.fromList([0, 0, 0, 24]),
        name: 'test.mp4',
      );

      final future = notifier.uploadAndSaveVideo(
        file: fakeFile,
        description: 'Video nông nghiệp #saurien',
        authorId: 'uid_creator_a',
        username: 'creator_a',
        hashtags: const ['saurien'],
        isCopyrightProtected: true,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeService.submitted, isTrue);
      expect(fakeService.lastProtectedFlag, isTrue);

      fakeService.emitStatus(
        const CoordinatorVideoStatus(
          videoId: 'vid_1',
          authorId: 'uid_creator_a',
          title: 'Video nông nghiệp',
          description: 'Video nông nghiệp #saurien',
          topic: 'farming_experience',
          hashtags: ['saurien'],
          isPublic: false,
          mediaState: 'validated',
          moderationStatus: 'pending_review',
          copyrightProtectionRequested: true,
          copyrightProtectionStatus: 'pending_approval',
          jobId: 'job_fb_1',
          jobStatus: 'completed',
          analysisStatus: 'completed',
          conclusion: 'no_match_above_threshold',
          candidateCount: 0,
        ),
      );

      final ok = await future;
      expect(ok, isTrue);
      expect(notifier.state.status, UploadStatus.noMatchPendingReview);
      expect(notifier.state.jobId, 'job_fb_1');
      expect(notifier.state.copyrightProtectionStatus, 'pending_approval');

      await fakeService.dispose();
    });

    test('maps matched similarity candidate and rejection reason cleanly', () async {
      final fakeService = _FakeFirebaseCopyrightService();
      final notifier = UploadNotifier(
        _NoopUploadRepository(),
        firebaseCopyright: fakeService,
        isLocalDemoMode: false,
        maxPollDuration: const Duration(seconds: 5),
      );

      final fakeFile = XFile.fromData(
        Uint8List.fromList([0, 0, 0, 24]),
        name: 'reup.mp4',
      );

      final future = notifier.uploadAndSaveVideo(
        file: fakeFile,
        description: 'Video reup',
        authorId: 'uid_creator_b',
        username: 'creator_b',
        hashtags: const [],
        isCopyrightProtected: false,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      fakeService.emitStatus(
        const CoordinatorVideoStatus(
          videoId: 'vid_2',
          authorId: 'uid_creator_b',
          title: 'Video reup',
          description: 'Video reup',
          topic: '',
          hashtags: [],
          isPublic: false,
          mediaState: 'validated',
          moderationStatus: 'pending_review',
          copyrightProtectionRequested: false,
          copyrightProtectionStatus: 'none',
          jobId: 'job_fb_2',
          jobStatus: 'completed',
          analysisStatus: 'completed',
          conclusion: 'similarity_candidates_found',
          candidateCount: 1,
        ),
      );

      final ok = await future;
      expect(ok, isTrue);
      expect(notifier.state.status, UploadStatus.matchedPendingReview);
      expect(notifier.state.candidateCount, 1);

      await fakeService.dispose();
    });

    test(
      'default production build ignores stale Local Demo session in SharedPreferences',
      () async {
        expect(AppConstants.localDemoMode, isFalse);
        SharedPreferences.setMockInitialValues({
          AppConstants.localDemoTokenStorageKey: 'stale-demo-token',
          AppConstants.localDemoUserStorageKey: jsonEncode({
            'userId': 'creator_a',
            'username': 'creator_a',
            'displayName': 'Creator A (Stale)',
            'role': 'user',
            'status': 'active',
          }),
        });

        final offlineCoordinator = CopyrightCoordinatorService(
          baseUrl: 'http://10.0.2.2:8010',
          client: MockClient(
            (_) async => http.Response('offline', 503),
          ),
        );
        final container = ProviderContainer(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(null)),
            coordinatorServiceFactoryProvider
                .overrideWithValue((_) => offlineCoordinator),
          ],
        );
        addTearDown(container.dispose);

        container.read(localDemoAuthProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(container.read(isLocalDemoModeProvider), isFalse);
        expect(container.read(isAuthenticatedProvider), isFalse);
        expect(container.read(effectiveUserIdProvider), isNull);
      },
    );
  });
}
