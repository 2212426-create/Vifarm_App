import 'dart:async';
import 'dart:convert';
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

/// 6 trạng thái hiển thị tối giản cho người dùng cuối (WP2).
enum SimpleUploadStage {
  idle,
  preparing,
  uploading,
  uploadedProcessing,
  published,
  restricted,
  failed,
}

/// Các trạng thái chi tiết nội bộ của quy trình tải lên & kiểm duyệt bản quyền.
enum UploadStatus {
  idle,
  preparing,
  uploading,
  queued,
  analyzing,
  waitingReview,
  matchedPendingReview,
  noMatchPendingReview,
  approved,
  rejected,
  copyrightRestricted,
  error,
  // Giữ tương thích tên cũ cho test/caller nếu có
  saving,
  success,
}

/// Bản nháp thông tin video lưu cục bộ qua [SharedPreferences] (WP2).
class UploadDraft {
  final String description;
  final String? topic;
  final bool isCopyrightProtected;
  final bool isSponsored;
  final bool allowDownload;
  final bool isDalatCampaign;
  final String crop;
  final String growthStage;
  final String region;
  final String relatedJournalId;
  final String productId;
  final String? videoPath;
  final int updatedAtMs;

  const UploadDraft({
    this.description = '',
    this.topic,
    this.isCopyrightProtected = false,
    this.isSponsored = false,
    this.allowDownload = true,
    this.isDalatCampaign = false,
    this.crop = '',
    this.growthStage = '',
    this.region = '',
    this.relatedJournalId = '',
    this.productId = '',
    this.videoPath,
    this.updatedAtMs = 0,
  });

  bool get hasMeaningfulContent =>
      description.trim().isNotEmpty ||
      (topic != null && topic!.isNotEmpty) ||
      isCopyrightProtected ||
      isSponsored ||
      !allowDownload ||
      isDalatCampaign ||
      crop.trim().isNotEmpty ||
      growthStage.trim().isNotEmpty ||
      region.trim().isNotEmpty ||
      relatedJournalId.trim().isNotEmpty ||
      productId.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'description': description,
        'topic': topic,
        'isCopyrightProtected': isCopyrightProtected,
        'isSponsored': isSponsored,
        'allowDownload': allowDownload,
        'isDalatCampaign': isDalatCampaign,
        'crop': crop,
        'growthStage': growthStage,
        'region': region,
        'relatedJournalId': relatedJournalId,
        'productId': productId,
        'videoPath': videoPath,
        'updatedAtMs': updatedAtMs,
      };

  factory UploadDraft.fromJson(Map<String, dynamic> json) {
    return UploadDraft(
      description: (json['description'] ?? '').toString(),
      topic: json['topic']?.toString(),
      isCopyrightProtected: json['isCopyrightProtected'] == true,
      isSponsored: json['isSponsored'] == true,
      allowDownload: json['allowDownload'] as bool? ?? true,
      isDalatCampaign: json['isDalatCampaign'] == true,
      crop: (json['crop'] ?? '').toString(),
      growthStage: (json['growthStage'] ?? '').toString(),
      region: (json['region'] ?? '').toString(),
      relatedJournalId: (json['relatedJournalId'] ?? '').toString(),
      productId: (json['productId'] ?? '').toString(),
      videoPath: json['videoPath']?.toString(),
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Thông tin khôi phục khi phiên tải lên bị gián đoạn giữa chừng (WP2).
class PendingUploadRecovery {
  final String videoId;
  final String filePath;
  final String description;
  final String? topic;
  final bool isCopyrightProtected;
  final int updatedAtMs;

  const PendingUploadRecovery({
    required this.videoId,
    required this.filePath,
    required this.description,
    this.topic,
    this.isCopyrightProtected = false,
    required this.updatedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'filePath': filePath,
        'description': description,
        'topic': topic,
        'isCopyrightProtected': isCopyrightProtected,
        'updatedAtMs': updatedAtMs,
      };

  factory PendingUploadRecovery.fromJson(Map<String, dynamic> json) {
    return PendingUploadRecovery(
      videoId: (json['videoId'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      topic: json['topic']?.toString(),
      isCopyrightProtected: json['isCopyrightProtected'] == true,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Helper lưu trữ bản nháp & trạng thái tải lên gián đoạn trong [SharedPreferences].
class UploadDraftPersistence {
  UploadDraftPersistence._();

  static Future<void> saveDraft(UploadDraft draft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!draft.hasMeaningfulContent) {
        await prefs.remove(AppConstants.uploadDraftStorageKey);
        return;
      }
      await prefs.setString(
        AppConstants.uploadDraftStorageKey,
        jsonEncode(draft.toJson()),
      );
    } catch (_) {}
  }

  static Future<UploadDraft?> loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.uploadDraftStorageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final draft = UploadDraft.fromJson(decoded);
        return draft.hasMeaningfulContent ? draft : null;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConstants.uploadDraftStorageKey);
    } catch (_) {}
  }

  static Future<void> savePendingRecovery(PendingUploadRecovery rec) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AppConstants.pendingUploadRecoveryKey,
        jsonEncode(rec.toJson()),
      );
    } catch (_) {}
  }

  static Future<PendingUploadRecovery?> loadPendingRecovery() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppConstants.pendingUploadRecoveryKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final rec = PendingUploadRecovery.fromJson(decoded);
        return rec.videoId.isNotEmpty ? rec : null;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> clearPendingRecovery() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(AppConstants.pendingUploadRecoveryKey);
    } catch (_) {}
  }
}

