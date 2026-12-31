import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';

void main() {
  test('chat listeners only accept the current authenticated UID', () {
    expect(chatSessionMatchesUser('buyer', 'buyer'), isTrue);
    expect(chatSessionMatchesUser('buyer', 'seller'), isFalse);
    expect(chatSessionMatchesUser('buyer', null), isFalse);
    expect(chatSessionMatchesUser('', 'buyer'), isFalse);
  });
}
