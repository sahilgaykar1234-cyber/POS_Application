// Grow › Today: the automatic "marketing team" – daily ideas from the
// cafe's own sales, the calendar and the menu; Post / Skip / Change; one-tap
// Facebook & Instagram when connected, the share sheet otherwise.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pos_app/core/theme/app_theme.dart';
import 'package:pos_app/features/grow/brand_kit.dart';
import 'package:pos_app/features/grow/daily_planner.dart';
import 'package:pos_app/features/grow/festival_calendar.dart';
import 'package:pos_app/features/grow/grow_insights.dart';
import 'package:pos_app/features/grow/idea_history.dart';
import 'package:pos_app/features/grow/poster_canvas.dart';
import 'package:pos_app/features/grow/poster_editor_screen.dart';
import 'package:pos_app/features/grow/poster_models.dart';
import 'package:pos_app/features/grow/social_service.dart';
import 'package:pos_app/features/grow/today_card.dart';
import 'package:pos_app/features/menu/menu_models.dart';
import 'package:pos_app/features/settings/business_settings.dart';

import 'grow_insights_test.dart' show sampleOrders;
import 'i18n_test.dart' show loadIndicFonts;
import 'layout_test.dart' show menu, loadInter, sizes;

const review = 'https://g.page/r/Flamy/review';
final monday = DateTime(2026, 11, 30, 10);
final tuesday = DateTime(2026, 12, 1, 10);
final insights = SalesInsights.compute(sampleOrders(), menu(), now: DateTime(2026, 11, 30, 23));
const brand = BrandKit(lang: PosterLang.en, theme: 1);

List<MarketingIdea> planFor(DateTime day, {PlannerHistory history = const PlannerHistory(), SalesInsights? ins, MenuData? m, String? reviewUrl = review, BrandKit kit = brand}) =>
    DailyPlanner.plan(today: day, insights: ins ?? insights, menu: m ?? menu(), brand: kit, shopName: 'Flamy Wood', reviewUrl: reviewUrl, history: history);

/// Lets real async work (image capture, prefs) run while frames are drawn.
Future<void> settle(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump();
  }
}

