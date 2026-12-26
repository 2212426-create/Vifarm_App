import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_region.dart';

Map<String, dynamic> configMap() => {
  'coverageVersion': 2,
  'revision': 2,
  'provinces': <String>[],
  'pickupAddress': 'Isolated fixture pickup',
  'methods': [
    {
      'id': 'standard',
      'fee': 41000,
      'provinces': ['*'],
    },
    {
      'id': 'local_express',
      'fee': 27000,
      'provinces': ['Lâm Đồng'],
    },
    {
      'id': 'seller_delivery',
      'fee': 19000,
      'provinces': ['Lâm Đồng', 'Khánh Hòa'],
    },
    {'id': 'farm_pickup', 'fee': 0},
  ],
};

void main() {
  final fixtures =
      jsonDecode(
            File(
              '../../test-fixtures/shipping-regions.json',
            ).readAsStringSync(),
          )
          as List;
  for (var i = 0; i < fixtures.length; i++) {
    final row = fixtures[i] as Map;
    test('Dart/Node region contract fixture $i', () {
      expect(
        shippingRegionMatches([
          row['area'] as String,
        ], row['province'] as String?),
        row['allowed'],
      );
    });
  }
  test(
    'V2 per-method scope, real seller fee and pickup independent from province',
    () {
      final config = ShippingConfiguration.fromMap(configMap());
      expect(config.available('Hải Phòng').map((m) => m.id), [
        'standard',
        'farm_pickup',
      ]);
      expect(config.available('Tỉnh Lâm Đồng'), hasLength(4));
      expect(config.available('Khánh Hòa').map((m) => m.id), [
        'standard',
        'seller_delivery',
        'farm_pickup',
      ]);
      expect(config.available(null).map((m) => m.id), ['farm_pickup']);
      expect(config.available('Hải Phòng').first.baseFee, 41000);
      expect(
        ShippingConfiguration.fromMap(config.toMap()).toMap(),
        config.toMap(),
      );
    },
  );
  test(
    'legacy scopes/fees stay unchanged and never expand standard nationwide',
    () {
      final raw = {
        'revision': 1,
        'methods': [
          {'id': 'standard', 'fee': 47000},
          {'id': 'local_express', 'fee': 23000},
        ],
        'provinces': ['Lâm Đồng'],
      };
      final legacy = ShippingConfiguration.fromMap(raw);
      expect(legacy.available('Hải Phòng'), isEmpty);
      expect(legacy.available('lâm đồng'), hasLength(2));
      expect(legacy.toMap().containsKey('coverageVersion'), isFalse);
      expect(legacy.methods.first.baseFee, 47000);
    },
  );
  test(
    'invalid V2 scopes fail closed; no global express, guessed fee or pickup address',
    () {
      for (final kind in [
        'express-global',
        'empty',
        'legacy-global',
        'unknown-version',
        'pickup-address',
        'fractional-fee',
      ]) {
        final raw = configMap();
        if (kind == 'express-global')
          (raw['methods'] as List)[1]['provinces'] = ['*'];
        if (kind == 'empty') (raw['methods'] as List)[0]['provinces'] = [];
        if (kind == 'legacy-global') raw['provinces'] = ['*'];
        if (kind == 'unknown-version') raw['coverageVersion'] = 3;
        if (kind == 'pickup-address') raw['pickupAddress'] = '';
        if (kind == 'fractional-fee') (raw['methods'] as List)[0]['fee'] = 1.5;
        expect(
          () => ShippingConfiguration.fromMap(raw),
          throwsStateError,
          reason: kind,
        );
      }
    },
  );
}
