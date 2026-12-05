import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/local_demo_auth_provider.dart';
import '../repositories/legacy_hashtag_fixer.dart';
import '../repositories/upload_repository.dart';
import '../services/copyright_coordinator_service.dart';
import '../services/firebase_copyright_service.dart';
import '../services/gemini_service.dart';

/// Các trạng thái thực tế của quy trình tải lên & kiểm duyệt bản quyền (WP2)
enum UploadStatus {
  idle,
  uploading,
  queued,
  analyzing,
  waitingReview,
  matchedPendingReview,
  noMatchPendingReview,
  approved,
  rejected,
  error,
  // Giữ tương thích tên cũ cho test/caller không phải Local Demo nếu có
  saving,
  success,
}

/// Trạng thái hiện tại của tác vụ upload & phân tích bản quyền
class UploadState {
  final UploadStatus status;
  final double progress;
  final String? errorMessage;
  final String? videoUrl;
  final String? videoId;
  final String? jobId;
  final String? conclusion;
  final String? copyrightProtectionStatus;
  final String? statusMessage;
  final String? safeErrorCode;
  final int candidateCount;
  final List<String> limitations;

  const UploadState({
    required this.status,
    this.progress = 0.0,
    this.errorMessage,
    this.videoUrl,
    this.videoId,
    this.jobId,
    this.conclusion,
    this.copyrightProtectionStatus,
    this.statusMessage,
    this.safeErrorCode,
    this.candidateCount = 0,
    this.limitations = const [],
  });

  bool get isWaitingModeration =>
      status == UploadStatus.queued ||
      status == UploadStatus.analyzing ||
      status == UploadStatus.waitingReview ||
      status == UploadStatus.matchedPendingReview ||
      status == UploadStatus.noMatchPendingReview;

  factory UploadState.fromCoordinatorStatus(CoordinatorVideoStatus status) {
    final mappedStatus = _mapStatus(status);
    return UploadState(
      status: mappedStatus,
      progress: 1.0,
      videoId: status.videoId,
      jobId: status.jobId,
      conclusion: status.conclusion,
      copyrightProtectionStatus: status.copyrightProtectionStatus,
      statusMessage: status.displayExplanation,
      errorMessage: status.isWorkerError ? status.safeErrorMessage : null,
      safeErrorCode: status.safeErrorCode,
      candidateCount: status.candidateCount,
      limitations: status.limitations,
      videoUrl: status.publicPlaybackUrl,
    );
  }

  static UploadStatus _mapStatus(CoordinatorVideoStatus s) {
    if (s.moderationStatus == 'approved' && s.isPublic) {
      return UploadStatus.approved;
    }
    if (s.moderationStatus == 'rejected') {
      return UploadStatus.rejected;
    }
    if (s.isWorkerError) {
      return UploadStatus.error;
    }
    if (s.isWaitingHumanReview && s.hasSimilarityMatch) {
      return UploadStatus.matchedPendingReview;
    }
    if (s.isWaitingHumanReview) {
      return UploadStatus.noMatchPendingReview;
    }
    if (s.jobStatus == 'processing' || s.mediaState == 'analyzing') {
      return UploadStatus.analyzing;
    }
    if (s.jobStatus == 'queued' || s.mediaState == 'pending_analysis') {
      return UploadStatus.queued;
    }
    return UploadStatus.waitingReview;
  }

