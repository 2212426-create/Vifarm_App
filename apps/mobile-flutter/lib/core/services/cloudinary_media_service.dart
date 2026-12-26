import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../constants/app_constants.dart';
import 'qa_media_uploader.dart';
import 'package:http_parser/http_parser.dart';

/// Request tùy chỉnh kế thừa từ http.MultipartRequest để giám sát tiến độ tải lên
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

final cloudinaryMediaServiceProvider = Provider<CloudinaryMediaService>((ref) {
  return CloudinaryMediaService();
});

/// Dịch vụ dùng chung xử lý việc tải lên media (ảnh, video) lên Cloudinary
class CloudinaryMediaService {
  final String cloudName;
  final String uploadPreset;
  final String imageUploadPreset;
  final String videoUploadPreset;
  final http.Client _client;
  final bool _externalUploadsBlocked;
  final Duration uploadTimeout;

  CloudinaryMediaService({
    String? cloudName,
    String? uploadPreset,
    String? imageUploadPreset,
    String? videoUploadPreset,
    http.Client? client,
    bool blockExternalUploads = false,
    this.uploadTimeout = const Duration(minutes: 3),
  }) : cloudName = cloudName ?? AppConstants.cloudinaryCloudName,
       uploadPreset = uploadPreset ?? AppConstants.cloudinaryUploadPreset,
       imageUploadPreset =
           imageUploadPreset ??
           uploadPreset ??
           AppConstants.cloudinaryImageUploadPreset,
       videoUploadPreset =
           videoUploadPreset ??
           uploadPreset ??
           AppConstants.cloudinaryVideoUploadPreset,
       _client = client ?? http.Client(),
       _externalUploadsBlocked =
           blockExternalUploads ||
           const bool.fromEnvironment('USE_FIREBASE_EMULATORS');

  /// Tải tệp hình ảnh lên Cloudinary REST API
  Future<String> uploadImage({
    required XFile file,
    String? folder,
    void Function(double progress)? onProgress,
    int maxSizeBytes = 10 * 1024 * 1024, // 10MB
  }) async {
    return _uploadMedia(
      file: file,
      resourceType: 'image',
      folder: folder,
      onProgress: onProgress,
      maxSizeBytes: maxSizeBytes,
    );
  }

  /// Tải tệp video lên Cloudinary REST API
  Future<String> uploadVideo({
    required XFile file,
    String? folder,
    void Function(double progress)? onProgress,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
    int maxSizeBytes = 100 * 1024 * 1024, // 100MB
  }) async {
    return _uploadMedia(
      file: file,
      resourceType: 'video',
      folder: folder,
      onProgress: onProgress,
      onBytesProgress: onBytesProgress,
      maxSizeBytes: maxSizeBytes,
    );
  }

  Future<String> _uploadMedia({
    required XFile file,
    required String resourceType,
    String? folder,
    void Function(double progress)? onProgress,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
    required int maxSizeBytes,
  }) async {
    if (_externalUploadsBlocked) {
      const qaBase = String.fromEnvironment('QA_MEDIA_API_URL');
      if (kDebugMode &&
          const bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
          qaBase.isNotEmpty) {
        return QaMediaUploader(apiBase: qaBase, client: _client).upload(
          file,
          maxBytes: maxSizeBytes,
          progress: onProgress,
          bytesProgress: onBytesProgress,
        );
      }
      throw StateError('Tải tệp đang bị tắt trong cấu hình hiện tại.');
    }
    // 1. Kiểm tra dung lượng tệp
    final length = await file.length();
    if (length <= 0) {
      throw Exception('Tệp truyền vào không hợp lệ hoặc rỗng.');
    }
    if (length > maxSizeBytes) {
      final maxMb = (maxSizeBytes / (1024 * 1024)).toStringAsFixed(1);
      throw Exception('Dung lượng tệp vượt quá giới hạn cho phép ($maxMb MB).');
    }

    final preset =
        (resourceType == 'image' ? imageUploadPreset : videoUploadPreset)
            .trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(cloudName) ||
        preset.isEmpty) {
      throw StateError(
        'Chưa cấu hình Cloudinary cho lượt tải lên mới. Vui lòng liên hệ quản trị viên.',
      );
    }
    // 2. Định hình URL endpoint của Cloudinary
    final url = Uri.parse(
      'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload',
    );

    // 3. Khởi tạo multipart request
    final request = http.MultipartRequest('POST', url);

