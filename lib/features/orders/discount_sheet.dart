import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../menu/menu_models.dart' show formatPrice;
import 'bill.dart';
import 'order_model.dart';
import 'order_service.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Add, change or remove the discount on an order – any time, before or
/// after payment. Returns the order as saved, or null when nothing changed.
Future<PosOrder?> showDiscountSheet(BuildContext context, PosOrder order) {
  return showModalBottomSheet<PosOrder>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 480),
    builder: (_) => _DiscountSheet(order: order),
  );
}

class _DiscountSheet extends StatefulWidget {
  const _DiscountSheet({required this.order});
  final PosOrder order;

  @override
  State<_DiscountSheet> createState() => _DiscountSheetState();
}

class _DiscountSheetState extends State<_DiscountSheet> {
  late final DiscountType _initialType = Bill.parseType(widget.order.data['discountType']);
  late DiscountType _type = _initialType == DiscountType.none ? DiscountType.percent : _initialType;
  late final _value = TextEditingController(
    text: _initialType == DiscountType.none ? '' : formatPrice(((widget.order.data['discountValue'] ?? 0) as num).toDouble()),
  );
  bool _busy = false;

  bool get _hasDiscount => _initialType != DiscountType.none;
  double get _entered => double.tryParse(_value.text.trim()) ?? 0;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Bill _bill(DiscountType type, double value) => Bill.compute(
        items: widget.order.items,
        gstEnabled: widget.order.hasGst,
        gstPercent: ((widget.order.data['gstPercentage'] ?? 5) as num).toDouble(),
        discountType: type,
        discountValue: value,
      );

  String? get _error {
    if (_value.text.trim().isEmpty) return null;
    if (_type == DiscountType.percent && _entered > 100) return tr('Can\'t be more than 100%');
    if (_type == DiscountType.amount && _entered > _bill(DiscountType.none, 0).subtotal) return tr('Can\'t be more than the bill');
    return null;
  }

  Future<void> _save(DiscountType type, double value) async {
    setState(() => _busy = true);
    try {
      final data = await OrderService.instance.setDiscount(widget.order, type: type, value: value);
      if (!mounted) return;
      Navigator.pop(context, PosOrder(widget.order.id, data));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showError(context, tr('Could not save the discount. Please check your connection.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final before = _bill(DiscountType.none, 0);
    final after = _bill(_type, _entered);
    final canSave = !_busy && _entered > 0 && _error == null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_hasDiscount ? tr('Edit discount') : tr('Add discount'), style: context.text.headlineSmall),
            const SizedBox(height: 2),
            Text('${widget.order.displayName} · ${widget.order.billNo}', style: TextStyle(color: p.inkSubtle, fontSize: 13)),
            const SizedBox(height: Space.lg),
            SegmentedButton<DiscountType>(
              segments: [
                ButtonSegment(value: DiscountType.percent, label: Text(tr('Percent (%)'))),
                ButtonSegment(value: DiscountType.amount, label: Text(tr('Amount (₹)'))),
              ],
              selected: {_type},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _type = s.first;
                _value.clear();
              }),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('discount-value'),
              controller: _value,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                labelText: _type == DiscountType.percent ? tr('Discount %') : tr('Discount amount'),
                prefixText: _type == DiscountType.amount ? '₹ ' : null,
                suffixText: _type == DiscountType.percent ? '%' : null,
                errorText: _error,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => canSave ? _save(_type, _entered) : null,
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final v in _type == DiscountType.percent ? const [5, 10, 15, 20] : const [20, 50, 100])
                  ChoiceChip(
                    label: Text(_type == DiscountType.percent ? '$v%' : '₹$v'),
                    selected: _entered == v,
                    onSelected: (_) => setState(() => _value.text = '$v'),
                  ),
              ],
            ),
            const SizedBox(height: Space.lg),

            // What the bill becomes.
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.cardR),
              child: Column(
                children: [
                  _row(context, tr('Subtotal'), Fmt.money(after.subtotal)),
                  _row(context, tr('Discount'), after.discount > 0 ? '− ${Fmt.money(after.discount)}' : '—', color: after.discount > 0 ? p.success : null),
                  if (after.gstEnabled) _row(context, tr('GST {0}%', [formatPrice(after.gstPercent)]), Fmt.money(after.gst)),
                  const Divider(height: Space.lg),
                  Row(
                    children: [
                      Text(tr('New total'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (after.total != before.total) ...[
                        Text(
                          Fmt.money(before.total),
                          style: TextStyle(color: p.inkSubtle, decoration: TextDecoration.lineThrough, fontSize: 13),
                        ),
                        const SizedBox(width: Space.sm),
                      ],
                      MoneyText(after.total, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.order.isPaid) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: p.inkSubtle),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      tr('This bill is already paid. The change is saved in the bill history.'),
                      style: TextStyle(color: p.inkSubtle, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Space.xl),
            Row(
              children: [
                if (_hasDiscount) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('discount-remove'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(color: p.danger.withValues(alpha: 0.5)),
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _busy ? null : () => _save(DiscountType.none, 0),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: Text(tr('Remove')),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                ],
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const Key('discount-save'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: canSave ? () => _save(_type, _entered) : null,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(_hasDiscount ? tr('Update discount') : tr('Apply discount')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _row(BuildContext context, String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Text(label, style: TextStyle(color: color ?? context.palette.inkMuted)),
            const Spacer(),
            Text(value, style: TextStyle(color: color ?? context.palette.inkMuted, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );
}
