import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/store/layouts/admin_store_review_screen.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'package:toptop_flutter/features/store/widgets/private_store_documents.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;

void main() {
  testWidgets(
    'Staff review renders pending registration instead of filtering it as a public storefront',
    (tester) async {
      final store = StoreModel.fromMap({
        'storeId': 'farm',
        'ownerId': 'seller',
        'status': 'pending',
        'version': 2,
        'storeName': 'QA Pending Farm',
        'createdAt': 1,
        'updatedAt': 1,
      }, 'farm');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            storeRegistrationDetailProvider.overrideWith(
              (ref, id) => Stream.value(store),
            ),
            privateStoreRegistrationProvider.overrideWith(
              (ref, id) async => {'documentIds': [], 'audit': []},
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AdminStoreReviewDetailScreen(storeId: 'farm'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('QA Pending Farm'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
