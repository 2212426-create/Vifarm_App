import 'profile_model.dart';
import 'user_model.dart';

/// Auth identity and Firestore authorization/bootstrap are separate stages.
class SessionData {
  final String uid;
  final UserModel account;
  final ProfileModel profile;
  const SessionData(this.uid, this.account, this.profile);
}

class SessionException implements Exception {
  final String code;
  final String operation;
  final String path;
  const SessionException(this.code, this.operation, this.path);
  @override
  String toString() => 'SessionException($code, $operation, $path)';
}

String sessionErrorMessage(Object error) {
  final code = error is SessionException
      ? error.code
      : error.toString().contains('permission-denied')
      ? 'permission-denied'
      : '';
  return switch (code) {
    'permission-denied' =>
      'Đã xác thực nhưng không có quyền tải hồ sơ. Vui lòng thử lại hoặc liên hệ quản trị viên.',
    'profile-required' =>
      'Tài khoản chưa có hồ sơ. Cần hoàn tất khởi tạo hồ sơ.',
    'account-required' =>
      'Chưa tìm thấy dữ liệu tài khoản trên máy chủ. Vui lòng liên hệ quản trị viên; hồ sơ hiện có được giữ nguyên.',
    'unauthenticated' =>
      'Phiên xác thực không còn hợp lệ. Vui lòng đăng nhập lại.',
    'session-changed' =>
      'Tài khoản đã thay đổi. Vui lòng thử lại với phiên hiện tại.',
    'user-disabled' => 'Tài khoản đã bị khóa.',
    'invalid-profile' =>
      'Dữ liệu hồ sơ không hợp lệ. Vui lòng liên hệ quản trị viên.',
    _ => 'Không tải được phiên sử dụng. Kiểm tra kết nối rồi thử lại.',
  };
}
