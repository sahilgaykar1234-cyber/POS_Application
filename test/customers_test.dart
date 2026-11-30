// Customers added by hand or imported from an old list (CSV): parsing,
// merging with customers from bills, saving, and the POS name lookup.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pos_app/core/auth/app_user.dart';
import 'package:pos_app/core/auth/auth_service.dart';
import 'package:pos_app/core/data/firestore_paths.dart';
import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/customers/customer_forms.dart';
import 'package:pos_app/features/customers/customer_records.dart';
import 'package:pos_app/features/customers/customers_screen.dart';
import 'package:pos_app/features/orders/order_model.dart';
import 'package:pos_app/features/orders/order_service.dart';

import 'layout_test.dart' show loadInter, sizes;

PosOrder bill(String id, String phone, String name, {double total = 200}) => PosOrder(id, {
      'status': 'completed',
      'customerPhone': phone,
      'customerName': name,
      'totalPrice': total,
      'items': const [],
      'createdAt': Timestamp.fromDate(DateTime(2026, 11, 20)),
    });

void main() {
  group('mobile numbers', () {
    test('normalized to 10 digits', () {
      expect(normalizeMobile('98250 12345'), '9825012345');
      expect(normalizeMobile('+91-98250-12345'), '9825012345');
      expect(normalizeMobile('09825012345'), '9825012345');
      expect(normalizeMobile(''), '');
      expect(normalizeMobile(null), '');
      expect(normalizeMobile('12345'), isNull);
      expect(normalizeMobile('1234567890'), isNull); // Indian mobiles start 6–9
    });
  });

  group('CSV', () {
    test('quotes, commas inside quotes, BOM, CRLF, semicolons', () {
      expect(splitCsv('﻿Name,Mobile\r\n"Patel, Asha",98250 12345\r\n'), [
        ['Name', 'Mobile'],
        ['Patel, Asha', '98250 12345'],
      ]);
      expect(splitCsv('a;b\n1;2'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(splitCsv('"say ""hi""",x'), [
        ['say "hi"', 'x'],
      ]);
    });

    test('columns found by heading; bad numbers skipped; duplicates once', () {
      final r = parseCustomerCsv('Mobile No,Customer Name,Remarks,WhatsApp offers\n'
          '9825012345,Asha,Birthday 12 Mar,yes\n'
          '12345,Bad Number,,\n'
          '+91 98250 12345,Asha Patel,,no\n'
          ',Ravi,walk-in regular,\n'
          ',,,\n');
      expect(r.rows.map((e) => e.name), ['Asha Patel', 'Ravi']);
      expect(r.rows.first.phone, '9825012345');
      expect(r.rows.first.marketingOptIn, isFalse); // last row wins
      expect(r.rows[1].note, 'walk-in regular');
      expect(r.skipped.single, contains('line 3'));
    });

    test('no headings: name, mobile, note – or mobile first', () {
      expect(parseCustomerCsv('Asha,9825012345,VIP\nRavi,9898989898').rows.map((e) => '${e.name}|${e.phone}|${e.note}'), ['Asha|9825012345|VIP', 'Ravi|9898989898|']);
      expect(parseCustomerCsv('9825012345,Asha').rows.single.name, 'Asha');
      expect(parseCustomerCsv('9825012345').rows.single.name, 'Customer 9825012345');
      expect(parseCustomerCsv('').rows, isEmpty);
    });
  });

  group('merge with customers from bills', () {
    test('joined by number; hand-added ones listed with 0 visits', () {
      final list = buildCustomers(
        [bill('1', '9825012345', 'asha'), bill('2', '9825012345', 'asha'), bill('3', '9898989898', 'Ravi')],
        const [
          SavedCustomer(id: '9825012345', name: 'Asha Patel', phone: '9825012345', note: 'VIP'),
          SavedCustomer(id: '9000000001', name: 'Old Customer', phone: '9000000001'),
        ],
      );
      expect(list.map((c) => c.name), ['Asha Patel', 'Ravi', 'Old Customer']);
      expect(list.first.orders, 2);
      expect(list.first.saved!.note, 'VIP');
      expect(list.last.orders, 0);
      expect(list.last.lastOrder, isNull);
      expect(list.last.spent, 0);
    });
  });

  group('saving (fake database)', () {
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

    test('add, edit (number change moves the record), delete', () async {
      final r = CustomerRecords.instance;
      await r.save(const CustomerRow(name: 'Asha', phone: '9825012345', note: 'VIP', marketingOptIn: true));
      var d = (await db.doc('cafes/A/customers/9825012345').get()).data()!;
      expect(d['name'], 'Asha');
      expect(d['marketingOptIn'], true);
      expect(d['source'], 'manual');
      final saved = (await r.byPhone('98250 12345'))!;
      await r.save(const CustomerRow(name: 'Asha Patel', phone: '9898989898'), existing: saved);
      expect((await db.doc('cafes/A/customers/9825012345').get()).exists, isFalse);
      d = (await db.doc('cafes/A/customers/9898989898').get()).data()!;
      expect(d['name'], 'Asha Patel');
      await r.delete('9898989898');
      expect((await db.collection('cafes/A/customers').get()).docs, isEmpty);
    });

    test('import: new and updated counted, never duplicated, audit logged', () async {
      await CustomerRecords.instance.save(const CustomerRow(name: 'Asha', phone: '9825012345'));
      final res = await CustomerRecords.instance.importRows(parseCustomerCsv('name,mobile\nAsha P,9825012345\nRavi,9898989898\nWalk-in,').rows);
      expect(res.added, 2);
      expect(res.updated, 1);
      final docs = (await db.collection('cafes/A/customers').get()).docs;
      expect(docs.length, 3);
      expect(docs.firstWhere((d) => d.id == '9825012345').data()['name'], 'Asha P');
      final logs = await db.collection('auditLogs').get();
      expect(logs.docs.single.data()['action'], 'customer.import');
    });

    test('POS: typing a saved number fills the name (no bills needed)', () async {
      await CustomerRecords.instance.save(const CustomerRow(name: 'Asha Patel', phone: '9825012345'));
      final k = await OrderService.instance.lookupByPhone('9825012345');
      expect(k!.name, 'Asha Patel');
      expect(k.lastItems, isEmpty);
      expect(await OrderService.instance.lookupByPhone('9898989898'), isNull);
    });
  });

  group('screen', () {
    setUpAll(loadInter);
    late FakeFirebaseFirestore db;
    setUp(() {
      db = FakeFirebaseFirestore();
      FirestorePaths.overrideDb = db;
      FirestorePaths.setActiveCafe('A');
    });
    tearDown(() {
      FirestorePaths.overrideDb = null;
      FirestorePaths.setActiveCafe(null);
    });

    Widget screen(List<SavedCustomer> saved) => MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CustomersScreen(ordersStream: Stream.value([bill('1', '9825012345', 'Asha')]), savedStream: Stream.value(saved)),
          ),
        );

    for (final s in sizes.entries) {
      testWidgets('lists hand-added customers · ${s.key}', (t) async {
        t.view.physicalSize = s.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(screen(const [SavedCustomer(id: '9000000001', name: 'Old Customer', phone: '9000000001', marketingOptIn: true)]));
        await t.pump();
        expect(t.takeException(), isNull);
        expect(find.text('Old Customer'), findsOneWidget);
        expect(find.textContaining('Added by you'), findsOneWidget);
        expect(find.byKey(const Key('customers-add')), findsOneWidget);
      });
    }

    testWidgets('Add customer: validates the number, saves', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(screen(const []));
      await t.pump();
      await t.tap(find.byKey(const Key('customers-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('customer-name')), 'Meena Shah');
      await t.enterText(find.byKey(const Key('customer-phone')), '12345');
      await t.tap(find.byKey(const Key('customer-save')));
      await t.pump();
      expect(find.text('Please enter a valid 10-digit mobile number.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('customer-phone')), '98250 12345');
      await t.pump();
      expect(find.textContaining('already a customer'), findsOneWidget);
      await t.enterText(find.byKey(const Key('customer-note')), 'Likes extra cheese');
      await t.tap(find.byKey(const Key('customer-save')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
      final d = (await db.doc('cafes/A/customers/9825012345').get()).data()!;
      expect(d['name'], 'Meena Shah');
      expect(d['note'], 'Likes extra cheese');
      expect(d['marketingOptIn'], false);
    });

    testWidgets('Import: preview, then saved', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => importCustomersFromFile(c, pickText: () async => 'Name,Phone\nAsha,9825012345\nRavi,9898989898\nBad,123'),
              child: const Text('go'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('Import 2 customers?'), findsOneWidget);
      expect(find.text('1 lines skipped:'), findsOneWidget);
      await t.tap(find.byKey(const Key('import-confirm')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      expect((await db.collection('cafes/A/customers').get()).docs.map((d) => d.id).toSet(), {'9825012345', '9898989898'});
      expect(find.textContaining('Imported: 2 new'), findsOneWidget);
    });
  });
}
