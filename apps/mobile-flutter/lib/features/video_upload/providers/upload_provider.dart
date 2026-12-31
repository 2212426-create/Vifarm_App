import 'dart:async';
import '../../auth/providers/local_demo_auth_provider.dart';
export '../services/upload_draft.dart';
import '../services/copyright_coordinator_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/providers/firebase_providers.dart';
import '../repositories/legacy_hashtag_fixer.dart';
import '../repositories/upload_repository.dart';
import '../services/gemini_service.dart';
import '../services/firebase_copyright_service.dart';
export '../../auth/providers/local_demo_auth_provider.dart'
    show isLocalDemoModeProvider;

/// Các trạng thái có thể có của tiến trình tải lên video
enum UploadStatus {
  idle,
  preparing,
  uploading,
  saving,
  queued,
  analyzing,
  approved,
  copyrightRestricted,
  rejected,
  matchedPendingReview,
  noMatchPendingReview,
  success,
  error,
}

enum SimpleUploadStage { idle, uploading, preparing, success, error }

final firebaseCopyrightServiceProvider = Provider<FirebaseCopyrightService>(
  (ref) => FirebaseCopyrightService(
    firestore: ref.watch(firestoreProvider),
    storage: ref.watch(firebaseStorageProvider),
    uploadRepository: ref.watch(uploadRepositoryProvider),
  ),
);

/// Lớp đại diện cho trạng thái hiện tại của tác vụ upload
class UploadState {
  final UploadStatus status;
  final double progress;
  final String? errorMessage;
  final String? videoUrl;
  final String? videoId;
  final String? jobId;
  final String? copyrightProtectionStatus;
  final int candidateCount;
  final int bytesSent;
  final int totalBytes;
  bool get isWaitingModeration => [
    UploadStatus.queued,
    UploadStatus.analyzing,
    UploadStatus.matchedPendingReview,
    UploadStatus.noMatchPendingReview,
  ].contains(status);
  String get simpleUserStatusLabel => simpleStatusLabel;
  String get simpleStatusLabel => switch (status) {
    UploadStatus.idle => '',
    UploadStatus.preparing || UploadStatus.saving => 'Đang chuẩn bị video',
    UploadStatus.uploading => 'Đang tải lên — $realUploadPercent%',
    UploadStatus.approved || UploadStatus.success => 'Đã đăng',
    UploadStatus.copyrightRestricted ||
    UploadStatus.rejected => 'Video bị hạn chế công khai',
    UploadStatus.error => 'Tải lên thất bại — Thử lại',
    _ => 'Đã tải lên, đang xử lý',
  };
  factory UploadState.fromCoordinatorStatus(CoordinatorVideoStatus v) {
    final status = v.isWorkerError
        ? UploadStatus.error
        : v.moderationStatus == 'copyright_restricted'
        ? UploadStatus.copyrightRestricted
        : v.moderationStatus == 'rejected'
        ? UploadStatus.rejected
        : v.moderationStatus == 'approved' && v.isPublic
        ? UploadStatus.approved
        : v.isWaitingHumanReview
        ? (v.hasSimilarityMatch
              ? UploadStatus.matchedPendingReview
              : UploadStatus.noMatchPendingReview)
        : v.jobStatus == 'processing' || v.mediaState == 'analyzing'
        ? UploadStatus.analyzing
        : UploadStatus.queued;
    return UploadState(
      status: status,
      progress: 1,
      videoId: v.videoId,
      jobId: v.jobId,
      copyrightProtectionStatus: v.copyrightProtectionStatus,
      candidateCount: v.candidateCount,
      errorMessage: v.safeErrorMessage,
    );
  }
  int get realUploadPercent =>
      ((totalBytes > 0 ? bytesSent / totalBytes : progress).clamp(0, 1) * 100)
          .round();
  SimpleUploadStage get simpleStage => switch (status) {
    UploadStatus.idle => SimpleUploadStage.idle,
    UploadStatus.uploading => SimpleUploadStage.uploading,
    UploadStatus.saving => SimpleUploadStage.preparing,
    UploadStatus.success => SimpleUploadStage.success,
    UploadStatus.error => SimpleUploadStage.error,
    UploadStatus.approved => SimpleUploadStage.success,
    _ => SimpleUploadStage.preparing,
  };

