import '../../../core/utils/text_utils.dart';

/// Filters only metadata already authorized by the saved-source repository.
bool matchesSavedTechniqueFilter({
  required String query,
  required String? selectedCrop,
  required String? crop,
  required Iterable<String> searchFields,
  required bool available,
}) {
  final term = TextUtils.removeDiacritics(query);
  if (term.isEmpty && selectedCrop == null) return true;
  if (!available) return false;
  if (selectedCrop != null && crop?.trim() != selectedCrop) return false;
  final text = TextUtils.removeDiacritics(searchFields.join(' '));
  return term.split(' ').where((word) => word.isNotEmpty).every(text.contains);
}
