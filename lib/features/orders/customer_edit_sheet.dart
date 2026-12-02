import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/ui.dart';
import 'order_model.dart';
import 'order_service.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Edit the customer's name and mobile on an order in one step (no need to
/// open the whole order). Returns the order as saved, or null if cancelled.
Future<PosOrder?> showEditCustomerSheet(BuildContext context, PosOrder order) {
  return showModalBottomSheet<PosOrder>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 480),
    builder: (_) => _CustomerSheet(order: order),
  );
}

/// The name as typed, without the "(Table 4)" the order stores with it; a
/// table-only order ("Table 4") has no customer name yet.
String editableCustomerName(PosOrder o) {
  final n = o.customerName
      .replaceAll(RegExp(r'\(Table\s*\d+\)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (n == 'Counter Customer' || n == 'Walk-in') return '';
  final t = o.tableNo.trim();
  if (t.isNotEmpty) {
    final label = t.toLowerCase().startsWith('table') ? t : 'Table $t';
    if (n.toLowerCase() == label.toLowerCase()) return '';
  }
  return n;
}

class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet({required this.order});
  final PosOrder order;

  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: editableCustomerName(widget.order));
  late final _phone = TextEditingController(text: widget.order.customerPhone);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    try {
      final data = await OrderService.instance.updateCustomer(widget.order, name: _name.text, phone: _phone.text);
      if (!mounted) return;
      Navigator.pop(context, PosOrder(widget.order.id, data));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showError(context, tr('Could not update the order. Please check your connection.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Customer details'), style: context.text.headlineSmall),
              const SizedBox(height: 2),
              Text(widget.order.billNo, style: TextStyle(color: p.inkSubtle, fontSize: 13)),
              const SizedBox(height: Space.lg),
              TextFormField(
                key: const Key('customer-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: tr('Customer name'), prefixIcon: const Icon(Icons.person_outline_rounded)),
                validator: (v) => (v ?? '').trim().isEmpty ? tr('Enter the customer\'s name') : null,
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                key: const Key('customer-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                decoration: InputDecoration(
                  labelText: tr('Mobile number (optional)'),
                  prefixIcon: const Icon(Icons.phone_outlined),
                  prefixText: '+91 ',
                ),
                validator: (v) {
                  final d = (v ?? '').trim();
                  return d.isEmpty || d.length == 10 ? null : tr('Enter a 10-digit mobile number');
                },
                onFieldSubmitted: (_) => _busy ? null : _save(),
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                key: const Key('customer-save'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _busy ? null : _save,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(tr('Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
