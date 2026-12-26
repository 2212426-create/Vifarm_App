import 'package:flutter_test/flutter_test.dart';
import 'support/leased_session_cases.dart';

void main() {
  for (final entry in leasedSessionCases().entries) {
    test(entry.key, entry.value);
  }
}
