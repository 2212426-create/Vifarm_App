import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toptop_flutter/features/near_me/services/geocoding_service.dart';

class _TrackedClient extends MockClient {
  int closes = 0;
  _TrackedClient(super.handler);
  @override
  void close() {
    closes++;
    super.close();
  }
}

void _check(bool value, String message) {
  if (!value) throw StateError(message);
}

Map<String, Future<void> Function()> geocodingCases() => {
  'empty or malformed provider data never invents an address or region':
      () async {
        for (final body in [
          '{}',
          '[]',
          'not-json',
          '{"address":{"city":42},"city":42}',
        ]) {
          var calls = 0;
          final client = _TrackedClient((_) async {
            calls++;
            return http.Response(body, 200);
          });
          final result = await http.runWithClient(
            () => reverseGeocode(10, 106),
            () => client,
          );
          _check(
            result == null,
            'Unusable provider payload became an address: $body',
          );
          _check(
            calls == 2 && client.closes == 1,
            'Fallback/ownership cleanup failed',
          );
        }
      },
  'primary success preserves actual coordinates and closes its owned client':
      () async {
        var calls = 0;
        final client = _TrackedClient((_) async {
          calls++;
          return http.Response(
            jsonEncode({
              'address': {
                'state': 'Example region',
                'city': 'Example city',
                'road': 'Example road',
              },
            }),
            200,
          );
        });
        final result = await http.runWithClient(
          () => reverseGeocode(10, 106),
          () => client,
        );
        _check(
          result?.region == 'Example region' &&
              result?.latitude == 10 &&
              result?.longitude == 106,
          'Provider values changed',
        );
        _check(
          calls == 1 && client.closes == 1,
          'Primary success leaked client or called fallback',
        );
      },
  'missing province stays unknown even when a real display address exists':
      () async {
        final client = _TrackedClient(
          (_) async =>
              http.Response('{"display_name":"Provider address"}', 200),
        );
        final result = await http.runWithClient(
          () => reverseGeocode(10, 106),
          () => client,
        );
        _check(
          result?.fullAddress == 'Provider address' && result?.region == '',
          'Missing region fabricated',
        );
      },
  'primary failure uses only actual fallback location fields': () async {
    var calls = 0;
    final client = _TrackedClient((_) async {
      if (++calls == 1) throw http.ClientException('isolated primary failure');
      return http.Response(
        '{"city":"Fallback city","principalSubdivision":"Fallback region"}',
        200,
      );
    });
    final result = await http.runWithClient(
      () => reverseGeocode(10, 106),
      () => client,
    );
    _check(
      result?.fullAddress == 'Fallback city, Fallback region',
      'Fallback data lost',
    );
    _check(calls == 2 && client.closes == 1, 'Fallback cleanup failed');
  },
  'caller-owned HTTP client stays usable after success and failure': () async {
    for (final status in [200, 503]) {
      final client = _TrackedClient(
        (_) async =>
            http.Response('{"display_name":"Provider address"}', status),
      );
      await reverseGeocode(10, 106, client: client);
      _check(client.closes == 0, 'Caller client was closed');
      client.close();
    }
  },
  'invalid coordinates fail before constructing or using a client': () async {
    var constructed = 0;
    for (final point in [(double.nan, 106.0), (91.0, 0.0), (0.0, 181.0)]) {
      final result = await http.runWithClient(
        () => reverseGeocode(point.$1, point.$2),
        () {
          constructed++;
          throw StateError('Invalid coordinate made a request');
        },
      );
      _check(result == null, 'Invalid coordinate accepted');
    }
    _check(constructed == 0, 'Invalid coordinates constructed a client');
  },
};