  const UploadState({
    required this.status,
    this.progress = 0.0,
    this.errorMessage,
    this.videoUrl,
    this.videoId,
    this.jobId,
    this.copyrightProtectionStatus,
    this.candidateCount = 0,
    this.bytesSent = 0,
    this.totalBytes = 0,
  });

  UploadState copyWith({
    UploadStatus? status,
    double? progress,
    String? errorMessage,
    String? videoUrl,
  }) {
    return UploadState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorMessage: errorMessage ?? this.errorMessage,
      videoUrl: videoUrl ?? this.videoUrl,
      videoId: videoId,
      jobId: jobId,
      copyrightProtectionStatus: copyrightProtectionStatus,
      candidateCount: candidateCount,
      bytesSent: bytesSent,
      totalBytes: totalBytes,
    );
  }
}

/// Provider của GeminiService
final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService();
});

/// Provider của UploadRepository
final uploadRepositoryProvider = Provider<UploadRepository>((ref) {
  return UploadRepository(firestore: ref.watch(firestoreProvider));
});

/// Provider của LegacyHashtagFixer
final legacyHashtagFixerProvider = Provider<LegacyHashtagFixer>((ref) {
  return LegacyHashtagFixer(
    firestore: ref.watch(firestoreProvider),
    geminiService: ref.watch(geminiServiceProvider),
  );
});

/// Bộ quản lý trạng thái tải lên video (UploadNotifier)
class UploadNotifier extends StateNotifier<UploadState> {
  final UploadRepository? _repository;

  final FirebaseCopyrightService? firebaseCopyright;
  final CopyrightCoordinatorService? coordinator;
  final String? coordinatorToken;
  final bool isLocalDemoMode;
  final Duration pollInterval, maxPollDuration;
  String? _retryVideoId;
  bool _disposed = false;
  UploadNotifier(
    UploadRepository? repository, {
    this.firebaseCopyright,
    this.coordinator,
    this.coordinatorToken,
    this.isLocalDemoMode = false,
    this.pollInterval = const Duration(seconds: 2),
    this.maxPollDuration = const Duration(seconds: 45),
  }) : _repository = repository,
       super(const UploadState(status: UploadStatus.idle));
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _set(UploadState value) {
    if (!_disposed) state = value;
  }

