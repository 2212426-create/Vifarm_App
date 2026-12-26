import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/quote_requests/widgets/quote_card_widget.dart';

void main() {
  test('seller quote fee input has no implicit shipping default', () {
    // The widget intentionally starts with an empty shipping field. A zero
    // fee is valid only when the seller explicitly enters 0.
    expect(parseSellerShippingFee(''), isNull);
    expect(parseSellerShippingFee('  '), isNull);
    expect(parseSellerShippingFee('-1'), isNull);
    expect(parseSellerShippingFee('0'), 0);
    expect(parseSellerShippingFee('30000'), 30000);
  });
}
