// Renders every main Manager/Captain screen with realistic sample data at
// phone, tablet and desktop sizes (light + dark) and fails on any layout
// overflow or exception.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pos_app/core/layout/app_shell.dart';
import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/core/utils/business_day.dart';
import 'package:pos_app/features/customers/customers_screen.dart';
import 'package:pos_app/features/kitchen/kitchen_screen.dart';
import 'package:pos_app/features/kitchen/order_alerts_host.dart';
import 'package:pos_app/features/manager/manager_home_screen.dart';
import 'package:pos_app/features/menu/menu_management_screen.dart';
import 'package:pos_app/features/menu/menu_models.dart';
import 'package:pos_app/features/orders/order_details_sheet.dart';
import 'package:pos_app/features/orders/order_model.dart';
import 'package:pos_app/features/orders/order_service.dart';
import 'package:pos_app/features/orders/orders_board_screen.dart';
import 'package:pos_app/features/orders/settle_bill_sheet.dart';
import 'package:pos_app/features/pos/pos_screen.dart';
import 'package:pos_app/features/reports/reports_screen.dart';
import 'package:pos_app/features/settings/business_settings.dart';
import 'package:pos_app/features/settings/settings_screen.dart';
import 'package:pos_app/features/orders/orders_screen.dart';
import 'package:pos_app/features/receipt/bill_view.dart';
import 'package:pos_app/features/takeaway/takeaway_screen.dart';

const sizes = {
  'small phone': Size(360, 740),
  'phone': Size(390, 844),
  'tablet': Size(820, 1180),
  'desktop': Size(1440, 900),
};

final now = DateTime.now();
Timestamp ago(int minutes) => Timestamp.fromDate(now.subtract(Duration(minutes: minutes)));

final settings = BusinessSettings({
  'shopName': 'Pizza La Forno',
  'showGst': true,
  'gstPercentage': '5',
  'numberOfTables': 12,
  'defaultOrderType': 'Dine-In',
});

MenuData menu() {
  const sizesClassic = [MenuVariant(label: '8 inch', price: 240, note: '6 pcs'), MenuVariant(label: '10 inch', price: 300, note: '6 pcs')];
  const burst = [MenuAddOn(name: 'Cheese burst-style', price: 120, variantLabels: ['10 inch'])];
  return MenuData(
    categories: const [
      MenuCategory(id: 'g', name: 'Garlic Bread', sortOrder: 1),
      MenuCategory(id: 'p', name: 'Pizza', sortOrder: 2),
      MenuCategory(id: 'b', name: 'Beverages', sortOrder: 3),
    ],
    subcategories: const [
      MenuSubcategory(id: 'c', categoryId: 'p', name: 'Classic', sortOrder: 1),
      MenuSubcategory(id: 'n', categoryId: 'p', name: 'Neapolitan Pizza', sortOrder: 2),
    ],
    items: const [
      MenuItem(id: '1', categoryId: 'p', subcategoryId: 'c', name: 'Margherita', description: 'Tomato sauce, mozzarella and fresh basil', variants: sizesClassic, addOns: burst),
      MenuItem(id: '2', categoryId: 'p', subcategoryId: 'c', name: 'Chili Cheese Corn', description: 'Sweet Corn , Paprika Spice', variants: sizesClassic, addOns: burst, spicyLevel: 1),
      MenuItem(id: '3', categoryId: 'p', subcategoryId: 'n', name: 'Seven Cheese Wonder', isJain: true, variants: [MenuVariant(label: '12 inch', price: 650)]),
      MenuItem(id: '4', categoryId: 'g', name: 'Paneer ,Red Peprika & Chilly Thecha', variants: [MenuVariant(label: 'Open', price: 260), MenuVariant(label: 'Stuffed', price: 260)], isAvailable: false),
      MenuItem(id: '5', categoryId: 'b', name: 'Thums Up', variants: [MenuVariant(label: 'Standard', price: 20)]),
    ],
  );
}

