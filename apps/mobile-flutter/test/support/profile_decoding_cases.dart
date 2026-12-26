import 'package:toptop_flutter/features/auth/models/profile_model.dart';

Map<String, void Function()> profileDecodingCases() => {
  'legacy numeric counters do not crash public profile decoding': () {
    final profile = ProfileModel.fromMap({
      'userId': 'canonical',
      'username': 'farm',
      'followers': '12',
      'following': 3.0,
      'likes': null,
    });
    if (profile.userId != 'canonical' ||
        profile.followers != 12 ||
        profile.following != 3 ||
        profile.likes != 0) {
      throw StateError('Legacy counters were not decoded safely');
    }
  },
  'malformed public text and nonfinite counters are isolated': () {
    final profile = ProfileModel.fromMap({
      'userId': 'canonical',
      'username': 'farm',
      'fullname': [],
      'bio': {},
      'avatar': false,
      'followers': double.nan,
      'following': -5,
      'likes': double.infinity,
    });
    if (profile.userId != 'canonical' ||
        profile.username != 'farm' ||
        profile.fullname.isNotEmpty ||
        profile.avatarUrl.isNotEmpty ||
        profile.followers != 0 ||
        profile.following != 0 ||
        profile.likes != 0) {
      throw StateError('Malformed fields escaped normalization');
    }
  },
  'invalid username remains a controlled unavailable-profile error': () {
    for (final value in [42, [], {}]) {
      var rejected = false;
      try {
        ProfileModel.fromMap({'username': value});
      } on FormatException {
        rejected = true;
      }
      if (!rejected) throw StateError('Malformed identity was accepted');
    }
  },
  'malformed privacy values fail closed while valid profile data is preserved':
      () {
        for (final value in ['false', 0, {}, []]) {
          if (!ProfileModel.fromMap({'isPrivate': value}).isPrivate) {
            throw StateError('Malformed privacy became public');
          }
        }
        final profile = ProfileModel.fromMap({
          'userId': 'u',
          'username': 'farm',
          'fullname': 'Name',
          'avatarUrl': 'https://example.invalid/existing.jpg',
          'bio': 'Keep',
          'isPrivate': false,
        });
        if (profile.isPrivate ||
            profile.bio != 'Keep' ||
            profile.username != 'farm' ||
            profile.avatarUrl != 'https://example.invalid/existing.jpg') {
          throw StateError('Valid profile data changed');
        }
      },
};
