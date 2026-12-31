import '../apps/mobile-flutter/lib/features/saved_techniques/models/saved_technique_filter.dart';

void main() {
  bool matches(String query, {String? selectedCrop, bool available = true}) =>
      matchesSavedTechniqueFilter(
        query: query,
        selectedCrop: selectedCrop,
        crop: 'Cà phê',
        searchFields: ['Tưới nước cà phê', 'Lâm Đồng', 'Bón phân'],
        available: available,
      );
  final cases = <String, bool>{
    'accented': matches('TƯỚI CÀ PHÊ'),
    'unaccented': matches('tuoi ca phe'),
    'decomposed Unicode': matches('tu\u031bo\u031b\u0301i ca\u0300 phe\u0302'),
    'crop filter': matches('bon phan', selectedCrop: 'Cà phê'),
    'different crop': !matches('', selectedCrop: 'Sầu riêng'),
    'empty result': !matches('khong co tu khoa nay'),
    'revoked source hidden from search': !matches('ca phe', available: false),
    'unfiltered unavailable reference retained': matches('', available: false),
  };
  for (final entry in cases.entries) {
    if (!entry.value) throw StateError('FAIL ${entry.key}');
  }
  print('PASS ${cases.length} saved-technique filter checks; no network or writes');
}