List<PosOrder> takeawayOrders() => [
      PosOrder('TKW00001', {'orderType': 'Takeaway', 'tableNo': '', 'tokenNo': 14, 'customerName': 'Rahul', 'customerPhone': '9825012345', 'status': 'pending', 'paymentStatus': 'pending', 'totalPrice': 540.0, 'items': [{'name': 'Margherita', 'size': '10 inch', 'price': 300.0, 'qty': 1}, {'name': 'Paneer ,Red Peprika & Chilly Thecha', 'size': 'Stuffed', 'price': 240.0, 'qty': 1}], 'createdAt': ago(2), 'pickupAt': Timestamp.fromDate(now.add(const Duration(minutes: 13)))}),
      PosOrder('TKW00002', {'orderType': 'Takeaway', 'tableNo': '', 'tokenNo': 12, 'customerName': 'Anita Desai', 'status': 'preparing', 'paymentStatus': 'paid_upi', 'totalPrice': 650.0, 'specialRequest': 'Extra napkins', 'items': [{'name': 'Seven Cheese Wonder', 'size': '12 inch', 'price': 650.0, 'qty': 1}], 'createdAt': ago(18), 'paidAt': ago(17), 'pickupAt': Timestamp.fromDate(now.subtract(const Duration(minutes: 3)))}),
      PosOrder('TKW00003', {'orderType': 'Takeaway', 'tableNo': '', 'tokenNo': 11, 'customerName': '', 'status': 'ready', 'paymentStatus': 'pending', 'totalPrice': 40.0, 'items': [{'name': 'Thums Up', 'size': 'Standard', 'price': 20.0, 'qty': 2}], 'createdAt': ago(25)}),
      PosOrder('TKW00004', {'orderType': 'Takeaway', 'tableNo': '', 'tokenNo': 10, 'customerName': 'Vikram', 'customerPhone': '9000011111', 'status': 'ready', 'paymentStatus': 'paid_cash', 'totalPrice': 300.0, 'items': [{'name': 'Margherita', 'size': '10 inch', 'price': 300.0, 'qty': 1}], 'createdAt': ago(30), 'paidAt': ago(29)}),
      PosOrder('TKW00005', {'orderType': 'Takeaway', 'tableNo': '', 'tokenNo': 9, 'customerName': 'Sonal', 'status': 'completed', 'paymentStatus': 'paid_card', 'totalPrice': 480.0, 'items': [{'name': 'Chili Cheese Corn', 'size': '8 inch', 'price': 240.0, 'qty': 2}], 'createdAt': ago(60), 'completedAt': ago(40)}),
    ];

List<PosOrder> orders() => [
      PosOrder('ORD000001', {
        'customerName': 'Rahul Sharma (Table 4)',
        'tableNo': 'Table 4',
        'customerPhone': '9825012345',
        'status': 'preparing',
        'paymentStatus': 'pending',
        'totalPrice': 1176.0,
        'subtotal': 1120.0,
        'hasGst': true,
        'gstPercentage': 5.0,
        'specialRequest': 'Less spicy, Jain for one pizza please',
        'hasNewItemsAdded': true,
        'items': [
          {'name': 'Margherita + Cheese burst-style', 'size': '10 inch', 'price': 420.0, 'qty': 2, 'isDone': false},
          {'name': 'Paneer ,Red Peprika & Chilly Thecha', 'size': 'Stuffed', 'price': 260.0, 'qty': 1, 'isDone': true},
          {'name': 'Thums Up', 'size': 'Standard', 'price': 20.0, 'qty': 1},
        ],
        'createdAt': ago(25),
      }),
      PosOrder('ORD000002', {
        'customerName': 'Sharma Tea Stall Very Long Name',
        'tableNo': 'Sharma Tea Stall Very Long Name',
        'status': 'pending',
        'paymentStatus': 'pending',
        'totalPrice': 300.0,
        'items': [
          {'name': 'Margherita', 'size': '10 inch', 'price': 300.0, 'qty': 1},
        ],
        'createdAt': ago(3),
      }),
      PosOrder('ORD000003', {
        'customerName': 'Table 9',
        'tableNo': '9',
        'status': 'ready',
        'paymentStatus': 'paid_upi',
        'totalPrice': 650.0,
        'items': [
          {'name': 'Seven Cheese Wonder', 'size': '12 inch', 'price': 650.0, 'qty': 1},
        ],
        'createdAt': ago(40),
      }),
      PosOrder('ORD000004', {
        'customerName': 'Priya',
        'customerPhone': '9000011111',
        'tableNo': '2',
        'status': 'completed',
        'paymentStatus': 'paid_cash',
        'totalPrice': 520.0,
        'discountGiven': 20.0,
        'items': [
          {'name': 'Chili Cheese Corn', 'size': '8 inch', 'price': 240.0, 'qty': 2},
        ],
        'createdAt': ago(120),
        'completedAt': ago(90),
      }),
    ];

