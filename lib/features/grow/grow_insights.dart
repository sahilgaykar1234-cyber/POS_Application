import '../menu/menu_models.dart';
import '../orders/order_model.dart';
import 'poster_models.dart';

/// Grow › Insights: worked out on this device from orders the POS has
/// already loaded (the daily screens' "since the 1st of last month" list),
/// so they cost no extra Firebase reads and nothing is written anywhere.
/// Pure (unit-tested).

/// Days the insights look back.
const int kInsightDays = 28;

/// Fewer non-cancelled orders than this in [kInsightDays] → "not enough
/// sales yet" (patterns would be noise).
const int kMinOrdersForInsights = 20;

class ItemStat {
  const ItemStat(this.item, this.qty, [this.prevQty = 0]);
  final MenuItem item;
  final int qty;

  /// Quantity in the 7 days before (only for "rising").
  final int prevQty;
}

class ItemPair {
  const ItemPair(this.a, this.b, this.orders);
  final MenuItem a;
  final MenuItem b;

  /// Bills that had both.
  final int orders;
}

class QuietSlot {
  const QuietSlot(this.startHour, this.percentBelow);

  /// Two-hour slot [startHour, startHour + 2).
  final int startHour;

  /// How much quieter than an average two hours of opening time (0–100).
  final int percentBelow;
}

class QuietDay {
  const QuietDay(this.weekday, this.percentBelow);

  /// DateTime.monday … DateTime.sunday.
  final int weekday;
  final int percentBelow;
}

class SalesInsights {
  const SalesInsights({
    required this.ordersInWindow,
    required this.orders7,
    required this.ordersPrev7,
    required this.sales7,
    required this.salesPrev7,
    this.bestSeller,
    this.rising,
    this.slow = const [],
    this.together,
    this.quietSlot,
    this.quietDay,
    this.topItems = const [],
  });

  /// Best sellers of the 4 weeks, most sold first (up to 7), even when
  /// there are too few bills for patterns.
  final List<ItemStat> topItems;

  final int ordersInWindow;
  final int orders7;
  final int ordersPrev7;
  final double sales7;
  final double salesPrev7;
  final ItemStat? bestSeller;
  final ItemStat? rising;
  final List<ItemStat> slow;
  final ItemPair? together;
  final QuietSlot? quietSlot;
  final QuietDay? quietDay;

  bool get enoughData => ordersInWindow >= kMinOrdersForInsights;
  double get avgBill7 => orders7 == 0 ? 0 : sales7 / orders7;
  double get avgBillPrev7 => ordersPrev7 == 0 ? 0 : salesPrev7 / ordersPrev7;

  /// Percent change, null when there is nothing to compare with.
  static int? change(num now, num before) => before <= 0 ? null : (((now - before) / before) * 100).round();

  static SalesInsights compute(Iterable<PosOrder> orders, MenuData menu, {DateTime? now}) {
    final end = now ?? DateTime.now();
    final from28 = end.subtract(const Duration(days: kInsightDays));
    final from7 = end.subtract(const Duration(days: 7));
    final from14 = end.subtract(const Duration(days: 14));

    final window = orders.where((o) => !o.isCancelled && o.createdAt != null && !o.createdAt!.isBefore(from28) && !o.createdAt!.isAfter(end)).toList();
    final last7 = window.where((o) => !o.createdAt!.isBefore(from7)).toList();
    final prev7 = window.where((o) => o.createdAt!.isBefore(from7) && !o.createdAt!.isBefore(from14)).toList();
    double sales(List<PosOrder> l) => l.fold(0.0, (s, o) => s + o.totalPrice);

    final base = SalesInsights(
      ordersInWindow: window.length,
      orders7: last7.length,
      ordersPrev7: prev7.length,
      sales7: sales(last7),
      salesPrev7: sales(prev7),
    );
    final match = MenuMatcher(menu);
    final qty28 = <String, int>{}, qty7 = <String, int>{}, qtyPrev7 = <String, int>{};
    final pairs = <String, int>{};
    for (final o in window) {
      final inOrder = <String>{};
      for (final line in o.items) {
        if (line['custom'] == true) continue;
        final item = match.of((line['name'] ?? '').toString());
        if (item == null) continue;
        final q = ((line['qty'] ?? 1) as num).toInt();
        qty28[item.id] = (qty28[item.id] ?? 0) + q;
        if (!o.createdAt!.isBefore(from7)) qty7[item.id] = (qty7[item.id] ?? 0) + q;
        if (o.createdAt!.isBefore(from7) && !o.createdAt!.isBefore(from14)) qtyPrev7[item.id] = (qtyPrev7[item.id] ?? 0) + q;
        inOrder.add(item.id);
      }
      final ids = inOrder.toList()..sort();
      for (var i = 0; i < ids.length; i++) {
        for (var j = i + 1; j < ids.length; j++) {
          final k = '${ids[i]}|${ids[j]}';
          pairs[k] = (pairs[k] ?? 0) + 1;
        }
      }
    }

    final top = (qty28.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : match.byId[a.key]!.name.compareTo(match.byId[b.key]!.name)))
        .take(7)
        .map((e) => ItemStat(match.byId[e.key]!, e.value))
        .toList();
    if (!base.enoughData) {
      return SalesInsights(
        ordersInWindow: base.ordersInWindow,
        orders7: base.orders7,
        ordersPrev7: base.ordersPrev7,
        sales7: base.sales7,
        salesPrev7: base.salesPrev7,
        topItems: top,
      );
    }

