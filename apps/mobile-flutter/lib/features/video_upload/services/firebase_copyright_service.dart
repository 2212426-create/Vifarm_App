import '../repositories/video_journal_commit.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/media/platform_media.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../../core/services/application_telemetry.dart';
import '../models/copyright_appeal_model.dart';
import '../repositories/upload_repository.dart';
import 'copyright_coordinator_service.dart';

/// Dịch vụ bản quyền chính thức kết nối trực tiếp Firebase (Firestore + Storage/Media).
/// Không phụ thuộc `LOCAL_DEMO_MODE` hay Coordinator HTTP `10.0.2.2:8010`.
class FirebaseCopyrightService {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final UploadRepository _uploadRepository;
  final String? Function()? _currentUid;

  FirebaseCopyrightService({
    required FirebaseFirestore firestore,
    required FirebaseStorage storage,
    required UploadRepository uploadRepository,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _storage = storage,
       _uploadRepository = uploadRepository,
       _currentUid = currentUid;

  /// Upload video lên Storage thật (Cloudinary trên Spark hoặc Firebase Storage nếu bật)
  /// ở trạng thái `pending_review`, `isPublic=false`, và tạo `analysis_requests` idempotent.
  /// [onProgress] và [onBytesProgress] luôn phản ánh chính xác tỷ lệ byte thực đã gửi.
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
    String videoUri = '';
    String storageObject = '';
    String mediaProvider = 'cloudinary';

    if (AppConstants.useFirebaseStorage) {
      storageObject =
          'videos/pending/$authorId/$videoId/source_v$assetVersion.mp4';
      final ref = _storage.ref().child(storageObject);
      final totalBytes = await file.length();
      final taskSnap = await PlatformMedia.uploadToFirebaseStorage(
        reference: ref,
        file: file,
        metadata: SettableMetadata(contentType: file.mimeType ?? 'video/mp4'),
      );
      if (totalBytes > 0) {
        onBytesProgress?.call(totalBytes, totalBytes);
      }
      onProgress(1.0);
      videoUri = await taskSnap.ref.getDownloadURL();
      mediaProvider = 'firebase_storage';
    } else {
      final totalBytes = await file.length();
      videoUri = await _uploadRepository.uploadVideoToCloudinary(
        file: file,
        onProgress: (p) {
          if (totalBytes > 0) {
            final sent = (p * totalBytes).round().clamp(0, totalBytes);
            onBytesProgress?.call(sent, totalBytes);
          }
          onProgress(p);
        },
      );
    }

    onFinalizingMetadata?.call();

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final protectionStatus = isCopyrightProtected ? 'pending_approval' : 'none';
    final thumbnailUrl = CloudinaryMediaUrlBuilder.buildThumbnailUrl(videoUri);

    final videoPayload = <String, dynamic>{
      'videoId': videoId,
      'status': 'active',
      'videoUri': videoUri,
      'sourceVideoUri': videoUri,
      'mediaAccessMode': 'legacy_public',
      if (thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
      if (thumbnailUrl.isNotEmpty) 'thumbnailUri': thumbnailUrl,
      'authorId': authorId,
      'username': username,
      'title': title,
      'description': description,
      'hashtags': hashtags,
      'location': location,
      'allowDownload': allowDownload,
      'allowDuet': allowDuet,
      'isCopyrightProtected': isCopyrightProtected,
      'copyrightProtectionRequested': isCopyrightProtected,
      'copyrightProtectionStatus': protectionStatus,
      'topic': topic,
      'isSponsored': isSponsored,
      if (crop != null && crop.isNotEmpty) 'crop': crop,
      if (growthStage != null && growthStage.isNotEmpty)
        'growthStage': growthStage,
      if (region != null && region.isNotEmpty) 'region': region,
      if (relatedJournalId != null && relatedJournalId.isNotEmpty)
        'relatedJournalId': relatedJournalId,
      if (taggedProductIds != null && taggedProductIds.isNotEmpty)
        'taggedProductIds': taggedProductIds,
      if (durationSeconds != null) 'durationSeconds': durationSeconds,
      'mediaProvider': mediaProvider,
      if (storageObject.isNotEmpty) 'storageObject': storageObject,
      'assetVersion': assetVersion,
      'analysisGeneration': 1,
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'moderationStatus': 'pending_review',
      'appealStatus': 'none',
      'isPublic': false,
      'totalLikes': 0,
      'totalComments': 0,
      'watchCount': 0,
      'timestamp': nowMs,
      'updatedAtMs': nowMs,
    };

    await commitVideoWithJournal(
      firestore: _firestore,
      videoId: videoId,
      authorId: authorId,
      data: videoPayload,
      create: true,
      currentUid: _currentUid,
      analysisRequest: {
        'requestId': '${videoId}_v$assetVersion',
        'videoId': videoId,
        'authorId': authorId,
        'assetVersion': assetVersion,
        'status': 'requested',
        'createdAtMs': nowMs,
      },
    );
    ApplicationTelemetry.emit('upload', {'documentId': videoId});

    return CoordinatorUploadCompleteResult(
      videoId: videoId,
      assetVersion: assetVersion,
      analysisGeneration: 1,
      jobId: '',
      // The batch acknowledges an analysis request, not a worker job.
      // A job exists only after the coordinator has accepted this request.
      createdNewJob: false,
      jobStatus: 'requested',
      mediaState: 'pending_analysis',
      moderationStatus: 'pending_review',
      isPublic: false,
      copyrightProtectionRequested: isCopyrightProtected,
      copyrightProtectionStatus: protectionStatus,
    );
  }

  /// Theo dõi trạng thái xử lý & kiểm duyệt của một video từ Firestore realtime.
  Stream<CoordinatorVideoStatus> watchVideoStatus(String videoId) {
    return _firestore
        .collection(AppConstants.videosCollection)
        .doc(videoId)
        .snapshots()
        .map((snap) => _mapVideoDoc(snap.id, snap.data() ?? const {}));
  }

  /// Theo dõi danh sách video của Creator hiện tại trên Firebase realtime.
  Stream<List<CoordinatorVideoStatus>> watchMyVideos(String authorId) {
    return _firestore
        .collection(AppConstants.videosCollection)
        .where('authorId', isEqualTo: authorId)
        .limit(100)
        .snapshots()
        .map((snapshot) {
          final list =
              snapshot.docs.map((d) => _mapVideoDoc(d.id, d.data())).toList()
                ..sort(
                  (a, b) => (b.createdAt ?? 0).compareTo(a.createdAt ?? 0),
                );
          return list;
        });
  }

  /// Theo dõi đơn khiếu nại mới nhất của chủ sở hữu cho một video.
  Stream<CopyrightAppealModel?> watchLatestAppeal({
    required String videoId,
    required String authorId,
  }) {
    return _firestore
        .collection(AppConstants.copyrightAppealsCollection)
        .where('videoId', isEqualTo: videoId)
        .where('authorId', isEqualTo: authorId)
        .snapshots()
        .map((snap) {
          if (snap.docs.isEmpty) return null;
          final appeals =
              snap.docs
                  .map((d) => CopyrightAppealModel.fromMap(d.data(), d.id))
                  .toList()
                ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
          return appeals.first;
        });
  }

  /// Creator gửi đơn khiếu nại + bằng chứng quyền sử dụng trực tiếp lên Firestore `copyright_appeals`.
  Future<CopyrightAppealModel> submitCopyrightAppeal({
    required String videoId,
    required String authorId,
    required String authorUsername,
    required int assetVersion,
    required String previousModerationStatus,
    required String reason,
    String evidenceNote = '',
    String evidenceUrl = '',
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw ArgumentError('Vui lòng nhập lý do khiếu nại.');
    }
    final trimmedEvidenceNote = evidenceNote.trim();
    final trimmedEvidenceUrl = evidenceUrl.trim();
    if (trimmedEvidenceNote.isEmpty && trimmedEvidenceUrl.isEmpty) {
      throw ArgumentError(
        'Vui lòng cung cấp bằng chứng quyền sử dụng (mô tả hoặc đường dẫn tài liệu).',
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final appealId = 'appeal_${videoId}_v${assetVersion}_$nowMs';
    final logId = 'log_appeal_${videoId}_$nowMs';

    final appeal = CopyrightAppealModel(
      appealId: appealId,
      videoId: videoId,
      authorId: authorId,
      authorUsername: authorUsername,
      assetVersion: assetVersion,
      reason: trimmedReason,
      evidenceNote: trimmedEvidenceNote,
      evidenceUrl: trimmedEvidenceUrl,
      status: 'pending',
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );

    final batch = _firestore.batch();
    batch.set(
      _firestore
          .collection(AppConstants.copyrightAppealsCollection)
          .doc(appealId),
      appeal.toMap(),
    );
    batch.update(
      _firestore.collection(AppConstants.videosCollection).doc(videoId),
      {
        'appealStatus': 'pending',
        'activeAppealId': appealId,
        'updatedAtMs': nowMs,
      },
    );
    batch.set(
      _firestore
          .collection(AppConstants.moderationAuditLogsCollection)
          .doc(logId),
      {
        'logId': logId,
        'videoId': videoId,
        'appealId': appealId,
        'assetVersion': assetVersion,
        'action': 'APPEAL_SUBMITTED',
        'actorType': 'creator',
        'actorUid': authorId,
        'actorLabel': authorUsername,
        'previousStatus': previousModerationStatus,
        'newStatus': previousModerationStatus,
        'reason': trimmedReason,
        'details': {
          'evidenceNote': trimmedEvidenceNote,
          'evidenceUrl': trimmedEvidenceUrl,
        },
        'createdAtMs': nowMs,
      },
    );

    await batch.commit();
    return appeal;
  }

  /// Creator thay thế bằng video MP4 mới:
  /// Tải lên bản mới -> tăng nguyên tử `assetVersion` trên `videos/{videoId}` ->
  /// tạo `analysis_requests/{videoId}_v{assetVersion}` để Worker vô hiệu kết quả cũ và phân tích lại.
  Future<int> replaceRestrictedVideo({
    required XFile file,
    required String videoId,
    required String authorId,
    required String authorUsername,
    required void Function(double progress) onProgress,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
    int? durationSeconds,
  }) async {
    String newVideoUri = '';
    String storageObject = '';
    String mediaProvider = 'cloudinary';

    if (AppConstants.useFirebaseStorage) {
      final nowTs = DateTime.now().millisecondsSinceEpoch;
      storageObject = 'videos/pending/$authorId/$videoId/replace_$nowTs.mp4';
      final ref = _storage.ref().child(storageObject);
      final totalBytes = await file.length();
      final taskSnap = await PlatformMedia.uploadToFirebaseStorage(
        reference: ref,
        file: file,
        metadata: SettableMetadata(contentType: file.mimeType ?? 'video/mp4'),
      );
      if (totalBytes > 0) {
        onBytesProgress?.call(totalBytes, totalBytes);
      }
      onProgress(1.0);
      newVideoUri = await taskSnap.ref.getDownloadURL();
      mediaProvider = 'firebase_storage';
    } else {
      final totalBytes = await file.length();
      newVideoUri = await _uploadRepository.uploadVideoToCloudinary(
        file: file,
        onProgress: (p) {
          if (totalBytes > 0) {
            final sent = (p * totalBytes).round().clamp(0, totalBytes);
            onBytesProgress?.call(sent, totalBytes);
          }
          onProgress(p);
        },
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final thumbnailUrl = CloudinaryMediaUrlBuilder.buildThumbnailUrl(
      newVideoUri,
    );

    final videoRef = _firestore
        .collection(AppConstants.videosCollection)
        .doc(videoId);

    final newVersion = await _firestore.runTransaction<int>((tx) async {
      final snap = await tx.get(videoRef);
      if (!snap.exists || snap.data() == null) {
        throw StateError('Video không tồn tại để thay thế.');
      }
      final data = snap.data()!;
      if ((data['authorId'] ?? '').toString() != authorId) {
        throw StateError('Bạn không có quyền thay thế video này.');
      }

      final currentVersion = (data['assetVersion'] as num?)?.toInt() ?? 1;
      final nextVersion = currentVersion + 1;
      final prevModStatus = (data['moderationStatus'] ?? 'pending_review')
          .toString();

      tx.update(videoRef, {
        'assetVersion': nextVersion,
        'replacedFromVersion': currentVersion,
        'videoUri': newVideoUri,
        'sourceVideoUri': newVideoUri,
        'playbackUrl': FieldValue.delete(),
        'analysisSummary': FieldValue.delete(),
        'safeError': FieldValue.delete(),
        'reviewedAssetVersion': FieldValue.delete(),
        'reviewedJobId': FieldValue.delete(),
        'mediaAccessMode': data['mediaAccessMode'] ?? 'legacy_public',
        if (thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
        if (thumbnailUrl.isNotEmpty) 'thumbnailUri': thumbnailUrl,
        'mediaProvider': mediaProvider,
        if (storageObject.isNotEmpty) 'storageObject': storageObject,
        if (durationSeconds != null) 'durationSeconds': durationSeconds,
        'mediaState': 'pending_analysis',
        'analysisStatus': 'queued',
        'moderationStatus': 'pending_review',
        'isPublic': false,
        'activeJobId': null,
        'copyrightProtectionStatus':
            data['copyrightProtectionRequested'] == true ||
                data['isCopyrightProtected'] == true
            ? 'pending_approval'
            : 'none',
        'autoDecisionReason': null,
        'restrictedAtMs': null,
        'decisionSource': null,
        'rejectedReason': '',
        'reviewNote': '',
        'appealStatus': 'none',
        'activeAppealId': null,
        'updatedAtMs': nowMs,
      });

      final reqId = '${videoId}_v$nextVersion';
      tx.set(
        _firestore
            .collection(AppConstants.analysisRequestsCollection)
            .doc(reqId),
        {
          'requestId': reqId,
          'videoId': videoId,
          'authorId': authorId,
          'assetVersion': nextVersion,
          'status': 'requested',
          'createdAtMs': nowMs,
        },
      );

      final logId = 'log_replace_${videoId}_v${nextVersion}_$nowMs';
      tx.set(
        _firestore
            .collection(AppConstants.moderationAuditLogsCollection)
            .doc(logId),
        {
          'logId': logId,
          'videoId': videoId,
          'appealId': null,
          'assetVersion': nextVersion,
          'action': 'VIDEO_REPLACED',
          'actorType': 'creator',
          'actorUid': authorId,
          'actorLabel': authorUsername,
          'previousStatus': prevModStatus,
          'newStatus': 'pending_review',
          'reason': 'Creator replaced video',
          'details': {
            'replacedFromVersion': currentVersion,
            'newAssetVersion': nextVersion,
          },
          'createdAtMs': nowMs,
        },
      );

      return nextVersion;
    });

    return newVersion;
  }

  /// Lấy chi tiết kết quả phân tích (nếu đã có jobId) cho màn hình Video của tôi.
  Future<Map<String, dynamic>?> fetchAnalysisResult(String jobId) async {
    if (jobId.isEmpty) return null;
    final snap = await _firestore
        .collection(AppConstants.analysisResultsCollection)
        .doc(jobId)
        .get();
    return snap.data();
  }

  static CoordinatorVideoStatus mapVideoDoc(
    String docId,
    Map<String, dynamic> data,
  ) => _mapVideoDoc(docId, data);

  static CoordinatorVideoStatus _mapVideoDoc(
    String docId,
    Map<String, dynamic> data,
  ) {
    final summary =
        data['analysisSummary'] as Map<String, dynamic>? ?? const {};
    final safeErr = data['safeError'] as Map<String, dynamic>?;
    final rawMod = (data['moderationStatus'] ?? 'pending_review')
        .toString()
        .trim()
        .toLowerCase();
    final normMod = rawMod == 'pending' ? 'pending_review' : rawMod;
    final isPublic = data['isPublic'] == true;
    final analysisStatus = (data['analysisStatus'] ?? 'unknown').toString();
    final mediaState = (data['mediaState'] ?? 'unknown').toString();

    String? jobStatus;
    if (analysisStatus == 'completed') {
      jobStatus = 'completed';
    } else if (analysisStatus == 'processing') {
      jobStatus = 'processing';
    } else if (analysisStatus == 'retrying') {
      jobStatus = 'retry_wait';
    } else if (analysisStatus == 'dead_letter' || analysisStatus == 'failed') {
      jobStatus = 'dead_letter';
    } else if (analysisStatus == 'queued') {
      jobStatus = 'queued';
    }
    if (data['activeJobId'] == null && summary['jobId'] == null)
      jobStatus = null;

    final reqProt =
        data['copyrightProtectionRequested'] == true ||
        data['isCopyrightProtected'] == true;
    final replacementAwaitingReview =
        normMod == 'pending_review' &&
        (data['assetVersion'] as num? ?? 1) >
            (data['replacedFromVersion'] as num? ?? 1);
    final protStatus =
        (replacementAwaitingReview
                ? (reqProt ? 'pending_approval' : 'none')
                : data['copyrightProtectionStatus'] ??
                      (reqProt
                          ? (normMod == 'approved'
                                ? 'protected'
                                : 'pending_approval')
                          : 'none'))
            .toString();

    final limitations = (summary['limitations'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    final autoDecisionReason = data['autoDecisionReason']?.toString();
    final rejectedReason = data['rejectedReason']?.toString();
    final rawReviewNote = data['reviewNote']?.toString();
    final reviewNote =
        (autoDecisionReason != null && autoDecisionReason.trim().isNotEmpty)
        ? autoDecisionReason
        : ((rejectedReason != null && rejectedReason.trim().isNotEmpty)
              ? rejectedReason
              : rawReviewNote);

    final rawVideoUri = data['videoUri']?.toString() ?? '';
    final explicitThumb =
        (data['thumbnailUrl'] ?? data['thumbnailUri'])?.toString() ?? '';
    final resolvedThumb = explicitThumb.isNotEmpty
        ? explicitThumb
        : CloudinaryMediaUrlBuilder.buildThumbnailUrl(rawVideoUri);
    final playbackUrl = data['playbackUrl']?.toString();

    return CoordinatorVideoStatus(
      videoId: (data['videoId'] ?? docId).toString(),
      authorId: (data['authorId'] ?? '').toString(),
      title: (data['title'] ?? data['description'] ?? docId).toString(),
      description: (data['description'] ?? '').toString(),
      topic: (data['topic'] ?? '').toString(),
      hashtags: (data['hashtags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      isPublic: isPublic,
      mediaState: mediaState,
      moderationStatus: normMod,
      copyrightProtectionRequested: reqProt,
      copyrightProtectionStatus: protStatus,
      jobId: (data['activeJobId'] ?? summary['jobId'])?.toString(),
      jobStatus: jobStatus,
      analysisStatus: analysisStatus,
      conclusion: summary['conclusion']?.toString(),
      candidateCount: (summary['candidateCount'] as num?)?.toInt() ?? 0,
      limitations: limitations,
      reviewNote: reviewNote,
      safeErrorCode: safeErr?['code']?.toString(),
      safeErrorMessage: (safeErr?['safeMessage'] ?? safeErr?['message'])
          ?.toString(),
      publicPlaybackUrl:
          isPublic &&
              normMod == 'approved' &&
              analysisStatus == 'completed' &&
              const ['validated', 'ready', 'published'].contains(mediaState) &&
              safeErr == null
          ? ((playbackUrl != null && playbackUrl.isNotEmpty)
                ? playbackUrl
                : rawVideoUri)
          : null,
      createdAt: (data['timestamp'] as num?)?.toInt(),
      updatedAt: (data['updatedAtMs'] as num?)?.toInt(),
      assetVersion: (data['assetVersion'] as num?)?.toInt() ?? 1,
      appealStatus: (data['appealStatus'] ?? 'none').toString(),
      activeAppealId: data['activeAppealId']?.toString(),
      autoDecisionReason: autoDecisionReason,
      restrictedAtMs: (data['restrictedAtMs'] as num?)?.toInt(),
      decisionSource: data['decisionSource']?.toString(),
      rejectedReason: rejectedReason,
      reviewedAt: (data['reviewedAt'] as num?)?.toInt(),
      copyrightExemptionNote: data['copyrightExemptionNote']?.toString(),
      thumbnailUrl: resolvedThumb,
      playbackUrl: playbackUrl,
      sourceVideoUri: data['sourceVideoUri']?.toString(),
      ownerVideoUri: rawVideoUri.isNotEmpty ? rawVideoUri : null,
    );
  }
}
