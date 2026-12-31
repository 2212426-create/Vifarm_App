import 'video_journal_commit.dart';
import 'package:http/http.dart' as http;
export '../../../core/services/cloudinary_media_service.dart'
    show CloudinaryMediaUrlBuilder;
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/media/media_thumbnail.dart';
import '../../../core/utils/text_utils.dart';
import '../../../core/services/cloudinary_media_service.dart';

/// Repository xử lý việc tải video lên Cloudinary và lưu siêu dữ liệu video lên Firestore
class UploadRepository {
  final FirebaseFirestore _firestore;
  final CloudinaryMediaService _cloudinaryService;
  final String? Function()? _currentUid;

  UploadRepository({
    required FirebaseFirestore firestore,
    CloudinaryMediaService? cloudinaryService,
    http.Client? httpClient,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _currentUid = currentUid,
       _cloudinaryService =
           cloudinaryService ?? CloudinaryMediaService(client: httpClient);

  Future<String> uploadVideoToCloudinaryWithBytes({
    required XFile file,
    required void Function(double) onProgress,
    required void Function(int, int) onBytesProgress,
  }) => _cloudinaryService.uploadVideo(
    file: file,
    folder: 'vifarm/videos',
    onProgress: onProgress,
    onBytesProgress: onBytesProgress,
  );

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
    String moderationStatus = 'pending_review',
    Map<String, dynamic>? copyrightMatch,
  }) async {
    final uri = Uri.tryParse(videoUrl);
    final qaLoopback =
        const bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
        uri != null &&
        uri.scheme == 'http' &&
        const ['127.0.0.1', 'localhost'].contains(uri.host);
    if (uri == null ||
        !(uri.scheme == 'https' || qaLoopback) ||
        uri.host.isEmpty ||
        videoId.isEmpty ||
        authorId.isEmpty ||
        hashtags.length > 100) {
      throw ArgumentError('Video URL, tài khoản hoặc metadata không hợp lệ.');
    }
    // 1. Tạo bản ghi video gốc trong bộ sưu tập "videos"
    final videoData = {
      'videoId': videoId,
      'videoUri': videoUrl,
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
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'status': 'active',
      'moderationStatus': moderationStatus,
      'isPublic': false,
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'copyrightProtectionStatus': isCopyrightProtected
          ? 'pending_approval'
          : 'none',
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
      'sourceVideoUri': videoUrl,
      'mediaAccessMode': 'legacy_public',
      'assetVersion': 1,
      'analysisGeneration': 1,
      'copyrightProtectionRequested': isCopyrightProtected,
    };
    videoData['moderationStatus'] = 'pending_review';
    await commitVideoWithJournal(
      firestore: _firestore,
      videoId: videoId,
      authorId: authorId,
      data: videoData,
      create: true,
      currentUid: _currentUid,
      analysisRequest: {
        'requestId': '${videoId}_v1',
        'videoId': videoId,
        'authorId': authorId,
        'assetVersion': 1,
        'status': 'requested',
        'createdAtMs': DateTime.now().millisecondsSinceEpoch,
      },
    );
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
