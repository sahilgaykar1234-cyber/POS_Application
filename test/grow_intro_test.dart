// The one-time "New: Grow" popup: looping demo, Skip / Try it now, and it
// is remembered on the device so it never shows twice.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/grow/grow_intro.dart';

import 'layout_test.dart' show loadInter, sizes;

void main() {
  setUpAll(loadInter);
  tearDown(() => GrowIntro.everyLoad = true);

  test('for now it shows on every load', () async {
    SharedPreferences.setMockInitialValues({});
    await GrowIntro.markPopupSeen();
    expect(await GrowIntro.shouldShowPopup(), isTrue);
  });

  Widget host(void Function(bool) onResult) => MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(onPressed: () async => onResult(await showGrowIntro(c)), child: const Text('open')),
          ),
        ),
      );

  for (final s in sizes.entries) {
    testWidgets('fits and animates · ${s.key}', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = s.value;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(host((_) {}));
      await t.tap(find.text('open'));
      for (var ms = 0; ms <= 6000; ms += 500) {
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), isNull, reason: 'frame at ${ms}ms');
      }
      expect(find.byKey(const Key('grow-intro')), findsOneWidget);
      expect(find.text('Try it now'), findsOneWidget);
    });
  }

  testWidgets('Try it now returns true; then never shown again', (t) async {
    GrowIntro.everyLoad = false;
    SharedPreferences.setMockInitialValues({});
    expect(await GrowIntro.shouldShowPopup(), isTrue);
    expect(await GrowIntro.showNewTag(), isTrue);
    bool? result;
    await t.pumpWidget(host((r) => result = r));
    await t.tap(find.text('open'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('grow-intro-try')));
    await t.pump(const Duration(seconds: 1));
    expect(result, isTrue);
    expect(find.byKey(const Key('grow-intro')), findsNothing);
    expect(await GrowIntro.shouldShowPopup(), isFalse);
    await GrowIntro.markTabOpened();
    expect(await GrowIntro.showNewTag(), isFalse);
  });

  testWidgets('Skip returns false and is remembered', (t) async {
    GrowIntro.everyLoad = false;
    SharedPreferences.setMockInitialValues({});
    bool? result;
    await t.pumpWidget(host((r) => result = r));
    await t.tap(find.text('open'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('grow-intro-skip')));
    await t.pump(const Duration(seconds: 1));
    expect(result, isFalse);
    expect(await GrowIntro.shouldShowPopup(), isFalse);
  });
}
