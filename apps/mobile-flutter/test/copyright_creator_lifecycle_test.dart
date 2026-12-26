import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/video_upload/layouts/my_copyright_videos_screen.dart';
import 'package:toptop_flutter/features/video_upload/providers/upload_provider.dart';
import 'package:toptop_flutter/features/video_upload/services/firebase_copyright_service.dart';
import 'package:toptop_flutter/features/video_upload/services/copyright_coordinator_service.dart';

class Owner implements User {
  Owner(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class CreatorStreams implements FirebaseCopyrightService {
  final canceled = <String>[];
  final streams = <String, StreamController<List<CoordinatorVideoStatus>>>{};
  @override
  Stream<List<CoordinatorVideoStatus>> watchMyVideos(String uid) => streams
      .putIfAbsent(
        uid,
        () => StreamController<List<CoordinatorVideoStatus>>.broadcast(
          onCancel: () => canceled.add(uid),
        ),
      )
      .stream;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets(
    'creator stream switches owner, drops old results and cancels on logout/dispose',
    (tester) async {
      final identity = StateProvider<User?>((ref) => Owner('alice'));
      final service = CreatorStreams();
      late WidgetRef ui;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => ref.watch(identity)),
            firebaseCopyrightServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                ui = ref;
                final uid = ref.watch(currentUserProvider)?.uid ?? '';
                final value = ref.watch(creatorCopyrightVideosProvider(uid));
                return Text(
                  value.valueOrNull?.map((v) => v.videoId).join(',') ??
                      'loading',
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      service.streams['alice']!.add([
        CoordinatorVideoStatus.fromJson({'videoId': 'alice-private'}),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('alice-private'), findsOneWidget);
      ui.read(identity.notifier).state = Owner('bob');
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(find.text('alice-private'), findsNothing);
      expect(service.canceled, contains('alice'));
      service.streams['alice']!.add([
        CoordinatorVideoStatus.fromJson({'videoId': 'late-alice'}),
      ]);
      service.streams['bob']!.add([
        CoordinatorVideoStatus.fromJson({'videoId': 'bob-private'}),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('late-alice'), findsNothing);
      expect(find.text('bob-private'), findsOneWidget);
      ui.read(identity.notifier).state = null;
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(find.text('bob-private'), findsNothing);
      expect(service.canceled, contains('bob'));
      await tester.pumpWidget(const SizedBox());
      for (final stream in service.streams.values) {
        await stream.close();
      }
    },
  );
}