/// Trạng thái hiện tại của tác vụ upload & phân tích bản quyền.
class UploadState {
  final UploadStatus status;
  final double progress;
  final int bytesSent;
  final int totalBytes;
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
    this.bytesSent = 0,
    this.totalBytes = 0,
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

  /// Phần trăm thực tế dựa trên số byte đã gửi (`bytesSent / totalBytes`).
  int get realUploadPercent {
    if (totalBytes > 0) {
      return ((bytesSent / totalBytes) * 100).round().clamp(0, 100);
    }
    return (progress * 100).round().clamp(0, 100);
  }

  /// Quy đổi về đúng 6 trạng thái đơn giản hiển thị cho người dùng (WP2).
  SimpleUploadStage get simpleStage {
    switch (status) {
      case UploadStatus.idle:
        return SimpleUploadStage.idle;
      case UploadStatus.preparing:
        return SimpleUploadStage.preparing;
      case UploadStatus.uploading:
        return SimpleUploadStage.uploading;
      case UploadStatus.queued:
      case UploadStatus.analyzing:
      case UploadStatus.waitingReview:
      case UploadStatus.matchedPendingReview:
      case UploadStatus.noMatchPendingReview:
      case UploadStatus.saving:
        return SimpleUploadStage.uploadedProcessing;
      case UploadStatus.approved:
      case UploadStatus.success:
        return SimpleUploadStage.published;
      case UploadStatus.rejected:
      case UploadStatus.copyrightRestricted:
        return SimpleUploadStage.restricted;
      case UploadStatus.error:
        return SimpleUploadStage.failed;
    }
  }

  /// Chuỗi trạng thái tối giản bắt buộc cho người dùng (WP2) — không chứa thuật ngữ kỹ thuật.
  String get simpleUserStatusLabel {
    switch (simpleStage) {
      case SimpleUploadStage.idle:
        return '';
      case SimpleUploadStage.preparing:
        return 'Đang chuẩn bị video';
      case SimpleUploadStage.uploading:
        return 'Đang tải lên — $realUploadPercent%';
      case SimpleUploadStage.uploadedProcessing:
        return 'Đã tải lên, đang xử lý';
      case SimpleUploadStage.published:
        return 'Đã đăng';
      case SimpleUploadStage.restricted:
        return 'Video bị hạn chế công khai';
      case SimpleUploadStage.failed:
        return 'Tải lên thất bại — Thử lại';
    }
  }