void main() {
  group('festival calendar', () {
    test('festivals today or within 2 days, nearest first', () {
      expect(festivalsSoon(DateTime(2026, 12, 23)).single.$2, 2);
      expect(festivalsSoon(DateTime(2026, 12, 25)).single.$1.festival.en, 'Merry Christmas');
      expect(festivalsSoon(DateTime(2026, 12, 26)), isEmpty);
      final ny = festivalsSoon(DateTime(2026, 12, 31));
      expect(ny.single.$1.festival.en, 'Happy New Year');
      expect(festivalsSoon(DateTime(2027, 10, 27)).single.$1.date, DateTime(2027, 10, 29));
    });
  });

  group('daily planner', () {
    test('Monday: trending, happy hour, dish-of-the-day reel (best 3 only)', () {
      final ideas = planFor(monday);
      expect(ideas.map((i) => i.kind), [IdeaKind.trending, IdeaKind.happyHour, IdeaKind.dishOfDay]);
      expect(ideas[1].offerName, 'Happy Hour');
      expect(ideas[1].recipe.detail, 'Every day, 3 PM – 5 PM');
      expect(ideas[2].format, IdeaFormat.reel);
      expect(ideas[2].recipe.size, PosterSize.story);
    });

    test('the slowest weekday gets a today-only offer', () {
      final first = planFor(tuesday).first;
      expect(first.kind, IdeaKind.slowDayOffer);
      expect(first.offerName, 'Tuesday Special');
      expect(first.recipe.headline, 'Today Only');
      expect(first.recipe.detail, 'Every Tuesday');
      expect(first.reasonArgs, ['Tuesday', insights.quietDay!.percentBelow]);
    });

    test('festival comes first, in festive colours and the customers\' language', () {
      final first = planFor(DateTime(2026, 12, 24), kit: const BrandKit(lang: PosterLang.gu, theme: 1)).first;
      expect(first.kind, IdeaKind.festival);
      expect(first.recipe.title, 'નાતાલની શુભેચ્છાઓ');
      expect(first.recipe.theme, 4);
      expect(first.reasonArgs, ['Merry Christmas', 1]);
    });

    test('weekend combo on Friday with a suggested price and offer', () {
      final ideas = planFor(DateTime(2026, 12, 4));
      final combo = ideas.firstWhere((i) => i.kind == IdeaKind.weekendCombo);
      expect(combo.recipe.title, 'Margherita + Thums Up');
      expect(combo.recipe.offer, 'Only ₹229');
      expect(combo.offerName, 'Combo: Margherita + Thums Up');
    });

    test('brand colours, QR and a stable id on every idea', () {
      for (final i in planFor(monday)) {
        expect(i.recipe.theme, 1);
        expect(i.recipe.qr, PosterQr.review);
        expect(i.id, startsWith('2026-11-30|'));
      }
      final noReview = planFor(monday, reviewUrl: null, kit: const BrandKit(lang: PosterLang.en, theme: 0, instagramUrl: 'https://instagram.com/flamy'));
      expect(noReview.first.recipe.qr, PosterQr.link);
      expect(noReview.first.recipe.link, 'https://instagram.com/flamy');
    });

    test('decided ideas disappear; the day keeps its 3 (no refilling)', () {
      final ideas = planFor(monday);
      final h = PlannerHistory(decided: {ideas.first.id: 'posted'}, lastByTopic: {ideas.first.topic: monday});
      final after = planFor(monday, history: h);
      expect(after.map((i) => i.kind), [IdeaKind.happyHour, IdeaKind.dishOfDay]);
      final all = PlannerHistory(decided: {for (final i in ideas) i.id: 'skipped'});
      expect(planFor(monday, history: all), isEmpty);
    });

    test('recently posted topics wait for their cool-down', () {
      final trending = planFor(monday).first;
      final h = PlannerHistory(lastByTopic: {trending.topic: monday.subtract(const Duration(days: 3))});
      expect(planFor(monday, history: h).map((i) => i.kind), isNot(contains(IdeaKind.trending)));
      final old = PlannerHistory(lastByTopic: {trending.topic: monday.subtract(const Duration(days: 8))});
      expect(planFor(monday, history: old).first.kind, IdeaKind.trending);
    });

    test('a dish added to the menu is announced', () {
      final h = PlannerHistory(knownItemIds: {'1', '2', '4', '5'});
      final idea = planFor(monday, history: h).firstWhere((i) => i.kind == IdeaKind.newItem);
      expect(idea.recipe.title, 'Seven Cheese Wonder');
      expect(idea.recipe.offer, '₹650');
      expect(planFor(monday, history: const PlannerHistory(knownItemIds: null)).where((i) => i.kind == IdeaKind.newItem), isEmpty);
    });

    test('dish of the day rotates and skips recent ones', () {
      final a = planFor(monday).firstWhere((i) => i.kind == IdeaKind.dishOfDay);
      final b = planFor(tuesday.add(const Duration(days: 1))).firstWhere((i) => i.kind == IdeaKind.dishOfDay);
      expect(a.subject, isNot(b.subject));
      final h = PlannerHistory(lastByTopic: {a.topic: monday.subtract(const Duration(days: 2))});
      expect(planFor(monday, history: h).firstWhere((i) => i.kind == IdeaKind.dishOfDay).subject, isNot(a.subject));
    });

    test('a brand-new cafe still gets a daily post (from its menu)', () {
      final none = SalesInsights.compute(const [], menu(), now: monday);
      final ideas = planFor(monday, ins: none);
      expect(ideas, isNotEmpty);
      expect(ideas.first.kind, IdeaKind.dishOfDay);
      expect(planFor(monday, ins: none, m: MenuData(categories: const [], subcategories: const [], items: const [])), isEmpty);
    });

    test('Sunday thanks + review; Monday counter flyer; Wednesday chef\'s pick', () {
      expect(planFor(DateTime(2026, 12, 6)).map((i) => i.kind), contains(IdeaKind.thankYou));
      expect(planFor(DateTime(2026, 12, 6), reviewUrl: null).map((i) => i.kind), isNot(contains(IdeaKind.thankYou)));
      final all = DailyPlanner.plan(today: monday, insights: insights, menu: menu(), brand: brand, shopName: 'X', reviewUrl: review, max: 10);
      final flyer = all.firstWhere((i) => i.kind == IdeaKind.weeklyFlyer);
      expect(flyer.format, IdeaFormat.flyer);
      expect(flyer.recipe.title.split('\n').first, 'Margherita — ₹240');
      final wed = DailyPlanner.plan(today: DateTime(2026, 12, 2), insights: insights, menu: menu(), brand: brand, shopName: 'X', max: 10);
      expect(wed.firstWhere((i) => i.kind == IdeaKind.chefsPick).recipe.title, 'Seven Cheese Wonder');
    });

    test('brand kit from settings', () {
      final k = BrandKit.of(BusinessSettings({'brandLang': 'gu', 'brandTheme': 99, 'instagramUrl': 'instagram.com/x'}));
      expect(k.lang, PosterLang.gu);
      expect(k.theme, PosterTheme.all.length - 1);
      expect(k.instagramUrl, isNull);
      expect(k.isSet, isTrue);
      expect(BrandKit.of(BusinessSettings(const {}), fallbackLang: PosterLang.hi).lang, PosterLang.hi);
    });

    test('city hashtags in captions', () {
      expect(cityOf('Shop 4, VIP Road, Vesu, Surat 395007'), 'Surat');
      expect(cityOf('Somewhere'), isNull);
      final c = posterCaption(planFor(monday).first.recipe, shopName: 'Flamy Wood', address: 'Vesu, Surat');
      expect(c, contains('#SuratFood'));
      expect(c, contains('#FlamyWood'));
    });
  });

  group('history on this device', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      IdeaHistoryStore.prefs = SharedPreferences.getInstance;
    });

    test('record, load, known items, cafes apart', () async {
      final store = IdeaHistoryStore.instance;
      expect((await store.load('A')).knownItemIds, isNull);
      await store.seedKnownItems('A', ['1', '2']);
      await store.seedKnownItems('A', ['9']); // only the first time
      final idea = planFor(monday).first;
      await store.record('A', idea, 'posted', now: monday);
      final h = await store.load('A');
      expect(h.decided[idea.id], 'posted');
      expect(h.lastByTopic[idea.topic], DateTime(2026, 11, 30));
      expect(h.knownItemIds, {'1', '2'});
      expect((await store.load('B')).decided, isEmpty);

      final newItem = planFor(monday, history: PlannerHistory(knownItemIds: {'1', '2'})).firstWhere((i) => i.kind == IdeaKind.newItem);
      await store.record('A', newItem, 'skipped', now: monday);
      expect((await store.load('A')).knownItemIds, contains(newItem.subject));
    });

    test('old decisions are pruned', () async {
      final idea = planFor(monday).first;
      await IdeaHistoryStore.instance.record('A', idea, 'posted', now: monday);
      await IdeaHistoryStore.instance.record('A', planFor(tuesday.add(const Duration(days: 5))).first, 'posted', now: tuesday.add(const Duration(days: 5)));
      expect((await IdeaHistoryStore.instance.load('A')).decided.containsKey(idea.id), isFalse);
    });
  });

  group('screens', () {
    setUpAll(() async {
      await loadInter();
      await loadIndicFonts();
    });
    late List<(String, Map<String, dynamic>)> calls;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      IdeaHistoryStore.prefs = SharedPreferences.getInstance;
      PosterPhotos.fetch = (_) async => null;
      SocialService.instance.reset();
      SocialService.isAvailable = () => false;
      calls = [];
    });
    tearDown(() {
      SocialService.isAvailable = () => false;
      SocialService.instance.reset();
    });

    testWidgets('every planned idea renders (all kinds, square and story)', (t) async {
      final ideas = <MarketingIdea>[];
      for (var d = 0; d < 7; d++) {
        ideas.addAll(DailyPlanner.plan(
          today: monday.add(Duration(days: d)),
          insights: insights,
          menu: menu(),
          brand: brand,
          shopName: 'Flamy Wood',
          reviewUrl: review,
          history: const PlannerHistory(knownItemIds: {'1'}),
          max: 20,
        ));
      }
      ideas.addAll(planFor(DateTime(2026, 12, 25)));
      expect(ideas.map((i) => i.kind).toSet(), IdeaKind.values.toSet());
      for (final i in ideas) {
        t.view.physicalSize = Size(i.recipe.size.width, i.recipe.size.height);
        t.view.devicePixelRatio = 1;
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: PosterCanvas(recipe: i.recipe, inputs: const PosterInputs(shopName: 'Flamy Wood', phone: '98250 12345', address: 'Vesu, Surat', reviewUrl: review)),
        ));
        expect(t.takeException(), isNull, reason: i.id);
      }
      t.view.reset();
    });

    Future<void> pumpCard(WidgetTester t, DateTime now, {Size size = const Size(1280, 900), Map<String, dynamic> settings = const {}}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: TodayMarketingCard(
              cafeId: 'A',
              now: now,
              saveSettings: (f) async => calls.add(('save', f)),
              data: (settings: BusinessSettings({'shopName': 'Flamy Wood', 'googleReviewUrl': review, ...settings}), menu: menu(), orders: sampleOrders()),
            ),
          ),
        ),
      ));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }

    for (final s in sizes.entries) {
      testWidgets('Today card · ${s.key}', (t) async {
        await pumpCard(t, monday, size: s.value);
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('today-post')), findsOneWidget);
        expect(find.byType(PosterCanvas), findsOneWidget);
      });
    }

    testWidgets('Skip moves on; after the day\'s ideas: all done', (t) async {
      await pumpCard(t, monday);
      expect(find.textContaining('is taking off'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await t.tap(find.byKey(const Key('today-skip')));
        await settle(t);
      }
      expect(find.textContaining('All done for today'), findsOneWidget);
      expect((await IdeaHistoryStore.instance.load('A')).decided.values.toSet(), {'skipped'});
    });

    testWidgets('Post (not connected): shares, turns the offer on, marks it posted', (t) async {
      await pumpCard(t, tuesday);
      expect(find.textContaining('Tuesday Special'), findsWidgets);
      await t.tap(find.byKey(const Key('today-post')));
      await settle(t);
      expect(calls.single.$2, {'growOffers': ['Tuesday Special']});
      final h = await IdeaHistoryStore.instance.load('A');
      expect(h.decided.values, contains('posted'));
    });

    testWidgets('Post (connected): one tap to Facebook (Instagram needs JPEG, made in the browser)', (t) async {
      SocialService.isAvailable = () => true;
      final published = <Map<String, dynamic>>[];
      SocialService.call = (name, data) async {
        if (name == 'socialStatus') return {'connected': true, 'pageName': 'Flamy Wood', 'instagram': 'flamywood'};
        if (name == 'socialPublish') {
          published.add(data);
          return {'posted': ['facebook'], 'errors': {}};
        }
        return {};
      };
      await pumpCard(t, monday);
      await t.pump();
      expect(find.text('Post to Facebook & Instagram'), findsOneWidget);
      await t.tap(find.byKey(const Key('today-post')));
      await settle(t);
      expect(published.single['targets'], ['facebook']); // JPEG conversion is browser-only
      expect(published.single['mimeType'], 'image/png');
      expect((published.single['caption'] as String), contains('#FlamyWood'));
      expect(find.textContaining('Posted to Facebook'), findsOneWidget);
    });

    testWidgets('accounts card: not set up / choose page / connected', (t) async {
      Future<void> pump() async {
        await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: SingleChildScrollView(child: SocialAccountsCard()))));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }

      await pump();
      expect(find.textContaining('being set up by BrandLift'), findsOneWidget);

      SocialService.isAvailable = () => true;
      SocialService.call = (name, data) async => {
            'connected': false,
            'pages': [
              {'id': '1', 'name': 'Flamy Wood', 'instagram': 'flamywood'},
              {'id': '2', 'name': 'Other', 'instagram': ''},
            ],
          };
      await t.runAsync(() => SocialService.instance.refresh(force: true));
      await t.pump();
      expect(find.text('Choose your Page'), findsOneWidget);

      SocialService.call = (name, data) async => {'connected': true, 'pageName': 'Flamy Wood', 'instagram': 'flamywood'};
      await t.runAsync(() => SocialService.instance.refresh(force: true));
      await t.pump();
      expect(find.text('Connected: Flamy Wood and @flamywood'), findsOneWidget);
    });

    testWidgets('brand kit: saves language, colours, Instagram link', (t) async {
      Map<String, dynamic>? saved;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(child: BrandKitCard(settings: BusinessSettings(const {}), loaded: true, save: (f) async => saved = f)),
        ),
      ));
      await t.tap(find.byKey(const Key('brand-theme-3')));
      await t.enterText(find.byKey(const Key('brand-instagram')), 'instagram.com/x');
      await t.pump();
      expect(t.widget<FilledButton>(find.byKey(const Key('brand-save'))).onPressed, isNull);
      await t.enterText(find.byKey(const Key('brand-instagram')), 'https://instagram.com/flamywood');
      await t.pump();
      await t.tap(find.byKey(const Key('brand-save')));
      await t.pump();
      expect(saved, {'brandLang': 'en', 'brandTheme': 3, 'instagramUrl': 'https://instagram.com/flamywood'});
    });
  });
}
