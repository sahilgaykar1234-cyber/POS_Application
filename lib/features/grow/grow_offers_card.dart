import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../orders/order_model.dart';
import '../settings/business_settings.dart';
import 'grow_offers.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Grow › Offers: the offers staff can pick at billing, and what each one
/// brought (from the orders already loaded – no extra reads).
class GrowOffersCard extends StatefulWidget {
  const GrowOffersCard({super.key, required this.settings, required this.loaded, required this.orders, required this.save});
  final BusinessSettings settings;
  final bool loaded;
  final List<PosOrder>? orders;
  final Future<void> Function(Map<String, dynamic> fields) save;

  @override
  State<GrowOffersCard> createState() => _GrowOffersCardState();
}

class _GrowOffersCardState extends State<GrowOffersCard> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _write(List<String> list) async {
    setState(() => _busy = true);
    try {
      await widget.save({'growOffers': offerNamesOf(list)});
    } catch (_) {
      if (mounted) showError(context, tr('Could not save. Please check your connection.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    final cur = widget.settings.growOffers;
    if (cur.length >= kMaxOffers) return showError(context, tr('Up to {0} offers. Remove one first.', [kMaxOffers]));
    if (cur.any((e) => e.toLowerCase() == n.toLowerCase())) return showError(context, tr('This offer is already in the list.'));
    _name.clear();
    await _write([...cur, n]);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final offers = widget.settings.growOffers;
    final report = widget.orders == null ? null : OfferReport.compute(widget.orders!);
    return SectionCard(
      title: tr('Offers and their results'),
      subtitle: tr('Staff pick the offer when settling the bill. You see how many bills each one brought.'),
      icon: Icons.local_offer_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              for (final o in offers)
                InputChip(label: Text(o), onDeleted: _busy ? null : () => _write([...offers]..remove(o)), deleteButtonTooltipMessage: tr('Remove')),
              if (offers.isEmpty) Text(tr('No offers yet. Add the ones you run, e.g. "Happy Hour".'), style: TextStyle(color: p.inkMuted)),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('offer-name'),
                  controller: _name,
                  maxLength: kMaxOfferNameLength,
                  decoration: InputDecoration(labelText: tr('New offer name'), hintText: tr('e.g. Happy Hour'), counterText: ''),
                  onSubmitted: (_) => _add(),
                ),
              ),
              const SizedBox(width: Space.sm),
              FilledButton.tonal(key: const Key('offer-add'), onPressed: _busy || !widget.loaded ? null : _add, child: Text(tr('Add'))),
            ],
          ),
          if (report != null && report.results.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            Text(
              report.since == null ? tr('Results') : tr('Results since {0}', [Fmt.date(report.since!)]),
              style: context.text.titleSmall,
            ),
            const SizedBox(height: Space.sm),
            for (final r in report.results)
              Padding(
                key: Key('offer-result-${r.name}'),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                    Flexible(
                      child: Text(
                        tr('{0} bills · {1} · avg {2}', [r.bills, Fmt.money(r.sales.round()), Fmt.money(r.avgBill.round())]),
                        textAlign: TextAlign.right,
                        style: TextStyle(color: p.inkMuted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            if (report.otherBills > 0)
              Text(
                tr('Bills without an offer: average {0}', [Fmt.money(report.otherAvgBill.round())]),
                style: TextStyle(color: p.inkSubtle, fontSize: 12),
              ),
          ],
        ],
      ),
    );
  }
}
