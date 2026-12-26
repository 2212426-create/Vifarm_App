import '../../../core/utils/text_utils.dart';

/// Model hồ sơ người dùng - ánh xạ từ Firestore collection "profiles"
/// Port từ Profile.java trong Android project
class ProfileModel {
  final String userId;
  final String username;
  final String fullname;
  final String avatarUrl;
  final String bio;
  final int followers;
  final int following;
  final int likes;
  final bool isPrivate;
  final String birthdate;

  ProfileModel({
    required this.userId,
    required this.username,
    this.fullname = '',
    this.avatarUrl = '',
    this.bio = 'Toptop user',
    this.followers = 0,
    this.following = 0,
    this.likes = 0,
    this.isPrivate = false,
    this.birthdate = '',
  });

  factory ProfileModel.fromMap(Map<String, dynamic> map) {
    if (map['username'] != null && map['username'] is! String) {
      throw const FormatException('Invalid profile username');
    }
    String? text(dynamic value) => value is String ? value : null;
    int count(dynamic value) {
      final number = value is num
          ? value
          : value is String
          ? num.tryParse(value.trim())
          : null;
      return number != null &&
              number.isFinite &&
              number >= 0 &&
              number <= 9007199254740991
          ? number.toInt()
          : 0;
    }

    return ProfileModel(
      userId: text(map['userId']) ?? '',
      username: text(map['username']) ?? '',
      fullname: text(map['fullname']) ?? '',
      avatarUrl: text(map['avatar']) ?? text(map['avatarUrl']) ?? '',
      bio: text(map['bio']) ?? 'Toptop user',
      followers: count(map['followers']),
      following: count(map['following']),
      likes: count(map['likes']),
      // Missing legacy privacy retains its default; malformed values are private.
      isPrivate: map['isPrivate'] == null
          ? false
          : map['isPrivate'] is bool
          ? map['isPrivate'] as bool
          : true,
      birthdate: text(map['birthdate']) ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
    'userId': userId,
    'username': username,
    'searchPrefixes': TextUtils.searchPrefixes([username, fullname]),
    'fullname': fullname,
    'avatar': avatarUrl,
    'bio': bio,
    'followers': followers,
    'following': following,
    'likes': likes,
    'isPrivate': isPrivate,
    'birthdate': birthdate,
  };

  ProfileModel copyWith({
    String? userId,
    String? username,
    String? fullname,
    String? avatarUrl,
    String? bio,
    int? followers,
    int? following,
    int? likes,
    bool? isPrivate,
    String? birthdate,
  }) {
    return ProfileModel(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      fullname: fullname ?? this.fullname,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      followers: followers ?? this.followers,
      following: following ?? this.following,
      likes: likes ?? this.likes,
      isPrivate: isPrivate ?? this.isPrivate,
      birthdate: birthdate ?? this.birthdate,
    );
  }
}
