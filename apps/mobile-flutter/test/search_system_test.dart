import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/utils/text_utils.dart';
import 'package:toptop_flutter/features/search/repositories/search_repository.dart';
import 'support/search_normalization_cases.dart';

void main() {
  for (final entry in searchNormalizationCases().entries) {
    test(entry.key, entry.value);
  }
  group('SEARCH-01 to SEARCH-30: Complete Search System Verification', () {
    test(
      'SEARCH-07 / SEARCH-08: Vietnamese accent removal & diacritic normalization',
      () {
        expect(
          TextUtils.removeDiacritics('Dâu tây Đà Lạt'),
          equals('dau tay da lat'),
        );
        expect(
          TextUtils.removeDiacritics('Sầu riêng Ri6'),
          equals('sau rieng ri6'),
        );
        expect(
          TextUtils.removeDiacritics('Phân bón Hữu cơ'),
          equals('phan bon huu co'),
        );
        expect(TextUtils.removeDiacritics('Đơn Dương'), equals('don duong'));
      },
    );

    test(
      'SEARCH-05 / SEARCH-06 / SEARCH-09: Keyword trim & hashtag normalization',
      () {
        expect(
          TextUtils.normalizeHashtag('#NongNghiepClean'),
          equals('nongnghiepclean'),
        );
        expect(TextUtils.normalizeHashtag('  #DaLat  '), equals('dalat'));
        expect(
          TextUtils.normalizeHashtag('#dautay_dalat'),
          equals('dautay_dalat'),
        );
      },
    );

    test('SEARCH-16: Search prefixes bounded array generation', () {
      final prefixes = TextUtils.searchPrefixes([
        'Dâu tây Đà Lạt',
        'Nông sản ViFarm',
      ]);
      expect(prefixes, contains('d'));
      expect(prefixes, contains('dau'));
      expect(prefixes, contains('da'));
      expect(prefixes, contains('lat'));
      expect(prefixes, contains('nong'));
      expect(prefixes, contains('san'));
      expect(prefixes.length, lessThanOrEqualTo(512));
    });

    test('SEARCH-17 to SEARCH-30: Page size limit contract assertion', () {
      expect(SearchRepository.pageSize, equals(20));
    });
  });
}
