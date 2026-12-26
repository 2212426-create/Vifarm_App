import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import '../config/application_api_configuration.dart';

/// Preserves the server contract without exposing its internal message/payload.
class ApplicationApiException extends StateError {
  ApplicationApiException({
    required this.statusCode,
    required this.code,
    required this.path,
    this.requestId,
  }) : super(_message(statusCode, code));

  final int statusCode;
  final String code;
  final String path;
  final String? requestId;

  static String _message(int status, String code) {
    switch (code) {
      case 'shipping-region':
        return 'Địa chỉ nằm ngoài phạm vi của phương thức vận chuyển đã chọn. Vui lòng đổi địa chỉ hoặc phương thức.';
      case 'shipping':
        return 'Cấu hình vận chuyển của gian hàng chưa hợp lệ hoặc đã thay đổi. Vui lòng liên hệ người bán.';
      case 'checkout-quote-expired':
      case 'checkout-quote-changed':
        return 'Bản tính giá đã hết hạn hoặc giá, tồn kho, vận chuyển đã thay đổi. Hãy kiểm tra tổng tiền lại trước khi đặt hàng.';
      case 'legacy-order':
        return 'Đơn hàng cũ chưa đủ bằng chứng giữ tồn kho hoặc biên nhận tạo đơn. Cần quản trị viên đối soát trước khi xử lý; dữ liệu đơn được giữ nguyên.';
      case 'legacy-membership':
      case 'membership-conflict':
        return 'Hội thoại cũ cần xác minh quyền của hai thành viên trước khi tiếp tục. Lịch sử tin nhắn được giữ nguyên. Vui lòng liên hệ hỗ trợ.';
      case 'chat-not-ready':
        return 'Dịch vụ xác thực quyền Chat chưa sẵn sàng. Vui lòng thử lại sau.';
      case 'chat-access':
        return 'Quyền truy cập hội thoại không còn hợp lệ. Vui lòng mở lại cuộc trò chuyện.';
      case 'transition':
      case 'order-version':
        return 'Không thể chuyển đơn hàng sang trạng thái này. Hãy tải lại đơn để xem trạng thái hiện tại.';
      case 'quote-stale':
      case 'quote-preimage':
        return 'Báo giá đã thay đổi hoặc ứng dụng cần nạp bản mới. Hãy mở lại báo giá trước khi thao tác.';
      case 'idempotency-conflict':
        return 'Yêu cầu này đã được dùng với nội dung khác. Dữ liệu được giữ nguyên; vui lòng liên hệ hỗ trợ.';
      case 'private-storage-unavailable':
        return 'Kênh gửi giấy tờ riêng tư chưa sẵn sàng. Bạn có thể lưu nháp và thử lại sau.';
      case 'legacy-registration':
        return 'Hồ sơ cũ cần được đối soát trước khi gửi lại. Vui lòng liên hệ quản trị.';
      case 'draft-conflict':
      case 'draft-preimage':
        return 'Bản nháp đã thay đổi hoặc ứng dụng cần nạp bản mới. Hãy mở lại hồ sơ trước khi lưu.';
    }
    if (status == 401 || status == 403) {
      return 'Phiên đăng nhập hoặc quyền truy cập không còn hợp lệ.';
    }
    if (status == 409) {
      return 'Yêu cầu chưa đáp ứng điều kiện xử lý. Dữ liệu được giữ nguyên.';
    }
    if (status == 422 || status == 400) {
      return 'Thông tin chưa hợp lệ. Vui lòng kiểm tra và thử lại.';
    }
    if (status == 429) return 'Quá nhiều yêu cầu. Vui lòng thử lại sau.';
    if (status == 503) return 'Dịch vụ chưa sẵn sàng. Vui lòng thử lại sau.';
    return 'Chưa thể xử lý yêu cầu. Vui lòng thử lại.';
  }

  @override
  String toString() => message.toString();
}

class ApplicationApi {
  ApplicationApi({FirebaseAuth? auth, http.Client? client, String? baseUrl})
    : _auth = auth,
      _client = client,
      _baseUrl = baseUrl ?? const String.fromEnvironment('VIFARM_API_URL');
  final FirebaseAuth? _auth;
  final http.Client? _client;
  final String _baseUrl;

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) => _request(path, body, timeout);
  Future<Map<String, dynamic>> get(String path) =>
      _request(path, null, const Duration(seconds: 15));
  Future<Map<String, dynamic>> _request(
    String path,
    Map<String, dynamic>? body,
    Duration timeout,
  ) async {
    final configuration = ApplicationApiConfiguration(url: _baseUrl);
    final base = configuration.endpoint;
    if (base == null) throw StateError(configuration.failureMessage);
    final endpoint = configuration.effectiveUrl;
    final auth = _auth ?? FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null) throw StateError('Vui lòng đăng nhập lại.');
    final client = _client ?? http.Client();
    final subscription = auth.authStateChanges().listen((next) {
      if (next?.uid != user.uid && _client == null) client.close();
    });
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final token = await user.getIdToken(attempt == 1).timeout(timeout);
        if (auth.currentUser?.uid != user.uid)
          throw StateError('Phiên đăng nhập đã thay đổi.');
        final uri = Uri.parse(
          '${endpoint.replaceAll(RegExp(r"/+$"), "")}$path',
        );
        final headers = {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'X-Request-ID': 'flutter_${DateTime.now().microsecondsSinceEpoch}',
        };
        final response =
            await (body == null
                    ? client.get(uri, headers: headers)
                    : client.post(
                        uri,
                        headers: headers,
                        body: jsonEncode(body),
                      ))
                .timeout(timeout);
        if (auth.currentUser?.uid != user.uid)
          throw StateError('Phiên đăng nhập đã thay đổi.');
        if (response.statusCode == 401 && attempt == 0) continue;
        if (response.statusCode < 200 || response.statusCode >= 300) {
          Map<String, dynamic> details = const {};
          try {
            final decoded = jsonDecode(response.body);
            if (decoded is Map<String, dynamic>) details = decoded;
          } on FormatException {
            // Proxies can return HTML: preserve the HTTP failure regardless.
          }
          String? identifier(Object? value) =>
              value is String &&
                  RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(value)
              ? value
              : null;
          final failure = ApplicationApiException(
            statusCode: response.statusCode,
            code: identifier(details['code']) ?? 'http-error',
            path: path,
            requestId:
                identifier(response.headers['x-request-id']) ??
                identifier(details['requestId']),
          );
          debugPrint(
            '[ApplicationApi] status=${failure.statusCode} code=${failure.code} requestId=${failure.requestId ?? "unavailable"}',
          );
          throw failure;
        }
        return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
      }
      throw StateError('Vui lòng đăng nhập lại.');
    } on http.ClientException {
      throw StateError(
        'Không kết nối được dịch vụ ViFarm. Kiểm tra kết nối API; nếu chạy điện thoại qua USB, kiểm tra ADB reverse cổng 8081 rồi thử lại cùng yêu cầu.',
      );
    } on TimeoutException {
      throw StateError(
        'Chưa nhận được xác nhận. Vui lòng thử lại cùng yêu cầu để tránh tạo trùng.',
      );
    } finally {
      await subscription.cancel();
      if (_client == null) client.close();
    }
  }
}
