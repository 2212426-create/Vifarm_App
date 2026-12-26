import 'package:toptop_flutter/core/utils/commerce_money.dart';

void _rejects(void Function() action) {
  try {
    action();
  } on StateError {
    return;
  }
  throw StateError('Invalid monetary line was accepted');
}

Map<String, void Function()> commerceMoneyCases() => {
  'quote cannot contain a free rounded line even with a delivery fee': () {
    for (final fee in [0, 10000]) {
      _rejects(
        () => quoteGrandTotal(unitPrice: 1, quantity: 0.1, shippingFee: fee),
      );
    }
  },
  'unsafe line and shipping sums are rejected before an offer write': () {
    const maxSafe = 9007199254740991;
    _rejects(
      () => quoteGrandTotal(unitPrice: maxSafe, quantity: 2, shippingFee: 0),
    );
    _rejects(
      () => quoteGrandTotal(unitPrice: maxSafe, quantity: 1, shippingFee: 1),
    );
  },
  'valid fractional quote totals keep existing VND rounding': () {
    if (quoteGrandTotal(unitPrice: 1, quantity: 0.5, shippingFee: 0) != 1 ||
        quoteGrandTotal(unitPrice: 80000, quantity: 0.5, shippingFee: 30000) !=
            70000) {
      throw StateError('Existing rounding changed');
    }
  },
  'invalid quantity and price/fee inputs fail with a controlled error': () {
    for (final quantity in [double.nan, double.infinity, 0, -1]) {
      _rejects(
        () => quoteGrandTotal(
          unitPrice: 1000,
          quantity: quantity,
          shippingFee: 0,
        ),
      );
    }
    _rejects(() => quoteGrandTotal(unitPrice: 0, quantity: 1, shippingFee: 1));
    _rejects(
      () => quoteGrandTotal(unitPrice: 1000, quantity: 1, shippingFee: -1),
    );
  },
};
