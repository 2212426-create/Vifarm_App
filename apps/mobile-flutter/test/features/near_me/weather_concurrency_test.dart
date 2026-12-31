import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toptop_flutter/features/near_me/repositories/weather_repository.dart';

String weatherFixture() => jsonEncode({
  'current': {
    'temperature_2m': 24.5,
    'weather_code': 2,
    'time': '2026-12-24T10:00',
  },
});

void main() {
  test(
    'different weather coordinates never share an in-flight result',
    () async {
      var requests = 0;
      final repository = WeatherRepository(
        client: MockClient((_) async {
          requests++;
          return http.Response(weatherFixture(), 200);
        }),
      );
      final result = await Future.wait([
        repository.getWeather(
          latitude: 10,
          longitude: 106,
          locationName: 'First',
        ),
        repository.getWeather(
          latitude: 21,
          longitude: 105,
          locationName: 'Second',
        ),
      ]);
      expect(requests, 2);
      expect(result.map((value) => value.latitude), [10, 21]);
      expect(result.map((value) => value.locationName), ['First', 'Second']);
    },
  );
  test(
    'simultaneous weather readers share one request while keeping their own location label',
    () async {
      var requests = 0;
      final gate = Completer<void>();
      final repository = WeatherRepository(
        client: MockClient((request) async {
          requests++;
          await gate.future;
          return http.Response(weatherFixture(), 200);
        }),
      );
      final first = repository.getWeather(
        latitude: 10,
        longitude: 106,
        locationName: 'Label one',
      );
      final second = repository.getWeather(
        latitude: 10,
        longitude: 106,
        locationName: 'Label two',
        forceRefresh: true,
      );
      await Future<void>.delayed(Duration.zero);
      final count = requests;
      gate.complete();
      final results = await Future.wait([first, second]);
      expect(count, 1);
      expect(results.map((value) => value.locationName), [
        'Label one',
        'Label two',
      ]);
      expect(results.every((value) => value.current.tempC == 24.5), isTrue);
    },
  );

  test(
    'failed in-flight weather request is released so a later explicit retry can recover',
    () async {
      var requests = 0;
      final repository = WeatherRepository(
        client: MockClient((request) async {
          requests++;
          return http.Response(
            requests == 1 ? '{}' : weatherFixture(),
            requests == 1 ? 503 : 200,
          );
        }),
      );
      await expectLater(
        repository.getWeather(
          latitude: 10,
          longitude: 106,
          locationName: 'Fixture',
        ),
        throwsA(isA<WeatherException>()),
      );
      final recovered = await repository.getWeather(
        latitude: 10,
        longitude: 106,
        locationName: 'Fixture',
      );
      expect(requests, 2);
      expect(recovered.current.tempC, 24.5);
    },
  );

  test('invalid coordinates are rejected before weather HTTP IO', () async {
    var requests = 0;
    final repository = WeatherRepository(
      client: MockClient((_) async {
        requests++;
        return http.Response(weatherFixture(), 200);
      }),
    );
    for (final location in [(double.nan, 106.0), (91.0, 0.0), (0.0, 181.0)]) {
      await expectLater(
        repository.getWeather(
          latitude: location.$1,
          longitude: location.$2,
          locationName: 'Invalid',
        ),
        throwsA(
          isA<WeatherException>().having(
            (error) => error.code,
            'code',
            'INVALID_LOCATION',
          ),
        ),
      );
    }
    expect(requests, 0);
  });
}
