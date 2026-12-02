import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart' show formatPrice;
import '../pos/pos_screen.dart';
import '../pos/print_helper.dart';
import '../settings/business_settings.dart';
import '../receipt/bill_view.dart';
import 'bill.dart';
import 'custom_item_dialog.dart';
import 'customer_edit_sheet.dart';
import 'discount_sheet.dart';
import 'order_model.dart';
import 'order_service.dart';
import 'settle_bill_sheet.dart';
import 'void_bill_dialog.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Everything you can do with one running order (table tap): customer,
/// discount, payment, items, print, free the table – all from here.
Future<void> showOrderDetailsSheet(
  BuildContext context,
  PosOrder order,
  BusinessSettings settings, {
  required bool canDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (sheetCtx) => _OrderDetails(
      order: order,
      settings: settings,
      canDelete: canDelete,
      parent: context,
    ),
  );
}

class _OrderDetails extends StatefulWidget {
  const _OrderDetails({
    required this.order,
    required this.settings,
    required this.canDelete,
    required this.parent,
  });
  final PosOrder order;
  final BusinessSettings settings;
  final bool canDelete;
  final BuildContext parent;

  @override
  State<_OrderDetails> createState() => _OrderDetailsState();
}

class _OrderDetailsState extends State<_OrderDetails> {
  /// The order as last saved from this sheet (discount / customer edits).
  late PosOrder _o = widget.order;
  bool _closing = false;

  BusinessSettings get _settings => widget.settings;

  Future<void> _run(Future<void> Function() fn, String ok) async {
    final parent = widget.parent;
    Navigator.pop(context);
    try {
      await fn();
      if (parent.mounted) showSuccess(parent, ok);
    } catch (_) {
      if (parent.mounted) {
        showError(parent, tr('Could not update the order. Please check your connection.'));
      }
    }
  }

  Future<void> _editCustomer() async {
    final saved = await showEditCustomerSheet(context, _o);
    if (saved != null && mounted) setState(() => _o = saved);
  }

  Future<void> _editDiscount() async {
    final saved = await showDiscountSheet(context, _o);
    if (saved != null && mounted) setState(() => _o = saved);
  }

  /// Paid already: close the bill and free the table – no second payment step.
  Future<void> _closePaid() async {
    final parent = widget.parent;
    if (_closing) return;
    setState(() => _closing = true);
    Navigator.pop(context);
    try {
      final data = await OrderService.instance.complete(_o, assignBillNumber: _settings.autoGenBillNumber);
      if (!parent.mounted) return;
      await showBill(parent, order: data, orderId: _o.id, settings: _settings.receiptSettings, mode: BillMode.details);
    } catch (_) {
      if (parent.mounted) showError(parent, tr('Could not close the bill.'));
    }
  }

