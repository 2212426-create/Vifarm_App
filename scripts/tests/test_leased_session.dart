import 'dart:io';
import '../apps/mobile-flutter/test/support/leased_session_cases.dart';

// Runs the same production-stream cases without mutating the Flutter SDK cache.
// From repo root: dart --packages=apps/mobile-flutter/.dart_tool/package_config.json scripts/tests/test_leased_session.dart
Future<void> main() async {
  var failures = 0;
  for (final entry in leasedSessionCases().entries) {
    try {
      await entry.value();
      stdout.writeln('PASS ${entry.key}');
    } catch (error) {
      failures++;
      stderr.writeln('FAIL ${entry.key}: $error');
    }
  }
  if (failures > 0) exitCode = 1;
}
