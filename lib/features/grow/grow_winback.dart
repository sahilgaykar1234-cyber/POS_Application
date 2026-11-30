import '../orders/order_model.dart';

/// Grow › Win back regulars: customers who agreed to get offers on WhatsApp
/// (a ticked box at billing → `marketingOptIn: true` on that bill), came at
/// least twice, and haven't been back for a while. Pure (unit-tested).

class Regular {
  const Regular({required this.phone, required this.name, required this.visits, required this.lastVisit, required this.spent});
  final String phone;
  final String name;
  final int visits;
  final DateTime lastVisit;
  final double spent;

  int daysAway(DateTime now) => now.difference(lastVisit).inDays;
}

/// [optedIn]: bills with consent (one cheap query, only when the manager
/// opens the list). [recent]: bills already loaded for the daily screens,
/// so a customer who came back without ticking the box is not "away".
List<Regular> lapsedRegulars({
  required Iterable<PosOrder> optedIn,
  required Iterable<PosOrder> recent,
  required DateTime now,
  int awayDays = 21,
  int minVisits = 2,
}) {
  String key(PosOrder o) => o.customerPhone.replaceAll(RegExp(r'\D'), '');
  final consent = <String>{};
  for (final o in optedIn) {
    if (o.data['marketingOptIn'] == true && key(o).length >= 10) consent.add(key(o));
  }
  // Explicit "stop" on any bill wins.
  for (final o in [...optedIn, ...recent]) {
    if (o.data['marketingOptIn'] == false) consent.remove(key(o));
  }

  final seen = <String>{};
  final visits = <String, int>{};
  final last = <String, DateTime>{};
  final names = <String, String>{};
  final spent = <String, double>{};
  for (final o in [...optedIn, ...recent]) {
    final k = key(o);
    if (!consent.contains(k) || o.isCancelled || o.createdAt == null || !seen.add(o.id)) continue;
    visits[k] = (visits[k] ?? 0) + 1;
    spent[k] = (spent[k] ?? 0) + o.totalPrice;
    if (last[k] == null || o.createdAt!.isAfter(last[k]!)) {
      last[k] = o.createdAt!;
      final n = o.customerName.replaceAll(RegExp(r'\s*\((Table|Token)[^)]*\)', caseSensitive: false), '').trim();
      if (n.isNotEmpty && !RegExp(r'^(guest|walk-in|walk-in guest)$', caseSensitive: false).hasMatch(n)) names[k] = n;
    }
  }
  final out = [
    for (final k in visits.keys)
      if (visits[k]! >= minVisits && now.difference(last[k]!).inDays >= awayDays)
        Regular(phone: k, name: names[k] ?? '', visits: visits[k]!, lastVisit: last[k]!, spent: spent[k]!),
  ]..sort((a, b) => b.visits != a.visits ? b.visits.compareTo(a.visits) : a.lastVisit.compareTo(b.lastVisit));
  return out;
}

/// The WhatsApp message: [template] with {name} and {shop}, plus how to stop.
String winBackMessage(String template, {required String name, required String shop}) {
  final first = name.trim().split(RegExp(r'\s+')).first;
  var t = template.replaceAll('{name}', first).replaceAll('{shop}', shop.trim());
  t = t.replaceAll(RegExp(r'Hi\s+,'), 'Hi,').replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
  return '$t\n\nReply STOP if you don\'t want these messages.';
}

const kDefaultWinBackTemplate = 'Hi {name}, we miss you at {shop}! Come back this week – show this message for 10% off your next bill. See you soon!';
