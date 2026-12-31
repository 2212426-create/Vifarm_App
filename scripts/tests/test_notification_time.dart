import '../apps/mobile-flutter/lib/features/chat/models/notification_time.dart';

void main() {
  const now = 2000000000;
  final cases = <int, String>{
    0: '',
    now + 60000: 'Vừa xong',
    now - 59000: 'Vừa xong',
    now - 60000: '1 phút',
    now - 3600000: '1 giờ',
    now - 86400000: '1 ngày',
    now - 16 * 86400000: '16 ngày',
  };
  for (final entry in cases.entries) {
    if (notificationRelativeTime(entry.key, nowMilliseconds: now) !=
        entry.value)
      throw StateError('Incorrect time boundary');
  }
  print(
    'PASS notification time boundaries and future-clock handling; no production reads/writes',
  );
}
