import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../models/session_model.dart';
export '../../../core/providers/firebase_providers.dart' show authStateProvider;
import '../repositories/auth_repository.dart';
import 'local_demo_auth_provider.dart';

final effectiveUserIdProvider = Provider<String?>((ref) {
  if (ref.watch(isLocalDemoModeProvider)) {
    final demo = ref.watch(localDemoAuthProvider);
    return demo.isLoggedIn ? demo.user?.userId : null;
  }
  return ref.watch(currentUserProvider)?.uid;
});
final isAuthenticatedProvider = Provider<bool>(
  (ref) => ref.watch(effectiveUserIdProvider) != null,
);

/// Provider cho AuthRepository
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    auth: ref.watch(firebaseAuthProvider),
    firestore: ref.watch(firestoreProvider),
  );
});

// Register every dependency synchronously. Watching an autoDispose status
// stream after awaiting Auth restoration can repeatedly drop/recreate that
// stream during rebuilds, causing unbounded server bootstrap reads.
final sessionProvider = FutureProvider<SessionData?>((ref) {
  final identity = ref.watch(authStateProvider);
  final repository = ref.watch(authRepositoryProvider);
  if (identity.hasError) {
    Error.throwWithStackTrace(
      identity.error!,
      identity.stackTrace ?? StackTrace.current,
    );
  }
  final user = identity.valueOrNull;
  if (identity.isLoading || user == null) return Future.value(null);
  final status = ref.watch(
    userStatusProvider(user.uid).select(
      (value) => (
        role: value.valueOrNull?.role,
        status: value.valueOrNull?.status,
        error: value.error,
      ),
    ),
  );
  if (status.error != null) throw status.error!;
  if (status.status == 'banned') {
    throw const SessionException('user-disabled', 'get', 'users/{uid}');
  }
  // Existing sign-ins must never recreate a missing account/profile as a side
  // effect of a provider refresh. Signup has an explicit initialization path.
  return repository.bootstrap(user);
});

/// Provider cho user hiện tại (nullable)
final currentUserProvider = Provider<User?>((ref) {
  final auth = ref.watch(authStateProvider);
  final identity = auth.valueOrNull;
  final session = ref.watch(sessionProvider);
  return !auth.isLoading &&
          !auth.hasError &&
          !session.isLoading &&
          !session.hasError &&
          session.valueOrNull?.uid == identity?.uid
      ? identity
      : null;
});

/// Provider tải thông tin profile của user hiện tại
final currentUserProfileProvider = FutureProvider<ProfileModel?>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;
  return ref.watch(authRepositoryProvider).getProfile(user.uid);
});

/// Provider theo dõi trạng thái user trong Firestore (kiểm tra banned)
final userStatusProvider = StreamProvider.autoDispose
    .family<UserModel?, String>((ref, uid) {
      return ref.watch(authRepositoryProvider).watchUserStatus(uid);
    });

/// State cho quá trình đăng nhập/đăng ký
class AuthState {
  final bool isLoading;
  final String? errorMessage;

  const AuthState({this.isLoading = false, this.errorMessage});

  AuthState copyWith({bool? isLoading, String? errorMessage}) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

/// Notifier xử lý các hành động xác thực (đăng nhập, đăng ký, đăng xuất, xóa tài khoản)
class AuthNotifier extends StateNotifier<AuthState> {
  final AuthRepository _repository;
  final void Function()? _refresh;

  AuthNotifier(this._repository, [this._refresh]) : super(const AuthState());

  /// Đăng ký bằng email
  Future<bool> signUp({required String email, required String password}) async {
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _repository.signUpWithEmail(email: email, password: password);
      _refresh?.call();
      state = state.copyWith(isLoading: false);
      return true;
    } on SessionException catch (e) {
      _refresh?.call();
      state = state.copyWith(
        isLoading: false,
        errorMessage: sessionErrorMessage(e),
      );
      return false;
    } on FirebaseAuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _mapFirebaseError(e.code),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Đăng ký thất bại: ${e.toString()}',
      );
      return false;
    }
  }

  /// Đăng nhập bằng email
  Future<bool> signIn({required String email, required String password}) async {
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _repository.signInWithEmail(email: email, password: password);
      _refresh?.call();
      state = state.copyWith(isLoading: false);
      return true;
    } on SessionException catch (e) {
      _refresh?.call();
      state = state.copyWith(
        isLoading: false,
        errorMessage: sessionErrorMessage(e),
      );
      return false;
    } on FirebaseAuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _mapFirebaseError(e.code),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Đăng nhập thất bại: ${e.toString()}',
      );
      return false;
    }
  }

  /// Đăng nhập bằng Google
  Future<bool> signInWithGoogle() async {
    if (state.isLoading) return false;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final user = await _repository.signInWithGoogle();
      _refresh?.call();
      state = state.copyWith(isLoading: false);
      return user != null;
    } on SessionException catch (e) {
      _refresh?.call();
      state = state.copyWith(
        isLoading: false,
        errorMessage: sessionErrorMessage(e),
      );
      return false;
    } on FirebaseAuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _mapFirebaseError(e.code),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceAll('Exception: ', ''),
      );
      return false;
    }
  }

  /// Đăng xuất
  Future<void> signOut() async {
    await _repository.signOut();
  }

  /// Xóa tài khoản
  Future<bool> deleteAccount(String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _repository.deleteAccount();
      _refresh?.call();
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Xóa tài khoản thất bại: ${e.toString()}',
      );
      return false;
    }
  }

  /// Xóa thông báo lỗi
  void clearError() {
    state = state.copyWith(errorMessage: null);
  }

  /// Chuyển mã lỗi Firebase thành thông báo tiếng Việt
  String _mapFirebaseError(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'Email đã được sử dụng bởi tài khoản khác.';
      case 'invalid-email':
        return 'Email không hợp lệ.';
      case 'weak-password':
        return 'Mật khẩu quá yếu. Vui lòng chọn mật khẩu mạnh hơn.';
      case 'user-not-found':
        return 'Không tìm thấy tài khoản với email này.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email hoặc mật khẩu không đúng.';
      case 'user-disabled':
        return 'Tài khoản đã bị vô hiệu hóa.';
      case 'too-many-requests':
        return 'Quá nhiều yêu cầu. Vui lòng thử lại sau.';
      case 'network-request-failed':
        return 'Lỗi kết nối mạng. Vui lòng kiểm tra internet.';
      default:
        return 'Đã xảy ra lỗi ($code). Vui lòng thử lại.';
    }
  }
}

/// Provider cho AuthNotifier
final authNotifierProvider = StateNotifierProvider<AuthNotifier, AuthState>((
  ref,
) {
  return AuthNotifier(
    ref.watch(authRepositoryProvider),
    () => ref.invalidate(sessionProvider),
  );
});
