import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/constants/app_constants.dart';
import 'package:toptop_flutter/features/chat/models/notification_model.dart';

void main() {
  test('order notification preserves orderId through copyWith', () {
    final original = NotificationModel.fromMap({
      'fromUsername': 'seller',
      'action': AppConstants.actionOrder,
      'timestamp': 1700000000000,
      'orderId': 'order_123',
      'isRead': false,
    }, id: 'event_1');

    final updated = original.copyWith(action: AppConstants.actionOrder);
    expect(updated.action, AppConstants.actionOrder);
    expect(updated.orderId, 'order_123');
    expect(updated.notificationId, 'event_1');
  });

  test('quote rejection notification preserves quoteId through copyWith', () {
    final original = NotificationModel.fromMap({
      'fromUsername': 'seller',
      'action': 'quote_rejected',
      'timestamp': 1700000000000,
      'quoteId': 'quote_123',
    }, id: 'event_quote');
    final updated = original.copyWith(action: 'quote_rejected');
    expect(updated.quoteId, 'quote_123');
    expect(updated.notificationId, 'event_quote');
  });
}
