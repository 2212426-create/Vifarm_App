import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/store/layouts/store_registration_screen.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';

class _Applicant implements User {
  @override
  String get uid => 'applicant';
  @override
  String? get phoneNumber => null;
  @override
  String? get email => 'test@example.invalid';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registration extends Fake implements StoreRepository {
  int submissions = 0;
  @override
  Future<void> ensureAtomicDraftSupport() async {}
  @override
  Future<void> saveRegistrationDraft(
    StoreModel store, {
    required StoreModel expected,
    required Map<String, dynamic> expectedPrivate,
  }) async {}
  @override
  Future<StoreModel?> getStoreByOwner(String uid) async => StoreModel.fromMap({
    'ownerId': uid,
    'storeName': '[VIFARM TEST] Farm',
    'storeType': 'individual',
    'contactName': 'Test applicant',
    'phone': '0900000000',
    'region': 'Lâm Đồng',
    'address': 'Test address',
    'status': 'draft',
    'version': 1,
  }, 'applicant');
  @override
  Future<Map<String, dynamic>> privateRegistration(String id) async => {
    'documentIds': ['test-doc'],
  };
  @override
  Future<String> submitStoreRegistration(StoreModel store) async {
    submissions++;
    return store.storeId;
  }
}

void main() {
  testWidgets(
    'direct registration submission commits once and leaves the form successfully',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Registration();
      final router = GoRouter(
        initialLocation: '/store/register',
        routes: [
          GoRoute(
            path: '/store/register',
            builder: (_, __) => const StoreRegistrationScreen(),
          ),
          GoRoute(
            path: '/my-farm',
            builder: (_, __) =>
                const Scaffold(body: Text('Submission complete')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_Applicant()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            storeRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      for (var step = 0; step < 3; step++) {
        await tester.tap(find.text('Tiếp tục'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Gửi đăng ký'));
      await tester.pumpAndSettle();
      expect(repository.submissions, 1);
      expect(find.text('Submission complete'), findsOneWidget);
      expect(
        find.text('Lỗi gửi hồ sơ đăng ký. Vui lòng thử lại.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
