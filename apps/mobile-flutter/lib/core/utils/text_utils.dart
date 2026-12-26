/// Utility class cho xử lý chuỗi tiếng Việt và tìm kiếm
class TextUtils {
  TextUtils._();

  /// Bounded index for Vietnamese accent-insensitive prefix search.
  static List<String> searchPrefixes(Iterable<String> values) {
    final result = <String>{};
    for (final value in values) {
      final normalized = removeDiacritics(value).replaceAll('#', '');
      for (final text in [normalized, ...normalized.split(' ')]) {
        for (var i = 1; i <= text.length && i <= 48; i++) {
          result.add(text.substring(0, i));
          if (result.length >= 512) return result.toList();
        }
      }
    }
    return result.toList();
  }

  /// Chuẩn hóa từ khóa: xóa dấu tiếng Việt, chuyển chữ thường, xóa khoảng trắng thừa
  static String removeDiacritics(String str) {
    if (str.isEmpty) return '';

    // Một lượt duyệt qua bảng tra dựng sẵn (trước đây ~130 lần replaceAll mỗi chuỗi,
    // mỗi lần tạo một chuỗi mới; hàm này chạy cho từng sản phẩm/video khi lọc, tìm kiếm).
    final units = str.trim().toLowerCase().codeUnits;
    final out = List<int>.filled(units.length, 0);
    var length = 0;
    for (var i = 0; i < units.length; i++) {
      final unit = units[i];
      // Keyboard/paste input may encode accents separately from the letter.
      if (unit >= 0x0300 && unit <= 0x036f) continue;
      out[length++] = _diacriticMap[unit] ?? unit;
    }

    return String.fromCharCodes(out, 0, length).replaceAll(_whitespace, ' ');
  }

  static final RegExp _whitespace = RegExp(r'\s+');

  /// Bảng tra ký tự có dấu -> ký tự gốc, dựng một lần từ [_vietnameseGroups].
  static final Map<int, int> _diacriticMap = () {
    final map = <int, int>{};
    for (final group in _vietnameseGroups) {
      final target = group.codeUnitAt(0);
      for (final unit in group.substring(1).codeUnits) {
        map[unit] = target;
      }
    }
    return map;
  }();

  static const _vietnameseGroups = [
    'aáàảãạăắằẳẵặâấầẩẫậ',
    'AÁÀẢÃẠĂẮẰẲẴẶÂẤẦẨẪẬ',
    'dđ',
    'DĐ',
    'eéèẻẽẹêếềểễệ',
    'EÉÈẺẼẸÊẾỀỂỄỆ',
    'iíìỉĩị',
    'IÍÌỈĨỊ',
    'oóòỏõọôốồổỗộơớờởỡợ',
    'OÓÒỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢ',
    'uúùủũụưứừửữự',
    'UÚÙỦŨỤƯỨỪỬỮỰ',
    'yýỳỷỹỵ',
    'YÝỲỶỸỴ',
  ];

  /// Chuẩn hóa hashtag (bỏ dấu #, xóa khoảng trắng, chữ thường)
  static String normalizeHashtag(String tag) {
    final clean = tag.trim().replaceAll('#', '');
    return removeDiacritics(clean);
  }
}
