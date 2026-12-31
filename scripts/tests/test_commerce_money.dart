import 'dart:io';
import '../apps/mobile-flutter/test/support/commerce_money_cases.dart';

// From repo root: dart --packages=apps/mobile-flutter/.dart_tool/package_config.json scripts/tests/test_commerce_money.dart
void main() {
  var failures = 0;
  for (final entry in commerceMoneyCases().entries) {
    try {
      entry.value();
      stdout.writeln('PASS ${entry.key}');
    } catch (error) {
      failures++;
      stderr.writeln('FAIL ${entry.key}: $error');
    }
  }
  if (failures > 0) exitCode = 1;
}