    // Thêm các thuộc tính preset và folder nếu có
    request.fields['upload_preset'] = preset;
    if (folder != null && folder.isNotEmpty) {
      request.fields['folder'] = folder;
    }

    // 4. Tạo file multipart platform-safe
    var sent = 0;
    final stream = file.openRead().map((chunk) {
      sent += chunk.length;
      onBytesProgress?.call(sent, length);
      onProgress?.call((sent / length).clamp(0.0, 1.0));
      return chunk;
    });
    final multipartFile = http.MultipartFile(
      'file',
      stream,
      length,
      filename: file.name,
      contentType: MediaType.parse(
        file.mimeType ?? (resourceType == 'video' ? 'video/mp4' : 'image/jpeg'),
      ),
    );
    request.files.add(multipartFile);

    // 5. Gửi request và xử lý phản hồi
    try {
      final response = await (() async {
        final streamedResponse = await _client.send(request);
        return http.Response.fromStream(streamedResponse);
      })().timeout(uploadTimeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final Map<String, dynamic> jsonResponse = jsonDecode(response.body);
        final secureUrl = jsonResponse['secure_url'] as String?;
        if (secureUrl != null && secureUrl.isNotEmpty) {
          return secureUrl;
        }

        // Dự phòng bằng regex parsing nếu JSON key bị biến đổi
        final match = RegExp(
          r'"secure_url"\s*:\s*"([^"]+)"',
        ).firstMatch(response.body);
        if (match != null && match.groupCount >= 1) {
          return match.group(1)!;
        }

        throw Exception('Phản hồi từ Cloudinary không chứa secure_url hợp lệ.');
      } else {
        debugPrint(
          '[CloudinaryMediaService] Upload failed: status=${response.statusCode}',
        );
        throw Exception(
          'Tải tệp lên Cloudinary thất bại (Mã lỗi: ${response.statusCode}).',
        );
      }
    } on FormatException {
      throw StateError(
        'Phản hồi tải tệp không hợp lệ. Chưa có xác nhận thành công.',
      );
    } on http.ClientException {
      throw StateError(
        'Không thể hoàn tất tải tệp. Vui lòng kiểm tra kết nối.',
      );
    } on TimeoutException {
      // A timeout is not proof that the provider rejected the file. Do not
      // automatically upload again and spend quota or create duplicate media.
      throw StateError(
        'Chưa nhận được xác nhận tải tệp. Hãy kiểm tra nội dung đã đăng trước khi thử lại.',
      );
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Không thể hoàn tất tải tệp. Vui lòng kiểm tra kết nối.');
    }
  }
}

/// Helper biến đổi URL Cloudinary sang dạng tối ưu hóa phát/xem thumbnail
class CloudinaryMediaUrlBuilder {
  CloudinaryMediaUrlBuilder._();

  static const String playbackTransform =
      'f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit';
  static const String thumbnailTransform =
      'so_0,f_jpg,q_auto:good,w_480,c_limit';

  static String buildPlaybackUrl(String rawVideoUri) {
    final trimmed = rawVideoUri.trim();
    if (trimmed.isEmpty) return '';
    // Reusing a derived URL must not create another transformation variant.
    if (trimmed.contains('/video/upload/$playbackTransform/')) return trimmed;
    const marker = '/video/upload/';
    final idx = trimmed.indexOf(marker);
    if (idx == -1 || !trimmed.contains('cloudinary.com')) {
      return trimmed;
    }
    final prefix = trimmed.substring(0, idx + marker.length);
    final rest = _sourcePath(trimmed.substring(idx + marker.length));
    final noQuery = rest.split('?').first;
    final restMp4 = _replaceExtension(noQuery, '.mp4');
    return '$prefix$playbackTransform/$restMp4';
  }

  static String buildThumbnailUrl(String rawVideoUri) {
    final trimmed = rawVideoUri.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.contains('/video/upload/$thumbnailTransform/')) return trimmed;
    const marker = '/video/upload/';
    final idx = trimmed.indexOf(marker);
    if (idx == -1 || !trimmed.contains('cloudinary.com')) {
      return '';
    }
    final prefix = trimmed.substring(0, idx + marker.length);
    final rest = _sourcePath(trimmed.substring(idx + marker.length));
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

  // Reuse the two established derivatives, including when switching from
  // playback to thumbnail or back. Never substitute the upload cloud name.
  static String _sourcePath(String path) {
    var source = path;
    while (source.startsWith('$playbackTransform/') ||
        source.startsWith('$thumbnailTransform/')) {
      source = source.substring(source.indexOf('/') + 1);
    }
    return source;
  }
}
