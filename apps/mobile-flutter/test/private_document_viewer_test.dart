import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'package:toptop_flutter/features/store/widgets/private_pdf_view.dart';
import 'package:toptop_flutter/features/store/widgets/private_store_documents.dart';

class ViewerUser implements User {
  ViewerUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ViewerRepository implements StoreRepository {
  int calls = 0;
  bool fail = false;
  Completer<Map<String, dynamic>>? pending;
  Map<String, dynamic> get pdf => {
    'mimeType': 'application/pdf',
    'contentBase64': base64Encode(utf8.encode('%PDF-1.4\nprivate test')),
  };
  @override
  Future<Map<String, dynamic>> privateDocument(
    String storeId,
    String documentId,
  ) async {
    calls++;
    if (pending != null) return pending!.future;
    if (fail) throw StateError('isolated outage');
    return pdf;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final viewerUserProvider = StateProvider<User?>((ref) => ViewerUser('seller'));

void main() {
  Future<ProviderContainer> mount(
    WidgetTester tester,
    ViewerRepository repo,
  ) async {
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith(
          (ref) => ref.watch(viewerUserProvider),
        ),
        storeRepositoryProvider.overrideWithValue(repo),
        privateStoreRegistrationProvider.overrideWith(
          (ref, id) async => {
            'documentIds': ['sample'],
            'audit': [],
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PrivateStoreDocuments(storeId: 'farm'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'private PDF opens from authorized bytes, closes and can retry errors',
    (tester) async {
      final repo = ViewerRepository();
      await mount(tester, repo);
      await tester.tap(find.text('Xem giấy tờ xác minh'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivatePdfView), findsOneWidget);
      if (kIsWeb) expect(find.byType(HtmlElementView), findsOneWidget);
      await tester.tap(find.text('Đóng tài liệu'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivatePdfView), findsNothing);
      if (kIsWeb) expect(find.byType(HtmlElementView), findsNothing);
      repo.fail = true;
      await tester.tap(find.text('Xem giấy tờ xác minh'));
      await tester.pumpAndSettle();
      expect(find.text('Không đọc được tài liệu. Thử lại.'), findsOneWidget);
      repo.fail = false;
      await tester.tap(find.text('Xem giấy tờ xác minh'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivatePdfView), findsOneWidget);
      expect(repo.calls, 3);
    },
  );

  testWidgets(
    'logout discards in-flight private PDF and does not restore it on login',
    (tester) async {
      final repo = ViewerRepository()
        ..pending = Completer<Map<String, dynamic>>();
      final container = await mount(tester, repo);
      await tester.tap(find.text('Xem giấy tờ xác minh'));
      await tester.pump();
      container.read(viewerUserProvider.notifier).state = null;
      await tester.pump();
      repo.pending!.complete(repo.pdf);
      await tester.pumpAndSettle();
      expect(find.byType(PrivatePdfView), findsNothing);
      container.read(viewerUserProvider.notifier).state = ViewerUser('seller');
      await tester.pumpAndSettle();
      expect(find.byType(PrivatePdfView), findsNothing);
      expect(repo.calls, 1);
    },
  );
}
