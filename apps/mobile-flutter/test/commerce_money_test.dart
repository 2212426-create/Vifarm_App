import 'package:flutter_test/flutter_test.dart';
import 'support/commerce_money_cases.dart';

void main() {
  for (final entry in commerceMoneyCases().entries) {
    test(entry.key, entry.value);
  }
}
