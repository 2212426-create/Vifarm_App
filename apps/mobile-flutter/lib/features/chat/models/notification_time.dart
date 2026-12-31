String notificationRelativeTime(int timestamp, {int? nowMilliseconds}) {
  if (timestamp <= 0) return '';
  // Web ints use 32-bit bitwise operations. A shifted upper bound can become
  // zero there and collapse every age to "just now". Only clamp the lower bound.
  final difference =
      (nowMilliseconds ?? DateTime.now().millisecondsSinceEpoch) - timestamp;
  final elapsed = difference < 0 ? 0 : difference;
  if (elapsed < 60000) return 'Vừa xong';
  if (elapsed < 3600000) return '${elapsed ~/ 60000} phút';
  if (elapsed < 86400000) return '${elapsed ~/ 3600000} giờ';
  return '${elapsed ~/ 86400000} ngày';
}
