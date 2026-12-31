import '../apps/mobile-flutter/lib/features/chat/models/notification_model.dart';

void main() {
  if (NotificationModel.parseSnapshot(null).isNotEmpty)
    throw StateError('Absent should be empty');
  for (final value in <Object>[
    'invalid',
    [1],
    {'broken': 1},
  ]) {
    var rejected = false;
    try {
      NotificationModel.parseSnapshot(value);
    } on FormatException {
      rejected = true;
    }
    if (!rejected)
      throw StateError('Corrupt data must be an error, not empty success');
  }
  final rows = NotificationModel.parseSnapshot({
    'older': {
      'action': 'order',
      'orderId': 'o',
      'timestamp': 1,
      'isRead': true,
    },
    'newer': {'action': 'quote_quoted', 'quoteId': 'q', 'timestamp': 2},
  });
  if (rows.first.notificationId != 'newer' ||
      rows.first.quoteId != 'q' ||
      !rows.last.isRead ||
      rows.last.orderId != 'o')
    throw StateError('Target/read state/sort changed');
  print(
    'PASS notification absent/corrupt/sort/target/read-state checks; no delivery or writes',
  );
}
