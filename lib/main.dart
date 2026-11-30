import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'package:pos_app/core/i18n/tr.dart';
import 'core/widgets/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Start-up (Firebase etc.) runs inside the SplashScreen, in parallel with
  // its animation; on failure it shows the error with a "Try again" button.
  runApp(const PosApp(init: _initApp));
}

/// Full async initialisation: Firebase → Firestore settings → Theme → Language.
/// Throws on hard failure so the splash can offer a retry.
Future<void> _initApp() async {
  await _startFirebase().timeout(const Duration(seconds: 20));

  // Offline cache. Settings can only be applied before Firestore is first
  // used; after a hot restart it is already running, so skip quietly.
  // (Safari private mode / Lockdown mode may refuse storage: also fine.)
  try {
    FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: 100 * 1024 * 1024);
  } catch (_) {}

  try {
    await ThemeController.instance.load();
  } catch (_) {}
  await LanguageController.instance.load();
}

Future<void> _startFirebase() async {
  // Public web config of the registered "SuratPOS Web" app (safe to ship;
  // security comes from Auth + Firestore rules). Source:
  //   firebase apps:sdkconfig web --project suratpos
  // On a hot restart (web) the Firebase app is still alive: reuse it.
  if (Firebase.apps.isNotEmpty) return;
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'AIzaSyDMe-TEEfwrfx7TH1bBVwqBQKuD_Zpabs0',
      appId: "1:696853288881:web:215140904c82a5c0a80f90",
      messagingSenderId: "696853288881",
      projectId: "suratpos",
      authDomain: "suratpos.firebaseapp.com",
      storageBucket: "suratpos.firebasestorage.app",
      measurementId: 'G-LCG416QZTD',
    ),
  );
}

class PosApp extends StatelessWidget {
  const PosApp({super.key, required this.init});

  final Future<void> Function() init;

  @override
  Widget build(BuildContext context) {
    final themes = ThemeController.instance;
    final language = LanguageController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([themes, language]),
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: AppConfig.appName,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themes.value,
        // Date pickers, Copy/Paste menus etc. follow the chosen language.
        locale: language.value.locale,
        supportedLocales: [for (final l in AppLanguage.values) l.locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // Show the animated splash first; it navigates to AuthGate when ready.
        home: SplashScreen(init: init),
      ),
    );
  }
}
