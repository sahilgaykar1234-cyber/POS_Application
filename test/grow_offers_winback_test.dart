// Grow › Offers (which offer brought a bill) and Win back regulars
// (consent-based WhatsApp offers). Only two optional fields on bills and
// one list in the existing settings document are written.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_app/core/auth/app_user.dart';
import 'package:pos_app/core/auth/auth_service.dart';
import 'package:pos_app/core/data/firestore_paths.dart';
import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/grow/grow_marketing_service.dart';
import 'package:pos_app/features/grow/grow_offers.dart';
import 'package:pos_app/features/grow/grow_offers_card.dart';
import 'package:pos_app/features/grow/grow_winback.dart';
import 'package:pos_app/features/grow/grow_winback_screen.dart';
import 'package:pos_app/features/orders/bill.dart';
import 'package:pos_app/features/orders/order_model.dart';
import 'package:pos_app/features/orders/order_service.dart';
import 'package:pos_app/features/orders/settle_bill_sheet.dart';
import 'package:pos_app/features/settings/business_settings.dart';

import 'layout_test.dart' show loadInter, sizes;

final now = DateTime(2026, 11, 30, 20);

PosOrder bill(String id, int daysAgo, {String phone = '', String name = '', bool? optIn, String offer = '', String status = 'completed', double total = 200, double discount = 0}) =>
    PosOrder(id, {
      'status': status,
      'paymentStatus': 'paid_upi',
      'customerPhone': phone,
      'customerName': name,
      'totalPrice': total,
      if (discount > 0) 'discountGiven': discount,
      'marketingOptIn': ?optIn,
      if (offer.isNotEmpty) 'offerName': offer,
      'items': const [],
      'createdAt': Timestamp.fromDate(now.subtract(Duration(days: daysAgo))),
    });

