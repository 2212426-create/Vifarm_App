// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/providers/firebase_providers.dart';
import 'package:toptop_flutter/core/router/navigation_session.dart';

class NavigationUser implements User {
  NavigationUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'restore/token refresh retain deep link; switch/logout reset cached navigators',
    () async {
      final auth = StreamController<User?>();
      final container = ProviderContainer(
        overrides: [authStateProvider.overrideWith((ref) => auth.stream)],
      );
      final listener = container.listen(
        navigationSessionEpochProvider,
        (_, _) {},
      );
      expect(container.read(navigationSessionEpochProvider), 0);
      Future<void> emit(User? user) async {
        auth.add(user);
        await Future<void>.delayed(Duration.zero);
      }

      await emit(NavigationUser('buyer'));
      expect(container.read(navigationSessionEpochProvider), 0);
      await emit(NavigationUser('buyer'));
      expect(container.read(navigationSessionEpochProvider), 0);
      await emit(NavigationUser('seller'));
      expect(container.read(navigationSessionEpochProvider), 1);
      await emit(null);
      expect(container.read(navigationSessionEpochProvider), 2);
      await emit(NavigationUser('buyer'));
      expect(container.read(navigationSessionEpochProvider), 2);
      listener.close();
      container.dispose();
      await auth.close();
    },
  );
}
