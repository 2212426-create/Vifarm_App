import 'package:toptop_flutter/features/video_feed/layouts/video_feed_screen.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/services/volume_sync_service.dart';
import 'video_feed_permission_test.dart' show NoVolume;
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/auth/models/user_model.dart';
import 'package:toptop_flutter/features/auth/models/session_model.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/auth/repositories/auth_repository.dart';
import 'package:toptop_flutter/features/auth/repositories/session_document_reader.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';
import 'package:toptop_flutter/features/cart/repositories/cart_repository.dart';
import 'package:toptop_flutter/features/profile/layouts/profile_screen.dart';
import 'support/memory_firestore.dart';
import 'cart_state_test.dart' show ControlledCartRepository;

class Identity implements User {
  @override
  final String uid;
  Identity(this.uid);
  @override
  String? get displayName => 'QA user';
  @override
  String? get email => 'qa@example.invalid';
  @override
  String? get photoURL => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class AuthClient implements FirebaseAuth {
  @override
  User? currentUser;
  AuthClient(this.currentUser);
  @override
  Future<void> signOut() async {
    currentUser = null;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class TokenIdentity extends Identity {
  TokenIdentity(super.uid);
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'unit-token';
}

class BootstrapRepository extends AuthRepository {
  BootstrapRepository(AuthClient auth, MemoryFirestore db)
    : super(auth: auth, firestore: db);
  @override
  void diagnostic(
    int step, {
    String operation = '-',
    String path = '-',
    String code = 'ok',
  }) {}
}

class DelayedRepository implements AuthRepository {
  final pending = <String, Completer<SessionData>>{};
  int calls = 0;
  final login = Completer<User>();
  @override
  Future<SessionData> bootstrap(User user, {bool initialize = false}) =>
      (pending[user.uid] ??= Completer<SessionData>()).future;
  @override
  Future<User> signInWithEmail({
    required String email,
    required String password,
  }) {
    calls++;
    return login.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

SessionData session(String uid) => SessionData(
  uid,
  UserModel(userId: uid, username: uid),
  ProfileModel(userId: uid, username: uid),
);

class DeniedFirestore extends MemoryFirestore {
  DeniedFirestore() : super({});
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      DeniedCollection();
}

class DeniedCollection implements CollectionReference<Map<String, dynamic>> {
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      DeniedReference();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class DeniedReference implements DocumentReference<Map<String, dynamic>> {
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async => throw FirebaseException(
    plugin: 'cloud_firestore',
    code: 'permission-denied',
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class ImmediateRepository implements AuthRepository {
  final void Function() observed;
  ImmediateRepository(this.observed);
  @override
  Future<SessionData> bootstrap(User user, {bool initialize = false}) async {
    observed();
    return session(user.uid);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test(
    'Verified session read retains existing account and uses owner token',
    () async {
      final auth = AuthClient(TokenIdentity('owner'));
      final client = MockClient((request) async {
        expect(request.url.host, 'firestore.googleapis.com');
        expect(
          request.url.path,
          '/v1/projects/project/databases/(default)/documents/users/owner',
        );
        expect(request.headers['Authorization'], 'Bearer unit-token');
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode({
            'name':
                'projects/project/databases/(default)/documents/users/owner',
            'fields': {
              'username': {'stringValue': 'Existing'},
              'followers': {'integerValue': '4'},
              'isPrivate': {'booleanValue': false},
            },
          }),
          200,
        );
      });
      final data = await SessionDocumentReader(
        auth,
        client: client,
      ).read('project', 'users', 'owner');
      expect(data, {
        'username': 'Existing',
        'followers': 4,
        'isPrivate': false,
      });
    },
  );
  test(
    'Verified session read distinguishes genuine absence, access failure and identity change',
    () async {
      final auth = AuthClient(TokenIdentity('owner'));
      Future<Map<String, dynamic>?> read(int status, Object body) =>
          SessionDocumentReader(
            auth,
            client: MockClient(
              (_) async => http.Response(jsonEncode(body), status),
            ),
          ).read('project', 'profiles', 'owner');
      expect(
        await read(404, {
          'error': {'status': 'NOT_FOUND'},
        }),
        isNull,
      );
      await expectLater(
        read(403, {}),
        throwsA(
          isA<SessionException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await expectLater(
        read(404, {}),
        throwsA(
          isA<SessionException>().having((e) => e.code, 'code', 'unavailable'),
        ),
      );
      final changed = SessionDocumentReader(
        auth,
        client: MockClient((_) async {
          auth.currentUser = TokenIdentity('other');
          return http.Response(
            jsonEncode({
              'name':
                  'projects/project/databases/(default)/documents/profiles/owner',
            }),
            200,
          );
        }),
      );
      await expectLater(
        changed.read('project', 'profiles', 'owner'),
        throwsA(
          isA<SessionException>().having(
            (e) => e.code,
            'code',
            'session-changed',
          ),
        ),
      );
    },
  );
  test(
    'late banned-account bootstrap cannot sign out a different current UID',
    () async {
      final readStarted = Completer<void>();
      final resume = Completer<void>();
      final auth = AuthClient(Identity('old'));
      final db = MemoryFirestore(
        {
          'users/old': {'status': 'banned'},
          'profiles/old': {'username': 'old'},
        },
        beforeRead: (path) async {
          if (path == 'users/old') {
            readStarted.complete();
            await resume.future;
          }
        },
      );
      final pending = BootstrapRepository(auth, db).bootstrap(Identity('old'));
      final assertion = expectLater(
        pending,
        throwsA(
          isA<SessionException>().having(
            (error) => error.code,
            'code',
            'session-changed',
          ),
        ),
      );
      await readStarted.future;
      auth.currentUser = Identity('current');
      resume.complete();
      await assertion;
      expect(auth.currentUser?.uid, 'current');
      expect(db.commits, 0);
    },
  );
  test(
    'Live account stream is not resubscribed on asynchronous session bootstrap',
    () async {
      var subscriptions = 0, bootstraps = 0;
      final repo = ImmediateRepository(() => bootstraps++);
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(Identity('a'))),
          authRepositoryProvider.overrideWithValue(repo),
          userStatusProvider.overrideWith((ref, uid) {
            subscriptions++;
            return Stream.value(
              UserModel(userId: uid, username: uid, status: 'active'),
            );
          }),
        ],
      );
      final restored = Completer<void>();
      final sub = container.listen(currentUserProvider, (_, next) {
        if (next?.uid == 'a' && !restored.isCompleted) restored.complete();
      });
      addTearDown(() {
        sub.close();
        container.dispose();
      });
      // Observe the restoration event instead of assuming the host scheduler
      // will complete the asynchronous bootstrap within 100 milliseconds.
      await restored.future.timeout(const Duration(seconds: 5));
      expect(container.read(currentUserProvider)?.uid, 'a');
      expect(subscriptions, 1);
      expect(bootstraps, lessThanOrEqualTo(2));
    },
  );

  testWidgets(
    'Guest Follow tab requests login without selecting private feed',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const VideoFeedScreen(),
          ),
          GoRoute(
            path: '/auth',
            builder: (context, state) =>
                const Scaffold(body: Text('Login request')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            volumeSyncServiceProvider.overrideWithValue(NoVolume()),
            homeFeedProvider.overrideWithValue(const AsyncData([])),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth');
      expect(
        router.routeInformationProvider.value.uri.queryParameters['from'],
        '/home',
      );
      expect(find.text('Login request'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    },
  );

  test(
    'Explicit missing-profile initialization preserves existing account and is idempotent',
    () async {
      final db = MemoryFirestore({
        'users/a': {
          'username': 'Existing',
          'role': 'moderator',
          'status': 'active',
        },
      });
      final repo = BootstrapRepository(AuthClient(Identity('a')), db);
      final result = await repo.bootstrap(Identity('a'), initialize: true);
      expect(result.account.role, 'moderator');
      expect(db.documents['users/a']!['username'], 'Existing');
      expect(db.documents['profiles/a']!['username'], 'Existing');
      expect(db.commits, 1);
      await repo.bootstrap(Identity('a'), initialize: true);
      expect(db.commits, 1);
    },
  );
  test(
    'Guest route allowlist excludes nested personal actions and reserved creation paths',
    () {
      for (final path in [
        '/cart',
        '/checkout',
        '/addresses',
        '/store/register',
        '/journal/create',
        '/journal/j/edit',
        '/marketplace/products/create',
        '/marketplace/products/edit/p',
        '/video/description',
        '/user/a/following',
        '/profile/edit',
        '/seller/orders',
        '/admin/stores',
      ]) {
        expect(isPublicLocation(path), false, reason: path);
      }
      for (final path in [
        '/home',
        '/my-farm',
        '/marketplace/products/p',
        '/store/s',
        '/user/a',
        '/video/v',
      ]) {
        expect(isPublicLocation(path), true, reason: path);
      }
    },
  );

  test('Existing bootstrap preserves records and uses document UID', () async {
    final db = MemoryFirestore({
      'users/a': {'username': 'Existing', 'role': 'user', 'status': 'active'},
      'profiles/a': {'username': 'Existing', 'bio': 'Keep'},
    });
    final repo = BootstrapRepository(AuthClient(Identity('a')), db);
    final result = await repo.bootstrap(Identity('a'));
    expect(result.uid, 'a');
    expect(result.profile.bio, 'Keep');
    expect(db.commits, 0);
  });
  test(
    'direct account/profile reads use document identity over legacy payload',
    () async {
      final db = MemoryFirestore({
        'users/a': {'userId': 'wrong', 'username': 'Existing'},
        'profiles/a': {'userId': 'wrong', 'username': 'Existing'},
      });
      final repository = BootstrapRepository(AuthClient(Identity('a')), db);
      expect((await repository.getUserData('a'))?.userId, 'a');
      expect((await repository.getProfile('a'))?.userId, 'a');
      expect(db.commits, 0);
    },
  );
  test(
    'Missing profile is initialization-required and does not write',
    () async {
      final db = MemoryFirestore({
        'users/a': {'username': 'a'},
      });
      await expectLater(
        BootstrapRepository(
          AuthClient(Identity('a')),
          db,
        ).bootstrap(Identity('a')),
        throwsA(
          isA<SessionException>().having(
            (e) => e.code,
            'code',
            'profile-required',
          ),
        ),
      );
      expect(db.commits, 0);
    },
  );
  test(
    'Permission denial is preserved, never treated as missing/new account',
    () async {
      final db = DeniedFirestore();
      await expectLater(
        BootstrapRepository(
          AuthClient(Identity('a')),
          db,
        ).bootstrap(Identity('a'), initialize: true),
        throwsA(
          isA<SessionException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      expect(db.commits, 0);
    },
  );
  test('Banned account cannot become ready', () async {
    final db = MemoryFirestore({
      'users/a': {'status': 'banned'},
      'profiles/a': {'username': 'a'},
    });
    await expectLater(
      BootstrapRepository(
        AuthClient(Identity('a')),
        db,
      ).bootstrap(Identity('a')),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'user-disabled',
        ),
      ),
    );
  });
  test('Malformed profile is distinct from missing', () async {
    final db = MemoryFirestore({
      'users/a': {'username': 'a'},
      'profiles/a': {'username': 42},
    });
    await expectLater(
      BootstrapRepository(
        AuthClient(Identity('a')),
        db,
      ).bootstrap(Identity('a')),
      throwsA(
        isA<SessionException>().having(
          (e) => e.code,
          'code',
          'invalid-profile',
        ),
      ),
    );
  });
  test(
    'Empty and foreign auth identity rejected before database operation',
    () async {
      final db = MemoryFirestore({});
      final repo = BootstrapRepository(AuthClient(Identity('a')), db);
      await expectLater(
        repo.bootstrap(Identity('')),
        throwsA(isA<SessionException>()),
      );
      await expectLater(
        repo.bootstrap(Identity('b')),
        throwsA(isA<SessionException>()),
      );
      expect(db.commits, 0);
    },
  );
  test(
    'Account switch ignores late previous bootstrap and sign-out clears identity',
    () async {
      final events = StreamController<User?>();
      final repo = DelayedRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => events.stream),
          authRepositoryProvider.overrideWithValue(repo),
          userStatusProvider.overrideWith(
            (ref, uid) => const Stream<UserModel?>.empty(),
          ),
        ],
      );
      final sub = container.listen(currentUserProvider, (_, __) {});
      events.add(Identity('a'));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserProvider), isNull);
      events.add(Identity('b'));
      await Future<void>.delayed(Duration.zero);
      repo.pending['a']!.complete(session('a'));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserProvider), isNull);
      repo.pending['b']!.complete(session('b'));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserProvider)?.uid, 'b');
      events.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserProvider), isNull);
      sub.close();
      container.dispose();
      await events.close();
    },
  );
  test('Rapid duplicate sign-in invokes repository only once', () async {
    final repo = DelayedRepository();
    final notifier = AuthNotifier(repo);
    final first = notifier.signIn(
      email: 'test@example.invalid',
      password: 'not-a-real-password',
    );
    expect(
      await notifier.signIn(
        email: 'test@example.invalid',
        password: 'not-a-real-password',
      ),
      false,
    );
    expect(repo.calls, 1);
    repo.login.complete(Identity('a'));
    expect(await first, true);
    notifier.dispose();
  });
  test('Guest notifier never loads or mutates injected cart data', () async {
    final repo = ControlledCartRepository([], {});
    final cart = CartNotifier(currentUserId: null, repository: repo);
    await expectLater(cart.updateQuantity('p', 1), throwsStateError);
    expect(cart.state, isEmpty);
    expect(repo.writes, 0);
    cart.dispose();
  });
  test(
    'Direct repository rejects guest/foreign identity before SDK access',
    () async {
      for (final uid in ['', 'b']) {
        final repo = FirestoreCartRepository(
          firestore: MemoryFirestore({}),
          uid: uid,
          currentUid: () => 'a',
        );
        await expectLater(repo.load(), throwsStateError);
        await expectLater(repo.cached(), throwsStateError);
      }
    },
  );
  test('Return location rejects external URLs and auth loops', () {
    for (final url in [
      'https://evil.invalid',
      '//evil.invalid',
      '/auth/login',
      '/session',
    ]) {
      expect(safeReturnLocation(url), '/home');
    }
    expect(
      safeReturnLocation('/marketplace/products/p?tab=1'),
      '/marketplace/products/p?tab=1',
    );
  });
  testWidgets(
    'Repeated login request replaces once and cancel returns to product',
    (tester) async {
      late BuildContext source;
      final router = GoRouter(
        initialLocation: '/marketplace/products/p',
        routes: [
          GoRoute(
            path: '/marketplace/products/:id',
            builder: (context, state) {
              source = context;
              return const Scaffold(body: Text('Product'));
            },
          ),
          GoRoute(
            path: '/auth',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => cancelAuthentication(context),
                child: const Text('Cancel'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      requestAuthentication(source);
      requestAuthentication(source);
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/marketplace/products/p',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    },
  );
  testWidgets('Guest profile renders login, never deleted-profile error', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          currentUserProvider.overrideWithValue(null),
          sessionProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(find.textContaining('deleted'), findsNothing);
  });
}
