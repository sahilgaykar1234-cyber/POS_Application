// The startup splash is the ONLY thing shown until the app's first real
// screen is ready, and it shows a loader meanwhile.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/core/widgets/splash_screen.dart';
import 'package:pos_app/core/widgets/startup_loading.dart';

void main() {
  setUp(() {
    StartupLoading.done = false;
    StartupLoading.active.value = 0;
  });

  testWidgets('splash stays with a loader until start-up ends, then shows the error and Try again works', (tester) async {
    var calls = 0;
    final first = Completer<void>();
    final second = Completer<void>();
    Future<void> init() {
      calls++;
      return calls == 1 ? first.future : second.future;
    }

    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: SplashScreen(init: init)));
    await tester.pump(const Duration(seconds: 3)); // intro animation done

    // Still starting: one splash, with the loader, no error yet.
    expect(find.text('BrandLift POS', findRichText: true), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    first.completeError(Exception('offline'));
    await tester.pumpAndSettle();

    // Splash gone, error screen shown.
    expect(find.text('BrandLift POS', findRichText: true), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(StartupLoading.done, isTrue);

    // Try again runs start-up again (it used to re-await the failed future).
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(calls, 2);
    second.completeError(Exception('still offline'));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
  });
}
