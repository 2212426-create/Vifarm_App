import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Only used by explicitly configured Emulator builds, never a live fallback.
class QaMediaUploader {
  QaMediaUploader({
    required this.apiBase,
    required this.client,
    Future<String?> Function()? token,
    String? Function()? currentUid,
    this.deliveryOrigin = const String.fromEnvironment('QA_MEDIA_DELIVERY_ORIGIN'),
  }) : _token =
           token ??
           (() async => FirebaseAuth.instance.currentUser?.getIdToken()),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  final String apiBase;
  // Reserved .test origin, fulfilled only by the isolated browser fixture host.
  // Keeps the normal HTTPS metadata contract; never changes production Rules.
  final String deliveryOrigin;
  final http.Client client;
  final Future<String?> Function() _token;
  final String? Function() _currentUid;

  Future<String> upload(
    XFile file, {
    required int maxBytes,
    void Function(double)? progress,
    void Function(int, int)? bytesProgress,
  }) async {
    final base = Uri.tryParse(apiBase);
    if (deliveryOrigin.isNotEmpty && deliveryOrigin != 'https://media.vifarm-qa.test') {
      throw StateError('QA media delivery origin is not allowed.');
    }
    if (base == null ||
        base.scheme != 'http' ||
        base.host != '127.0.0.1' ||
        base.port == 8081 ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/')) {
      throw StateError('Địa chỉ media QA không hợp lệ.');
    }
    final health = await client
        .get(base.resolve('/health'))
        .timeout(const Duration(seconds: 5));
    final identity = jsonDecode(health.body) as Map;
    if (health.statusCode != 200 ||
        identity['qaOnly'] != true ||
        identity['projectId'] != 'demo-vifarm-recovery') {
      throw StateError('Media chỉ được gửi tới môi trường QA độc lập.');
    }
    final uid = _currentUid();
    if (uid == null) throw StateError('Vui lòng đăng nhập QA.');
    final token = await _token();
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    if (token == null) throw StateError('Vui lòng đăng nhập QA.');
    final length = await file.length();
    if (length <= 0 || length > maxBytes || length > 10 * 1024 * 1024) {
      throw StateError('Media QA phải có kích thước từ 1 byte đến 10 MiB.');
    }
    final ext = file.name.split('.').last.toLowerCase();
    final mime =
        file.mimeType ??
        {
          'png': 'image/png',
          'jpg': 'image/jpeg',
          'jpeg': 'image/jpeg',
          'mp4': 'video/mp4',
          'webm': 'video/webm',
        }[ext];
    if (mime == null) {
      throw StateError('Media QA chỉ nhận PNG, JPEG, MP4 hoặc WebM.');
    }
    progress?.call(0);
    bytesProgress?.call(0, length);
    final bytes = await file.readAsBytes();
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    final response = await client
        .post(
          base.resolve('/qa/media/upload'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'mimeType': mime,
            'contentBase64': base64Encode(bytes),
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    if (response.statusCode != 200) {
      throw StateError(
        'Tải media QA thất bại (${response.statusCode}). Có thể thử lại.',
      );
    }
    final result = jsonDecode(response.body) as Map;
    final path = result['path'];
    if (result['qaOnly'] != true ||
        path is! String ||
        !RegExp(r'^/qa/media/[A-Za-z0-9_-]+/[a-f0-9]{64}$').hasMatch(path)) {
      throw StateError('Phản hồi media QA không hợp lệ.');
    }
    progress?.call(1);
    bytesProgress?.call(length, length);
    return (deliveryOrigin.isEmpty ? base : Uri.parse(deliveryOrigin)).resolve(path).toString();
  }
}
