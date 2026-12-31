import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';

class CountingProfiles implements ProfileRepository {
  int active = 0;
  int opened = 0;
  @override
  Stream<ProfileModel?> watchProfile(String uid) {
    late StreamController<ProfileModel?> controller;
    controller = StreamController<ProfileModel?>(
      onListen: () {
        active++;
        opened++;
        controller.add(ProfileModel(userId: uid, username: uid));
      },
      onCancel: () {
        active--;
      },
    );
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'profile listeners stop after profile and Inbox rows leave the tree',
    () async {
      final repo = CountingProfiles();
      final container = ProviderContainer(
        overrides: [profileRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final subscriptions = <ProviderSubscription<dynamic>>[];
      for (var i = 0; i < 20; i++) {
        subscriptions.add(
          container.listen(userProfileStreamProvider('user_$i'), (_, _) {}),
        );
        subscriptions.add(
          container.listen(chatProfileProvider('user_$i'), (_, _) {}),
        );
      }
      await container.pump();
      expect(repo.active, greaterThan(0));
      for (final subscription in subscriptions) {
        subscription.close();
      }
      await container.pump();
      // ignore: avoid_print
      print('PROFILE_LISTENERS opened=${repo.opened} retained=${repo.active}');
      expect(repo.active, 0);
    },
  );
}