Future<void> pumpAt(WidgetTester t, Size size, Widget child, ThemeData theme) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: child)));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void checkScreen(String name, Widget Function() build) {
  for (final theme in {'light': AppTheme.light(), 'dark': AppTheme.dark()}.entries) {
    for (final s in sizes.entries) {
      testWidgets('$name · ${s.key} · ${theme.key}', (t) async {
        await pumpAt(t, s.value, build(), theme.value);
        expect(t.takeException(), isNull);
      });
    }
  }
}

/// Load the real Inter font so text is measured like in the app.
Future<void> loadInter() async {
  final loader = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    loader.addFont(rootBundle.load('assets/fonts/Inter-$w.ttf'));
  }
  await loader.load();
}

void main() {
  setUpAll(loadInter);

  checkScreen('POS', () => PosScreen(menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)));
  checkScreen('Tables', () => OrdersBoardScreen(canDelete: true, ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)));
  checkScreen('Kitchen', () => KitchenScreen(ordersStream: Stream.value(orders())));
  checkScreen(
    'Dashboard',
    () => ManagerHomeScreen(
      onNewOrder: () {},
      onOpenTables: () {},
      ordersStream: Stream.value(orders()),
      settingsStream: Stream.value(settings),
    ),
  );
  checkScreen('Reports', () => ReportsScreen(ordersStream: Stream.value(orders())));
  checkScreen('Customers', () => CustomersScreen(ordersStream: Stream.value(orders())));
  checkScreen('Bill · payment successful', () => BillView(order: orders()[3].data, orderId: 'ORD000004', settings: settings.receiptSettings, mode: BillMode.paymentSuccess));
  checkScreen('Bill · closed unpaid', () => BillView(order: orders()[0].data, orderId: 'ORD000001', settings: settings.receiptSettings, mode: BillMode.closedUnpaid));
  checkScreen('Bill · details', () => BillView(order: orders()[1].data, orderId: 'ORD000002', settings: settings.receiptSettings));
  checkScreen('Orders', () => OrdersScreen(ordersStream: Stream.value([...orders(), ...takeawayOrders()]), settingsStream: Stream.value(settings)));
  checkScreen('Orders (empty)', () => OrdersScreen(ordersStream: Stream.value(const []), settingsStream: Stream.value(settings)));
  checkScreen('Takeaway', () => TakeawayScreen(ordersStream: Stream.value([...orders(), ...takeawayOrders()]), settingsStream: Stream.value(settings)));
  checkScreen('Takeaway (empty)', () => TakeawayScreen(ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)));
  checkScreen('POS takeaway mode', () => PosScreen(initialOrderType: 'Takeaway', menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)));
  checkScreen('Menu management', () => MenuManagementScreen(cafeId: 'test', menuStream: Stream.value(menu())));
  checkScreen('Settings', () => SettingsScreen(loader: () async => settings));

  for (final s in sizes.entries) {
    testWidgets('AppShell with 10 sections · ${s.key}', (t) async {
      await pumpAt(
        t,
        s.value,
        AppShell(
          brandTitle: 'Pizza La Forno',
          brandSubtitle: 'Manager',
          destinations: [
            for (var i = 0; i < 10; i++)
              ShellDestination(icon: Icons.circle_outlined, label: 'Section $i', onMobileBar: i < 4, badge: i == 2 ? 5 : null, section: i == 4 ? 'Manage' : null),
          ],
          selectedIndex: 2,
          onSelect: (_) {},
          onLogout: () {},
          body: const Center(child: Text('body')),
        ),
        AppTheme.light(),
      );
      expect(t.takeException(), isNull);
      expect(find.text('Section 2'), findsWidgets);
    });

    testWidgets('Manager bottom navigation · ${s.key}', (t) async {
      var selected = 2;
      await pumpAt(
        t,
        s.value,
        StatefulBuilder(
          builder: (ctx, set) => AppShell(
            bottomNav: true,
            brandTitle: 'Pizza La Forno',
            brandSubtitle: 'Manager',
            destinations: [
              for (final l in ['Dashboard', 'Tables', 'Kitchen', 'Menu', 'Reports', 'Customers', 'Settings'])
                ShellDestination(icon: Icons.circle_outlined, label: l, onMobileBar: ['Dashboard', 'Tables', 'Kitchen', 'Menu'].contains(l), badge: l == 'Tables' ? 3 : null),
            ],
            selectedIndex: selected,
            onSelect: (i) => set(() => selected = i),
            onLogout: () {},
            body: const Center(child: Text('body')),
          ),
        ),
        AppTheme.light(),
      );
      expect(t.takeException(), isNull);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      final slots = (s.value.width / 96).floor().clamp(5, 12);
      if (7 <= slots) {
        expect(find.text('Settings'), findsOneWidget, reason: 'all sections fit');
        expect(find.text('More'), findsNothing);
      } else {
        expect(find.text('More'), findsOneWidget);
        await t.tap(find.text('More'));
        await t.pumpAndSettle();
        expect(find.text('Sign out'), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('Settle bill sheet · ${s.key}', (t) async {
      await pumpAt(
        t,
        s.value,
        Builder(builder: (ctx) => TextButton(onPressed: () => showSettleBillSheet(ctx, orders().first, settings), child: const Text('open'))),
        AppTheme.light(),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Settle bill'), findsOneWidget);
      // The discount is not edited in the payment form any more: its link
      // opens the discount sheet, whose preview must fit every size.
      await t.ensureVisible(find.byKey(const Key('settle-discount')));
      await t.tap(find.byKey(const Key('settle-discount')));
      await t.pumpAndSettle();
      expect(find.text('Add discount'), findsWidgets);
      await t.enterText(find.byKey(const Key('discount-value')), '10');
      await t.pumpAndSettle();
      expect(find.text('New total'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('Order details sheet · ${s.key}', (t) async {
      await pumpAt(
        t,
        s.value,
        Builder(builder: (ctx) => TextButton(onPressed: () => showOrderDetailsSheet(ctx, orders().first, settings, canDelete: true), child: const Text('open'))),
        AppTheme.light(),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Settle bill'), findsOneWidget);
      expect(find.byKey(const Key('details-customer')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('Order details · paid: no second payment step · ${s.key}', (t) async {
      final paid = orders().firstWhere((o) => o.isPaid && o.isActive);
      await pumpAt(
        t,
        s.value,
        Builder(builder: (ctx) => TextButton(onPressed: () => showOrderDetailsSheet(ctx, paid, settings, canDelete: true), child: const Text('open'))),
        AppTheme.light(),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Settle bill'), findsNothing);
      expect(find.byKey(const Key('details-close-paid')), findsOneWidget);
      expect(find.text('Change payment'), findsOneWidget);
      expect(find.text('Free table only'), findsNothing);
      // Title is the table once – not "Table 9 (Table 9)".
      expect(find.text('Table 9 (Table 9)'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  for (final size in [sizes['phone']!, sizes['desktop']!]) {
    testWidgets('Settings: save bar only when changed, page scrolls to the end · ${size.width}', (t) async {
      await pumpAt(t, size, SettingsScreen(loader: () async => settings), AppTheme.light());
      await t.pumpAndSettle();
      expect(find.text('You have unsaved changes'), findsNothing);
      // The last section must be reachable (nothing hidden behind an empty bar).
      await t.scrollUntilVisible(find.text('Auto'), 300, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      expect(find.text('Auto'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextFormField, 'Footer'), 'See you soon');
      await t.pumpAndSettle();
      expect(find.text('You have unsaved changes'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('POS phone: add items then open the cart sheet', (t) async {
    await pumpAt(t, sizes['phone']!, PosScreen(menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)), AppTheme.light());
    await t.tap(find.text('Add').last); // Thums Up (single size → added directly)
    await t.pumpAndSettle();
    expect(find.text('View order'), findsOneWidget);
    await t.tap(find.text('View order'));
    await t.pumpAndSettle();
    expect(find.text('Send to kitchen'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('POS: customer name is optional', (t) async {
    await pumpAt(t, sizes['phone']!, PosScreen(menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)), AppTheme.light());
    await t.tap(find.text('Add').last);
    await t.pumpAndSettle();
    await t.tap(find.text('View order'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Customer name'), findsOneWidget);
    expect(find.text('Customer name *'), findsNothing);
    await t.tap(find.text('Send to kitchen'));
    await t.pump();
    expect(find.text('Name is required'), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Tables has no New order button (tap a free table instead)', (t) async {
    for (final size in [sizes['desktop']!, sizes['phone']!]) {
      await pumpAt(t, size, OrdersBoardScreen(canDelete: true, ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)), AppTheme.light());
      expect(find.text('New order'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Virtual table'), findsOneWidget);
    }
  });

  testWidgets('POS: phone lookup fills, replaces and clears the customer name', (t) async {
    final known = {
      '6353268656': KnownCustomer('Sahil', const [], DateTime(2026, 11, 1)),
      '6353268655': KnownCustomer('Sahil 2', const [], DateTime(2026, 11, 1)),
    };
    await pumpAt(
      t,
      sizes['desktop']!,
      PosScreen(
        menuStream: Stream.value(menu()),
        settingsStream: Stream.value(settings),
        customerLookup: (p) async => known[p],
      ),
      AppTheme.light(),
    );
    final phone = find.widgetWithText(TextField, 'Mobile');
    final name = find.byKey(const Key('pos-customer-name'));
    String nameText() => (t.widget<TextField>(name)).controller!.text;

    await t.enterText(phone, '6353268656');
    await t.pumpAndSettle();
    expect(nameText(), 'Sahil');

    await t.enterText(phone, '635326865'); // deleting a digit clears the auto name
    await t.pumpAndSettle();
    expect(nameText(), '');

    await t.enterText(phone, '6353268655'); // other known customer → replaced
    await t.pumpAndSettle();
    expect(nameText(), 'Sahil 2');
    expect(find.textContaining('Welcome back, Sahil 2'), findsOneWidget);

    await t.enterText(phone, '6353268658'); // unknown number → blank
    await t.pumpAndSettle();
    expect(nameText(), '');
    expect(find.textContaining('Welcome back'), findsNothing);

    await t.enterText(name, 'Ravi'); // typed by hand → never overwritten
    await t.enterText(phone, '6353268656');
    await t.pumpAndSettle();
    expect(nameText(), 'Ravi');
    expect(t.takeException(), isNull);
  });

  testWidgets('POS takeaway: no table field and no pickup-time picker', (t) async {
    await pumpAt(t, sizes['desktop']!, PosScreen(initialOrderType: 'Takeaway', menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)), AppTheme.light());
    expect(find.text('Pickup in'), findsNothing);
    expect(find.text('ASAP'), findsNothing);
    expect(find.widgetWithText(TextField, 'Table / counter'), findsNothing);
    await t.tap(find.text('Dine-in'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Table / counter'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('POS desktop: size picker adds a line with add-on', (t) async {
    await pumpAt(t, sizes['desktop']!, PosScreen(menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)), AppTheme.light());
    await t.tap(find.text('Margherita').first);
    await t.pumpAndSettle();
    await t.tap(find.text('10 inch'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cheese burst-style'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Add to order'));
    await t.pumpAndSettle();
    expect(find.text('Margherita + Cheese burst-style'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('POS: extra off-menu item with its own price', (t) async {
    await pumpAt(t, sizes['desktop']!, PosScreen(menuStream: Stream.value(menu()), settingsStream: Stream.value(settings)), AppTheme.light());
    await t.ensureVisible(find.byKey(const Key('pos-add-extra')));
    await t.tap(find.byKey(const Key('pos-add-extra')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('custom-name')), 'Coke 750 ml');
    await t.enterText(find.byKey(const Key('custom-price')), '45');
    await t.enterText(find.byKey(const Key('custom-qty')), '2');
    await t.pump();
    await t.tap(find.text('Add  ₹90'));
    await t.pumpAndSettle();
    expect(find.text('Coke 750 ml'), findsOneWidget);
    expect(find.textContaining('extra'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  for (final s in sizes.entries) {
    testWidgets('Dashboard recent bills have Edit and Delete · ${s.key}', (t) async {
      await pumpAt(
        t,
        s.value,
        ManagerHomeScreen(onNewOrder: () {}, onOpenTables: () {}, ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)),
        AppTheme.light(),
      );
      bool keyStarts(Widget w, String pre) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith(pre);
      final del = find.byWidgetPredicate((w) => keyStarts(w, 'recent-delete-'), skipOffstage: false).first;
      await t.scrollUntilVisible(del, 300, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      final edit = find.byWidgetPredicate((w) => keyStarts(w, 'recent-edit-'));
      expect(edit, findsWidgets);
      // Edit menu: customer, discount and items, all from the dashboard.
      await t.tap(edit.first);
      await t.pumpAndSettle();
      expect(find.text('Customer details'), findsOneWidget);
      expect(find.textContaining('discount'), findsOneWidget);
      expect(find.text('Edit items'), findsOneWidget);
      await t.tapAt(const Offset(2, 2)); // close the menu
      await t.pumpAndSettle();
      await t.tap(del);
      await t.pumpAndSettle();
      expect(find.textContaining('Cancel bill'), findsWidgets);
      expect(find.byKey(const Key('void-confirm')), findsOneWidget);
      await t.tap(find.text('Keep bill'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  for (final s in sizes.entries) {
    testWidgets('Captain: new order pop-up with chime · ${s.key}', (t) async {
      final ctrl = StreamController<List<PosOrder>>();
      var chimes = 0;
      await pumpAt(
        t,
        s.value,
        OrderAlertsHost(ordersStream: ctrl.stream, chime: () => chimes++, child: KitchenScreen(ordersStream: const Stream.empty())),
        AppTheme.light(),
      );
      ctrl.add(orders());
      await t.pump();
      expect(find.byType(Material).evaluate().where((e) => e.widget.key.toString().contains('order-alert')), isEmpty);
      final fresh = PosOrder('NEW00001', {
        'customerName': 'Mehta (Table 7)',
        'tableNo': '7',
        'status': 'pending',
        'specialRequest': 'No onion',
        'items': [
          for (var i = 0; i < 6; i++) {'name': 'Pizza number $i with a long name', 'size': '10 inch', 'qty': 1},
          {'name': 'Coke', 'qty': 1, 'custom': true},
        ],
        'createdAt': ago(0),
      });
      ctrl.add([...orders(), fresh]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(chimes, 1);
      expect(find.byKey(const Key('order-alert-NEW00001')), findsOneWidget);
      expect(find.text('Table 7'), findsOneWidget);
      expect(find.text('+2 more items'), findsOneWidget);
      expect(find.text('Note: No onion'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('OK'));
      await t.pump();
      expect(find.byKey(const Key('order-alert-NEW00001')), findsNothing);
      await t.pumpWidget(const SizedBox());
      unawaited(ctrl.close());
    });
  }

  for (final s in sizes.entries) {
    testWidgets('Takeaway shows exactly one "New takeaway" button · ${s.key}', (t) async {
      await pumpAt(t, s.value, TakeawayScreen(ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)), AppTheme.light());
      expect(find.text('No takeaway orders yet today'), findsOneWidget);
      expect(find.text('New takeaway'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);

      await pumpAt(t, s.value, TakeawayScreen(ordersStream: Stream.value([...orders(), ...takeawayOrders()]), settingsStream: Stream.value(settings)), AppTheme.light());
      final buttons = find.text('New takeaway').evaluate().length + find.byType(FloatingActionButton).evaluate().length;
      expect(buttons, 1);
      expect(t.takeException(), isNull);
    });
  }

  for (final s in sizes.entries) {
    testWidgets('Payment success: dialog on wide screens, full screen on phones · ${s.key}', (t) async {
      await pumpAt(
        t,
        s.value,
        Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => showBill(context, order: orders()[3].data, orderId: 'ORD000004', settings: settings.receiptSettings, mode: BillMode.paymentSuccess),
              child: const Text('open'),
            ),
          ),
        ),
        AppTheme.light(),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Payment successful'), findsOneWidget);
      expect(find.byType(Dialog), s.value.width >= 760 ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('bill-print')), findsOneWidget);
      expect(find.byKey(const Key('bill-whatsapp')), findsOneWidget);
      expect(find.text('RECEIPT'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('Orders: every bill opens on tap and has Print and WhatsApp · ${s.key}', (t) async {
      final list = [...orders(), ...takeawayOrders()];
      await pumpAt(t, s.value, OrdersScreen(ordersStream: Stream.value(list), settingsStream: Stream.value(settings)), AppTheme.light());
      await t.pump();
      final first = filterTodayFirstId(list);
      // The row (table) / card (phone) itself opens the bill; no separate View icon.
      expect(
        find.byWidgetPredicate((w) => w.key == Key('order-row-$first') || w.key == Key('order-card-$first'), skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byKey(Key('order-view-$first'), skipOffstage: false), findsNothing);
      expect(find.byKey(Key('order-print-$first'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(Key('order-whatsapp-$first'), skipOffstage: false), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Dashboard recent bills: print and WhatsApp on every bill', (t) async {
    await pumpAt(t, sizes['desktop']!, ManagerHomeScreen(onNewOrder: () {}, onOpenTables: () {}, onOpenOrders: () {}, ordersStream: Stream.value(orders()), settingsStream: Stream.value(settings)), AppTheme.light());
    final printBtn = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('recent-print-'), skipOffstage: false);
    final waBtn = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('recent-whatsapp-'), skipOffstage: false);
    expect(printBtn, findsWidgets);
    expect(waBtn.evaluate().length, printBtn.evaluate().length);
    // No duplicates of the bottom navigation on the dashboard.
    expect(find.text('All orders', skipOffstage: false), findsNothing);
    expect(find.text('New order', skipOffstage: false), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Tables', skipOffstage: false), findsNothing);
  });

  testWidgets('Dashboard recent bills: every order of the business day (not just 8)', (t) async {
    final many = [
      for (var i = 0; i < 12; i++)
        PosOrder('MANY$i', {
          'customerName': 'Guest $i',
          'tableNo': '${i + 1}',
          'status': 'completed',
          'paymentStatus': 'paid_cash',
          'totalPrice': 100.0,
          'items': [
            {'name': 'Tea', 'price': 100, 'qty': 1},
          ],
          'createdAt': ago(i),
        }),
    ];
    await pumpAt(t, sizes['desktop']!, ManagerHomeScreen(onNewOrder: () {}, onOpenTables: () {}, ordersStream: Stream.value(many), settingsStream: Stream.value(settings)), AppTheme.light());
    final rows = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('recent-print-MANY'), skipOffstage: false);
    // Orders made before today's business day started (e.g. just after 5 AM) are excluded.
    final expected = many.where((o) => o.createdAt!.isAfter(BusinessDay.today().$1)).length;
    expect(rows.evaluate().length, expected);
    expect(t.takeException(), isNull);
  });
}

/// Newest order created today (what the Orders screen lists first).
String filterTodayFirstId(List<PosOrder> list) {
  final today = DateTime(now.year, now.month, now.day);
  final todays = list.where((o) => o.createdAt != null && !o.createdAt!.isBefore(today)).toList()
    ..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
  return todays.first.id;
}
