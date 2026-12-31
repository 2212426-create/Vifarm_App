import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> loadEvidenceFonts(WidgetTester tester) async {
  if (Platform.environment['VIFARM_CAPTURE_EVIDENCE'] != '1') return;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('vifarm/volume_channel'), (_) async => {'volume': 5, 'isMuted': false});
  messenger.setMockMethodCallHandler(const MethodChannel('vifarm/volume_events'), (_) async => null);
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
  await tester.runAsync(() async {
    final bytes = await File('../../.tooling/flutter/bin/cache/artifacts/material_fonts/roboto-regular.ttf').readAsBytes();
    for (final family in ['Roboto', 'Ahem']) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
}

/// Optional real widget raster capture. Fixtures are NOT production UI/UAT.
Future<void> captureEvidence(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (Platform.environment['VIFARM_CAPTURE_EVIDENCE'] != '1') return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(
      '../../docs/report-evidence/$name',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}
