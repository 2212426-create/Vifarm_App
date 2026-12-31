import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/video_upload/layouts/video_description_screen.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('video settings retain Material ink in $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: const VideoDescriptionScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final download = find.widgetWithText(
        SwitchListTile,
        'Cho phép tải xuống',
      );
      await tester.ensureVisible(download);
      final before = tester.widget<SwitchListTile>(download).value;
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(download).value, !before);
      expect(tester.takeException(), isNull);
    });
  }
}
