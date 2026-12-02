// OrderService against an in-memory Firestore: bill series, tokens, settle,
// free table, delete and the shared "live" order stream.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/core/data/firestore_paths.dart';
import 'package:pos_app/features/orders/bill.dart';
import 'package:pos_app/features/orders/bill_numbers.dart';
import 'package:pos_app/features/orders/order_model.dart';
import 'package:pos_app/features/orders/order_service.dart';

void main() {
  late FakeFirebaseFirestore db;
  final svc = OrderService.instance;
  final now = DateTime.now();
  final fy = financialYearShort(now);
  String no(int n) => formatBillNumber(now, n);

  CollectionReference<Map<String, dynamic>> orders() => db.collection('cafes').doc('cafeA').collection('orders');
  DocumentReference<Map<String, dynamic>> billCounter() =>
      db.collection('cafes').doc('cafeA').collection('counters').doc(billCounterName(now));

  Future<({String id, int? token, String? billNo})> place({String table = '1', String type = 'Dine-In', bool billNo = true}) =>
      svc.saveOrder(
        tableNo: table,
        rawName: 'Sahil',
        rawPhone: '',
        orderType: type,
        note: '',
        cart: [
          {'name': 'Margherita', 'price': 200, 'size': 'Regular', 'qty': 1, 'isDone': false},
        ],
        gstEnabled: false,
        gstPercent: 5,
        assignBillNumber: billNo,
      );

  Future<PosOrder> load(String id) async => PosOrder.fromDoc(await orders().doc(id).get());

  setUp(() {
    db = FakeFirebaseFirestore();
    FirestorePaths.overrideDb = db;
    FirestorePaths.setActiveCafe(null);
    FirestorePaths.setActiveCafe('cafeA');
  });

  tearDown(() => FirestorePaths.overrideDb = null);

  group('bill series', () {
    test('new orders are numbered 0001, 0002, 0003 in this year', () async {
      final a = await place(), b = await place(), c = await place();
      expect([a.billNo, b.billNo, c.billNo], [no(1), no(2), no(3)]);
      expect(no(1), '$fy/0001');
      expect((await load(c.id)).billNo, no(3));
      expect((await billCounter().get()).data()!['next'], 4);
    });

    test('continues an existing counter (regression: numbers went missing)', () async {
      await billCounter().set({'next': 5});
      final a = await place();
      expect(a.billNo, no(5));
      expect((await load(a.id)).data['billNo'], no(5));
    });

    test('a new series starts right after the latest existing bill', () async {
      await orders().doc('old').set({'billSeq': 7, 'billFy': financialYear(now), 'billKey': billKey(now, 7), 'billNo': no(7), 'status': 'completed'});
      expect((await place()).billNo, no(8));
    });

    test('legacy bills without billKey are respected', () async {
      await orders().doc('old').set({'billSeq': 3, 'billFy': financialYear(now), 'billNo': no(3), 'status': 'completed'});
      expect((await place()).billNo, no(4));
    });

    test('"Auto bill number" off: no number', () async {
      final a = await place(billNo: false);
      expect(a.billNo, isNull);
      expect((await load(a.id)).data.containsKey('billNo'), isFalse);
    });

    test('takeaway gets a daily token and a bill number', () async {
      final a = await place(table: '', type: 'Takeaway');
      final b = await place(table: '', type: 'Takeaway');
      expect([a.token, b.token], [1, 2]);
      expect([a.billNo, b.billNo], [no(1), no(2)]);
    });
  });

  group('settle / free table', () {
    test('order without a number gets the next one when paid', () async {
      await billCounter().set({'next': 10});
      final a = await place(billNo: false);
      final o = await load(a.id);
      final data = await svc.settle(
        order: o,
        method: PaymentMethod.upi,
        discountType: DiscountType.amount,
        discountValue: 20,
        cashReceived: null,
        complete: true,
      );
      expect(data['billNo'], no(10));
      expect(data['paymentStatus'], 'paid_upi');
      expect(data['totalPrice'], 180);
      expect(data['status'], 'completed');
      expect(data['paidAt'], isA<Timestamp>());
      final saved = await load(a.id);
      expect(saved.billNo, no(10));
      expect(saved.data['discountGiven'], 20);
      expect(saved.isPaid, isTrue);
    });

    test('paying keeps the existing number and does not touch the counter', () async {
      final a = await place();
      final data = await svc.settle(
        order: await load(a.id),
        method: PaymentMethod.cash,
        discountType: DiscountType.none,
        discountValue: 0,
        cashReceived: 500,
        complete: false,
      );
      expect(data['billNo'], no(1));
      expect(data['changeReturned'], 300);
      expect((await billCounter().get()).data()!['next'], 2);
      expect((await load(a.id)).data['cashReceived'], 500);
    });

    test('free table assigns a number if missing', () async {
      final a = await place(billNo: false);
      final data = await svc.complete(await load(a.id));
      expect(data['billNo'], no(1));
      expect((await load(a.id)).isCompleted, isTrue);
    });
  });

  group('discount lives on the order (add / edit / remove any time)', () {
    test('add, change and remove before payment', () async {
      final a = await place();
      var data = await svc.setDiscount(await load(a.id), type: DiscountType.percent, value: 10);
      expect(data['totalPrice'], 180);
      expect((await load(a.id)).data['discountGiven'], 20);

      data = await svc.setDiscount(await load(a.id), type: DiscountType.amount, value: 50);
      expect(data['totalPrice'], 150);
      final changed = await load(a.id);
      expect(changed.data['discountType'], 'amount');
      expect(changed.discount, 50);

      data = await svc.setDiscount(changed, type: DiscountType.none, value: 0);
      expect(data['totalPrice'], 200);
      final removed = await load(a.id);
      expect(removed.totalPrice, 200);
      for (final k in ['discountType', 'discountValue', 'discountGiven']) {
        expect(removed.data.containsKey(k), isFalse, reason: k);
      }
    });

    test('paying keeps the discount set on the order', () async {
      final a = await place();
      await svc.setDiscount(await load(a.id), type: DiscountType.amount, value: 20);
      final data = await svc.settle(order: await load(a.id), method: PaymentMethod.cash, cashReceived: 200, complete: false);
      expect(data['totalPrice'], 180);
      expect(data['changeReturned'], 20);
      expect((await load(a.id)).data['discountGiven'], 20);
    });

    test('a wrong discount can be fixed after payment (change recomputed)', () async {
      final a = await place();
      await svc.setDiscount(await load(a.id), type: DiscountType.amount, value: 50);
      await svc.settle(order: await load(a.id), method: PaymentMethod.cash, cashReceived: 200, complete: false);
      await svc.setDiscount(await load(a.id), type: DiscountType.amount, value: 20);
      final fixed = await load(a.id);
      expect(fixed.isPaid, isTrue);
      expect(fixed.totalPrice, 180);
      expect(fixed.data['changeReturned'], 20);
    });

    test('adding items keeps the discount (10% of the new subtotal)', () async {
      final a = await place();
      await svc.setDiscount(await load(a.id), type: DiscountType.percent, value: 10);
      await svc.saveOrder(
        existing: await load(a.id),
        tableNo: '1',
        rawName: 'Sahil',
        rawPhone: '',
        orderType: 'Dine-In',
        note: '',
        cart: [
          {'name': 'Margherita', 'price': 200, 'size': 'Regular', 'qty': 2, 'isDone': false},
        ],
        gstEnabled: false,
        gstPercent: 5,
      );
      final o = await load(a.id);
      expect(o.subtotal, 400);
      expect(o.discount, 40);
      expect(o.totalPrice, 360);
    });
  });

  group('customer details', () {
    test('name and mobile change without touching items or totals', () async {
      final a = await place();
      await svc.setDiscount(await load(a.id), type: DiscountType.amount, value: 20);
      await svc.updateCustomer(await load(a.id), name: 'Priya', phone: '98250 00001');
      final o = await load(a.id);
      expect(o.customerName, 'Priya (Table 1)');
      expect(o.customerPhone, '9825000001');
      expect(o.totalPrice, 180);
      expect(o.items.length, 1);
    });

    test('takeaway: the name has no table', () async {
      final a = await place(table: '', type: 'Takeaway');
      await svc.updateCustomer(await load(a.id), name: 'Rahul', phone: '');
      expect((await load(a.id)).customerName, 'Rahul');
    });
  });

  group('cancel (void) instead of delete', () {
    test('a cancelled bill keeps its number; the next bill never reuses it', () async {
      await place();
      final b = await place();
      await svc.voidOrder(await load(b.id), reason: 'Customer left');
      final v = await load(b.id);
      expect(v.isCancelled, isTrue);
      expect(v.billNo, no(2));
      expect(v.data['voidReason'], 'Customer left');
      expect((await place()).billNo, no(3));
    });

    test('a reason is required', () async {
      final a = await place();
      expect(() => svc.voidOrder(PosOrder(a.id, const {}), reason: '  '), throwsArgumentError);
    });
  });

  test('live stream: running orders + recent ones, not old closed bills', () async {
    final old = Timestamp.fromDate(DateTime(now.year, now.month - 3, 5));
    await orders().doc('oldRunning').set({'status': 'pending', 'createdAt': old});
    await orders().doc('oldClosed').set({'status': 'completed', 'createdAt': old});
    await orders().doc('todayClosed').set({'status': 'completed', 'createdAt': Timestamp.fromDate(now)});
    final ids = (await svc.watchLive().first).map((o) => o.id).toSet();
    expect(ids, {'oldRunning', 'todayClosed'});
    final all = (await svc.watchHistory().first).map((o) => o.id).toSet();
    expect(all, {'oldRunning', 'oldClosed', 'todayClosed'});
  });
}
