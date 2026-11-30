// Grow › Insights: worked out from the orders already loaded (no Firebase
// reads or writes). Four weeks of made-up sales with known patterns.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/grow/grow_insights.dart';
import 'package:pos_app/features/grow/grow_screen.dart';
import 'package:pos_app/features/grow/poster_editor_screen.dart';
import 'package:pos_app/features/grow/poster_models.dart';
import 'package:pos_app/features/grow/poster_store.dart';
import 'package:pos_app/features/menu/menu_models.dart';
import 'package:pos_app/features/orders/order_model.dart';
import 'package:pos_app/features/settings/business_settings.dart';

import 'layout_test.dart' show menu, loadInter, sizes;

final now = DateTime(2026, 11, 30, 23);

PosOrder bill(String id, DateTime at, List<Map<String, dynamic>> items, {String status = 'completed', double total = 300}) =>
    PosOrder(id, {'status': status, 'paymentStatus': 'paid_cash', 'items': items, 'totalPrice': total, 'createdAt': Timestamp.fromDate(at)});

Map<String, dynamic> line(String name, {int qty = 1, bool custom = false}) => {'name': name, 'qty': qty, 'price': 100, 'size': 'Standard', if (custom) 'custom': true};

/// Open 12:00–22:00. 15:00–17:00 is quiet (one order every other day),
/// Tuesdays only have lunch. Every bill has Margherita (sometimes with an
/// add-on), every 3rd also a Thums Up. Chili Cheese Corn took off this week.
List<PosOrder> sampleOrders() {
  final out = <PosOrder>[];
  var n = 0;
  for (var daysAgo = 1; daysAgo <= 27; daysAgo++) {
    final day = DateTime(now.year, now.month, now.day - daysAgo);
    for (var h = 12; h <= 21; h++) {
      if (day.weekday == DateTime.tuesday && h > 14) continue;
      final perHour = (h == 15 || h == 16) ? (daysAgo.isEven ? 1 : 0) : 2;
      for (var k = 0; k < perHour; k++) {
        n++;
        out.add(bill('b$n', DateTime(day.year, day.month, day.day, h, 10 + k), [
          line(n % 4 == 0 ? 'Margherita + Cheese burst-style' : 'Margherita'),
          if (n % 3 == 0) line('Thums Up', qty: 2),
          line('Pani', custom: true),
        ]));
      }
    }
  }
  // Chili Cheese Corn: 1 sold the week before, 10 this week.
  out.add(bill('c0', now.subtract(const Duration(days: 10)), [line('Chili Cheese Corn')]));
  for (var i = 0; i < 10; i++) {
    out.add(bill('c${i + 1}', now.subtract(Duration(days: 1 + i % 5, hours: 3)), [line('Chili Cheese Corn')]));
  }
  // Cancelled bills never count.
  for (var i = 0; i < 30; i++) {
    out.add(bill('x$i', now.subtract(const Duration(days: 2)), [line('Seven Cheese Wonder', qty: 5)], status: 'cancelled'));
  }
  // Too old.
  out.add(bill('old', now.subtract(const Duration(days: 40)), [line('Seven Cheese Wonder', qty: 50)]));
  return out;
}

