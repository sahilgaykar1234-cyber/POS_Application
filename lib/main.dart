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

  // Build the init future but do NOT await it here — the SplashScreen will
  // run animations in parallel and navigate when both are ready.
  final initFuture = _initApp();

  runApp(PosApp(initFuture: initFuture));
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

/// Shown instead of a blank page when the app cannot connect at start-up.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFC2410C)),
                  const SizedBox(height: 16),
                  Text(tr('Could not start BrandLift POS'), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(
                    tr('Please check the internet connection and try again. On iPhone, don\'t use Private browsing and turn off content blockers for this site.'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => main(),
                    icon: const Icon(Icons.refresh),
                    label: Text(tr('Try again')),
                  ),
                  const SizedBox(height: 16),
                  Text('$error', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PosApp extends StatelessWidget {
  const PosApp({super.key, required this.initFuture});

  final Future<void> initFuture;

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
        home: SplashScreen(initFuture: initFuture),
      ),
    );
  }
}
