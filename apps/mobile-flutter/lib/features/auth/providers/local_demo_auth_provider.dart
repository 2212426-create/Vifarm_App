import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../video_upload/services/copyright_coordinator_service.dart';

final isLocalDemoModeProvider = Provider<bool>(
  (ref) => kDebugMode && const bool.fromEnvironment('LOCAL_DEMO_MODE'),
);

/// Phiên đăng nhập Local Demo Mode được xác thực bởi Copyright Coordinator
class LocalDemoAuthState {
  final bool isInitialized;
  final bool isLoading;
  final String baseUrl;
  final String? token;
  final CoordinatorUser? user;
  final String? errorMessage;

  const LocalDemoAuthState({
    this.isInitialized = false,
    this.isLoading = false,
    required this.baseUrl,
    this.token,
    this.user,
    this.errorMessage,
  });

  bool get isLoggedIn => token != null && token!.isNotEmpty && user != null;

  LocalDemoAuthState copyWith({
    bool? isInitialized,
    bool? isLoading,
    String? baseUrl,
    String? token,
    bool clearToken = false,
    CoordinatorUser? user,
    bool clearUser = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LocalDemoAuthState(
      isInitialized: isInitialized ?? this.isInitialized,
      isLoading: isLoading ?? this.isLoading,
      baseUrl: baseUrl ?? this.baseUrl,
      token: clearToken ? null : (token ?? this.token),
      user: clearUser ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

typedef CoordinatorServiceFactory =
    CopyrightCoordinatorService Function(String baseUrl);

final coordinatorServiceFactoryProvider = Provider<CoordinatorServiceFactory>((
  ref,
) {
  return (baseUrl) => CopyrightCoordinatorService(baseUrl: baseUrl);
});

final allowDemoSessionRestoreProvider = Provider<bool>((ref) {
  return AppConstants.localDemoMode;
});

class LocalDemoAuthNotifier extends StateNotifier<LocalDemoAuthState> {
  final CoordinatorServiceFactory _serviceFactory;
  final bool _allowSessionRestore;
  int _sessionEpoch = 0;

  LocalDemoAuthNotifier(
    this._serviceFactory, {
    bool allowSessionRestore = AppConstants.localDemoMode,
  }) : _allowSessionRestore = allowSessionRestore,
       super(
         LocalDemoAuthState(baseUrl: AppConstants.defaultLocalCopyrightApiUrl),
       ) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    if (!_allowSessionRestore) {
      if (mounted) {
        state = state.copyWith(isInitialized: true);
      }
      return;
    }
    final startEpoch = _sessionEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_sessionEpoch != startEpoch || !mounted) return;
      final savedUrl = prefs.getString(AppConstants.copyrightApiUrlStorageKey);
      final baseUrl = (savedUrl != null && savedUrl.trim().isNotEmpty)
          ? savedUrl.trim()
          : AppConstants.defaultLocalCopyrightApiUrl;
      final token = prefs.getString(AppConstants.localDemoTokenStorageKey);
      final rawUser = prefs.getString(AppConstants.localDemoUserStorageKey);

      CoordinatorUser? cachedUser;
      if (rawUser != null && rawUser.isNotEmpty) {
        try {
          cachedUser = CoordinatorUser.fromJson(
            jsonDecode(rawUser) as Map<String, dynamic>,
          );
        } catch (_) {}
      }

      if (token != null && token.isNotEmpty && cachedUser != null) {
        if (_sessionEpoch != startEpoch || !mounted) return;
        state = state.copyWith(
          isInitialized: true,
          baseUrl: baseUrl,
          token: token,
          user: cachedUser,
        );
        // Xác thực lại quyền/vai trò từ Coordinator (tránh stale token/role)
        try {
          final freshUser = await _serviceFactory(baseUrl).me(token: token);
          if (_sessionEpoch != startEpoch || !mounted) return;
          await prefs.setString(
            AppConstants.localDemoUserStorageKey,
            jsonEncode(freshUser.toJson()),
          );
          if (_sessionEpoch == startEpoch && mounted) {
            state = state.copyWith(user: freshUser);
          }
        } on CoordinatorApiException catch (e) {
          if (_sessionEpoch == startEpoch &&
              (e.statusCode == 401 || e.statusCode == 403)) {
            await signOutDemo();
          }
        } catch (_) {
          // Mất mạng tạm thời: giữ thông tin phiên đã lưu, mọi API call sau vẫn qua Bearer token
        }
        return;
      }

      if (_sessionEpoch == startEpoch && mounted) {
        state = state.copyWith(isInitialized: true, baseUrl: baseUrl);
      }
    } catch (_) {
      if (_sessionEpoch == startEpoch && mounted) {
        state = state.copyWith(isInitialized: true);
      }
    }
  }

  Future<void> setBaseUrl(String url) async {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.copyrightApiUrlStorageKey, normalized);
    state = state.copyWith(baseUrl: normalized, clearError: true);
  }

  Future<bool> signInDemo({
    required String username,
    required String password,
    String? baseUrl,
  }) async {
    _sessionEpoch++;
    final targetUrl = (baseUrl != null && baseUrl.trim().isNotEmpty)
        ? baseUrl.trim().replaceAll(RegExp(r'/+$'), '')
        : state.baseUrl;

    state = state.copyWith(
      isLoading: true,
      baseUrl: targetUrl,
      clearError: true,
    );

    try {
      final result = await _serviceFactory(
        targetUrl,
      ).login(username: username, password: password);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.copyrightApiUrlStorageKey, targetUrl);
      await prefs.setString(
        AppConstants.localDemoTokenStorageKey,
        result.token,
      );
      await prefs.setString(
        AppConstants.localDemoUserStorageKey,
        jsonEncode(result.user.toJson()),
      );
      state = state.copyWith(
        isInitialized: true,
        isLoading: false,
        baseUrl: targetUrl,
        token: result.token,
        user: result.user,
        clearError: true,
      );
      return true;
    } on CoordinatorApiException catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.message);
      return false;
    } on http.ClientException {
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'Không thể kết nối Local Demo Coordinator tại $targetUrl. Hãy kiểm tra server đang chạy.',
      );
      return false;
    } on TimeoutException {
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'Hết thời gian kết nối tới Local Demo Coordinator ($targetUrl).',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Lỗi đăng nhập Local Demo: $e',
      );
      return false;
    }
  }

  Future<void> signOutDemo() async {
    _sessionEpoch++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.localDemoTokenStorageKey);
    await prefs.remove(AppConstants.localDemoUserStorageKey);
    state = state.copyWith(
      isInitialized: true,
      isLoading: false,
      clearToken: true,
      clearUser: true,
      clearError: true,
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

final localDemoAuthProvider =
    StateNotifierProvider<LocalDemoAuthNotifier, LocalDemoAuthState>((ref) {
      return LocalDemoAuthNotifier(
        ref.watch(coordinatorServiceFactoryProvider),
        allowSessionRestore: ref.watch(allowDemoSessionRestoreProvider),
      );
    });

final copyrightCoordinatorProvider = Provider<CopyrightCoordinatorService>((
  ref,
) {
  final baseUrl = ref.watch(localDemoAuthProvider.select((s) => s.baseUrl));
  return ref.watch(coordinatorServiceFactoryProvider)(baseUrl);
});
