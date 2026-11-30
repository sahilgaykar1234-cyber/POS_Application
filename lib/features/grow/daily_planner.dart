import '../menu/menu_models.dart';
import 'brand_kit.dart';
import 'festival_calendar.dart';
import 'grow_insights.dart';
import 'poster_models.dart';

/// Grow › Today: the "marketing team". Every day it picks what is worth
/// posting from the cafe's own sales, the calendar and the menu, and makes
/// it ready to post: poster/reel, texts in the customers' language, caption,
/// and (for offers) the offer for billing. The merchant only checks and taps
/// Post or Skip. Pure and deterministic for a given day (unit-tested).

enum IdeaKind { festival, slowDayOffer, newItem, weekendCombo, trending, happyHour, chefsPick, dishOfDay, thankYou, weeklyFlyer }

enum IdeaFormat {
  /// Square image post (Instagram / Facebook feed, WhatsApp).
  post,

  /// Short vertical video (Reels, Status) made from the story poster.
  reel,

  /// Printed A5 flyer for the counter / tables.
  flyer,
}

class MarketingIdea {
  const MarketingIdea({
    required this.kind,
    required this.subject,
    required this.day,
    required this.recipe,
    required this.format,
    required this.reasonKey,
    this.reasonArgs = const [],
    this.offerName,
    required this.priority,
  });

  final IdeaKind kind;

  /// What it is about (item id, festival name, weekday…), so the same thing
  /// is not suggested again too soon.
  final String subject;
  final DateTime day;
  final PosterRecipe recipe;
  final IdeaFormat format;

  /// Why we suggest it – English text for tr() with {0}… args.
  final String reasonKey;
  final List<Object> reasonArgs;

  /// Offer to add to billing when it is posted (so results are tracked).
  final String? offerName;
  final int priority;

  String get topic => '${kind.name}:$subject';
  String get id => '${ymd(day)}|$topic';
}

String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// What was posted / skipped before (kept on this device).
class PlannerHistory {
  const PlannerHistory({this.decided = const {}, this.lastByTopic = const {}, this.knownItemIds});

  /// Idea id → 'posted' | 'skipped' (for today's list).
  final Map<String, String> decided;

  /// Topic → last day it was posted or skipped.
  final Map<String, DateTime> lastByTopic;

  /// Menu items already seen; null on the very first day (nothing is "new").
  final Set<String>? knownItemIds;

  bool recentlyUsed(String topic, DateTime day, int days) {
    final last = lastByTopic[topic];
    if (last == null) return false;
    // Today's own decisions are handled by [decided], so the day's list
    // stays the same while the merchant works through it.
    final ago = DateTime(day.year, day.month, day.day).difference(DateTime(last.year, last.month, last.day)).inDays;
    return ago > 0 && ago < days;
  }
}

class DailyPlanner {
  DailyPlanner._();

