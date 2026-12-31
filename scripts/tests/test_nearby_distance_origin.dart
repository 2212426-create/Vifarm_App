import '../apps/mobile-flutter/lib/features/near_me/services/nearby_distance.dart';

void main() {
  if (distanceKm(10, 106, null, 106) != null ||
      distanceKm(double.nan, 0, 1, 1) != null ||
      distanceKm(0, 0, 91, 1) != null)
    throw StateError('Invalid coordinates invented distance');
  if (distanceKm(0, 0, 0, 0) != 0) throw StateError('Valid coincident points');
  final degree = distanceKm(0, 0, 0, 1)!;
  if ((degree - 111.195).abs() > 0.01) throw StateError('Distance units');
  if (!nearbyDistanceLabel(
    1.2,
    isGps: false,
    region: 'Lâm Đồng',
  ).contains('tâm Lâm Đồng'))
    throw StateError('Manual origin missing');
  if (nearbyDistanceLabel(1.2, isGps: true, region: '') != 'Cách 1.2 km')
    throw StateError('GPS label');
  if (nearbyDistanceLabel(null, isGps: true, region: '').contains('0 m'))
    throw StateError('Missing distance fabricated');
  if (!distanceKm(0, 0, 0, 180)!.isFinite)
    throw StateError('Antipodal numerical stability');
  print(
    'PASS nearby invalid/coincident/unit/antipodal and manual-vs-GPS label checks; no live GPS claim',
  );
}