  /// Thực thi toàn bộ quy trình: Tải lên Cloudinary -> Lưu thông tin Firestore
  Future<bool> uploadAndSaveVideo({
    required XFile file,
    required String description,
    required String authorId,
    required String username,
    required List<String> hashtags,
    String? location,
    bool allowDownload = true,
    bool allowDuet = true,
    bool isCopyrightProtected = false,
    String? topic,
    bool isSponsored = false,
    String? crop,
    String? growthStage,
    String? region,
    String? relatedJournalId,
    List<String>? taggedProductIds,
    int? durationSeconds,
    String? idempotentVideoId,
    bool waitForAnalysis = true,
  }) async {
    final videoId =
        idempotentVideoId ??
        _retryVideoId ??
        '${authorId}_${DateTime.now().microsecondsSinceEpoch}';
    _retryVideoId = videoId;
    _set(UploadState(status: UploadStatus.preparing, videoId: videoId));
    void bytes(int sent, int total) => _set(
      UploadState(
        status: UploadStatus.uploading,
        videoId: videoId,
        bytesSent: sent,
        totalBytes: total,
        progress: total > 0 ? sent / total : 0,
      ),
    );
    try {
      if (!isLocalDemoMode &&
          firebaseCopyright == null &&
          _repository != null) {
        final url = await _repository.uploadVideoToCloudinary(
          file: file,
          onProgress: (p) => _set(
            UploadState(
              status: UploadStatus.uploading,
              videoId: videoId,
              progress: p,
            ),
          ),
        );
        await _repository.saveVideoToFirestore(
          videoId: videoId,
          videoUrl: url,
          description: description,
          authorId: authorId,
          username: username,
          hashtags: hashtags.toSet().toList(),
          location: location,
          allowDownload: allowDownload,
          allowDuet: allowDuet,
          isCopyrightProtected: isCopyrightProtected,
          topic: topic,
          isSponsored: isSponsored,
          crop: crop,
          growthStage: growthStage,
          region: region,
          relatedJournalId: relatedJournalId,
          taggedProductIds: taggedProductIds,
          keyframesPhash: const [],
          moderationStatus: 'pending_review',
        );
        _retryVideoId = null;
        _set(
          UploadState(
            status: UploadStatus.queued,
            videoId: videoId,
            progress: 1,
          ),
        );
        return true;
      }
      CoordinatorUploadCompleteResult result;
      if (isLocalDemoMode) {
        final api = coordinator;
        final token = coordinatorToken;
        if (api == null || token == null)
          throw StateError('Demo coordinator is not configured');
        final media = await api.uploadMediaStream(
          token: token,
          file: file,
          onBytesProgress: bytes,
        );
        result = await api.completeUpload(
          token: token,
          videoId: videoId,
          storageObject: media.storageObject,
          objectGeneration: media.objectGeneration,
          title: description,
          description: description,
          hashtags: hashtags,
          topic: topic ?? 'farming_experience',
          isCopyrightProtected: isCopyrightProtected,
          expectedSha256: media.serverSha256,
          durationSeconds: durationSeconds,
        );
      } else {
        final api = firebaseCopyright;
        if (api == null)
          throw StateError('Firebase upload service is not configured');
        result = await api.submitVideoForCopyrightAnalysis(
          file: file,
          videoId: videoId,
          authorId: authorId,
          username: username,
          title: description,
          description: description,
          hashtags: hashtags.toSet().toList(),
          isCopyrightProtected: isCopyrightProtected,
          onProgress: (p) {},
          onBytesProgress: bytes,
          onFinalizingMetadata: () => _set(
            UploadState(
              status: UploadStatus.saving,
              videoId: videoId,
              progress: 1,
            ),
          ),
          location: location,
          allowDownload: allowDownload,
          allowDuet: allowDuet,
          topic: topic,
          isSponsored: isSponsored,
          crop: crop,
          growthStage: growthStage,
          region: region,
          relatedJournalId: relatedJournalId,
          taggedProductIds: taggedProductIds,
          durationSeconds: durationSeconds,
        );
      }
      _set(
        UploadState(
          status: UploadStatus.queued,
          progress: 1,
          videoId: videoId,
          jobId: result.jobId.trim().isEmpty ? null : result.jobId,
          copyrightProtectionStatus: result.copyrightProtectionStatus,
        ),
      );
      _retryVideoId = null;
      if (!waitForAnalysis || _disposed) return true;
      if (!isLocalDemoMode) {
        try {
          await firebaseCopyright!
              .watchVideoStatus(videoId)
              .map((v) {
                _set(UploadState.fromCoordinatorStatus(v));
                return v;
              })
              .firstWhere((v) => _disposed || v.isTerminal)
              .timeout(maxPollDuration);
        } on TimeoutException {
          /* Queue acknowledgement is not approval. */
        }
      } else {
        final deadline = DateTime.now().add(maxPollDuration);
        while (!_disposed && DateTime.now().isBefore(deadline)) {
          try {
            final v = await coordinator!.getVideoStatus(
              token: coordinatorToken!,
              videoId: videoId,
            );
            if (_disposed) break;
            _set(UploadState.fromCoordinatorStatus(v));
            if (v.isTerminal) break;
          } catch (_) {
            /* Bounded polling retries; never invent a decision. */
          }
          await Future<void>.delayed(pollInterval);
        }
      }
      return true;
    } catch (_) {
      _set(
        UploadState(
          status: UploadStatus.error,
          videoId: videoId,
          errorMessage: 'Không thể tải video. Vui lòng thử lại.',
        ),
      );
      return false;
    }
  }

  /// Khởi tạo lại trạng thái upload
  void reset() {
    state = UploadState(status: UploadStatus.idle);
  }
}

/// Provider quản lý trạng thái tác vụ tải lên video
final uploadStateProvider = StateNotifierProvider<UploadNotifier, UploadState>((
  ref,
) {
  if (ref.watch(isLocalDemoModeProvider)) {
    return UploadNotifier(
      null,
      isLocalDemoMode: true,
      coordinator: ref.watch(copyrightCoordinatorProvider),
      coordinatorToken: ref.watch(localDemoAuthProvider).token,
    );
  }
  return UploadNotifier(
    ref.watch(uploadRepositoryProvider),
    firebaseCopyright: ref.watch(firebaseCopyrightServiceProvider),
  );
});
