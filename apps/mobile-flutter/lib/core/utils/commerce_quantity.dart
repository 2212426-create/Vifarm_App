/// Preserve the quantity being purchased; a fixed decimal count can display a
/// different amount for valid steps such as 0.25 or 0.05.
String commerceQuantity(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();
