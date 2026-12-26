import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/features/auth/providers/local_demo_auth_provider.dart';
import 'package:toptop_flutter/features/video_upload/layouts/my_copyright_videos_screen.dart';
import 'package:toptop_flutter/features/video_upload/providers/upload_provider.dart';
import 'package:toptop_flutter/features/video_upload/repositories/upload_repository.dart';
import 'package:toptop_flutter/features/video_upload/services/copyright_coordinator_service.dart';

class _StubUploadRepository implements UploadRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CoordinatorVideoStatus neutral wording & state mapping', () {
    test(
      'similarity match stays pending_review and never claims infringement',
      () {
        final status = CoordinatorVideoStatus.fromJson({
          'videoId': 'v_match_1',
          'authorId': 'creator_a',
          'title': 'Demo similarity',
          'description': 'desc',
          'topic': 'farming_experience',
          'hashtags': ['rice'],
          'isPublic': false,
          'mediaState': 'pending_review',
          'moderationStatus': 'pending_review',
          'copyrightProtectionRequested': true,
          'copyrightProtectionStatus': 'pending_approval',
          'jobId': 'job_1',
          'jobStatus': 'completed',
          'analysisStatus': 'completed',
          'conclusion': 'similarity_candidates_found',
          'candidateCount': 2,
          'limitations': [],
        });

        expect(status.hasSimilarityMatch, isTrue);
        expect(status.isWaitingHumanReview, isTrue);
        expect(status.isTerminal, isTrue);
        expect(status.displayStatusLabel, contains('tương đồng'));
        expect(status.displayStatusLabel, isNot(contains('vi phạm bản quyền')));
        expect(status.displayExplanation, contains('kiểm duyệt viên'));

        final uiState = UploadState.fromCoordinatorStatus(status);
        expect(uiState.status, UploadStatus.matchedPendingReview);
        expect(uiState.isWaitingModeration, isTrue);
      },
    );

    test(
      'no match waits for moderation and states scope limitation honestly',
      () {
        final status = CoordinatorVideoStatus.fromJson({
          'videoId': 'v_nomatch_1',
          'authorId': 'creator_a',
          'title': 'New video',
          'description': '',
          'topic': 'garden_tour',
          'hashtags': const <String>[],
          'isPublic': false,
          'mediaState': 'pending_review',
          'moderationStatus': 'pending_review',
          'copyrightProtectionRequested': false,
          'copyrightProtectionStatus': 'none',
          'jobId': 'job_2',
          'jobStatus': 'completed',
          'analysisStatus': 'completed',
          'conclusion': 'no_match_above_threshold',
          'candidateCount': 0,
        });

        expect(
          status.displayExplanation,
          contains('trong phạm vi dữ liệu đối chiếu'),
        );
        expect(
          UploadState.fromCoordinatorStatus(status).status,
          UploadStatus.noMatchPendingReview,
        );
      },
    );
  });

  group('UploadNotifier Coordinator integration & resilience', () {
    test(
      'uploads real bytes, polls queued -> analyzing -> matchedPendingReview',
      () async {
        var pollCount = 0;
        String? capturedVideoId;
        bool uploadCompleteCalledWithProtect = false;

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/media/upload') {
            expect(request.headers['Authorization'], 'Bearer test-token');
            expect(request.bodyBytes.length, 4);
            return http.Response(
              jsonEncode({
                'storageObject': 'local_media/obj1.mp4',
                'objectGeneration': 'gen_1',
                'serverSha256': 'abc123',
                'sizeBytes': 4,
              }),
              201,
            );
          }
          if (request.url.path == '/api/v1/videos/upload-complete') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedVideoId = body['videoId'] as String;
            uploadCompleteCalledWithProtect =
                body['isCopyrightProtected'] == true;
            return http.Response(
              jsonEncode({
                'videoId': capturedVideoId,
                'assetVersion': 1,
                'analysisGeneration': 1,
                'jobId': 'job_abc',
                'createdNewJob': true,
                'jobStatus': 'queued',
                'mediaState': 'pending_analysis',
                'moderationStatus': 'pending_review',
                'isPublic': false,
                'copyrightProtectionRequested': true,
                'copyrightProtectionStatus': 'pending_protection',
              }),
              201,
            );
          }
          if (request.url.path == '/api/v1/videos/$capturedVideoId/status') {
            pollCount++;
            if (pollCount == 1) {
              return http.Response(
                jsonEncode({
                  'videoId': capturedVideoId,
                  'authorId': 'creator_a',
                  'title': 'Test',
                  'description': 'desc',
                  'topic': 'farming_experience',
                  'hashtags': const <String>[],
                  'isPublic': false,
                  'mediaState': 'analyzing',
                  'moderationStatus': 'pending_review',
                  'copyrightProtectionRequested': true,
                  'copyrightProtectionStatus': 'pending_protection',
                  'jobId': 'job_abc',
                  'jobStatus': 'processing',
                  'analysisStatus': 'processing',
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'videoId': capturedVideoId,
                'authorId': 'creator_a',
                'title': 'Test',
                'description': 'desc',
                'topic': 'farming_experience',
                'hashtags': const <String>[],
                'isPublic': false,
                'mediaState': 'pending_review',
                'moderationStatus': 'pending_review',
                'copyrightProtectionRequested': true,
                'copyrightProtectionStatus': 'pending_protection',
                'jobId': 'job_abc',
                'jobStatus': 'completed',
                'analysisStatus': 'completed',
                'conclusion': 'exact_match_candidate',
                'candidateCount': 1,
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = CopyrightCoordinatorService(
          baseUrl: 'http://127.0.0.1:8010',
          client: mockHttp,
        );

        final notifier = UploadNotifier(
          _StubUploadRepository(),
          coordinator: service,
          coordinatorToken: 'test-token',
          isLocalDemoMode: true,
          pollInterval: const Duration(milliseconds: 5),
          maxPollDuration: const Duration(seconds: 2),
        );

        final fakeFile = XFile.fromData(
          Uint8List.fromList([1, 2, 3, 4]),
          name: 'demo.mp4',
        );

        final ok = await notifier.uploadAndSaveVideo(
          file: fakeFile,
          description: 'Video test',
          authorId: 'creator_a',
          username: 'creator_a',
          hashtags: const ['lúa'],
          isCopyrightProtected: true,
          durationSeconds: 12,
        );

        expect(ok, isTrue);
        expect(uploadCompleteCalledWithProtect, isTrue);
        expect(pollCount, 2);
        expect(notifier.state.status, UploadStatus.matchedPendingReview);
        expect(notifier.state.jobId, 'job_abc');
        expect(notifier.state.copyrightProtectionStatus, 'pending_protection');
      },
    );

    test(
      'retries preserve same videoId and error never bypasses moderation',
      () async {
        final seenVideoIds = <String>[];
        var attempt = 0;

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/media/upload') {
            return http.Response(
              jsonEncode({
                'storageObject': 'local_media/obj2.mp4',
                'objectGeneration': 'gen_2',
                'serverSha256': 'def456',
                'sizeBytes': 4,
              }),
              201,
            );
          }
          if (request.url.path == '/api/v1/videos/upload-complete') {
            attempt++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            seenVideoIds.add(body['videoId'] as String);
            if (attempt == 1) {
              return http.Response(
                jsonEncode({
                  'error': {
                    'code': 'WORKER_UNAVAILABLE',
                    'message': 'Coordinator tạm bận',
                  },
                }),
                503,
              );
            }
            return http.Response(
              jsonEncode({
                'videoId': body['videoId'],
                'assetVersion': 1,
                'analysisGeneration': 1,
                'jobId': 'job_retry',
                'createdNewJob': false,
                'jobStatus': 'queued',
                'mediaState': 'pending_analysis',
                'moderationStatus': 'pending_review',
                'isPublic': false,
                'copyrightProtectionRequested': false,
                'copyrightProtectionStatus': 'none',
              }),
              201,
            );
          }
          if (request.url.path.endsWith('/status')) {
            return http.Response(
              jsonEncode({
                'videoId': seenVideoIds.last,
                'authorId': 'creator_a',
                'title': 'Retry demo',
                'description': '',
                'topic': 'farming_experience',
                'hashtags': const <String>[],
                'isPublic': false,
                'mediaState': 'pending_review',
                'moderationStatus': 'pending_review',
                'copyrightProtectionRequested': false,
                'copyrightProtectionStatus': 'none',
                'jobId': 'job_retry',
                'jobStatus': 'completed',
                'analysisStatus': 'completed',
                'conclusion': 'no_match_in_index',
                'candidateCount': 0,
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = CopyrightCoordinatorService(
          baseUrl: 'http://127.0.0.1:8010',
          client: mockHttp,
        );

        final notifier = UploadNotifier(
          _StubUploadRepository(),
          coordinator: service,
          coordinatorToken: 'test-token',
          isLocalDemoMode: true,
          pollInterval: const Duration(milliseconds: 5),
          maxPollDuration: const Duration(seconds: 2),
        );

        final fakeFile = XFile.fromData(
          Uint8List.fromList([5, 6, 7, 8]),
          name: 'retry.mp4',
        );

        final firstOk = await notifier.uploadAndSaveVideo(
          file: fakeFile,
          description: 'Retry',
          authorId: 'creator_a',
          username: 'creator_a',
          hashtags: const [],
        );
        expect(firstOk, isFalse);
        expect(notifier.state.status, UploadStatus.error);
        expect(notifier.state.videoId, isNotNull);

        final secondOk = await notifier.uploadAndSaveVideo(
          file: fakeFile,
          description: 'Retry',
          authorId: 'creator_a',
          username: 'creator_a',
          hashtags: const [],
        );
        expect(secondOk, isTrue);
        expect(seenVideoIds.length, 2);
        expect(seenVideoIds[0], equals(seenVideoIds[1]));
        expect(notifier.state.status, UploadStatus.noMatchPendingReview);
      },
    );
  });

  group('MyCopyrightVideosScreen widget', () {
    testWidgets('renders uploaded video copyright states from Coordinator', (
      tester,
    ) async {
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'token': 'demo-tok',
              'expiresAt': '2026-12-05T01:56:24.000000Z',
              'user': {
                'userId': 'creator_a',
                'username': 'creator_a',
                'displayName': 'Creator A',
                'role': 'creator',
                'status': 'active',
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/auth/me') {
          return http.Response(
            jsonEncode({
              'user': {
                'userId': 'creator_a',
                'username': 'creator_a',
                'displayName': 'Creator A',
                'role': 'creator',
                'status': 'active',
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/videos/mine') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'videos': [
                  {
                    'videoId': 'v_protected',
                    'authorId': 'creator_a',
                    'title': 'Kỹ thuật chăm sầu riêng',
                    'description': '',
                    'topic': 'farming_experience',
                    'hashtags': const <String>[],
                    'isPublic': true,
                    'mediaState': 'approved',
                    'moderationStatus': 'approved',
                    'copyrightProtectionRequested': true,
                    'copyrightProtectionStatus': 'protected',
                    'jobId': 'job_ok',
                    'jobStatus': 'completed',
                    'analysisStatus': 'completed',
                    'conclusion': 'no_match_in_index',
                    'candidateCount': 0,
                  },
                ],
              }),
            ),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = CopyrightCoordinatorService(
        baseUrl: 'http://127.0.0.1:8010',
        client: mockHttp,
      );

      final container = ProviderContainer(
        overrides: [
          isLocalDemoModeProvider.overrideWithValue(true),
          allowDemoSessionRestoreProvider.overrideWithValue(true),
          coordinatorServiceFactoryProvider.overrideWithValue((_) => service),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(localDemoAuthProvider.notifier)
          .signInDemo(username: 'creator_a', password: 'pw');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MyCopyrightVideosScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Kỹ thuật chăm sầu riêng'), findsOneWidget);
      expect(find.text('Đã đăng'), findsOneWidget);
      expect(find.text('Bảo vệ bản quyền: Đã bật'), findsOneWidget);
    });
  });

  group('VF-AI-005 WP4 Flutter resilience checks', () {
    test(
      'survives transient network drop during polling without bypassing moderation',
      () async {
        var polls = 0;
        String? vid;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/media/upload') {
            return http.Response(
              jsonEncode({
                'storageObject': 'local_media/netdrop.mp4',
                'objectGeneration': 'gen_1',
                'serverSha256': '111222',
                'sizeBytes': 4,
              }),
              201,
            );
          }
          if (request.url.path == '/api/v1/videos/upload-complete') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            vid = body['videoId'] as String;
            return http.Response(
              jsonEncode({
                'videoId': vid,
                'assetVersion': 1,
                'analysisGeneration': 1,
                'jobId': 'job_netdrop',
                'createdNewJob': true,
                'jobStatus': 'queued',
                'mediaState': 'pending_analysis',
                'moderationStatus': 'pending_review',
                'isPublic': false,
                'copyrightProtectionRequested': false,
                'copyrightProtectionStatus': 'none',
              }),
              201,
            );
          }
          if (request.url.path == '/api/v1/videos/$vid/status') {
            polls++;
            if (polls <= 2) {
              throw http.ClientException(
                'Simulated offline drop during polling',
              );
            }
            return http.Response(
              jsonEncode({
                'videoId': vid,
                'authorId': 'creator_a',
                'title': 'Recovered after network drop',
                'description': '',
                'topic': 'farming_experience',
                'hashtags': const <String>[],
                'isPublic': false,
                'mediaState': 'validated',
                'moderationStatus': 'pending_review',
                'copyrightProtectionRequested': false,
                'copyrightProtectionStatus': 'none',
                'jobId': 'job_netdrop',
                'jobStatus': 'completed',
                'analysisStatus': 'completed',
                'conclusion': 'no_match_above_threshold',
                'candidateCount': 0,
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = CopyrightCoordinatorService(
          baseUrl: 'http://127.0.0.1:8010',
          client: mockHttp,
        );
        final notifier = UploadNotifier(
          _StubUploadRepository(),
          coordinator: service,
          coordinatorToken: 'tok',
          isLocalDemoMode: true,
          pollInterval: const Duration(milliseconds: 5),
          maxPollDuration: const Duration(seconds: 2),
        );
        final fakeFile = XFile.fromData(
          Uint8List.fromList([1, 2, 3, 4]),
          name: 'drop.mp4',
        );
        final ok = await notifier.uploadAndSaveVideo(
          file: fakeFile,
          description: 'Drop test',
          authorId: 'creator_a',
          username: 'creator_a',
          hashtags: const [],
        );
        expect(ok, isTrue);
        expect(polls, 3);
        expect(notifier.state.status, UploadStatus.noMatchPendingReview);
        expect(notifier.state.isWaitingModeration, isTrue);
      },
    );

    test(
      'restores Local Demo auth session cleanly across app restart via /api/v1/auth/me',
      () async {
        final storedToken = 'persisted-hmac-token';
        SharedPreferences.setMockInitialValues({
          'copyright_api_url': 'http://10.0.2.2:8010',
          'local_demo_token': storedToken,
          'local_demo_user': jsonEncode({
            'userId': 'creator_a',
            'username': 'creator_a',
            'displayName': 'Creator A (Cached)',
            'role': 'user',
            'status': 'active',
          }),
        });

        var meCalled = false;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            meCalled = true;
            expect(request.headers['Authorization'], 'Bearer $storedToken');
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'user': {
                    'userId': 'creator_a',
                    'username': 'creator_a',
                    'displayName': 'Creator A (Verified Restart)',
                    'role': 'user',
                    'status': 'active',
                  },
                }),
              ),
              200,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('Not Found', 404);
        });

        final service = CopyrightCoordinatorService(
          baseUrl: 'http://10.0.2.2:8010',
          client: mockHttp,
        );
        final container = ProviderContainer(
          overrides: [
            isLocalDemoModeProvider.overrideWithValue(true),
            allowDemoSessionRestoreProvider.overrideWithValue(true),
            coordinatorServiceFactoryProvider.overrideWithValue((_) => service),
          ],
        );
        addTearDown(container.dispose);

        // Trigger lazy provider initialization then wait for async _restoreSession()
        container.read(localDemoAuthProvider);
        for (var i = 0; i < 40; i++) {
          if (meCalled &&
              container.read(localDemoAuthProvider).user?.displayName ==
                  'Creator A (Verified Restart)') {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        final restored = container.read(localDemoAuthProvider);
        expect(meCalled, isTrue);
        expect(restored.isLoggedIn, isTrue);
        expect(restored.token, storedToken);
        expect(restored.user?.userId, 'creator_a');
        expect(restored.user?.displayName, 'Creator A (Verified Restart)');
      },
    );
  });
}
