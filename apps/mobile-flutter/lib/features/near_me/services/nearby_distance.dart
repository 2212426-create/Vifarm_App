import 'dart:math' as math;

bool validCoordinates(double? latitude, double? longitude) =>
    latitude != null &&
    longitude != null &&
    latitude.isFinite &&
    longitude.isFinite &&
    latitude.abs() <= 90 &&
    longitude.abs() <= 180;

double? distanceKm(double fromLat, double fromLon, double? lat, double? lon) {
  if (!validCoordinates(fromLat, fromLon) || !validCoordinates(lat, lon))
    return null;
  double rad(double x) => x * math.pi / 180;
  final a =
      math.pow(math.sin(rad(lat! - fromLat) / 2), 2) +
      math.cos(rad(fromLat)) *
          math.cos(rad(lat)) *
          math.pow(math.sin(rad(lon! - fromLon) / 2), 2);
  return 6371 * 2 * math.asin(math.sqrt(a.clamp(0, 1)));
}

String nearbyDistanceLabel(
  double? km, {
  required bool isGps,
  required String region,
}) {
  if (km == null || !km.isFinite || km < 0) return 'Chưa có tọa độ hợp lệ';
  final distance = km < 1
      ? '${(km * 1000).round()} m'
      : '${km.toStringAsFixed(1)} km';
  return isGps ? 'Cách $distance' : 'Cách tâm $region $distance';
}
