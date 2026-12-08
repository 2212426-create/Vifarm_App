import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/saved_techniques/layouts/saved_techniques_screen.dart';
import 'package:toptop_flutter/features/saved_techniques/repositories/saved_techniques_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';

class LibraryUser implements User {
  @override
  String get uid => 'reader';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'Library handles unavailable source and missing image at 320px in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(LibraryUser()),
              userProfileStreamProvider.overrideWith(
                (ref, id) => Stream.value(null),
              ),
              savedTechniqueEntriesProvider.overrideWith(
                (ref, uid) => Stream.value([
                  const SavedTechniqueEntry(
                    id: 'removed',
                    message: 'Video nguồn đã xóa hoặc không tồn tại.',
                  ),
                  SavedTechniqueEntry(
                    id: 'available',
                    video: VideoModel(
                      videoId: 'available',
                      videoUri: 'https://example.test/source.mp4',
                      authorId: 'author',
                      timestamp: 1,
                      description: 'Kỹ thuật chăm sóc vườn',
                      crop: 'Sầu riêng',
                      username: 'Nhà vườn',
                    ),
                  ),
                ]),
              ),
            ],
            child: MaterialApp(
              theme: brightness == Brightness.dark
                  ? AppTheme.darkTheme
                  : AppTheme.lightTheme,
              home: const SavedTechniquesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Video nguồn đã xóa hoặc không tồn tại.'),
          findsOneWidget,
        );
        expect(find.text('Kỹ thuật chăm sóc vườn'), findsOneWidget);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(find.byTooltip('Bỏ lưu'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