    // Best seller (4 weeks).
    ItemStat? best;
    for (final e in qty28.entries) {
      if (best == null || e.value > best.qty || (e.value == best.qty && match.byId[e.key]!.name.compareTo(best.item.name) < 0)) {
        best = ItemStat(match.byId[e.key]!, e.value);
      }
    }

    // Rising: biggest growth this week, at least 5 sold and +30 %.
    ItemStat? rising;
    for (final e in qty7.entries) {
      final before = qtyPrev7[e.key] ?? 0;
      if (e.value < 5 || e.value < before * 1.3 || e.value - before < 3) continue;
      if (e.key == best?.item.id && before > 0 && e.value < before * 1.5) continue;
      if (rising == null || e.value - before > rising.qty - rising.prevQty) rising = ItemStat(match.byId[e.key]!, e.value, before);
    }

    // Slow: on the menu and available, sold at most once in 4 weeks.
    final slow = window.length < 40
        ? <ItemStat>[]
        : (menu.items.where((i) => i.isAvailable && (qty28[i.id] ?? 0) <= 1).map((i) => ItemStat(i, qty28[i.id] ?? 0)).toList()
              ..sort((a, b) => a.qty != b.qty ? a.qty.compareTo(b.qty) : a.item.name.compareTo(b.item.name)))
            .take(3)
            .toList();

    // Ordered together on at least 3 bills (and at least 5 % of bills).
    ItemPair? together;
    for (final e in pairs.entries) {
      if (e.value < 3 || e.value < window.length * 0.05) continue;
      if (together == null || e.value > together.orders) {
        final ids = e.key.split('|');
        together = ItemPair(match.byId[ids[0]]!, match.byId[ids[1]]!, e.value);
      }
    }

    return SalesInsights(
      ordersInWindow: base.ordersInWindow,
      orders7: base.orders7,
      ordersPrev7: base.ordersPrev7,
      sales7: base.sales7,
      salesPrev7: base.salesPrev7,
      bestSeller: best,
      rising: rising,
      slow: slow,
      together: together,
      quietSlot: _quietSlot(window),
      quietDay: _quietDay(window, from28, end),
      topItems: top,
    );
  }

  /// The quietest two opening hours, if at least 30 % below average.
  static QuietSlot? _quietSlot(List<PosOrder> window) {
    final perHour = List<int>.filled(24, 0);
    for (final o in window) {
      perHour[o.createdAt!.hour]++;
    }
    // An hour counts as "open" when it had orders on most days' worth.
    final peak = perHour.reduce((a, b) => a > b ? a : b);
    final open = [for (var h = 0; h < 24; h++) perHour[h] >= 3 && perHour[h] >= peak * 0.08];
    final slots = <int>[for (var h = 0; h < 23; h++) if (open[h] && open[h + 1]) h];
    if (slots.length < 3) return null;
    final sums = {for (final h in slots) h: perHour[h] + perHour[h + 1]};
    final avg = sums.values.reduce((a, b) => a + b) / sums.length;
    final quietest = slots.reduce((a, b) => sums[b]! < sums[a]! ? b : a);
    final below = ((1 - sums[quietest]! / avg) * 100).round();
    return below >= 30 ? QuietSlot(quietest, below) : null;
  }

  /// The quietest weekday, if at least 25 % below average.
  static QuietDay? _quietDay(List<PosOrder> window, DateTime from, DateTime to) {
    final perDay = List<int>.filled(8, 0);
    for (final o in window) {
      perDay[o.createdAt!.weekday]++;
    }
    // How many of each weekday the window had (normally 4).
    final days = List<int>.filled(8, 0);
    for (var d = DateTime(from.year, from.month, from.day + 1); !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      days[d.weekday]++;
    }
    final avgPer = [for (var w = 1; w <= 7; w++) days[w] == 0 ? 0.0 : perDay[w] / days[w]];
    final mean = avgPer.reduce((a, b) => a + b) / 7;
    if (mean <= 0) return null;
    var low = 0;
    for (var i = 1; i < 7; i++) {
      if (avgPer[i] < avgPer[low]) low = i;
    }
    final below = ((1 - avgPer[low] / mean) * 100).round();
    return below >= 25 ? QuietDay(low + 1, below) : null;
  }
}