  UploadState copyWith({
    UploadStatus? status,
    double? progress,
    String? errorMessage,
    bool clearError = false,
    String? videoUrl,
    String? videoId,
    String? jobId,
    String? conclusion,
    String? copyrightProtectionStatus,
    String? statusMessage,
    String? safeErrorCode,
    int? candidateCount,
    List<String>? limitations,
  }) {
    return UploadState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      videoUrl: videoUrl ?? this.videoUrl,
      videoId: videoId ?? this.videoId,
      jobId: jobId ?? this.jobId,
      conclusion: conclusion ?? this.conclusion,
      copyrightProtectionStatus:
          copyrightProtectionStatus ?? this.copyrightProtectionStatus,
      statusMessage: statusMessage ?? this.statusMessage,
      safeErrorCode: safeErrorCode ?? this.safeErrorCode,
      candidateCount: candidateCount ?? this.candidateCount,
      limitations: limitations ?? this.limitations,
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

/// Provider của FirebaseCopyrightService (luồng chính thức qua Firebase)
final firebaseCopyrightServiceProvider =
    Provider<FirebaseCopyrightService>((ref) {
  return FirebaseCopyrightService(
    firestore: ref.watch(firestoreProvider),
    storage: ref.watch(firebaseStorageProvider),
    uploadRepository: ref.watch(uploadRepositoryProvider),
  );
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
  final UploadRepository _repository;
  final FirebaseCopyrightService? _firebaseCopyright;
  final CopyrightCoordinatorService? _coordinator;
  final String? _coordinatorToken;
  final bool _isLocalDemoMode;
  final Duration _pollInterval;
  final Duration _maxPollDuration;

  String? _inFlightVideoId;

  UploadNotifier(
    this._repository, {
    FirebaseCopyrightService? firebaseCopyright,
    CopyrightCoordinatorService? coordinator,
    String? coordinatorToken,
    bool isLocalDemoMode = false,
    Duration pollInterval = const Duration(milliseconds: 1200),
    Duration maxPollDuration = const Duration(seconds: 75),
  })  : _firebaseCopyright = firebaseCopyright,
        _coordinator = coordinator,
        _coordinatorToken = coordinatorToken,
        _isLocalDemoMode = isLocalDemoMode,
        _pollInterval = pollInterval,
        _maxPollDuration = maxPollDuration,
        super(const UploadState(status: UploadStatus.idle));

  String _generateDeterministicVideoId(String? retryKey) {
    if (retryKey != null && retryKey.isNotEmpty) {
      return retryKey;
    }
    if (_inFlightVideoId != null) {
      return _inFlightVideoId!;
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final rand = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
    _inFlightVideoId = 'vid_${ts}_$rand';
    return _inFlightVideoId!;
  }

  Future<void> _persistTrackedVideoId(String videoId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing =
          prefs.getStringList(AppConstants.localDemoTrackedVideosKey) ?? [];
      if (!existing.contains(videoId)) {
        await prefs.setStringList(
          AppConstants.localDemoTrackedVideosKey,
          [videoId, ...existing].take(50).toList(),
        );
      }
    } catch (_) {}
  }

  /// Tải lên và gửi phân tích qua Copyright Coordinator (Local Demo Mode)
  /// hoặc Cloudinary/Firestore khi không bật Local Demo Mode.
  Future<bool> uploadAndSaveVideo({
    required XFile file,
    required String description,
    required String authorId,
    required String username,
    required List<String> hashtags,
    String? title,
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
  }) async {
    if (_isLocalDemoMode || (_coordinatorToken?.isNotEmpty ?? false)) {
      return _uploadViaCoordinator(
        file: file,
        title: title,
        description: description,
        hashtags: hashtags,
        isCopyrightProtected: isCopyrightProtected,
        topic: topic,
        durationSeconds: durationSeconds,
        idempotentVideoId: idempotentVideoId,
      );
    }

    // Luồng chính thức Firebase (Storage/Media + Firestore + Python Worker qua Firebase Admin SDK)
    final fbService = _firebaseCopyright;
    if (fbService == null) {
      state = const UploadState(
        status: UploadStatus.error,
        safeErrorCode: 'FIREBASE_SERVICE_MISSING',
        errorMessage: 'Dịch vụ bản quyền Firebase chưa sẵn sàng.',
      );
      return false;
    }

    final videoId = _generateDeterministicVideoId(idempotentVideoId);
    final derivedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : (description.trim().isNotEmpty
            ? description.trim().split('\n').first
            : 'Video nông nghiệp ${videoId.substring(0, min(8, videoId.length))}');

    state = UploadState(
      status: UploadStatus.uploading,
      progress: 0.05,
      videoId: videoId,
      statusMessage: 'Đang tải video lên hệ thống ViFarm Firebase...',
    );

    StreamSubscription<CoordinatorVideoStatus>? sub;
    try {
      final submitRes = await fbService.submitVideoForCopyrightAnalysis(
        file: file,
        videoId: videoId,
        authorId: authorId,
        username: username,
        title: derivedTitle,
        description: description,
        hashtags: hashtags.toSet().toList(),
        isCopyrightProtected: isCopyrightProtected,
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
        onProgress: (p) {
          state = state.copyWith(status: UploadStatus.uploading, progress: p);
        },
      );

      state = UploadState(
        status: UploadStatus.queued,
        progress: 1.0,
        videoId: submitRes.videoId,
        copyrightProtectionStatus: submitRes.copyrightProtectionStatus,
        statusMessage:
            'Video đã được lưu ở trạng thái chờ phân tích bản quyền. Đang chờ Copyright Worker xử lý...',
      );

      final completer = Completer<bool>();
      sub = fbService.watchVideoStatus(videoId).listen(
        (current) {
          final mapped = UploadState.fromCoordinatorStatus(current);
          state = mapped;
          if (current.isTerminal && !completer.isCompleted) {
            if (!current.isWorkerError) {
              _inFlightVideoId = null;
            }
            completer.complete(!current.isWorkerError);
          }
        },
        onError: (_) {},
      );

      final completed = await completer.future.timeout(
        _maxPollDuration,
        onTimeout: () {
          state = state.copyWith(
            status: UploadStatus.queued,
            statusMessage:
                'Video đã vào hàng đợi Firebase và đang chờ Copyright Worker xử lý. Theo dõi trong "Video của tôi".',
          );
          _inFlightVideoId = null;
          return true;
        },
      );
      return completed;
    } catch (e) {
      state = state.copyWith(
        status: UploadStatus.error,
        videoId: videoId,
        errorMessage: 'Không thể gửi video lên Firebase: $e',
      );
      return false;
    } finally {
      await sub?.cancel();
    }
  }

  Future<bool> _uploadViaCoordinator({
    required XFile file,
    required String? title,
    required String description,
    required List<String> hashtags,
    required bool isCopyrightProtected,
    required String? topic,
    required int? durationSeconds,
    required String? idempotentVideoId,
  }) async {
    final coordinator = _coordinator;
    final token = _coordinatorToken;
    if (coordinator == null || token == null || token.isEmpty) {
      state = const UploadState(
        status: UploadStatus.error,
        safeErrorCode: 'AUTH_REQUIRED',
        errorMessage:
            'Bạn chưa đăng nhập phiên Local Demo Coordinator. Vui lòng đăng nhập lại.',
      );
      return false;
    }

    final videoId = _generateDeterministicVideoId(idempotentVideoId);
    state = UploadState(
      status: UploadStatus.uploading,
      progress: 0.15,
      videoId: videoId,
      statusMessage: 'Đang đọc tệp video và tải lên Copyright Coordinator...',
    );

    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        state = UploadState(
          status: UploadStatus.error,
          videoId: videoId,
          safeErrorCode: 'EMPTY_MEDIA',
          errorMessage: 'Tệp video rỗng, không thể tải lên.',
        );
        return false;
      }

      state = state.copyWith(
        progress: 0.45,
        statusMessage: 'Đang tải tệp video gốc lên máy chủ đối chiếu...',
      );

      final mediaRes = await coordinator.uploadMediaBytes(
        token: token,
        bytes: bytes,
      );

      state = state.copyWith(
        status: UploadStatus.queued,
        progress: 0.75,
        statusMessage: 'Đang tạo công việc phân tích bản quyền...',
      );

      final derivedTitle = (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : (description.trim().isNotEmpty
              ? description.trim().split('\n').first
              : 'Video nông nghiệp ${videoId.substring(0, min(8, videoId.length))}');

      final enqueueRes = await coordinator.completeUpload(
        token: token,
        videoId: videoId,
        storageObject: mediaRes.storageObject,
        objectGeneration: mediaRes.objectGeneration,
        title: derivedTitle,
        description: description,
        hashtags: hashtags.toSet().toList(),
        topic: topic ?? 'farming_experience',
        isCopyrightProtected: isCopyrightProtected,
        expectedSha256: mediaRes.serverSha256,
        durationSeconds: durationSeconds,
      );

      await _persistTrackedVideoId(videoId);

      state = UploadState(
        status: UploadStatus.queued,
        progress: 1.0,
        videoId: enqueueRes.videoId,
        jobId: enqueueRes.jobId,
        copyrightProtectionStatus: enqueueRes.copyrightProtectionStatus,
        statusMessage:
            'Video đã vào hàng đợi phân tích. Đang chờ Copyright Worker xử lý...',
      );

      // Theo dõi trạng thái thực từ Coordinator cho tới khi Worker hoàn tất đối chiếu hoặc quá thời gian chờ
      final deadline = DateTime.now().add(_maxPollDuration);
      while (DateTime.now().isBefore(deadline)) {
        try {
          final current = await coordinator.getVideoStatus(
            token: token,
            videoId: videoId,
          );
          final mapped = UploadState.fromCoordinatorStatus(current);
          state = mapped;

          if (current.isTerminal) {
            if (!current.isWorkerError) {
              _inFlightVideoId = null;
            }
            return !current.isWorkerError;
          }
        } on CoordinatorApiException catch (e) {
          if (e.statusCode == 401 || e.statusCode == 403) {
            state = UploadState(
              status: UploadStatus.error,
              videoId: videoId,
              jobId: enqueueRes.jobId,
              safeErrorCode: e.code,
              errorMessage: e.message,
            );
            return false;
          }
        } catch (_) {
          // Lỗi mạng tạm thời khi polling: tiếp tục chờ tới deadline thay vì bỏ qua bước phân tích
        }
        await Future<void>.delayed(_pollInterval);
      }

      // Quá timeout polling nhưng job đã vào hàng đợi an toàn (không bao giờ tự động cho qua public feed)
      state = state.copyWith(
        status: UploadStatus.analyzing,
        statusMessage:
            'Video vẫn đang được phân tích trên nền. Bạn có thể theo dõi trạng thái trong mục "Video của tôi".',
      );
      _inFlightVideoId = null;
      return true;
    } on CoordinatorApiException catch (e) {
      state = UploadState(
        status: UploadStatus.error,
        videoId: videoId,
        safeErrorCode: e.code,
        errorMessage: e.message,
      );
      return false;
    } catch (e) {
      state = UploadState(
        status: UploadStatus.error,
        videoId: videoId,
        safeErrorCode: 'COORDINATOR_UNREACHABLE',
        errorMessage:
            'Không thể kết nối Copyright Coordinator. Video chưa được đăng công khai. ($e)',
      );
      return false;
    }
  }

  /// Khởi tạo lại trạng thái upload (và giữ/xóa retry ID tùy chọn)
  void reset({bool clearRetryId = true}) {
    if (clearRetryId) {
      _inFlightVideoId = null;
    }
    state = const UploadState(status: UploadStatus.idle);
  }
}

/// Provider quản lý trạng thái tác vụ tải lên video
final uploadStateProvider = StateNotifierProvider<UploadNotifier, UploadState>((
  ref,
) {
  final demoSession = ref.watch(localDemoAuthProvider);
  final isLocalDemo = ref.watch(isLocalDemoModeProvider);
  final coordinator = ref.watch(copyrightCoordinatorProvider);
  final firebaseCopyright = ref.watch(firebaseCopyrightServiceProvider);
  return UploadNotifier(
    ref.watch(uploadRepositoryProvider),
    firebaseCopyright: firebaseCopyright,
    coordinator: coordinator,
    coordinatorToken: demoSession.token,
    isLocalDemoMode: isLocalDemo,
  );
});
