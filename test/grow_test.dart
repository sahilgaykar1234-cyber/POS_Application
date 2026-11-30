// Grow module: bill promotions on every bill format, poster recipes (saved
// on the device only), and the Grow / poster screens rendering without
// overflow in every poster language and size.
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/grow/bill_promo.dart';
import 'package:pos_app/features/grow/grow_screen.dart';
import 'package:pos_app/features/grow/poster_canvas.dart';
import 'package:pos_app/features/grow/poster_editor_screen.dart';
import 'package:pos_app/features/grow/poster_models.dart';
import 'package:pos_app/features/grow/poster_store.dart';
import 'package:pos_app/features/grow/qr_svg.dart';
import 'package:pos_app/features/orders/whatsapp_bill.dart';
import 'package:pos_app/features/receipt/escpos_receipt.dart';
import 'package:pos_app/features/receipt/receipt_data.dart';
import 'package:pos_app/features/receipt/receipt_html.dart';
import 'package:pos_app/features/settings/business_settings.dart';

import 'i18n_test.dart' show loadIndicFonts;
import 'layout_test.dart' show menu, loadInter, sizes;

const review = 'https://g.page/r/CafeTest123/review';
const promoSettings = {
  'shopName': 'Pizza La Forno',
  'thankYouMessage': 'Thank You!',
  'billPromoText': '  Show this   bill next visit for 10% off ',
  'googleReviewUrl': review,
};

Map<String, dynamic> order({String status = 'completed'}) => {
      'billNo': '26-27/0042',
      'status': status,
      'paymentStatus': 'paid_upi',
      'items': [
        {'name': 'Margherita', 'size': '8 inch', 'price': 240, 'qty': 1},
      ],
      'subtotal': 240,
      'totalPrice': 240,
      'createdAt': Timestamp.fromDate(DateTime(2026, 11, 30, 19, 5)),
    };

