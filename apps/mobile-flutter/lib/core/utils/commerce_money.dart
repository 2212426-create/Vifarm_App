/// The same VND rounding used by the trusted checkout service.
String formatVnd(num amount) {
  if (!amount.isFinite) return 'Chưa có giá hợp lệ';
  return '${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => '.')}đ';
}

int quoteGrandTotal({
  required int unitPrice,
  required num quantity,
  required int shippingFee,
}) {
  const maxSafeVnd = 9007199254740991;
  void invalid() => throw StateError(
    'Giá trị báo giá không hợp lệ. Hãy kiểm tra đơn giá, số lượng và phí vận chuyển.',
  );
  if (unitPrice <= 0 ||
      unitPrice > maxSafeVnd ||
      !quantity.isFinite ||
      quantity <= 0 ||
      quantity > 1e9 ||
      shippingFee < 0 ||
      shippingFee > maxSafeVnd) {
    invalid();
  }
  // Double arithmetic matches the Web/Node boundary and avoids native-int
  // multiplication overflow before checking the supported monetary range.
  final raw = unitPrice.toDouble() * quantity.toDouble();
  if (!raw.isFinite || raw > maxSafeVnd) invalid();
  final itemTotal = raw.round();
  if (itemTotal <= 0 || shippingFee > maxSafeVnd - itemTotal) invalid();
  return itemTotal + shippingFee;
}
