import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/constants/app_constants.dart';
import 'package:toptop_flutter/core/router/shared_content_link.dart';

void main() {
  test(
    'shared content keeps its type, including legacy and markdown links',
    () {
      for (final prefix in AppConstants.shareUrlPrefixes) {
        expect(
          sharedContentLink('[Product](${prefix}product_sku1)')?.route,
          '/marketplace/products/sku1',
        );
        expect(
          sharedContentLink('${prefix}store_store1')?.route,
          '/store/store1',
        );
        expect(
          sharedContentLink('${prefix}profile_user1')?.route,
          '/user/user1',
        );
        expect(sharedContentLink('${prefix}journal_j1')?.route, '/journal/j1');
        expect(sharedContentLink('[Video](${prefix}video123)')?.id, 'video123');
      }
    },
  );
  test('untrusted or malformed destinations never produce an app route', () {
    for (final text in [
      'https://example.invalid/?id=product_sku1',
      '${AppConstants.shareBaseUrl}product_',
      '${AppConstants.shareBaseUrl}product_../admin',
      '${AppConstants.shareBaseUrl}product_sku1?redirect=admin',
    ]) {
      expect(sharedContentLink(text), isNull);
    }
  });
}