/// Finds the menu item a bill line came from. Bills store the name only;
/// add-ons are folded into it ("Margherita + Cheese burst").
class MenuMatcher {
  MenuMatcher(MenuData menu)
      : byId = {for (final i in menu.items) i.id: i},
        _byName = {for (final i in menu.items) i.name.trim().toLowerCase(): i},
        _longestFirst = [...menu.items]..sort((a, b) => b.name.length.compareTo(a.name.length));

  final Map<String, MenuItem> byId;
  final Map<String, MenuItem> _byName;
  final List<MenuItem> _longestFirst;
  final Map<String, MenuItem?> _cache = {};

  MenuItem? of(String lineName) => _cache.putIfAbsent(lineName, () {
        final n = lineName.trim().toLowerCase();
        if (n.isEmpty) return null;
        final exact = _byName[n];
        if (exact != null) return exact;
        for (final i in _longestFirst) {
          final m = i.name.trim().toLowerCase();
          if (m.isNotEmpty && n.startsWith('$m + ')) return i;
        }
        return null;
      });
}

/// "3 PM – 5 PM"
String hourRange(int start, [int hours = 2]) {
  String h(int x) {
    final v = x % 24;
    final n = v % 12 == 0 ? 12 : v % 12;
    return '$n ${v < 12 ? 'AM' : 'PM'}';
  }

  return '${h(start)} – ${h(start + hours)}';
}

const _weekdays = {
  PosterLang.en: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
  PosterLang.hi: ['सोमवार', 'मंगलवार', 'बुधवार', 'गुरुवार', 'शुक्रवार', 'शनिवार', 'रविवार'],
  PosterLang.gu: ['સોમવાર', 'મંગળવાર', 'બુધવાર', 'ગુરુવાર', 'શુક્રવાર', 'શનિવાર', 'રવિવાર'],
  PosterLang.mr: ['सोमवार', 'मंगळवार', 'बुधवार', 'गुरुवार', 'शुक्रवार', 'शनिवार', 'रविवार'],
};

/// English weekday name (DateTime.monday = 1).
String weekdayName(int weekday) => _weekdays[PosterLang.en]![(weekday - 1) % 7];

/// Poster text: "Every day, 3 PM – 5 PM" in the poster's language.
String everyDayAt(PosterLang l, String range) => switch (l) {
      PosterLang.en => 'Every day, $range',
      PosterLang.hi => 'रोज़ $range',
      PosterLang.gu => 'દરરોજ $range',
      PosterLang.mr => 'दररोज $range',
    };

/// Poster text: "Every Tuesday" in the poster's language.
String everyWeekday(PosterLang l, int weekday) {
  final d = _weekdays[l]![(weekday - 1) % 7];
  return switch (l) { PosterLang.en => 'Every $d', PosterLang.hi => 'हर $d', PosterLang.gu => 'દર $dે', PosterLang.mr => 'दर $dी' };
}

/// A suggested combo price: about 10 % off, ending in 9 (₹280 → ₹249).
double comboPrice(double sum) {
  final p = (sum * 0.9).floor();
  if (p < 20) return p.toDouble();
  return ((p ~/ 10) * 10 - 1).toDouble();
}
