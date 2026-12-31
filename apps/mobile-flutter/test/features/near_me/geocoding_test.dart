import 'package:flutter_test/flutter_test.dart';
import '../../support/geocoding_cases.dart';

void main() {
  for (final entry in geocodingCases().entries) {
    test(entry.key, entry.value);
  }
}
