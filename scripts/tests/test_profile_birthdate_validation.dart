import '../apps/mobile-flutter/lib/core/utils/validators.dart';

void main() {
  final now = DateTime(2026, 12, 25);
  final cases = <String, bool>{
    'optional empty': Validators.validateBirthdate('', now: now) == null,
    'adult leap birthday': Validators.validateBirthdate('29/02/2000', now: now) == null,
    'invalid leap date': Validators.validateBirthdate('29/02/2001', now: now) != null,
    'month rollover denied': Validators.validateBirthdate('31/02/2000', now: now) != null,
    'exact16 accepted': Validators.validateBirthdate('25/12/2010', now: now) == null,
    'not yet16 denied': Validators.validateBirthdate('26/12/2010', now: now) != null,
    'future denied': Validators.validateBirthdate('01/01/2030', now: now) != null,
    'wrong format denied': Validators.validateBirthdate('2000-01-01', now: now) != null,
  };
  for (final test in cases.entries) {
    if (!test.value) throw StateError('FAIL ${test.key}');
  }
  print('PASS ${cases.length} profile birthdate checks; no network or writes');
}
