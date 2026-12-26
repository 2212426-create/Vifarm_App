import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/config/application_api_configuration.dart';
import 'package:toptop_flutter/core/services/application_api.dart';

void main() {
  test('native empty API fails before Firebase token or HTTP access', () async {
    const config = ApplicationApiConfiguration(
      url: '',
      debug: true,
      web: false,
    );
    expect(config.endpoint, isNull);
    expect(config.failureMessage, contains('ViFarm Android USB'));
    await expectLater(
      ApplicationApi(baseUrl: '').get('/health'),
      throwsStateError,
    );
  });
  test('reviewed USB file works only with Debug and explicit local opt-in', () {
    final file =
        jsonDecode(File('config/local-android-usb.json').readAsStringSync())
            as Map;
    final config = ApplicationApiConfiguration(
      url: file['VIFARM_API_URL'],
      allowLocal: file['ALLOW_LOCAL_API'] == 'true',
      debug: true,
      web: false,
    );
    expect(config.endpoint?.origin, 'http://127.0.0.1:8081');
    expect(file['USE_FIREBASE_EMULATORS'], 'false');
    expect(
      ApplicationApiConfiguration(
        url: config.url,
        allowLocal: true,
        debug: false,
        web: false,
      ).endpoint,
      isNull,
    );
    expect(
      ApplicationApiConfiguration(
        url: config.url,
        allowLocal: false,
        debug: true,
        web: false,
      ).endpoint,
      isNull,
    );
  });
  test('web fallback preserved, diagnostics redact invalid input', () {
    expect(
      const ApplicationApiConfiguration(
        url: '',
        debug: true,
        web: true,
      ).endpoint?.origin,
      'http://127.0.0.1:8081',
    );
    const config = ApplicationApiConfiguration(
      url: 'https://user:secret@example.com?token=secret',
    );
    expect(config.diagnostic, isNot(contains('secret')));
    expect(config.diagnostic, contains('NOT_CONFIGURED'));
  });
  test('actual compile-time USB defines reach the common API resolver', () {
    if (const bool.fromEnvironment('USB_CONFIGURATION_TEST')) {
      const config = ApplicationApiConfiguration();
      expect(config.url, 'http://127.0.0.1:8081');
      expect(config.allowLocal, isTrue);
      expect(config.endpoint, isNotNull);
    }
  });
}
