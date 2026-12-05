import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/media/platform_media.dart';
import '../repositories/upload_repository.dart';
import 'copyright_coordinator_service.dart';

/// Dịch vụ bản quyền chính thức kết nối trực tiếp Firebase (Firestore + Storage/Media).
/// Không phụ thuộc `LOCAL_DEMO_MODE` hay Coordinator HTTP `10.0.2.2:8010`.
class FirebaseCopyrightService {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final UploadRepository _uploadRepository;

  FirebaseCopyrightService({
    required FirebaseFirestore firestore,
    required FirebaseStorage storage,
    required UploadRepository uploadRepository,
  })  : _firestore = firestore,
        _storage = storage,
        _uploadRepository = uploadRepository;

  /// Upload video lên Storage thật (Firebase Storage nếu bucket được bật,
  /// hoặc Cloudinary trên Spark) ở trạng thái `pending_review`, `isPublic=false`,
  /// và tạo `analysis_requests` idempotent cho Copyright Worker.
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
      storageObject = 'videos/pending/$authorId/$videoId/source_v$assetVersion.mp4';
      final ref = _storage.ref().child(storageObject);
      final taskSnap = await PlatformMedia.uploadToFirebaseStorage(
        reference: ref,
        file: file,
        metadata: SettableMetadata(contentType: file.mimeType ?? 'video/mp4'),
      );
      onProgress(0.85);
      videoUri = await taskSnap.ref.getDownloadURL();
      mediaProvider = 'firebase_storage';
    } else {
      videoUri = await _uploadRepository.uploadVideoToCloudinary(
        file: file,
        onProgress: (p) => onProgress((p * 0.85).clamp(0.0, 0.85)),
      );
    }

    onProgress(0.92);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final protectionStatus = isCopyrightProtected ? 'pending_approval' : 'none';

    final videoPayload = <String, dynamic>{
      'videoId': videoId,
      'videoUri': videoUri,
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
      if (growthStage != null && growthStage.isNotEmpty) 'growthStage': growthStage,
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
      'isPublic': false,
      'totalLikes': 0,
      'totalComments': 0,
      'watchCount': 0,
      'timestamp': nowMs,
      'updatedAtMs': nowMs,
    };

    final videoRef =
        _firestore.collection(AppConstants.videosCollection).doc(videoId);
    final reqRef = _firestore
        .collection(AppConstants.analysisRequestsCollection)
        .doc('${videoId}_v$assetVersion');

    await videoRef.set(videoPayload);

    // Idempotent analysis request: call create directly (Firestore Rules disallow
    // `get` on non-existent docs because `resource == null`, and disallow updates).
    try {
      await reqRef.set({
        'requestId': '${videoId}_v$assetVersion',
        'videoId': videoId,
        'authorId': authorId,
        'assetVersion': assetVersion,
        'status': 'requested',
        'createdAtMs': nowMs,
      });
    } catch (_) {
      // Ignore already-exists or transient errors; Worker reconcile_missing_jobs()
      // also recovers directly from videos.mediaState == 'pending_analysis'.
    }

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
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((d) => _mapVideoDoc(d.id, d.data()))
          .toList()
        ..sort((a, b) => (b.createdAt ?? 0).compareTo(a.createdAt ?? 0));
      return list;
    });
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

  static CoordinatorVideoStatus _mapVideoDoc(
    String docId,
    Map<String, dynamic> data,
  ) {
    final summary = data['analysisSummary'] as Map<String, dynamic>? ?? const {};
    final safeErr = data['safeError'] as Map<String, dynamic>?;
    final rawMod = (data['moderationStatus'] ?? 'pending_review')
        .toString()
        .trim()
        .toLowerCase();
    final normMod = rawMod == 'pending' ? 'pending_review' : rawMod;
    final isPublic = (data['isPublic'] as bool?) ?? (normMod == 'approved');
    final analysisStatus = (data['analysisStatus'] ??
            (normMod == 'approved' ? 'completed' : 'queued'))
        .toString();
    final mediaState = (data['mediaState'] ??
            (normMod == 'approved' ? 'validated' : 'pending_analysis'))
        .toString();

    String? jobStatus;
    if (analysisStatus == 'completed') {
      jobStatus = 'completed';
    } else if (analysisStatus == 'processing') {
      jobStatus = 'processing';
    } else if (analysisStatus == 'retrying') {
      jobStatus = 'retry_wait';
    } else if (analysisStatus == 'dead_letter' || analysisStatus == 'failed') {
      jobStatus = 'dead_letter';
    } else {
      jobStatus = 'queued';
    }

    final reqProt = data['copyrightProtectionRequested'] == true ||
        data['isCopyrightProtected'] == true;
    final protStatus = (data['copyrightProtectionStatus'] ??
            (reqProt
                ? (normMod == 'approved' ? 'protected' : 'pending_approval')
                : 'none'))
        .toString();

    final limitations = (summary['limitations'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    final topMatchId = summary['topMatchVideoId']?.toString();
    final topMethod = summary['highestMethod']?.toString();
    final topScore = (summary['highestScore'] as num?)?.toDouble();
    String? reviewNote = (data['rejectedReason'] ?? data['reviewNote'])?.toString();
    if ((reviewNote == null || reviewNote.isEmpty) &&
        topMatchId != null &&
        normMod == 'pending_review') {
      final scoreStr =
          topScore != null ? ' (${(topScore * 100).toStringAsFixed(1)}%)' : '';
      reviewNote =
          'Nguồn tương đồng cao nhất: $topMatchId qua ${topMethod ?? 'visual'}$scoreStr';
    }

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
      safeErrorMessage:
          (safeErr?['safeMessage'] ?? safeErr?['message'])?.toString(),
      publicPlaybackUrl: isPublic ? data['videoUri']?.toString() : null,
      createdAt: (data['timestamp'] as num?)?.toInt(),
      updatedAt: (data['updatedAtMs'] as num?)?.toInt(),
    );
  }
}