  Future<void> _freeUnpaid() async {
    final parent = widget.parent;
    final ok = await showConfirmDialog(
      context,
      title: tr('Free {0}?', [_o.displayName]),
      message: tr('The bill will be closed and the table marked free{0}.', [tr(' without recording a payment')]),
      confirmLabel: tr('Free table'),
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
    try {
      final data = await OrderService.instance.complete(_o, assignBillNumber: _settings.autoGenBillNumber);
      if (!parent.mounted) return;
      await showBill(parent, order: data, orderId: _o.id, settings: _settings.receiptSettings, mode: BillMode.closedUnpaid);
    } catch (_) {
      if (parent.mounted) showError(parent, tr('Could not close the bill.'));
    }
  }

  void _settle() {
    final parent = widget.parent;
    Navigator.pop(context);
    showSettleBillSheet(parent, _o, _settings);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final o = _o;
    final minutes = o.createdAt == null ? null : DateTime.now().difference(o.createdAt!).inMinutes;
    final takeawayNoTable = o.isTakeaway && o.tableNo.isEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---- Header: where + bill, status on the right.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_title(o), style: context.text.headlineSmall),
                    const SizedBox(height: 2),
                    Text(
                      [o.billNo, o.orderType, if (minutes != null) tr('{0} min ago', [minutes])].join(' · '),
                      style: TextStyle(color: p.inkSubtle, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusChip(o.statusLabel),
                  const SizedBox(height: 4),
                  StatusChip(
                    o.isPaid ? tr('Paid · {0}', [o.paymentLabel]) : tr('Payment due'),
                    color: o.isPaid ? p.success : p.warning,
                    tint: o.isPaid ? p.successTint : p.warningTint,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: Space.md),

          // ---- Customer: one tap to edit name / mobile.
          _CustomerTile(order: o, onTap: _editCustomer),
          const SizedBox(height: Space.md),

          // ---- Items and totals (discount editable right here).
          _BillCard(order: o, onDiscount: _editDiscount),
          const SizedBox(height: Space.lg),

          // ---- Kitchen
          if (o.status == 'pending' || o.status == 'preparing') ...[
            _KitchenButton(
              icon: o.status == 'pending' ? Icons.local_fire_department_outlined : Icons.room_service_outlined,
              label: o.status == 'pending' ? tr('Start cooking') : tr('Food ready'),
              onTap: () => _run(
                () => OrderService.instance.setStatus(o.id, o.status == 'pending' ? 'preparing' : 'ready'),
                o.status == 'pending' ? tr('Marked as preparing') : tr('Marked as ready'),
              ),
            ),
            const SizedBox(height: Space.sm),
          ],

          // ---- Main action: pay, or (already paid) just close.
          SizedBox(
            height: 52,
            child: o.isPaid
                ? FilledButton.icon(
                    key: const Key('details-close-paid'),
                    style: FilledButton.styleFrom(backgroundColor: p.success, foregroundColor: context.onStatusFill),
                    onPressed: _closing ? null : _closePaid,
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      takeawayNoTable ? tr('Hand over & close') : tr('Free table'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  )
                : FilledButton.icon(
                    key: const Key('details-settle'),
                    onPressed: _settle,
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(tr('Settle bill'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(widget.parent, MaterialPageRoute(builder: (_) => PosScreen(editing: o, standalone: true)));
                  },
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: Text(tr('Add items')),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => printBill(context, order: o.data, settings: _settings.receiptSettings, orderId: o.id),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: Text(tr('Print')),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          OutlinedButton.icon(
            key: const Key('details-add-extra'),
            onPressed: () async {
              final item = await showCustomItemDialog(context);
              if (item == null || !mounted) return;
              await _run(
                () => OrderService.instance.addCustomItem(o, item.toLine()),
                tr('{0} added · ₹{1}', [item.name, formatPrice(item.price * item.qty)]),
              );
            },
            icon: const Icon(Icons.add_shopping_cart_outlined, size: 18),
            label: Text(tr('Extra item (not on menu)')),
          ),
          const SizedBox(height: Space.sm),

          // ---- Less common actions.
          Row(
            children: [
              Expanded(
                child: o.isPaid
                    ? TextButton(
                        key: const Key('details-change-payment'),
                        onPressed: _settle,
                        child: Text(tr('Change payment')),
                      )
                    : TextButton(
                        onPressed: _freeUnpaid,
                        child: Text(tr('Free table only')),
                      ),
              ),
              if (widget.canDelete)
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: p.danger),
                    onPressed: () async {
                      final voided = await showVoidBillDialog(widget.parent, o);
                      if (voided && mounted) Navigator.pop(this.context);
                    },
                    child: Text(tr('Cancel bill')),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Table 4" / "Token #12" / the customer – never the same thing twice.
  static String _title(PosOrder o) {
    if (o.tableNo.trim().isNotEmpty) {
      final t = o.tableNo.trim();
      return t.toLowerCase().startsWith('table') || t.toLowerCase().startsWith('v-') ? t : tr('Table {0}', [t]);
    }
    if (o.isTakeaway && o.tokenNo != null) return tr('Token #{0}', [o.tokenNo]);
    return o.displayName;
  }
}

/// Customer name + mobile with an edit affordance.
class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.order, required this.onTap});
  final PosOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final name = editableCustomerName(order);
    final phone = order.customerPhone;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(borderRadius: Radii.cardR, side: BorderSide(color: p.border)),
      child: InkWell(
        key: const Key('details-customer'),
        borderRadius: Radii.cardR,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: p.primaryTint,
                child: Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: TextStyle(color: p.primaryHover, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? tr('Add customer name') : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, color: name.isEmpty ? p.primaryHover : p.ink),
                    ),
                    Text(
                      phone.isEmpty ? tr('No mobile number') : phone,
                      style: TextStyle(color: p.inkSubtle, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              Icon(Icons.edit_outlined, size: 18, color: p.inkSubtle),
            ],
          ),
        ),
      ),
    );
  }
}

/// Items, then subtotal / discount / GST / total. The discount row (or the
/// "Add discount" link) opens the discount sheet.
class _BillCard extends StatelessWidget {
  const _BillCard({required this.order, required this.onDiscount});
  final PosOrder order;
  final VoidCallback onDiscount;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final o = order;
    final dType = Bill.parseType(o.data['discountType']);
    final dValue = ((o.data['discountValue'] ?? 0) as num).toDouble();
    final hasDiscount = o.discount > 0;
    final showBreakdown = hasDiscount || o.hasGst;

