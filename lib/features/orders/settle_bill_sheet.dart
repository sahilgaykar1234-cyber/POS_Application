import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart' show formatPrice;
import '../pos/print_helper.dart';
import '../settings/business_settings.dart';
import 'bill.dart';
import '../receipt/bill_view.dart';
import 'discount_sheet.dart';
import 'order_model.dart';
import 'order_service.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Checkout: payment method, cash received / change, then "Mark paid" or
/// "Paid & free table" (shows the receipt). The discount is not part of the
/// payment: it is managed on the order (discount_sheet.dart) and only shown
/// here, with a shortcut to change it.
Future<void> showSettleBillSheet(BuildContext context, PosOrder order, BusinessSettings settings) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _SettleSheet(order: order, settings: settings, parentContext: context),
  );
}

class _SettleSheet extends StatefulWidget {
  const _SettleSheet({required this.order, required this.settings, required this.parentContext});
  final PosOrder order;
  final BusinessSettings settings;
  final BuildContext parentContext;

  @override
  State<_SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<_SettleSheet> {
  /// The order as last saved (the discount can be changed from here).
  late PosOrder _order = widget.order;
  late PaymentMethod _method = methodFromStatus(widget.order.paymentStatus) ?? PaymentMethod.cash;
  final _cash = TextEditingController();
  bool _busy = false;

  /// Grow: offer that brought this bill ('' = none) and WhatsApp consent.
  late String _offer = (widget.order.data['offerName'] ?? '').toString();
  late bool _optIn = widget.order.data['marketingOptIn'] == true;
  bool get _hasPhone => widget.order.customerPhone.trim().isNotEmpty;

  @override
  void dispose() {
    _cash.dispose();
    super.dispose();
  }

  double get _gstPct => ((_order.data['gstPercentage'] ?? 5) as num).toDouble();
  DiscountType get _dType => Bill.parseType(_order.data['discountType']);
  double get _dValue => ((_order.data['discountValue'] ?? 0) as num).toDouble();

  Bill get _bill => Bill.compute(
        items: _order.items,
        gstEnabled: _order.hasGst,
        gstPercent: _gstPct,
        discountType: _dType,
        discountValue: _dValue,
      );

  Future<void> _editDiscount() async {
    final saved = await showDiscountSheet(context, _order);
    if (saved != null && mounted) setState(() => _order = saved);
  }

  double? get _cashReceived => double.tryParse(_cash.text.trim());

  Map<String, dynamic> _draftWithDiscount() {
    final b = _bill;
    return {
      ..._order.data,
      'subtotal': b.subtotal,
      'totalPrice': b.total,
      'discountGiven': b.discount,
      'paymentStatus': _method.status,
    };
  }

  Future<void> _settle({required bool complete}) async {
    final b = _bill;
    if (_method == PaymentMethod.cash && _cashReceived != null && _cashReceived! < b.total) {
      return showError(context, tr('Cash received is less than the total.'));
    }
    setState(() => _busy = true);
    try {
      final data = await OrderService.instance.settle(
        order: _order,
        method: _method,
        cashReceived: _cashReceived,
        complete: complete,
        assignBillNumber: widget.settings.autoGenBillNumber,
        offerName: _offer,
        marketingOptIn: _hasPhone && _optIn,
      );
      if (!mounted) return;
      final parent = widget.parentContext;
      Navigator.pop(context);
      // Payment is saved: show the confirmation with the receipt.
      if (parent.mounted) {
        await showBill(parent, order: data, orderId: widget.order.id, settings: widget.settings.receiptSettings, mode: BillMode.paymentSuccess);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, tr('Could not save the payment. Please check your connection.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = _bill;
    final change = (_cashReceived ?? 0) - b.total;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(_order.isPaid ? tr('Change payment') : tr('Settle bill'), style: context.text.headlineSmall)),
                Text(_order.billNo, style: TextStyle(color: p.inkSubtle, fontWeight: FontWeight.w600)),
              ],
            ),
            Text(_order.displayName, style: TextStyle(color: p.inkSubtle)),
            const SizedBox(height: Space.lg),

            // Items summary
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.cardR),
              child: Column(
                children: [
                  for (final it in _order.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(width: 28, child: Text('${it['qty'] ?? 1}×', style: TextStyle(color: p.inkSubtle, fontWeight: FontWeight.w600))),
                          Expanded(
                            child: Text(
                              '${it['name']}${(it['size'] ?? 'Standard') != 'Standard' ? ' (${it['size']})' : ''}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Text(
                            Fmt.money(((it['price'] ?? 0) as num) * ((it['qty'] ?? 1) as num)),
                            style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.lg),

            // Grow: which offer brought this bill.
            if (widget.settings.growOffers.isNotEmpty || _offer.isNotEmpty) ...[
              Text(tr('Offer used'), style: context.text.titleSmall),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  ChoiceChip(label: Text(tr('None')), selected: _offer.isEmpty, onSelected: (_) => setState(() => _offer = '')),
                  for (final o in {...widget.settings.growOffers, if (_offer.isNotEmpty) _offer})
                    ChoiceChip(key: Key('offer-$o'), label: Text(o), selected: _offer == o, onSelected: (_) => setState(() => _offer = o)),
                ],
              ),
              const SizedBox(height: Space.lg),
            ],

            // Grow: consent for offers on WhatsApp (asked, never assumed).
            if (_hasPhone) ...[
              CheckboxListTile(
                key: const Key('marketing-opt-in'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _optIn,
                onChanged: (v) => setState(() => _optIn = v ?? false),
                title: Text(tr('Customer agrees to get offers on WhatsApp')),
                subtitle: Text(tr('Ask first. They can say STOP any time.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
              ),
              const SizedBox(height: Space.sm),
            ],

            // Payment method
            Text(tr('Payment method'), style: context.text.titleSmall),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                for (final m in PaymentMethod.values) ...[
                  Expanded(
                    child: _MethodButton(
                      method: m,
                      selected: _method == m,
                      onTap: () => setState(() => _method = m),
                    ),
                  ),
                  if (m != PaymentMethod.values.last) const SizedBox(width: Space.sm),
                ],
              ],
            ),
            if (_method == PaymentMethod.cash) ...[
              const SizedBox(height: Space.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cash,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: InputDecoration(labelText: tr('Cash received'), prefixText: '₹ '),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: Space.md),
                      decoration: BoxDecoration(
                        color: _cashReceived == null ? p.surfaceAlt : (change >= 0 ? p.successTint : p.dangerTint),
                        borderRadius: Radii.controlR,
                      ),
                      child: Row(
                        children: [
                          Text(tr('Change'), style: TextStyle(color: p.inkSubtle, fontSize: 13)),
                          const Spacer(),
                          Text(
                            _cashReceived == null ? '—' : (change >= 0 ? Fmt.money(change) : tr('Short {0}', [Fmt.money(-change)])),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: _cashReceived == null ? p.inkSubtle : (change >= 0 ? p.success : p.danger),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final note in _quickCash(b.total))
                    ActionChip(label: Text('₹$note'), onPressed: () => setState(() => _cash.text = '$note')),
                ],
              ),
            ],
            const SizedBox(height: Space.lg),

            // Totals
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: Radii.cardR),
              child: Column(
                children: [
                  _row(tr('Subtotal'), Fmt.money(b.subtotal)),
                  // The discount belongs to the order: shown here, changed in
                  // its own sheet (also reachable from the order).
                  InkWell(
                    key: const Key('settle-discount'),
                    borderRadius: Radii.controlR,
                    onTap: _busy ? null : _editDiscount,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Text(
                            b.discount > 0
                                ? (_dType == DiscountType.percent ? tr('Discount ({0}%)', [formatPrice(_dValue)]) : tr('Discount'))
                                : tr('Add discount'),
                            style: TextStyle(color: b.discount > 0 ? p.success : p.primaryHover, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: Space.xs),
                          Icon(b.discount > 0 ? Icons.edit_outlined : Icons.local_offer_outlined, size: 14, color: b.discount > 0 ? p.success : p.primaryHover),
                          const Spacer(),
                          if (b.discount > 0)
                            Text('− ${Fmt.money(b.discount)}', style: TextStyle(color: p.success, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
                        ],
                      ),
                    ),
                  ),
                  if (b.gstEnabled) _row(tr('GST {0}%', [formatPrice(b.gstPercent)]), '₹${b.gst.toStringAsFixed(2)}'),
                  const Divider(height: Space.lg),
                  Row(
                    children: [
                      Text(tr('Grand total'), style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      MoneyText(b.total, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => printBill(context, order: _draftWithDiscount(), settings: widget.settings.receiptSettings, orderId: widget.order.id),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: Text(tr('Print')),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _settle(complete: false),
                    child: Text(tr('Mark paid')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.success, foregroundColor: context.onStatusFill),
                onPressed: _busy ? null : () => _settle(complete: true),
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_circle_outline),
                label: Text(widget.order.isTakeaway && widget.order.tableNo.isEmpty ? tr('Paid & hand over') : tr('Paid & free table'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String l, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Text(l, style: TextStyle(color: color ?? context.palette.inkMuted)),
            const Spacer(),
            Text(v, style: TextStyle(color: color ?? context.palette.inkMuted, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );

  /// Exact amount and the next round notes above it.
  static List<int> _quickCash(double total) {
    final exact = total.ceil();
    final out = <int>{exact};
    for (final step in [50, 100, 500, 2000]) {
      final v = ((exact + step - 1) ~/ step) * step;
      if (v >= exact) out.add(v);
    }
    return out.toList()..sort();
  }
}

class _MethodButton extends StatelessWidget {
  const _MethodButton({required this.method, required this.selected, required this.onTap});
  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = switch (method) {
      PaymentMethod.cash => Icons.payments_outlined,
      PaymentMethod.upi => Icons.qr_code_2_rounded,
      PaymentMethod.card => Icons.credit_card_rounded,
    };
    return Material(
      color: selected ? p.primaryTint : p.surface,
      shape: RoundedRectangleBorder(borderRadius: Radii.controlR, side: BorderSide(color: selected ? p.primary : p.borderStrong, width: selected ? 2 : 1)),
      child: InkWell(
        borderRadius: Radii.controlR,
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: selected ? p.primary : p.inkSubtle),
              Text(tr(method.label), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: selected ? p.primaryHover : p.inkMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
