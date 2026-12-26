/// Keep absent/null/empty distinct when applying a biography draft.
class ProfileBioPreimage {
  final bool hasField;
  final String? value;
  const ProfileBioPreimage({required this.hasField, this.value});

  factory ProfileBioPreimage.fromMap(Map<String, dynamic> data) {
    final value = data['bio'];
    if (value != null && value is! String) {
      throw const FormatException('Tiểu sử có kiểu dữ liệu không hợp lệ.');
    }
    return ProfileBioPreimage(
      hasField: data.containsKey('bio'),
      value: value as String?,
    );
  }

  bool matches(Map<String, dynamic> data) =>
      data.containsKey('bio') == hasField && data['bio'] == value;
}
