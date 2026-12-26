import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/shared/widgets/follow_button.dart';

// Controlled repository boundary for UI assertions; never a server verification.
class FollowUser implements User {
  @override
  String get uid => 'buyer_with_underscore';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ControlledFollow implements ProfileRepository {
  final pending = Completer<bool>();
  int writes = 0;
  @override
  Future<bool> followUser({
    required String currentUid,
    required String targetUid,
    required String currentUsername,
  }) {
    writes++;
    return pending.future;
  }

  @override
  Future<bool> unfollowUser({
    required String currentUid,
    required String targetUid,
  }) {
    writes++;
    return pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'Follow prevents repeated taps, recovers from failure in ${brightness.name}',
      (tester) async {
        final repo = ControlledFollow();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(FollowUser()),
              currentUserProfileProvider.overrideWith((ref) async => null),
              profileRepositoryProvider.overrideWithValue(repo),
              relationshipStatusProvider.overrideWith(
                (ref, ids) => Stream.value(false),
              ),
            ],
            child: MaterialApp(
              theme: brightness == Brightness.dark
                  ? AppTheme.darkTheme
                  : AppTheme.lightTheme,
              home: const Scaffold(
                body: Center(
                  child: FollowButton(
                    targetUid: 'seller_with_underscore',
                    targetUsername: 'Nhà vườn',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Theo dõi'));
        await tester.pump();
        await tester.tap(find.byType(FilledButton));
        expect(repo.writes, 1);
        repo.pending.completeError(StateError('permission denied'));
        await tester.pumpAndSettle();
        expect(find.text('Theo dõi'), findsOneWidget);
        expect(find.textContaining('Không thể cập nhật'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Follow reflects shared stream, tick state, and reduced motion', (
    tester,
  ) async {
    final status = StreamController<bool>.broadcast();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(FollowUser()),
          relationshipStatusProvider.overrideWith((ref, ids) => status.stream),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const Scaffold(
              body: FollowButton(targetUid: 'seller', targetUsername: 'Seller'),
            ),
          ),
        ),
      ),
    );
    status.add(false);
    await tester.pumpAndSettle();
    expect(find.text('Theo dõi'), findsOneWidget);
    status.add(true);
    await tester.pumpAndSettle();
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
      tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher)).duration,
      Duration.zero,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await status.close();
  });
  testWidgets('Cannot follow yourself', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(FollowUser())],
        child: const MaterialApp(
          home: Scaffold(
            body: FollowButton(
              targetUid: 'buyer_with_underscore',
              targetUsername: 'Me',
            ),
          ),
        ),
      ),
    );
    expect(find.byType(FilledButton), findsNothing);
  });
}
