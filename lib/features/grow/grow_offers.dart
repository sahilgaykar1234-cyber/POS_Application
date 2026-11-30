import '../orders/order_model.dart';

/// Grow › Offers: the cafe's offer names (kept in the existing business
/// settings document) and how many bills each one brought, worked out from
/// the orders already loaded (each bill stores `offerName` when staff picked
/// an offer at billing). Pure (unit-tested).

const int kMaxOffers = 10;
const int kMaxOfferNameLength = 40;

/// Clean list of offer names: trimmed, no blanks or duplicates, at most
/// [kMaxOffers], each at most [kMaxOfferNameLength] characters.
List<String> offerNamesOf(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  for (final v in raw) {
    var s = (v ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.length > kMaxOfferNameLength) s = s.substring(0, kMaxOfferNameLength).trimRight();
    if (s.isEmpty || out.any((e) => e.toLowerCase() == s.toLowerCase())) continue;
    out.add(s);
    if (out.length == kMaxOffers) break;
  }
  return out;
}

class OfferResult {
  const OfferResult(this.name, this.bills, this.sales, this.discount);
  final String name;
  final int bills;
  final double sales;
  final double discount;
  double get avgBill => bills == 0 ? 0 : sales / bills;
}

class OfferReport {
  const OfferReport({required this.since, required this.results, required this.otherBills, required this.otherSales});

  /// Oldest bill looked at.
  final DateTime? since;

  /// One per offer that has bills, most bills first.
  final List<OfferResult> results;

  /// Bills without an offer (to compare the average bill).
  final int otherBills;
  final double otherSales;
  double get otherAvgBill => otherBills == 0 ? 0 : otherSales / otherBills;

  static OfferReport compute(Iterable<PosOrder> orders) {
    final by = <String, OfferResult>{};
    var otherBills = 0;
    var otherSales = 0.0;
    DateTime? since;
    for (final o in orders) {
      if (o.isCancelled || !o.isPaid) continue;
      final at = o.createdAt;
      if (at != null && (since == null || at.isBefore(since))) since = at;
      final name = (o.data['offerName'] ?? '').toString().trim();
      if (name.isEmpty) {
        otherBills++;
        otherSales += o.totalPrice;
        continue;
      }
      final cur = by[name];
      by[name] = OfferResult(name, (cur?.bills ?? 0) + 1, (cur?.sales ?? 0) + o.totalPrice, (cur?.discount ?? 0) + o.discount);
    }
    final list = by.values.toList()..sort((a, b) => b.bills != a.bills ? b.bills.compareTo(a.bills) : a.name.compareTo(b.name));
    return OfferReport(since: since, results: list, otherBills: otherBills, otherSales: otherSales);
  }
}
