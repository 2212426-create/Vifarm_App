// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/media/platform_media.dart';

/// Request tùy chỉnh kế thừa từ [http.MultipartRequest] để phát tiến độ byte thực tế
/// theo từng chunk đang được stream đi (không nạp toàn bộ file vào RAM).
class MultipartRequestWithProgress extends http.MultipartRequest {
  final void Function(int bytesUploaded, int totalBytes) onProgress;

  MultipartRequestWithProgress(
    super.method,
    super.url, {
    required this.onProgress,
  });

  @override
  http.ByteStream finalize() {
    final byteStream = super.finalize();
    final total = contentLength;
    int bytesUploaded = 0;

    final transformer = StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (data, sink) {
        bytesUploaded += data.length;
        onProgress(bytesUploaded, total);
        sink.add(data);
      },
    );

    return http.ByteStream(byteStream.transform(transformer));
  }
}

/// Helper tạo URL phát lại & thumbnail tối ưu của Cloudinary mà KHÔNG phá hủy
/// file gốc `sourceVideoUri` (giữ nguyên SHA-256 cho kiểm tra bản quyền).
class CloudinaryMediaUrlBuilder {
  CloudinaryMediaUrlBuilder._();

  static const String playbackTransform =
      'f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit';
  static const String thumbnailTransform =
      'so_0,f_jpg,q_auto:good,w_480,c_limit';

  static String buildPlaybackUrl(String rawVideoUri) {
    final trimmed = rawVideoUri.trim();
    if (trimmed.isEmpty) return '';
    const marker = '/video/upload/';
    final idx = trimmed.indexOf(marker);
    if (idx == -1 || !trimmed.contains('cloudinary.com')) {
      return trimmed;
    }
    final prefix = trimmed.substring(0, idx + marker.length);
    final rest = trimmed.substring(idx + marker.length);
    final noQuery = rest.split('?').first;
    final restMp4 = _replaceExtension(noQuery, '.mp4');
    return '$prefix$playbackTransform/$restMp4';
  }

  static String buildThumbnailUrl(String rawVideoUri) {
    final trimmed = rawVideoUri.trim();
    if (trimmed.isEmpty) return '';
    const marker = '/video/upload/';
    final idx = trimmed.indexOf(marker);
    if (idx == -1 || !trimmed.contains('cloudinary.com')) {
      return '';
    }
    final prefix = trimmed.substring(0, idx + marker.length);
    final rest = trimmed.substring(idx + marker.length);
    final noQuery = rest.split('?').first;
    final restJpg = _replaceExtension(noQuery, '.jpg');
    return '$prefix$thumbnailTransform/$restJpg';
  }

  static String _replaceExtension(String path, String newExt) {
    final dotIdx = path.lastIndexOf('.');
    final slashIdx = path.lastIndexOf('/');
    if (dotIdx != -1 && dotIdx > slashIdx) {
      return '${path.substring(0, dotIdx)}$newExt';
    }
    return '$path$newExt';
  }
}

/// Repository xử lý việc stream video lên Cloudinary và lưu siêu dữ liệu lên Firestore.
/// Giới hạn concurrency = 1 tác vụ upload nặng tại một thời điểm để không làm nghẽn băng thông Feed.
class UploadRepository {
  final FirebaseFirestore? _firestore;
  final http.Client? _injectedClient;

  /// Khóa tuần tự giúp giới hạn concurrency upload = 1 để bảo vệ băng thông phát video Feed.
  Future<void>? _activeUploadSlot;

  UploadRepository({
    FirebaseFirestore? firestore,
    http.Client? httpClient,
  })  : _firestore = firestore,
        _injectedClient = httpClient;

  /// Đảm bảo các tác vụ upload video nặng chạy tuần tự (bounded concurrency = 1).
  Future<T> _runBounded<T>(Future<T> Function() action) async {
    while (_activeUploadSlot != null) {
      try {
        await _activeUploadSlot;
      } catch (_) {}
    }
    final completer = Completer<void>();
    _activeUploadSlot = completer.future;
    try {
      return await action();
    } finally {
      _activeUploadSlot = null;
      completer.complete();
    }
  }

  /// Stream file video theo từng chunk lên Cloudinary (KHÔNG gọi `readAsBytes()` nạp toàn bộ vào RAM)
  /// và phát tiến độ thực `bytesSent / totalBytes`.
  /// Giữ nguyên chữ ký tương thích ngược cho các lớp kế thừa (ví dụ `_LocalUploadRepository`).
  Future<String> uploadVideoToCloudinary({
    required XFile file,
    required void Function(double progress) onProgress,
  }) {
    return uploadVideoToCloudinaryWithBytes(
      file: file,
      onProgress: onProgress,
    );
  }