  factory UploadState.fromCoordinatorStatus(CoordinatorVideoStatus status) {
    final mappedStatus = _mapStatus(status);
    return UploadState(
      status: mappedStatus,
      progress: 1.0,
      videoId: status.videoId,
      jobId: status.jobId,
      conclusion: status.conclusion,
      copyrightProtectionStatus: status.copyrightProtectionStatus,
      statusMessage: status.creatorExplanation,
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
    if (s.moderationStatus == 'copyright_restricted') {
      return UploadStatus.copyrightRestricted;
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
    int? bytesSent,
    int? totalBytes,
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
      bytesSent: bytesSent ?? this.bytesSent,
      totalBytes: totalBytes ?? this.totalBytes,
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
  // ignore: unused_field
  final UploadRepository _repository;
  final FirebaseCopyrightService? _firebaseCopyright;
  final CopyrightCoordinatorService? _coordinator;
  final String? _coordinatorToken;
  final bool _isLocalDemoMode;
  final Duration _pollInterval;
  final Duration _maxPollDuration;

  String? _inFlightVideoId;
  bool _isUploading = false;
  StreamSubscription<CoordinatorVideoStatus>? _backgroundStatusSub;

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

  @override
  void dispose() {
    _backgroundStatusSub?.cancel();
    super.dispose();
  }

  String _generateDeterministicVideoId(String? retryKey) {
    if (retryKey != null && retryKey.isNotEmpty) {
      _inFlightVideoId = retryKey;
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
  ///
  /// Đặt [waitForAnalysis] = `false` trên UI chính thức để người dùng có thể
  /// quay về Bảng tin ngay sau khi `analysis_requests` đã được ghi bền vững lên Firestore.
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
    bool waitForAnalysis = true,
  }) async {
    if (_isUploading) {
      return false;
    }
    _isUploading = true;

    try {
      if (_isLocalDemoMode || (_coordinatorToken?.isNotEmpty ?? false)) {
        return await _uploadViaCoordinator(
          file: file,
          title: title,
          description: description,
          hashtags: hashtags,
          isCopyrightProtected: isCopyrightProtected,
          topic: topic,
          durationSeconds: durationSeconds,
          idempotentVideoId: idempotentVideoId,
          waitForAnalysis: waitForAnalysis,
        );
      }

      // Luồng chính thức Firebase (Cloudinary/Storage + Firestore)
      final fbService = _firebaseCopyright;
      if (fbService == null) {
        state = const UploadState(
          status: UploadStatus.error,
          safeErrorCode: 'FIREBASE_SERVICE_MISSING',
          errorMessage: 'Dịch vụ tải lên chưa sẵn sàng.',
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
        status: UploadStatus.preparing,
        progress: 0.0,
        bytesSent: 0,
        totalBytes: 0,
        videoId: videoId,
        statusMessage: 'Đang chuẩn bị video',
      );

      final fileLength = await file.length();
      if (fileLength <= 0) {
        state = UploadState(
          status: UploadStatus.error,
          videoId: videoId,
          safeErrorCode: 'EMPTY_MEDIA',
          errorMessage: 'Tệp video rỗng, không thể tải lên.',
        );
        return false;
      }

      await UploadDraftPersistence.savePendingRecovery(
        PendingUploadRecovery(
          videoId: videoId,
          filePath: file.path,
          description: description,
          topic: topic,
          isCopyrightProtected: isCopyrightProtected,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      state = UploadState(
        status: UploadStatus.uploading,
        progress: 0.0,
        bytesSent: 0,
        totalBytes: fileLength,
        videoId: videoId,
        statusMessage: 'Đang tải lên — 0%',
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
          onBytesProgress: (sent, total) {
            if (!mounted) return;
            final frac = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
            final pct = total > 0 ? ((sent / total) * 100).round().clamp(0, 100) : 0;
            state = state.copyWith(
              status: UploadStatus.uploading,
              progress: frac,
              bytesSent: sent,
              totalBytes: total,
              statusMessage: 'Đang tải lên — $pct%',
            );
          },
          onProgress: (p) {
            if (!mounted) return;
            // Chỉ dùng fallback nếu callback byte không được gọi (ví dụ trong mock test)
            if (state.totalBytes == 0 || p >= 1.0) {
              final pct = (p * 100).round().clamp(0, 100);
              state = state.copyWith(
                status: UploadStatus.uploading,
                progress: p.clamp(0.0, 1.0),
                statusMessage: 'Đang tải lên — $pct%',
              );
            }
          },
        );

        await UploadDraftPersistence.clearPendingRecovery();
        await UploadDraftPersistence.clearDraft();

        state = UploadState(
          status: UploadStatus.queued,
          progress: 1.0,
          bytesSent: fileLength,
          totalBytes: fileLength,
          videoId: submitRes.videoId,
          copyrightProtectionStatus: submitRes.copyrightProtectionStatus,
          statusMessage: 'Đã tải lên, đang xử lý',
        );

        if (!waitForAnalysis) {
          _inFlightVideoId = null;
          await _backgroundStatusSub?.cancel();
          _backgroundStatusSub = fbService.watchVideoStatus(videoId).listen(
            (current) {
              if (!mounted) return;
              state = UploadState.fromCoordinatorStatus(current);
              if (current.isTerminal) {
                _backgroundStatusSub?.cancel();
              }
            },
            onError: (_) {},
          );
          return true;
        }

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
              statusMessage: 'Đã tải lên, đang xử lý',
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
          errorMessage: 'Tải lên thất bại. Vui lòng thử lại.',
        );
        return false;
      } finally {
        await sub?.cancel();
      }
    } finally {
      _isUploading = false;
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
    required bool waitForAnalysis,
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
      status: UploadStatus.preparing,
      progress: 0.0,
      videoId: videoId,
      statusMessage: 'Đang chuẩn bị video',
    );

    try {
      final fileLength = await file.length();
      if (fileLength <= 0) {
        state = UploadState(
          status: UploadStatus.error,
          videoId: videoId,
          safeErrorCode: 'EMPTY_MEDIA',
          errorMessage: 'Tệp video rỗng, không thể tải lên.',
        );
        return false;
      }

      state = UploadState(
        status: UploadStatus.uploading,
        progress: 0.0,
        bytesSent: 0,
        totalBytes: fileLength,
        videoId: videoId,
        statusMessage: 'Đang tải lên — 0%',
      );

      final mediaRes = await coordinator.uploadMediaStream(
        token: token,
        file: file,
        onBytesProgress: (sent, total) {
          if (!mounted) return;
          final frac = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
          final pct = total > 0 ? ((sent / total) * 100).round().clamp(0, 100) : 0;
          state = state.copyWith(
            status: UploadStatus.uploading,
            progress: frac,
            bytesSent: sent,
            totalBytes: total,
            statusMessage: 'Đang tải lên — $pct%',
          );
        },
      );

      state = state.copyWith(
        status: UploadStatus.queued,
        progress: 1.0,
        bytesSent: fileLength,
        totalBytes: fileLength,
        statusMessage: 'Đã tải lên, đang xử lý',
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
      await UploadDraftPersistence.clearPendingRecovery();
      await UploadDraftPersistence.clearDraft();

      state = UploadState(
        status: UploadStatus.queued,
        progress: 1.0,
        bytesSent: fileLength,
        totalBytes: fileLength,
        videoId: enqueueRes.videoId,
        jobId: enqueueRes.jobId,
        copyrightProtectionStatus: enqueueRes.copyrightProtectionStatus,
        statusMessage: 'Đã tải lên, đang xử lý',
      );

      if (!waitForAnalysis) {
        _inFlightVideoId = null;
        return true;
      }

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

      state = state.copyWith(
        status: UploadStatus.analyzing,
        statusMessage: 'Đã tải lên, đang xử lý',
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
        errorMessage: 'Không thể kết nối máy chủ. Vui lòng thử lại.',
      );
      return false;
    }
  }

  /// Khởi tạo lại trạng thái upload (và giữ/xóa retry ID tùy chọn)
  void reset({bool clearRetryId = true}) {
    _backgroundStatusSub?.cancel();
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
  final firebaseCopyright =
      isLocalDemo ? null : ref.watch(firebaseCopyrightServiceProvider);
  final uploadRepo =
      isLocalDemo ? UploadRepository() : ref.watch(uploadRepositoryProvider);
  return UploadNotifier(
    uploadRepo,
    firebaseCopyright: firebaseCopyright,
    coordinator: coordinator,
    coordinatorToken: demoSession.token,
    isLocalDemoMode: isLocalDemo,
  );
});
