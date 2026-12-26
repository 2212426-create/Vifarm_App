import 'package:flutter/foundation.dart';
import 'application_api.dart';

/// Best effort observations. The server validates source facts and deduplicates.
/// Failures leave analytics missing; they never become invented successful events.
class ApplicationTelemetry {
  static Future<void> emit(String kind, [Map<String, dynamic> fields = const {}]) async {
    try {
      await ApplicationApi().post('/v1/analytics/events', {'kind': kind, ...fields});
    } catch (_) {
      debugPrint('[ViFarm] telemetry not acknowledged');
    }
  }
}
