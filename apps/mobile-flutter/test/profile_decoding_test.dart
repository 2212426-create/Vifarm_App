import 'package:flutter_test/flutter_test.dart';
import 'support/profile_decoding_cases.dart';

void main() {
  for (final entry in profileDecodingCases().entries) {
    test(entry.key, entry.value);
  }
}
