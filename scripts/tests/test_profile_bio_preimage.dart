import '../apps/mobile-flutter/lib/features/profile/models/profile_bio_preimage.dart';
void main() {
  final absent = ProfileBioPreimage.fromMap({});
  final nul = ProfileBioPreimage.fromMap({'bio': null});
  final empty = ProfileBioPreimage.fromMap({'bio': ''});
  final text = ProfileBioPreimage.fromMap({'bio': 'nông dân'});
  final checks = <bool>[
    absent.matches({}), !absent.matches({'bio': null}),
    nul.matches({'bio': null}), !nul.matches({}),
    empty.matches({'bio': ''}), !empty.matches({'bio': null}),
    text.matches({'bio': 'nông dân'}), !text.matches({'bio': 'newer edit'}),
  ];
  var invalidRejected = false;
  try { ProfileBioPreimage.fromMap({'bio': 1}); } on FormatException { invalidRejected = true; }
  checks.add(invalidRejected);
  if (checks.any((ok) => !ok)) throw StateError('Biography preimage check failed');
  print('PASS ${checks.length} biography preimage checks; no network or writes');
}