  /// Ideas for [today], best first. Already decided ones are left out.
  static List<MarketingIdea> plan({
    required DateTime today,
    required SalesInsights insights,
    required MenuData menu,
    required BrandKit brand,
    required String shopName,
    String? reviewUrl,
    PlannerHistory history = const PlannerHistory(),
    int max = 3,
  }) {
    final day = DateTime(today.year, today.month, today.day);
    final lang = brand.lang;
    final w = day.weekday;
    final ideas = <MarketingIdea>[];
    final available = menu.items.where((i) => i.isAvailable).toList();

    PosterRecipe start(PosterTemplate t, {PosterSize size = PosterSize.square, int? theme}) => PosterRecipe.start(
          t,
          lang: lang,
          shopName: shopName,
          hasReviewLink: reviewUrl != null,
        ).copyWith(
          id: '${ymd(day)}-${t.name}',
          size: size,
          theme: theme ?? brand.theme,
          // Every automatic post carries a QR: reviews or Instagram.
          qr: reviewUrl != null ? PosterQr.review : (brand.instagramUrl != null ? PosterQr.link : PosterQr.none),
          link: brand.instagramUrl ?? '',
        );

    void add(MarketingIdea i, {int cooldownDays = 0}) {
      if (cooldownDays > 0 && history.recentlyUsed(i.topic, day, cooldownDays)) return;
      ideas.add(i);
    }

    // 1. Festival today or in the next 2 days (festive colours).
    for (final (f, inDays) in festivalsSoon(day)) {
      add(
        MarketingIdea(
          kind: IdeaKind.festival,
          subject: f.festival.en,
          day: day,
          recipe: start(PosterTemplate.festival, theme: 4).copyWith(title: f.festival.greeting(lang)),
          format: IdeaFormat.post,
          reasonKey: inDays == 0 ? '{0} is today – greet your customers.' : '{0} is in {1} days – greet early, people plan their outings.',
          reasonArgs: inDays == 0 ? [f.festival.en] : [f.festival.en, inDays],
          priority: 100 - inDays,
        ),
        cooldownDays: 5,
      );
    }

    // 2. Today is the slowest weekday: a "today only" offer.
    final qd = insights.quietDay;
    if (qd != null && qd.weekday == w) {
      final name = '${weekdayName(w)} Special';
      add(MarketingIdea(
        kind: IdeaKind.slowDayOffer,
        subject: weekdayName(w),
        day: day,
        recipe: start(PosterTemplate.happyHour).copyWith(
          headline: PosterTexts.line('todayOnly', lang),
          offer: PosterTexts.line('off15', lang),
          detail: everyWeekday(lang, w),
        ),
        format: IdeaFormat.post,
        reasonKey: '{0}s are {1}% slower than your other days. A today-only offer brings people in.',
        reasonArgs: [weekdayName(w), qd.percentBelow],
        offerName: name,
        priority: 85,
      ));
    }

    // 3. A dish added to the menu since we last looked.
    final known = history.knownItemIds;
    if (known != null) {
      final fresh = available.where((i) => !known.contains(i.id)).toList()..sort((a, b) => a.name.compareTo(b.name));
      if (fresh.isNotEmpty) {
        add(
          MarketingIdea(
            kind: IdeaKind.newItem,
            subject: fresh.first.id,
            day: day,
            recipe: start(PosterTemplate.newItem).withItems([fresh.first]),
            format: IdeaFormat.post,
            reasonKey: '{0} is new on your menu. Announce it while it is new.',
            reasonArgs: [fresh.first.name],
            priority: 80,
          ),
          cooldownDays: 30,
        );
      }
    }

    // 4. Friday / Saturday: the pair people already order together.
    final tg = insights.together;
    if (tg != null && (w == DateTime.friday || w == DateTime.saturday)) {
      double low(MenuItem m) => m.variants.isEmpty ? 0 : m.variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);
      final price = comboPrice(low(tg.a) + low(tg.b));
      add(
        MarketingIdea(
          kind: IdeaKind.weekendCombo,
          subject: '${tg.a.id}+${tg.b.id}',
          day: day,
          recipe: start(PosterTemplate.combo).withItems([tg.a, tg.b], price: price).copyWith(headline: PosterTexts.line('weekendCombo', lang)),
          format: IdeaFormat.post,
          reasonKey: '{0} and {1} are ordered together on {2} bills. A weekend combo sells more of both.',
          reasonArgs: [tg.a.name, tg.b.name, tg.orders],
          offerName: _cut('Combo: ${tg.a.name} + ${tg.b.name}'),
          priority: 75,
        ),
        cooldownDays: 6,
      );
    }

    // 5. Rising item.
    final rs = insights.rising;
    if (rs != null) {
      add(
        MarketingIdea(
          kind: IdeaKind.trending,
          subject: rs.item.id,
          day: day,
          recipe: start(PosterTemplate.special)
              .withItems([rs.item]).copyWith(headline: PosterTexts.line('trending', lang), detail: PosterTexts.line('everyoneOrdering', lang)),
          format: IdeaFormat.post,
          reasonKey: '{0} is taking off: {1} sold this week. Ride the trend.',
          reasonArgs: [rs.item.name, rs.qty],
          priority: 70,
        ),
        cooldownDays: 7,
      );
    }

