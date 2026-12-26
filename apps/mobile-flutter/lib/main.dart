import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'core/config/application_api_configuration.dart';

Future<void> runViFarm({List<Override> overrides = const []}) async {
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Color(0xFF121212),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );

    // Chỉ cho phép orientation dọc
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  runApp(ProviderScope(overrides: overrides, child: const ViFarmApp()));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    debugPrint(const ApplicationApiConfiguration().diagnostic);
  }

  const useEmulators =
      kDebugMode && bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  const host = String.fromEnvironment(
    'EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );
  await Firebase.initializeApp(
    options: useEmulators
        ? const FirebaseOptions(
            apiKey: 'demo-emulator-key',
            appId: '1:1234567890:web:vifarm',
            messagingSenderId: '1234567890',
            projectId: 'demo-vifarm-recovery',
            databaseURL:
                'https://demo-vifarm-recovery-default-rtdb.firebaseio.com',
            storageBucket: 'demo-vifarm-recovery.appspot.com',
          )
        : DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: 64 * 1024 * 1024,
  );
  if (useEmulators) {
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      8187,
      automaticHostMapping: false,
    );
    await FirebaseAuth.instance.useAuthEmulator(
      host,
      9097,
      automaticHostMapping: false,
    );
    FirebaseDatabase.instance.useDatabaseEmulator(
      host,
      9007,
      automaticHostMapping: false,
    );
    await FirebaseStorage.instance.useStorageEmulator(
      host,
      9197,
      automaticHostMapping: false,
    );
  }

  await runViFarm();
}
