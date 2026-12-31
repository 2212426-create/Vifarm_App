import 'dart:convert';
import 'dart:developer' show log;
import 'package:http/http.dart' as http;

class GeocodedAddress {
  final String fullAddress;
  final String region;
  final String city;
  final String? road;
  final double latitude;
  final double longitude;

  const GeocodedAddress({
    required this.fullAddress,
    required this.region,
    required this.city,
    this.road,
    required this.latitude,
    required this.longitude,
  });
}

String? _addressText(dynamic value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// Chuyển đổi tọa độ GPS thành địa chỉ thực tế (reverse geocoding)
/// Ưu tiên OpenStreetMap Nominatim, dự phòng BigDataCloud API.
Future<GeocodedAddress?> reverseGeocode(
  double lat,
  double lon, {
  http.Client? client,
}) async {
  if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
    return null;
  }

  final httpClient = client ?? http.Client();
  final shouldClose = client == null;

  try {
    try {
      // 1. OpenStreetMap Nominatim (tiếng Việt, chi tiết tới cấp đường/phường)
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&addressdetails=1',
      );
      final response = await httpClient
          .get(uri, headers: {'User-Agent': 'ViFarm-App/1.0'})
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final address = data['address'] as Map<String, dynamic>? ?? {};

        final state = address['state'] is String
            ? (address['state'] as String).replaceAll('Tỉnh ', '').trim()
            : '';
        final city =
            _addressText(address['city']) ??
            _addressText(address['town']) ??
            _addressText(address['suburb']) ??
            '';
        final road = _addressText(address['road']);
        final suburb = _addressText(address['suburb']);
        final neighbourhood = _addressText(address['neighbourhood']);

        final parts = <String>[];
        if (road != null && road.isNotEmpty) parts.add(road);
        if (neighbourhood != null &&
            neighbourhood.isNotEmpty &&
            !parts.contains(neighbourhood)) {
          parts.add(neighbourhood);
        }
        if (suburb != null && suburb.isNotEmpty && !parts.contains(suburb)) {
          parts.add(suburb);
        }
        if (city.isNotEmpty && !parts.contains(city)) parts.add(city);
        if (state.isNotEmpty && !parts.contains(state)) parts.add(state);

        final cleanAddress = parts.isNotEmpty
            ? parts.join(', ')
            : (_addressText(data['display_name']) ?? '');

        if (cleanAddress.isNotEmpty) {
          return GeocodedAddress(
            fullAddress: cleanAddress,
            region: state,
            city: city,
            road: road,
            latitude: lat,
            longitude: lon,
          );
        }
      }
    } catch (e) {
      log(
        'Nominatim geocode failed ($e), falling back to BigDataCloud',
        name: 'ViFarm.geocoding',
      );
    }

    try {
      // 2. Dự phòng: BigDataCloud Reverse Geocoding
      final bdcUri = Uri.parse(
        'https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$lat&longitude=$lon&localityLanguage=vi',
      );
      final bdcRes = await httpClient
          .get(bdcUri)
          .timeout(const Duration(seconds: 4));
      if (bdcRes.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(bdcRes.bodyBytes)) as Map<String, dynamic>;
        final state = data['principalSubdivision'] is String
            ? (data['principalSubdivision'] as String)
                  .replaceAll('Tỉnh ', '')
                  .trim()
            : '';
        final city =
            _addressText(data['city']) ?? _addressText(data['locality']) ?? '';

        final parts = <String>[];
        if (city.isNotEmpty) parts.add(city);
        if (state.isNotEmpty && !parts.contains(state)) parts.add(state);

        final full = parts.isNotEmpty ? parts.join(', ') : state;
        if (full.isEmpty) return null;
        return GeocodedAddress(
          fullAddress: full,
          region: state,
          city: city,
          latitude: lat,
          longitude: lon,
        );
      }
    } catch (e) {
      log('BigDataCloud geocode failed: $e', name: 'ViFarm.geocoding');
    }
    return null;
  } finally {
    if (shouldClose) httpClient.close();
  }
}
