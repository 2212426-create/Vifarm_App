/// Spelling normalization only; deliberately does not merge administrative areas.
String normalizeShippingProvince(String value) {
  var text = value.toLowerCase().trim();
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  for (final entry in groups.entries) {
    for (final rune in entry.value.runes) {
      text = text.replaceAll(String.fromCharCode(rune), entry.key);
    }
  }
  text = text.replaceAll(RegExp(r'[\u0300-\u036f]'), '');
  text = text.replaceFirst(RegExp(r'^(tinh\s+|thanh\s+pho\s+|tp\.?\s*)'), '');
  return text.trim().replaceAll(RegExp(r'\s+'), ' ');
}

bool shippingRegionMatches(List<String> areas, String? province) {
  if (province == null || normalizeShippingProvince(province).isEmpty) {
    return false;
  }
  return areas.any(
    (p) =>
        p == '*' ||
        normalizeShippingProvince(p) == normalizeShippingProvince(province),
  );
}