void main() {
  group('SalesInsights', () {
    final i = SalesInsights.compute(sampleOrders(), menu(), now: now);

    test('enough data, weekly numbers', () {
      expect(i.enoughData, isTrue);
      expect(i.orders7, greaterThan(0));
      expect(i.ordersPrev7, greaterThan(0));
      expect(i.avgBill7, closeTo(300, 0.01));
    });

    test('best seller counts add-on lines as the base item', () {
      expect(i.bestSeller!.item.name, 'Margherita');
      expect(i.bestSeller!.qty, i.ordersInWindow - 11);
    });

    test('rising item', () {
      expect(i.rising!.item.name, 'Chili Cheese Corn');
      expect(i.rising!.qty, 10);
      expect(i.rising!.prevQty, 1);
    });

    test('ordered together', () {
      final t = i.together!;
      expect({t.a.name, t.b.name}, {'Margherita', 'Thums Up'});
      expect(t.orders, greaterThanOrEqualTo(3));
    });

    test('slow items: available, (almost) never sold; cancelled and old bills ignored', () {
      expect(i.slow.map((s) => s.item.name), ['Seven Cheese Wonder']);
    });

    test('quiet two hours and quiet day', () {
      expect(i.quietSlot!.startHour, 15);
      expect(i.quietSlot!.percentBelow, greaterThanOrEqualTo(30));
      expect(i.quietDay!.weekday, DateTime.tuesday);
    });

    test('too few bills → no patterns', () {
      final few = SalesInsights.compute(sampleOrders().take(5), menu(), now: now);
      expect(few.enoughData, isFalse);
      expect(few.bestSeller, isNull);
      expect(few.together, isNull);
    });

    test('no orders at all', () {
      final none = SalesInsights.compute(const [], menu(), now: now);
      expect(none.ordersInWindow, 0);
      expect(none.avgBill7, 0);
      expect(SalesInsights.change(5, 0), isNull);
      expect(SalesInsights.change(12, 10), 20);
    });
  });

  group('helpers', () {
    test('menu matcher', () {
      final m = MenuMatcher(menu());
      expect(m.of('Margherita')!.id, '1');
      expect(m.of('  margherita ')!.id, '1');
      expect(m.of('Margherita + Cheese burst-style')!.id, '1');
      expect(m.of('Margheritas'), isNull);
      expect(m.of(''), isNull);
    });

    test('texts', () {
      expect(hourRange(15), '3 PM – 5 PM');
      expect(hourRange(11), '11 AM – 1 PM');
      expect(hourRange(23), '11 PM – 1 AM');
      expect(everyWeekday(PosterLang.en, DateTime.tuesday), 'Every Tuesday');
      expect(everyWeekday(PosterLang.gu, DateTime.tuesday), 'દર મંગળવારે');
      expect(everyWeekday(PosterLang.mr, DateTime.sunday), 'दर रविवारी');
      expect(everyDayAt(PosterLang.hi, '3 PM – 5 PM'), 'रोज़ 3 PM – 5 PM');
    });

    test('combo price ends in 9, about 10 % off', () {
      expect(comboPrice(280), 249);
      expect(comboPrice(500), 449);
      expect(comboPrice(15), 13);
    });

    test('poster from items', () {
      final m = menu();
      MenuItem item(String id) => m.items.firstWhere((i) => i.id == id);
      final combo = PosterRecipe.start(PosterTemplate.combo).withItems([item('1'), item('5')], price: 249);
      expect(combo.itemIds, ['1', '5']);
      expect(combo.title, 'Margherita + Thums Up');
      expect(combo.offer, 'Only ₹249');
      final special = PosterRecipe.start(PosterTemplate.special, lang: PosterLang.hi).withItems([item('1'), item('5')]);
      expect(special.itemIds, ['1']);
      expect(special.offer, '₹240');
      expect(PosterRecipe.start(PosterTemplate.festival).withItems([item('1')]).itemIds, isEmpty);
    });
  });

  group('Grow screen insights', () {
    setUpAll(loadInter);
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PosterStore.prefs = SharedPreferences.getInstance;
      PosterPhotos.fetch = (_) async => null;
    });

    Widget screen(List<PosOrder> orders) => MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: GrowScreen(
              cafeId: 'c1',
              settingsStream: Stream.value(BusinessSettings(const {'shopName': 'Pizza La Forno'})),
              menuStream: Stream.value(menu()),
              ordersStream: Stream.value(orders),
              saveSettings: (_) async {},
              now: now,
            ),
          ),
        );

    for (final s in sizes.entries) {
      testWidgets('all insight cards · ${s.key}', (t) async {
        t.view.physicalSize = s.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(screen(sampleOrders()));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        for (final k in ['rising', 'best', 'together', 'quiet-hours', 'quiet-day', 'slow']) {
          expect(find.byKey(Key('insight-$k'), skipOffstage: false), findsOneWidget, reason: k);
        }
      });
    }

    testWidgets('"Make poster" opens the editor with the combo filled in', (t) async {
      t.view.physicalSize = const Size(1400, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(screen(sampleOrders()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final card = find.byKey(const Key('insight-together'));
      await t.ensureVisible(card);
      await t.tap(find.descendant(of: card, matching: find.byType(FilledButton)));
      await t.pumpAndSettle();
      expect(find.byType(PosterEditorScreen), findsOneWidget);
      expect(find.text('Margherita + Thums Up'), findsWidgets);
    });

    testWidgets('few bills: explains when insights appear', (t) async {
      await t.pumpWidget(screen(sampleOrders().take(3).toList()));
      await t.pump();
      expect(find.textContaining('Insights appear after about'), findsOneWidget);
    });
  });
}
