import 'package:toptop_flutter/core/utils/text_utils.dart';

Map<String, void Function()> searchNormalizationCases() => {
  'composed and decomposed Vietnamese use the same stored search prefix': () {
    for (final term in ['Đà Lạt', 'Đa\u0300 La\u0323t', '  #ĐÀ   LẠT ']) {
      if (TextUtils.normalizeHashtag(term) != 'da lat') {
        throw StateError('Different normalized key for $term');
      }
      if (!TextUtils.searchPrefixes([term]).contains('da lat')) {
        throw StateError('Index and query disagree');
      }
    }
  },
  'whole-name spaces and punctuation survive normalized search': () {
    for (final term in ['dau-tay', 'da lat', 'farm_1']) {
      if (TextUtils.normalizeHashtag(term) != term ||
          !TextUtils.searchPrefixes([term]).contains(term)) {
        throw StateError('Valid search characters changed');
      }
    }
  },
};
