// ignore_for_file: subtype_of_sealed_class
import 'dart:convert';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toptop_flutter/core/services/application_api.dart';

class ApiUser implements User {
  @override
  final String uid;
  ApiUser(this.uid);
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'emulator-test-token';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ApiAuth implements FirebaseAuth {
  User? user = ApiUser('owner');
  @override
  User? get currentUser => user;
  @override
  Stream<User?> authStateChanges() => Stream.value(user);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class StalledApiUser extends ApiUser {
  StalledApiUser() : super('owner');
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) =>
      Completer<String?>().future;
}

void main() {
  test(
    'unavailable API and HTTP timeout report retry guidance without inventing an order',
    () async {
      for (final timeout in [false, true]) {
        var sent = 0;
        final client = MockClient((_) {
          sent++;
          if (timeout) return Completer<http.Response>().future;
          throw http.ClientException('isolated unreachable API');
        });
        await expectLater(
          ApplicationApi(
            auth: ApiAuth(),
            client: client,
            baseUrl: 'https://qa.invalid',
          ).post('/v1/checkout', {
            'requestId': 'stable',
          }, timeout: const Duration(milliseconds: 20)),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'safe guidance',
              contains(timeout ? 'cùng yêu cầu' : 'ADB reverse'),
            ),
          ),
        );
        expect(sent, 1);
        client.close();
      }
    },
  );
  test('stalled token acquisition times out before any HTTP request', () async {
    var sent = 0;
    final client = MockClient((_) async {
      sent++;
      return http.Response('{}', 200);
    });
    final auth = ApiAuth()..user = StalledApiUser();
    await expectLater(
      ApplicationApi(
        auth: auth,
        client: client,
        baseUrl: 'https://local.invalid',
      ).post(
        '/v1/stores/farm/registration',
        {},
        timeout: const Duration(milliseconds: 10),
      ),
      throwsStateError,
    );
    expect(sent, 0);
    client.close();
  });
  test(
    'Business API preserves original status/code/request ID without raw payload',
    () async {
      for (final entry in [
        ('/v1/chat/session', 'legacy-membership'),
        ('/v1/chat/session', 'membership-conflict'),
        ('/v1/orders/order/status', 'legacy-order'),
        ('/v1/orders/order/status', 'order-version'),
      ]) {
        final client = MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': entry.$2,
              'requestId': 'trace_1',
              'message': 'PRIVATE-SERVER-TEXT',
            }),
            409,
          ),
        );
        final api = ApplicationApi(
          auth: ApiAuth(),
          client: client,
          baseUrl: 'https://qa.invalid',
        );
        await expectLater(
          api.post(entry.$1, {}),
          throwsA(
            isA<ApplicationApiException>()
                .having((e) => e.code, 'code', entry.$2)
                .having((e) => e.statusCode, 'HTTP', 409)
                .having((e) => e.requestId, 'request ID', 'trace_1')
                .having((e) => e.path, 'path', entry.$1)
                .having(
                  (e) => e.toString(),
                  'safe text',
                  allOf(
                    isNot(contains('Bad state')),
                    isNot(contains('PRIVATE-SERVER-TEXT')),
                  ),
                ),
          ),
        );
        client.close();
      }
    },
  );

  for (final entry in [
    (503, 'private-storage-unavailable', 'lưu nháp'),
    (409, 'legacy-registration', 'đối soát'),
  ]) {
    test(
      'Store API ${entry.$2} gives safe actionable error without raw server text',
      () async {
        final client = MockClient(
          (_) async => http.Response(
            jsonEncode({'code': entry.$2, 'message': 'PRIVATE-SERVER-TEXT'}),
            entry.$1,
          ),
        );
        final api = ApplicationApi(
          auth: ApiAuth(),
          client: client,
          baseUrl: 'https://qa.invalid',
        );
        await expectLater(
          api.post('/v1/stores/farm/documents', {}),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              allOf(contains(entry.$3), isNot(contains('PRIVATE-SERVER-TEXT'))),
            ),
          ),
        );
        client.close();
      },
    );
  }
  test(
    'UID change before response hides previous session store error',
    () async {
      final auth = ApiAuth();
      final client = MockClient((_) async {
        auth.user = ApiUser('other');
        return http.Response('{"code":"legacy-registration"}', 409);
      });
      final api = ApplicationApi(
        auth: auth,
        client: client,
        baseUrl: 'https://qa.invalid',
      );
      await expectLater(
        api.post('/v1/stores/farm/registration', {}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Phiên đăng nhập đã thay đổi'),
          ),
        ),
      );
      client.close();
    },
  );
}