void main() {
  group('offers', () {
    test('offer names are cleaned', () {
      expect(offerNamesOf(['  Happy   Hour ', 'happy hour', '', null, 'Combo']), ['Happy Hour', 'Combo']);
      expect(offerNamesOf('not a list'), isEmpty);
      expect(offerNamesOf(List.generate(20, (i) => 'O$i')).length, kMaxOffers);
      expect(offerNamesOf(['x' * 100]).single.length, kMaxOfferNameLength);
      expect(BusinessSettings({'growOffers': ['Happy Hour', 'Happy Hour']}).growOffers, ['Happy Hour']);
    });

    test('report: paid, not cancelled; most bills first', () {
      final r = OfferReport.compute([
        bill('1', 1, offer: 'Happy Hour', total: 180, discount: 20),
        bill('2', 2, offer: 'Happy Hour', total: 220, discount: 30),
        bill('3', 3, offer: 'Combo', total: 299),
        bill('4', 4, offer: 'Combo', status: 'cancelled'),
        bill('5', 5, total: 400),
        bill('6', 6, total: 600),
        PosOrder('7', {...bill('7', 1, offer: 'Combo').data, 'paymentStatus': 'pending'}),
      ]);
      expect(r.results.map((e) => e.name), ['Happy Hour', 'Combo']);
      expect(r.results.first.bills, 2);
      expect(r.results.first.sales, 400);
      expect(r.results.first.discount, 50);
      expect(r.results.first.avgBill, 200);
      expect(r.otherBills, 2);
      expect(r.otherAvgBill, 500);
      expect(r.since, now.subtract(const Duration(days: 6)));
    });
  });

  group('win back', () {
    test('only consenting regulars who have been away', () {
      final optedIn = [
        // Asha: 3 visits, consent, last 30 days ago → listed.
        bill('a1', 30, phone: '9825000001', name: 'Asha Patel (Table 2)', optIn: true),
        bill('a2', 40, phone: '9825000001', name: 'Asha Patel', optIn: true),
        // Ravi: consent but only 1 visit → not a regular.
        bill('r1', 40, phone: '9825000002', name: 'Ravi', optIn: true),
        // Meena: consent, but came back 3 days ago (without ticking) → not away.
        bill('m1', 50, phone: '9825000003', name: 'Meena', optIn: true),
        // Kiran: consent, later said STOP on a bill → never listed.
        bill('k1', 60, phone: '9825000004', name: 'Kiran', optIn: true),
        bill('k2', 45, phone: '9825000004', name: 'Kiran', optIn: true),
      ];
      final recent = [
        bill('a3', 35, phone: '9825000001', name: 'Asha Patel'),
        bill('a2', 40, phone: '9825000001', name: 'Asha Patel', optIn: true), // same bill in both lists: counted once
        bill('m2', 3, phone: '9825000003', name: 'Meena'),
        bill('m3', 20, phone: '9825000003', name: 'Meena', status: 'cancelled'),
        bill('k3', 30, phone: '9825000004', name: 'Kiran', optIn: false),
        // No consent at all.
        bill('n1', 40, phone: '9825000005', name: 'Nitin'),
        bill('n2', 50, phone: '9825000005', name: 'Nitin'),
      ];
      final list = lapsedRegulars(optedIn: optedIn, recent: recent, now: now);
      expect(list.map((r) => r.phone), ['9825000001']);
      final asha = list.single;
      expect(asha.visits, 3);
      expect(asha.name, 'Asha Patel');
      expect(asha.daysAway(now), 30);
      expect(asha.spent, 600);

      // Meena shows once the window is shorter than her absence? No – she came 3 days ago.
      expect(lapsedRegulars(optedIn: optedIn, recent: recent, now: now, awayDays: 2).map((r) => r.phone), contains('9825000003'));
      expect(lapsedRegulars(optedIn: optedIn, recent: recent, now: now, awayDays: 60), isEmpty);
    });

    test('message', () {
      final m = winBackMessage(kDefaultWinBackTemplate, name: 'Asha Patel', shop: 'Flamy Wood');
      expect(m, startsWith('Hi Asha, we miss you at Flamy Wood!'));
      expect(m, endsWith("Reply STOP if you don't want these messages."));
      expect(winBackMessage('Hi {name}, hello', name: '', shop: ''), startsWith('Hi, hello'));
    });
  });

  group('Firebase writes (fake database)', () {
    late FakeFirebaseFirestore db;
    setUp(() {
      db = FakeFirebaseFirestore();
      FirestorePaths.overrideDb = db;
      FirestorePaths.setActiveCafe('A');
      AuthService.instance.currentUser = AppUser.resolve(uid: 'm1', email: 'm@pos.example.com', displayName: 'Manager', claims: const {'role': 'manager', 'cafeId': 'A'});
    });
    tearDown(() {
      FirestorePaths.overrideDb = null;
      FirestorePaths.setActiveCafe(null);
      AuthService.instance.currentUser = null;
    });

    Future<PosOrder> seed(String id, Map<String, dynamic> data) async {
      final full = {
        'billNo': '26-27/00$id',
        'status': 'ready',
        'paymentStatus': 'pending',
        'items': [
          {'name': 'Margherita', 'qty': 1, 'price': 240, 'size': 'Standard'},
        ],
        'totalPrice': 240,
        'createdAt': Timestamp.now(),
        ...data,
      };
      await db.doc('cafes/A/orders/$id').set(full);
      return PosOrder(id, full);
    }

    Future<Map<String, dynamic>> read(String id) async => (await db.doc('cafes/A/orders/$id').get()).data()!;

    test('settle saves the offer and consent in the same update', () async {
      final o = await seed('1', {'customerPhone': '9825000001'});
      await OrderService.instance.settle(order: o, method: PaymentMethod.upi, discountType: DiscountType.none, discountValue: 0, cashReceived: null, complete: true, offerName: ' Happy Hour ', marketingOptIn: true);
      final d = await read('1');
      expect(d['offerName'], 'Happy Hour');
      expect(d['marketingOptIn'], true);
    });

    test('no phone → no consent; untick / no offer removes the fields', () async {
      final noPhone = await seed('2', {});
      await OrderService.instance.settle(order: noPhone, method: PaymentMethod.cash, discountType: DiscountType.none, discountValue: 0, cashReceived: null, complete: false, marketingOptIn: true);
      expect((await read('2')).containsKey('marketingOptIn'), isFalse);

      final o = await seed('3', {'customerPhone': '9825000001', 'offerName': 'Combo', 'marketingOptIn': true});
      await OrderService.instance.settle(order: o, method: PaymentMethod.cash, discountType: DiscountType.none, discountValue: 0, cashReceived: null, complete: false);
      final d = await read('3');
      expect(d.containsKey('offerName'), isFalse);
      expect(d.containsKey('marketingOptIn'), isFalse);
    });

    test('opted-in list and STOP (cancelled bills untouched, audit logged)', () async {
      await seed('a', {'customerPhone': '9825000001', 'marketingOptIn': true, 'status': 'completed'});
      await seed('b', {'customerPhone': '9825000001', 'status': 'completed'});
      await seed('c', {'customerPhone': '9825000001', 'status': 'cancelled', 'marketingOptIn': true});
      await seed('d', {'customerPhone': '9825000002', 'marketingOptIn': true, 'status': 'completed'});
      expect((await GrowMarketingService.instance.optedInBills()).map((o) => o.id).toSet(), {'a', 'c', 'd'});

      expect(await GrowMarketingService.instance.optOut('98250 00001'), 2);
      expect((await read('a'))['marketingOptIn'], false);
      expect((await read('b'))['marketingOptIn'], false);
      expect((await read('c'))['marketingOptIn'], true); // cancelled bills are final
      expect((await read('d'))['marketingOptIn'], true);
      final logs = await db.collection('auditLogs').get();
      expect(logs.docs.map((d) => d.data()['action']), contains('customer.marketingOptOut'));
      expect(logs.docs.first.data().toString(), isNot(contains('9825000001')));
    });
  });

  group('screens', () {
    setUpAll(loadInter);
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('settle sheet: offer chips and consent box (only with a phone)', (t) async {
      final settings = BusinessSettings({'growOffers': ['Happy Hour', 'Combo']});
      Future<void> open(PosOrder o) async {
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showSettleBillSheet(c, o, settings), child: const Text('open')))),
        ));
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      }

      await open(PosOrder('x', {'customerPhone': '9825000001', 'items': const [], 'totalPrice': 0}));
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('offer-Happy Hour')), findsOneWidget);
      expect(find.byKey(const Key('marketing-opt-in')), findsOneWidget);
      await t.tap(find.byKey(const Key('marketing-opt-in')));
      await t.pump();
      expect(t.widget<CheckboxListTile>(find.byKey(const Key('marketing-opt-in'))).value, isTrue);

      await open(PosOrder('y', {'items': const [], 'totalPrice': 0}));
      expect(find.byKey(const Key('marketing-opt-in')), findsNothing);
    });

    testWidgets('offers card: add an offer, see results', (t) async {
      Map<String, dynamic>? saved;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: GrowOffersCard(
              settings: BusinessSettings({'growOffers': ['Combo']}),
              loaded: true,
              orders: [bill('1', 1, offer: 'Combo', total: 299), bill('2', 2, total: 400)],
              save: (f) async => saved = f,
            ),
          ),
        ),
      ));
      expect(find.byKey(const Key('offer-result-Combo')), findsOneWidget);
      await t.enterText(find.byKey(const Key('offer-name')), 'Happy Hour');
      await t.tap(find.byKey(const Key('offer-add')));
      await t.pump();
      expect(saved, {'growOffers': ['Combo', 'Happy Hour']});
    });

    for (final s in sizes.entries) {
      testWidgets('win back screen · ${s.key}: send opens WhatsApp, STOP removes', (t) async {
        t.view.physicalSize = s.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final chats = <String>[];
        final stopped = <String>[];
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: WinBackScreen(
            cafeId: 'A',
            shopName: 'Flamy Wood',
            recent: const [],
            now: now,
            loadOptedIn: () async => [
              bill('a1', 30, phone: '9825000001', name: 'Asha Patel', optIn: true),
              bill('a2', 40, phone: '9825000001', name: 'Asha Patel', optIn: true),
            ],
            openChat: (n, text) async {
              chats.add('$n|$text');
              return true;
            },
            optOut: (p) async {
              stopped.add(p);
              return 2;
            },
          ),
        ));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('winback-9825000001')), findsOneWidget);

        await t.tap(find.byKey(const Key('winback-send-9825000001')));
        await t.pumpAndSettle();
        expect(chats.single, startsWith('919825000001|Hi Asha, we miss you at Flamy Wood!'));
        expect(find.textContaining('message sent today'), findsOneWidget);

        await t.tap(find.text('Stop messages'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(FilledButton, 'Stop messages'));
        await t.pumpAndSettle();
        expect(stopped, ['9825000001']);
        expect(find.byKey(const Key('winback-9825000001')), findsNothing);
      });
    }
  });
}
