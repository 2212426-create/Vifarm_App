// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/media/media_thumbnail.dart';
import '../../../core/utils/text_utils.dart';
import '../../../core/services/cloudinary_media_service.dart';

/// Repository xử lý việc tải video lên Cloudinary và lưu siêu dữ liệu video lên Firestore
class UploadRepository {
  final FirebaseFirestore _firestore;
  final CloudinaryMediaService _cloudinaryService;

  UploadRepository({
    required FirebaseFirestore firestore,
    CloudinaryMediaService? cloudinaryService,
  }) : _firestore = firestore,
       _cloudinaryService = cloudinaryService ?? CloudinaryMediaService();

  /// Tải video cục bộ lên Cloudinary bằng REST API và báo tiến trình tải lên từ 0.0 -> 1.0
  Future<String> uploadVideoToCloudinary({
    required XFile file,
    required void Function(double progress) onProgress,
  }) async {
    return _cloudinaryService.uploadVideo(
      file: file,
      folder: 'vifarm/videos',
      onProgress: onProgress,
    );
  }

  /// Tải ảnh lên Cloudinary
  Future<String> uploadImageToCloudinary({required XFile file}) async {
    return _cloudinaryService.uploadImage(file: file, folder: 'vifarm/chat');
  }

  /// Đồng bộ lưu trữ siêu dữ liệu video lên các bảng Firestore tương ứng
  Future<void> saveVideoToFirestore({
    required String videoId,
    required String videoUrl,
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
    List<String>? keyframesPhash,
    String moderationStatus = 'pending',
    Map<String, dynamic>? copyrightMatch,
  }) async {
    final uri = Uri.tryParse(videoUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        videoId.isEmpty ||
        authorId.isEmpty ||
        hashtags.length > 100) {
      throw ArgumentError('Video URL, tài khoản hoặc metadata không hợp lệ.');
    }
    // 1. Tạo bản ghi video gốc trong bộ sưu tập "videos" (tuân thủ Firestore Rules production)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final effectiveModerationStatus =
        moderationStatus == 'pending' ? 'pending_review' : moderationStatus;
    final videoData = {
      'videoId': videoId,
      'videoUri': videoUrl,
      'sourceVideoUri': videoUrl,
      'authorId': authorId,
      'username': username,
      'description': description,
      'searchPrefixes': TextUtils.searchPrefixes([
        description,
        username,
        ...hashtags,
        crop ?? '',
      ]),
      'thumbnailUri': cloudinaryVideoThumbnail(videoUrl),
      'totalLikes': 0,
      'totalComments': 0,
      'watchCount': 0,
      'timestamp': nowMs,
      'updatedAtMs': nowMs,
      'status': 'active',
      'mediaAccessMode': 'legacy_public',
      'assetVersion': 1,
      'analysisGeneration': 1,
      'moderationStatus': effectiveModerationStatus,
      'isPublic': false,
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'copyrightProtectionRequested': isCopyrightProtected,
      'copyrightProtectionStatus':
          isCopyrightProtected ? 'pending_approval' : 'none',
      'appealStatus': 'none',
      'activeAppealId': null,
      'copyrightExemptionGranted': false,
      'hashtags': hashtags,
      'location': location,
      'allowDownload': allowDownload,
      'allowDuet': allowDuet,
      'isCopyrightProtected': isCopyrightProtected,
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
    };

    final batch = _firestore.batch();
    batch.set(
      _firestore.collection(AppConstants.videosCollection).doc(videoId),
      videoData,
    );
    if (effectiveModerationStatus == 'pending_review') {
      final reqId = '${videoId}_v1';
      batch.set(
        _firestore
            .collection(AppConstants.analysisRequestsCollection)
            .doc(reqId),
        {
          'requestId': reqId,
          'videoId': videoId,
          'authorId': authorId,
          'assetVersion': 1,
          'status': 'requested',
          'createdAtMs': nowMs,
        },
      );
    }
    // Do not publish pending thumbnails through public mirrors or hashtag indexes.
    if (effectiveModerationStatus == 'approved') {
      final summary = {
        'videoId': videoId,
        'thumbnailUri': cloudinaryVideoThumbnail(videoUrl),
        'watchCount': 0,
      };
      batch.set(_firestore.collection('video_summaries').doc(videoId), summary);
      batch.set(
        _firestore
            .collection(AppConstants.profilesCollection)
            .doc(authorId)
            .collection('public_videos')
            .doc(videoId),
        summary,
      );
      for (final tag in hashtags.toSet()) {
        batch.set(
          _firestore
              .collection('hashtags')
              .doc('${videoId}_${Uri.encodeComponent(tag)}'),
          {
            'hashtag': tag,
            'videoId': videoId,
            'thumbnailUri': summary['thumbnailUri'],
          },
        );
      }
    }
    await batch.commit();
  }

  /// Lấy danh sách vân tay video để đối soát bản quyền
  Future<List<Map<String, dynamic>>> getAllVideosForCopyrightCheck() async {
    final snapshot = await _firestore
        .collection('videos')
        .orderBy('timestamp', descending: true)
        .limit(200)
        .get();
    return snapshot.docs.map((doc) {
      final data = doc.data();

      // Lấy vân tay đã lưu trong CSDL, nếu không có thì mặc định là chuỗi rỗng
      List<String> phash = [];
      if (data['keyframes_phash'] != null) {
        phash = List<String>.from(data['keyframes_phash']);
      }

      return {
        'video_id': data['videoId'],
        'author_id': data['authorId'],
        'keyframes_phash': phash,
      };
    }).toList();
  }
}