void main() {
  group('bill promo helpers', () {
    test('review link: https web addresses only', () {
      expect(reviewLinkOrNull(review), review);
      expect(reviewLinkOrNull('  $review '), review);
      expect(reviewLinkOrNull('http://g.page/r/x'), isNull);
      expect(reviewLinkOrNull('g.page/r/x'), isNull);
      expect(reviewLinkOrNull('https://localhost'), isNull);
      expect(reviewLinkOrNull('javascript:alert(1)'), isNull);
      expect(reviewLinkOrNull(''), isNull);
      expect(reviewLinkOrNull(null), isNull);
    });

    test('offer line is tidied and limited', () {
      expect(billPromoOf('  a   b \n c '), 'a b c');
      expect(billPromoOf('x' * 300).length, kBillPromoMaxLength);
      expect(billPromoOf(null), '');
    });

    test('QR as SVG for the browser-printed bill', () {
      final svg = qrSvg(review)!;
      expect(svg, startsWith('<svg'));
      expect(svg, contains('<path'));
      expect(qrSvg('x' * 5000), isNull);
    });
  });

  group('promotions on bills', () {
    test('ReceiptData carries the promo and review link', () {
      final r = ReceiptData.from(order(), 'abc123', promoSettings);
      expect(r.promo, 'Show this bill next visit for 10% off');
      expect(r.reviewUrl, review);
    });

    test('not on cancelled bills', () {
      final r = ReceiptData.from(order(status: 'cancelled'), 'abc123', promoSettings);
      expect(r.promo, '');
      expect(r.reviewUrl, isNull);
      expect(buildWhatsAppBill(order: order(status: 'cancelled'), orderId: 'abc123', settings: promoSettings), isNot(contains('10% off')));
    });

    test('nothing added when not set', () {
      final r = ReceiptData.from(order(), 'abc123', const {'shopName': 'X', 'googleReviewUrl': 'not a link'});
      expect(r.promo, '');
      expect(r.reviewUrl, isNull);
      final html = receiptHtml(r, PaperSize.thermal58);
      expect(html, isNot(contains('<svg')));
      expect(html, isNot(contains('class="c promo"')));
    });

    test('browser print shows the offer and a QR code', () {
      final html = receiptHtml(ReceiptData.from(order(), 'abc123', promoSettings), PaperSize.thermal58);
      expect(html, contains('Show this bill next visit for 10% off'));
      expect(html, contains('<svg'));
      expect(html, contains(kReviewQrCaption));
    });

    test('WhatsApp text has the offer and review link', () {
      final text = buildWhatsAppBill(order: order(), orderId: 'abc123', settings: promoSettings);
      expect(text, contains('*Show this bill next visit for 10% off*'));
      expect(text, contains(review));
    });

    test('thermal printer gets the offer and a native QR code', () async {
      final bytes = await EscPosReceipt.build(order: order(), settings: promoSettings, orderId: 'abc123');
      final s = latin1.decode(bytes, allowInvalid: true);
      expect(s, contains('10% off'));
      expect(s, contains(review)); // QR data
      expect(s, contains(String.fromCharCodes([0x1D, 0x28, 0x6B]))); // GS ( k
      final plain = await EscPosReceipt.build(order: order(), settings: const {'shopName': 'X'}, orderId: 'abc123');
      expect(latin1.decode(plain, allowInvalid: true), isNot(contains(String.fromCharCodes([0x1D, 0x28, 0x6B]))));
    });

    test('BusinessSettings passes both fields to receipts', () {
      final s = BusinessSettings(promoSettings);
      expect(s.receiptSettings['googleReviewUrl'], review);
      expect(s.receiptSettings['billPromoText'], 'Show this   bill next visit for 10% off');
    });
  });

  group('poster recipes', () {
    test('start fills texts in the chosen language', () {
      final r = PosterRecipe.start(PosterTemplate.happyHour, lang: PosterLang.gu);
      expect(r.headline, 'હેપ્પી અવર');
      expect(r.offer, '20% છૂટ');
      final rev = PosterRecipe.start(PosterTemplate.reviewUs, hasReviewLink: true);
      expect(rev.qr, PosterQr.review);
      expect(PosterRecipe.start(PosterTemplate.announcement, shopName: 'Flamy Wood').title, 'Flamy Wood');
    });

    test('every template has texts in every language', () {
      for (final t in PosterTemplate.values) {
        for (final l in PosterLang.values) {
          expect(PosterTexts.of(t, l).headline, isNotEmpty, reason: '$t $l');
        }
      }
      for (final f in Festival.all) {
        for (final l in PosterLang.values) {
          expect(f.greeting(l), isNotEmpty);
        }
      }
    });

    test('JSON round trip keeps everything', () {
      final r = PosterRecipe.start(PosterTemplate.combo).copyWith(
        size: PosterSize.story,
        theme: 3,
        itemIds: ['1', '5'],
        qr: PosterQr.link,
        link: 'https://instagram.com/cafe',
        showContact: false,
        usePhoto: false,
        title: 'Margherita + Thums Up',
      );
      final back = PosterRecipe.listFromJson(PosterRecipe.listToJson([r])).single;
      expect(back.toJson(), r.toJson());
    });

    test('damaged saved data never throws', () {
      expect(PosterRecipe.listFromJson('not json'), isEmpty);
      expect(PosterRecipe.listFromJson('{"a":1}'), isEmpty);
      final r = PosterRecipe.listFromJson('[{"template":"nope","theme":99,"itemIds":[1,2,3,4,5,6],"size":7}]').single;
      expect(r.template, PosterTemplate.special);
      expect(r.theme, PosterTheme.all.length - 1);
      expect(r.itemIds, ['1', '2', '3', '4']); // at most 4 (counter flyer)
      expect(r.size, PosterSize.square);
    });

    test('caption for social posts', () {
      final c = posterCaption(PosterRecipe.start(PosterTemplate.combo).copyWith(title: 'Pizza + Coke', offer: 'Only ₹299'),
          shopName: 'Pizza La Forno', phone: '98250 12345');
      expect(c, contains('Combo Offer – Pizza + Coke'));
      expect(c, contains('Only ₹299'));
      expect(c, contains('#PizzaLaForno'));
      expect(c, contains('#combo'));
    });
  });

  group('poster store (this device only)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PosterStore.prefs = SharedPreferences.getInstance;
    });

    test('save, replace, delete; cafes are kept apart', () async {
      final store = PosterStore.instance;
      final a = PosterRecipe.start(PosterTemplate.special);
      final b = PosterRecipe.start(PosterTemplate.festival);
      expect(await store.save('cafeA', a), isTrue);
      await store.save('cafeA', b);
      await store.save('cafeA', a.copyWith(title: 'Edited'));
      final list = await store.load('cafeA');
      expect(list.map((e) => e.id), [a.id, b.id]);
      expect(list.first.title, 'Edited');
      expect(list.first.savedAt, isNotNull);
      expect(await store.load('cafeB'), isEmpty);
      await store.delete('cafeA', a.id);
      expect((await store.load('cafeA')).map((e) => e.id), [b.id]);
    });

    test('keeps at most ${PosterStore.maxSaved}', () async {
      for (var i = 0; i < PosterStore.maxSaved + 5; i++) {
        await PosterStore.instance.save('c', PosterRecipe.start(PosterTemplate.special).copyWith(id: 'p$i'));
      }
      final list = await PosterStore.instance.load('c');
      expect(list.length, PosterStore.maxSaved);
      expect(list.first.id, 'p${PosterStore.maxSaved + 4}');
    });
  });

  group('screens', () {
    setUpAll(() async {
      await loadInter();
      await loadIndicFonts();
    });
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PosterStore.prefs = SharedPreferences.getInstance;
      PosterPhotos.fetch = (_) async => null;
    });

    for (final lang in PosterLang.values) {
      for (final size in PosterSize.values) {
        testWidgets('poster canvas · all templates · ${lang.name} · ${size.name}', (t) async {
          t.view.physicalSize = Size(size.width, size.height);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          for (final tpl in PosterTemplate.values) {
            final r = PosterRecipe.start(tpl, lang: lang, shopName: 'Pizza La Forno', hasReviewLink: true)
                .copyWith(size: size, title: tpl.usesItems ? 'Margherita + Seven Cheese Wonder' : null, offer: tpl.usesItems ? '₹890' : null);
            await t.pumpWidget(MaterialApp(
              theme: AppTheme.light(),
              home: PosterCanvas(
                recipe: r,
                inputs: const PosterInputs(
                  shopName: 'Pizza La Forno – Vesu, Surat',
                  phone: '98250 12345',
                  address: 'Shop 4, Some Long Complex Name, Near The Big Circle, VIP Road, Vesu, Surat 395007',
                  reviewUrl: review,
                ),
              ),
            ));
            expect(t.takeException(), isNull, reason: '$tpl');
          }
        });
      }
    }

    for (final s in sizes.entries) {
      testWidgets('Grow screen · ${s.key}', (t) async {
        t.view.physicalSize = s.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: GrowScreen(
              cafeId: 'c1',
              settingsStream: Stream.value(BusinessSettings(promoSettings)),
              menuStream: Stream.value(menu()),
              ordersStream: Stream.value(const []),
              saveSettings: (_) async {},
            ),
          ),
        ));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('grow-template-combo')), findsOneWidget);
      });

      testWidgets('Poster editor · ${s.key}', (t) async {
        t.view.physicalSize = s.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: PosterEditorScreen(
            cafeId: 'c1',
            recipe: PosterRecipe.start(PosterTemplate.combo).copyWith(itemIds: ['1', '5']),
            menu: menu(),
            settings: BusinessSettings(promoSettings),
          ),
        ));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('poster-share')), findsOneWidget);
        expect(find.byType(PosterCanvas), findsOneWidget);
      });
    }

    testWidgets('bill promotions: saves both fields; rejects a non-https link', (t) async {
      Map<String, dynamic>? saved;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: BillPromoCard(settings: BusinessSettings(const {}), loaded: true, save: (f) async => saved = f),
          ),
        ),
      ));
      await t.enterText(find.byKey(const Key('promo-text')), 'Free chai on Mondays');
      await t.enterText(find.byKey(const Key('review-link')), 'g.page/abc');
      await t.pump();
      expect(t.widget<FilledButton>(find.byKey(const Key('promo-save'))).onPressed, isNull);
      await t.enterText(find.byKey(const Key('review-link')), review);
      await t.pump();
      await t.tap(find.byKey(const Key('promo-save')));
      await t.pump();
      expect(saved, {'billPromoText': 'Free chai on Mondays', 'googleReviewUrl': review});
    });

    testWidgets('editor: saving keeps the design on this device', (t) async {
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = PosterRecipe.start(PosterTemplate.special);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: PosterEditorScreen(cafeId: 'c1', recipe: r, menu: menu(), settings: BusinessSettings(promoSettings)),
      ));
      await t.pump();
      await t.tap(find.byKey(const Key('poster-save')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect((await PosterStore.instance.load('c1')).single.id, r.id);
    });
  });
}
