import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/store/layouts/seller_store_settings_screen.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('CAPTURE_QA_SCREENSHOTS')) {
    setUpAll(() async {
      for (final entry in {
        'Roboto': 'roboto-regular.ttf',
        'MaterialIcons': 'materialicons-regular.otf',
      }.entries) {
        final bytes = await File(
          '../../.tooling/flutter/bin/cache/artifacts/material_fonts/${entry.value}',
        ).readAsBytes();
        await (FontLoader(
          entry.key,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
  }
  for (final state in ['active', 'closed', 'suspended']) {
    testWidgets('Seller operating control respects $state under actual theme', (
      tester,
    ) async {
      final boundaryKey = GlobalKey();
      if (const bool.fromEnvironment('CAPTURE_QA_SCREENSHOTS')) {
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final store = StoreModel.fromMap({
        'ownerId': 'test-buyer',
        'storeName': 'QA Farm',
        'status': 'approved',
        'operatingStatus': state,
        'createdAt': 1,
        'updatedAt': 1,
      }, 'farm');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            userStoreStreamProvider.overrideWith(
              (ref, uid) => Stream.value(store),
            ),
          ],
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const SellerStoreSettingsScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.value, state == 'active');
      expect(tile.onChanged != null, state != 'suspended');
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_QA_SCREENSHOTS')) {
        await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            '../../.tooling/report-audit/widget-evidence',
          );
          await directory.create(recursive: true);
          await File(
            '${directory.path}/seller-settings-$state.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