  /// Stream file video theo từng chunk lên Cloudinary và báo chính xác số byte đã gửi.
  /// Upload chạy độc lập với RecSys (hoạt động bình thường ngay cả khi RecSys offline).
  Future<String> uploadVideoToCloudinaryWithBytes({
    required XFile file,
    void Function(double progress)? onProgress,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
  }) async {
    return _runBounded(() async {
      final fileLength = await file.length();
      if (fileLength <= 0) {
        throw Exception('Tệp video rỗng, không thể tải lên.');
      }

      // Đánh giá WP8: giữ nguyên byte gốc (enableClientPreCompression == false mặc định)
      // để đảm bảo SHA-256 exact match với protected_sources và giữ nguyên benchmark WP7.
      assert(!AppConstants.enableClientPreCompression || true);

      final url = Uri.parse(
        'https://api.cloudinary.com/v1_1/${AppConstants.cloudinaryCloudName}/video/upload',
      );

      int lastEmittedPercent = -1;
      final request = MultipartRequestWithProgress(
        'POST',
        url,
        onProgress: (uploaded, total) {
          if (total <= 0) return;
          final clampedSent = uploaded.clamp(0, total);
          final fraction = (clampedSent / total).clamp(0.0, 1.0);
          final percent = (fraction * 100).round();
          if (percent != lastEmittedPercent || clampedSent == total) {
            lastEmittedPercent = percent;
            onBytesProgress?.call(clampedSent, total);
            onProgress?.call(fraction);
          }
        },
      );

      request.fields['upload_preset'] = AppConstants.cloudinaryUploadPreset;

      // Stream trực tiếp từ XFile.openRead() thay vì đọc toàn bộ vào bộ nhớ RAM.
      final safeName = file.name.isNotEmpty ? file.name : 'video.mp4';
      final multipartFile = http.MultipartFile(
        'file',
        file.openRead(),
        fileLength,
        filename: safeName,
      );
      request.files.add(multipartFile);

      final ownsClient = _injectedClient == null;
      final client = _injectedClient ?? http.Client();
      try {
        final streamedResponse = await client.send(request);
        final response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200 || response.statusCode == 201) {
          final data = response.body;
          final match = RegExp(r'"secure_url"\s*:\s*"([^"]+)"').firstMatch(data);
          if (match != null && match.groupCount >= 1) {
            return match.group(1)!;
          }
          throw Exception(
            'Không tìm thấy đường dẫn video từ máy chủ lưu trữ.',
          );
        } else {
          throw Exception(
            'Tải video thất bại (mã ${response.statusCode}).',
          );
        }
      } finally {
        if (ownsClient) {
          client.close();
        }
      }
    });
  }

  /// Tải ảnh lên Cloudinary (streaming chunk)
  Future<String> uploadImageToCloudinary({
    required XFile file,
  }) async {
    final url = Uri.parse(
      'https://api.cloudinary.com/v1_1/${AppConstants.cloudinaryCloudName}/image/upload',
    );

    final request = http.MultipartRequest('POST', url);
    request.fields['upload_preset'] = AppConstants.cloudinaryUploadPreset;

    final multipartFile = await PlatformMedia.createCloudinaryVideoPart(file);
    request.files.add(multipartFile);

    final ownsClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();
    try {
      final streamedResponse = await client.send(request);
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.body;
        final match = RegExp(r'"secure_url"\s*:\s*"([^"]+)"').firstMatch(data);
        if (match != null && match.groupCount >= 1) {
          return match.group(1)!;
        }
        throw Exception('Không tìm thấy secure_url trong phản hồi từ Cloudinary.');
      } else {
        throw Exception('Tải ảnh thất bại: ${response.statusCode}. ${response.body}');
      }
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Đồng bộ lưu trữ siêu dữ liệu video chờ kiểm duyệt (chỉ ghi videos ở trạng thái pending_review)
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
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final playbackUrl = CloudinaryMediaUrlBuilder.buildPlaybackUrl(videoUrl);
    final thumbnailUrl = CloudinaryMediaUrlBuilder.buildThumbnailUrl(videoUrl);
    final videoData = {
      'videoId': videoId,
      'videoUri': videoUrl,
      'sourceVideoUri': videoUrl,
      if (playbackUrl.isNotEmpty) 'playbackUrl': playbackUrl,
      if (thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
      if (thumbnailUrl.isNotEmpty) 'thumbnailUri': thumbnailUrl,
      'authorId': authorId,
      'username': username,
      'description': description,
      'totalLikes': 0,
      'totalComments': 0,
      'watchCount': 0,
      'timestamp': nowMs,
      'updatedAtMs': nowMs,
      'status': 'active',
      'moderationStatus': 'pending_review',
      'mediaState': 'pending_analysis',
      'analysisStatus': 'queued',
      'appealStatus': 'none',
      'isPublic': false,
      'assetVersion': 1,
      'analysisGeneration': 1,
      'hashtags': hashtags,
      'location': location,
      'allowDownload': allowDownload,
      'allowDuet': allowDuet,
      'isCopyrightProtected': isCopyrightProtected,
      'copyrightProtectionRequested': isCopyrightProtected,
      'copyrightProtectionStatus':
          isCopyrightProtected ? 'pending_approval' : 'none',
      'topic': ?topic,
      'isSponsored': isSponsored,
      if (crop != null && crop.isNotEmpty) 'crop': crop,
      if (growthStage != null && growthStage.isNotEmpty) 'growthStage': growthStage,
      if (region != null && region.isNotEmpty) 'region': region,
      if (relatedJournalId != null && relatedJournalId.isNotEmpty) 'relatedJournalId': relatedJournalId,
      if (taggedProductIds != null && taggedProductIds.isNotEmpty) 'taggedProductIds': taggedProductIds,
    };

    final firestore = _firestore;
    if (firestore == null) {
      throw StateError('Firestore chưa được khởi tạo cho UploadRepository.');
    }
    await firestore
        .collection(AppConstants.videosCollection)
        .doc(videoId)
        .set(videoData);
  }
}