    Widget line(String label, String value, {Color? color, FontWeight? weight}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Text(label, style: TextStyle(color: color ?? p.inkMuted, fontWeight: weight)),
              const Spacer(),
              Text(value, style: TextStyle(color: color ?? p.inkMuted, fontWeight: weight, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.cardR),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final it in o.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 30,
                        child: Text('${it['qty'] ?? 1}×', style: TextStyle(fontWeight: FontWeight.w700, color: p.inkSubtle)),
                      ),
                      Expanded(
                        child: Text(
                          '${it['name']}${(it['size'] ?? 'Standard') != 'Standard' ? ' (${it['size']})' : ''}',
                          style: TextStyle(fontWeight: it['isNew'] == true ? FontWeight.w700 : null),
                        ),
                      ),
                      if (it['isNew'] == true) ...[
                        const SizedBox(width: Space.sm),
                        StatusChip(tr('New'), color: p.primary, tint: p.primaryTint),
                        const SizedBox(width: Space.sm),
                      ],
                      Text(
                        Fmt.money(((it['price'] ?? 0) as num) * ((it['qty'] ?? 1) as num)),
                        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                  if ((it['note'] ?? '').toString().trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 30, top: 2),
                      child: Text(
                        tr('Note: {0}', [it['note']]),
                        style: TextStyle(color: p.warning, fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
          if (o.specialRequest.isNotEmpty) ...[
            const Divider(height: Space.lg),
            Row(
              children: [
                Icon(Icons.sticky_note_2_outlined, size: 16, color: p.warning),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(o.specialRequest, style: TextStyle(color: p.warning, fontWeight: FontWeight.w600))),
              ],
            ),
          ],
          const Divider(height: Space.lg),
          if (showBreakdown) line(tr('Subtotal'), Fmt.money(o.subtotal)),
          if (hasDiscount)
            InkWell(
              key: const Key('details-discount'),
              borderRadius: Radii.controlR,
              onTap: onDiscount,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Text(
                      dType == DiscountType.percent ? tr('Discount ({0}%)', [formatPrice(dValue)]) : tr('Discount'),
                      style: TextStyle(color: p.success, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: Space.xs),
                    Icon(Icons.edit_outlined, size: 14, color: p.success),
                    const Spacer(),
                    Text(
                      '− ${Fmt.money(o.discount)}',
                      style: TextStyle(color: p.success, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            ),
          if (o.hasGst)
            line(tr('GST {0}%', [formatPrice(((o.data['gstPercentage'] ?? 5) as num).toDouble())]), Fmt.money(o.gstAmount)),
          if (showBreakdown) const SizedBox(height: Space.xs),
          Row(
            children: [
              Text(tr('Total'), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (!hasDiscount) ...[
                const SizedBox(width: Space.sm),
                TextButton.icon(
                  key: const Key('details-add-discount'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: Space.sm)),
                  onPressed: onDiscount,
                  icon: const Icon(Icons.local_offer_outlined, size: 16),
                  label: Text(tr('Add discount')),
                ),
              ],
              const Spacer(),
              MoneyText(o.totalPrice, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }
}

class _KitchenButton extends StatelessWidget {
  const _KitchenButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: context.palette.info,
            side: BorderSide(color: context.palette.info),
          ),
          onPressed: onTap,
          icon: Icon(icon),
          label: Text(label),
        ),
      );
}
