import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/constants/app_constants.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../models/session_model.dart';
import 'session_document_reader.dart';

/// Repository xử lý logic xác thực và quản lý user/profile ViFarm
class AuthRepository {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final _bootstraps = <(String, bool), Future<SessionData>>{};
  final SessionDocumentReader? _sessionDocumentReader;

  AuthRepository({
    required this._auth,
    required this._firestore,
    this._sessionDocumentReader,
  });

  Future<Map<String, dynamic>?> _readSessionDocument(
    DocumentReference<Map<String, dynamic>> reference,
  ) async {
    // The Web REST reader targets the live Firestore service. Emulator tokens
    // must stay with the SDK instance already configured by main.dart.
    const emulatorDebug =
        kDebugMode && bool.fromEnvironment('USE_FIREBASE_EMULATORS');
    if ((!kIsWeb || emulatorDebug) && _sessionDocumentReader == null) {
      final snapshot = await reference
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 20));
      return snapshot.exists ? snapshot.data() : null;
    }
    final collection = reference.parent.id;
    final uid = reference.id;
    final project = _firestore.app.options.projectId;
    if (project.isEmpty) {
      throw SessionException('unavailable', 'get', '$collection/{uid}');
    }
    return (_sessionDocumentReader ?? SessionDocumentReader(_auth)).read(
      project,
      collection,
      uid,
    );
  }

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

  Future<SessionData> bootstrap(User user, {bool initialize = false}) {
    // Auth-state listeners and the signup callback can initialize the same
    // account together. Share that operation rather than racing two creates.
    final key = (user.uid, initialize);
    final existing = _bootstraps[key];
    if (existing != null) return existing;
    late final Future<SessionData> pending;
    pending = _bootstrap(user, initialize: initialize)
        .timeout(
          const Duration(seconds: 45),
          onTimeout: () => throw const SessionException(
            'unavailable',
            'bootstrap',
            'session',
          ),
        )
        .whenComplete(() {
          // A late completion from an earlier retry must not evict the new one.
          if (identical(_bootstraps[key], pending)) _bootstraps.remove(key);
        });
    _bootstraps[key] = pending;
    return pending;
  }

  void retryBootstrap(String uid) {
    if (_auth.currentUser?.uid != uid) {
      throw const SessionException('session-changed', 'bootstrap', 'session');
    }
    // Clear only this identity's pending cache, not its Auth session or data.
    _bootstraps.removeWhere((key, _) => key.$1 == uid);
  }

  Future<SessionData> _bootstrap(User user, {bool initialize = false}) async {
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
      final accountData = await _readSessionDocument(accountRef);
      if (_auth.currentUser?.uid != uid) {
        throw const SessionException(
          'session-changed',
          'bootstrap',
          'users/{uid}',
        );
      }
      if (accountData?['status'] == 'banned') {
        await _auth.signOut();
        throw FirebaseAuthException(code: 'user-disabled');
      }
      step = 7;
      path = 'profiles/{uid}';
      diagnostic(step, operation: operation, path: path);
      final profileData = await _readSessionDocument(profileRef);
      if (_auth.currentUser?.uid != uid) {
        throw const SessionException(
          'session-changed',
          'bootstrap',
          'users/{uid}',
        );
      }
      step = 8;
      diagnostic(step);
      if (accountData?['status'] == 'banned') {
        throw const SessionException('user-disabled', 'get', 'users/{uid}');
      }
      if (accountData == null || profileData == null) {
        if (!initialize)
          throw SessionException(
            accountData == null ? 'account-required' : 'profile-required',
            'get',
            accountData == null ? 'users/{uid}' : 'profiles/{uid}',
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
          if (_auth.currentUser?.uid != uid) {
            throw const SessionException(
              'session-changed',
              'bootstrap',
              'users/{uid}',
            );
          }
          if (account.data()?['status'] == 'banned') {
            throw const SessionException('user-disabled', 'get', 'users/{uid}');
          }
          if (accountData == null && !account.exists)
            tx.set(
              accountRef,
              UserModel(
                userId: uid,
                username: username,
                email: user.email ?? '',
                avatarUrl: user.photoURL ?? '',
              ).toMap(),
            );
          if (profileData == null && !profile.exists)
            tx.set(
              profileRef,
              ProfileModel(
                userId: uid,
                username:
                    (account.data()?['username'] ?? accountData?['username'])
                        as String? ??
                    username,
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
      final account = UserModel.fromMap({...accountData, 'userId': uid});
      // Public profile cards tolerate legacy display fields. Session bootstrap
      // must still reject a malformed own profile instead of authorizing it.
      if (const [
            'username',
            'fullname',
            'avatar',
            'avatarUrl',
            'bio',
            'birthdate',
          ].any(
            (field) =>
                profileData[field] != null && profileData[field] is! String,
          ) ||
          (profileData['isPrivate'] != null &&
              profileData['isPrivate'] is! bool)) {
        throw const SessionException(
          'invalid-profile',
          'get',
          'profiles/{uid}',
        );
      }
      final profile = ProfileModel.fromMap({...profileData, 'userId': uid});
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
    if (kIsWeb && _auth.currentUser?.uid == uid) {
      final data = await _readSessionDocument(
        _firestore.collection(AppConstants.usersCollection).doc(uid),
      );
      return data == null ? null : UserModel.fromMap({...data, 'userId': uid});
    }
    final doc = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .get();

    if (!doc.exists || doc.data() == null) return null;
    return UserModel.fromMap({...doc.data()!, 'userId': doc.id});
  }

  Future<ProfileModel?> getProfile(String uid) async {
    if (kIsWeb && _auth.currentUser?.uid == uid) {
      final data = await _readSessionDocument(
        _firestore.collection(AppConstants.profilesCollection).doc(uid),
      );
      return data == null
          ? null
          : ProfileModel.fromMap({...data, 'userId': uid});
    }
    final doc = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .get();

    if (!doc.exists || doc.data() == null) return null;
    return ProfileModel.fromMap({...doc.data()!, 'userId': doc.id});
  }

  Stream<UserModel?> watchUserStatus(String uid) {
    return _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .snapshots()
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return UserModel.fromMap({...doc.data()!, 'userId': doc.id});
        });
  }
}