    // 6. Monday & Thursday: remind about the happy hour at the quiet time.
    final qs = insights.quietSlot;
    if (qs != null && (w == DateTime.monday || w == DateTime.thursday)) {
      add(
        MarketingIdea(
          kind: IdeaKind.happyHour,
          subject: '${qs.startHour}',
          day: day,
          recipe: start(PosterTemplate.happyHour).copyWith(detail: everyDayAt(lang, hourRange(qs.startHour))),
          format: IdeaFormat.post,
          reasonKey: '{0} is your quietest time ({1}% fewer orders). A happy hour fills it.',
          reasonArgs: [hourRange(qs.startHour), qs.percentBelow],
          offerName: 'Happy Hour',
          priority: 65,
        ),
        cooldownDays: 3,
      );
    }

    // 7. Wednesday: give a slow dish a push.
    if (w == DateTime.wednesday && insights.slow.isNotEmpty) {
      final it = insights.slow.first.item;
      add(
        MarketingIdea(
          kind: IdeaKind.chefsPick,
          subject: it.id,
          day: day,
          recipe: start(PosterTemplate.special).withItems([it]).copyWith(headline: PosterTexts.line('chefsPick', lang), detail: PosterTexts.line('mustTry', lang)),
          format: IdeaFormat.post,
          reasonKey: '{0} hardly sells. A "chef\'s pick" post gives it a fair chance before you drop it.',
          reasonArgs: [it.name],
          priority: 55,
        ),
        cooldownDays: 14,
      );
    }

    // 8. Every day: a dish-of-the-day reel, rotating the best sellers
    //    (or the menu, for a new cafe). Reels reach the most new people.
    final pool = insights.topItems.map((s) => s.item).where((i) => i.isAvailable).toList();
    final candidates = pool.isNotEmpty
        ? pool
        : ([...available]..sort((a, b) => (b.imageUrl != null ? 1 : 0) - (a.imageUrl != null ? 1 : 0) != 0 ? (b.imageUrl != null ? 1 : 0) - (a.imageUrl != null ? 1 : 0) : a.name.compareTo(b.name)));
    if (candidates.isNotEmpty) {
      final dayIndex = day.difference(DateTime(day.year)).inDays;
      for (var k = 0; k < candidates.length; k++) {
        final it = candidates[(dayIndex + k) % candidates.length];
        if (history.recentlyUsed('${IdeaKind.dishOfDay.name}:${it.id}', day, 6) && k < candidates.length - 1) continue;
        add(MarketingIdea(
          kind: IdeaKind.dishOfDay,
          subject: it.id,
          day: day,
          recipe: start(PosterTemplate.special, size: PosterSize.story)
              .withItems([it]).copyWith(headline: PosterTexts.line('dishOfDay', lang), detail: PosterTexts.line('mustTry', lang)),
          format: IdeaFormat.reel,
          reasonKey: pool.isNotEmpty ? 'One of your best sellers. A short reel every day keeps you in front of new customers.' : 'A short reel every day keeps you in front of new customers.',
          priority: 50,
        ));
        break;
      }
    }

    // 9. Sunday: thank customers and ask for reviews.
    if (w == DateTime.sunday && reviewUrl != null) {
      add(
        MarketingIdea(
          kind: IdeaKind.thankYou,
          subject: 'week',
          day: day,
          recipe: start(PosterTemplate.reviewUs).copyWith(headline: PosterTexts.line('thankYou', lang), detail: PosterTexts.line('thankReview', lang)),
          format: IdeaFormat.post,
          reasonKey: 'More Google reviews bring more walk-ins. Sunday is when people have time to write one.',
          priority: 45,
        ),
        cooldownDays: 6,
      );
    }

    // 10. Monday: a printed flyer of this week's specials for the counter.
    if (w == DateTime.monday) {
      final items = (pool.isNotEmpty ? pool : available).take(4).toList();
      if (items.length >= 2) {
        add(
          MarketingIdea(
            kind: IdeaKind.weeklyFlyer,
            subject: 'week',
            day: day,
            recipe: start(PosterTemplate.dailyFlyer).withItems(items),
            format: IdeaFormat.flyer,
            reasonKey: 'A fresh flyer on the counter makes customers add one more dish.',
            priority: 40,
          ),
          cooldownDays: 6,
        );
      }
    }

    // A good daily rhythm is 1–3 posts: the top ones only.
    ideas.sort((a, b) => b.priority.compareTo(a.priority));
    return ideas.take(max).where((i) => !history.decided.containsKey(i.id)).toList();
  }

  static String _cut(String s) => s.length <= 40 ? s : '${s.substring(0, 39)}…';
}
