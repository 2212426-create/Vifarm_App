import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/constants/app_constants.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../models/session_model.dart';

/// Repository xử lý logic xác thực và quản lý user/profile ViFarm
class AuthRepository {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  AuthRepository({required this._auth, required this._firestore});

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<User> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    diagnostic(1);
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    diagnostic(2);
    final user = credential.user;
    if (user == null) {
      throw Exception('Lỗi xác thực người dùng mới.');
    }

    await bootstrap(user, initialize: true);

    return user;
  }

  Future<User> signInWithEmail({
    required String email,
    required String password,
  }) async {
    diagnostic(1);
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    diagnostic(2);
    final user = credential.user;
    if (user == null) {
      throw Exception('Đăng nhập thất bại.');
    }

    await bootstrap(user);

    return user;
  }

  Future<User?> signInWithGoogle() async {
    diagnostic(1);
    late User user;
    var isNewUser = false;

    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      diagnostic(1);
      final credential = await _auth.signInWithPopup(provider);
      user = credential.user!;
      isNewUser = credential.additionalUserInfo?.isNewUser ?? false;
    } else {
      final googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) return null;

      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      final userCredential = await _auth.signInWithCredential(credential);
      final signedInUser = userCredential.user;
      if (signedInUser == null) {
        throw Exception('Đăng nhập bằng tài khoản Google thất bại.');
      }
      user = signedInUser;
      isNewUser = userCredential.additionalUserInfo?.isNewUser ?? false;
    }

    diagnostic(2);
    await bootstrap(user, initialize: isNewUser);

    return user;
  }

  void diagnostic(
    int step, {
    String operation = '-',
    String path = '-',
    String code = 'ok',
  }) {
    if (!kDebugMode) return;
    try {
      debugPrint(
        '[AUTH-STEP-${step.toString().padLeft(2, '0')}] '
        'project=${_firestore.app.options.projectId} signedIn=${_auth.currentUser != null} '
        'operation=$operation path=$path code=$code source=${StackTrace.current.toString().split("\n").skip(1).first.trim()}',
      );
    } catch (_) {
      /* Diagnostics must never affect authentication. */
    }
  }

  Future<SessionData> bootstrap(User user, {bool initialize = false}) async {
    final uid = user.uid;
    if (uid.trim().isEmpty ||
        uid.contains('/') ||
        _auth.currentUser?.uid != uid) {
      throw const SessionException(
        'unauthenticated',
        'bootstrap',
        'users/{uid}',
      );
    }
    diagnostic(3);
    diagnostic(4);
    diagnostic(5);
    final accountRef = _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid);
    final profileRef = _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid);
    var step = 6;
    var operation = 'get';
    var path = 'users/{uid}';
    try {
      diagnostic(step, operation: operation, path: path);
      final accountDoc = await accountRef
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 20));
      if (accountDoc.data()?['status'] == 'banned') {
        await _auth.signOut();
        throw FirebaseAuthException(code: 'user-disabled');
      }
      step = 7;
      path = 'profiles/{uid}';
      diagnostic(step, operation: operation, path: path);
      final profileDoc = await profileRef
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 20));
      step = 8;
      diagnostic(step);
      if (accountDoc.data()?['status'] == 'banned') {
        throw const SessionException('user-disabled', 'get', 'users/{uid}');
      }
      if (!accountDoc.exists || !profileDoc.exists) {
        if (!initialize)
          throw SessionException(
            'profile-required',
            'get',
            !accountDoc.exists ? 'users/{uid}' : 'profiles/{uid}',
          );
        step = 9;
        operation = 'transaction:create-missing';
        diagnostic(step, operation: operation, path: path);
        final raw = user.displayName?.trim().isNotEmpty == true
            ? user.displayName!
            : (user.email?.split('@').first ?? 'user');
        final name = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_.]'), '');
        final username = name.isEmpty
            ? 'user'
            : name.substring(0, name.length.clamp(0, 80));
        await _firestore.runTransaction((tx) async {
          final account = await tx.get(accountRef);
          final profile = await tx.get(profileRef);
          if (account.data()?['status'] == 'banned') {
            throw const SessionException('user-disabled', 'get', 'users/{uid}');
          }
          if (!account.exists)
            tx.set(
              accountRef,
              UserModel(
                userId: uid,
                username: username,
                email: user.email ?? '',
                avatarUrl: user.photoURL ?? '',
              ).toMap(),
            );
          if (!profile.exists)
            tx.set(
              profileRef,
              ProfileModel(
                userId: uid,
                username: account.data()?['username'] as String? ?? username,
                fullname: raw.substring(0, raw.length.clamp(0, 160)),
                avatarUrl: user.photoURL ?? '',
                bio: 'Thành viên ViFarm',
              ).toMap(),
            );
        });
        return bootstrap(user);
      }
      if (_auth.currentUser?.uid != uid) {
        throw const SessionException(
          'session-changed',
          'bootstrap',
          'users/{uid}',
        );
      }
      final account = UserModel.fromMap({...accountDoc.data()!, 'userId': uid});
      final profile = ProfileModel.fromMap({
        ...profileDoc.data()!,
        'userId': uid,
      });
      diagnostic(10);
      diagnostic(11);
      return SessionData(uid, account, profile);
    } on TimeoutException {
      diagnostic(step, operation: operation, path: path, code: 'unavailable');
      throw SessionException('unavailable', operation, path);
    } on FirebaseAuthException {
      rethrow;
    } on FirebaseException catch (e) {
      diagnostic(step, operation: operation, path: path, code: e.code);
      throw SessionException(e.code, operation, path);
    } on TypeError {
      diagnostic(
        step,
        operation: operation,
        path: path,
        code: 'invalid-profile',
      );
      throw SessionException('invalid-profile', operation, path);
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<void> deleteAccount() async {
    // Client cannot atomically delete Auth, Firestore, RTDB and media. The old
    // sequence removed profile documents before Auth could reject recent-login,
    // leaving a signed-in account without its data. No destructive partial run.
    throw StateError(
      'Chưa thể xóa tài khoản an toàn: cần dịch vụ máy chủ xóa dữ liệu đồng bộ. Chưa có dữ liệu nào bị xóa.',
    );
  }

  Future<UserModel?> getUserData(String uid) async {
    final doc = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .get();

    if (!doc.exists || doc.data() == null) return null;
    return UserModel.fromMap(doc.data()!);
  }

  Future<ProfileModel?> getProfile(String uid) async {
    final doc = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .get();

    if (!doc.exists || doc.data() == null) return null;
    return ProfileModel.fromMap(doc.data()!);
  }

  Stream<UserModel?> watchUserStatus(String uid) {
    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .snapshots()
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return UserModel.fromMap(doc.data()!);
        });
  }
}
