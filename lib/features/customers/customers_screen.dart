import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/confirm_dialog.dart';
import 'customer_privacy.dart';
import 'customer_records.dart';
import 'customer_forms.dart';
import '../orders/order_model.dart';
import '../orders/order_service.dart';
import 'package:pos_app/core/i18n/tr.dart';

class CustomerSummary {
  CustomerSummary({required this.name, required this.phone, required this.lastOrder, this.saved});
  String name;
  final String phone;

  /// Newest completed bill; null for a customer added by hand with no bill yet.
  final PosOrder? lastOrder;

  /// The record added by hand / imported (name, note, consent), if any.
  SavedCustomer? saved;
  int orders = 1;
  double spent = 0;
}

/// Same aggregation as the original directory: completed orders only,
/// keyed by phone (else name), newest order first. Customers added by hand
/// ([saved]) are joined by mobile number, or listed on their own (0 visits).
List<CustomerSummary> buildCustomers(List<PosOrder> all, [List<SavedCustomer> saved = const []]) {
  final docs = [...all]..sort((a, b) {
      final tA = a.createdAt, tB = b.createdAt;
      if (tA == null && tB == null) return 0;
      if (tA == null) return 1;
      if (tB == null) return -1;
      return tB.compareTo(tA);
    });
  final map = <String, CustomerSummary>{};
  for (final o in docs) {
    if (o.status != 'completed') continue;
    var phone = o.customerPhone.trim();
    var name = o.customerName.replaceAll(r'$1', '').replaceAll(RegExp(r'\(Table\s*\d+\)', caseSensitive: false), '').trim();
    if (RegExp(r'^[a-zA-Z\s]+$').hasMatch(phone) && RegExp(r'^\d{10}').hasMatch(name)) {
      final t = name;
      name = phone;
      phone = t;
    }
    if (name.isEmpty) name = 'Walk-in Guest';
    final key = phone.isNotEmpty ? phone : name.toLowerCase();
    final c = map[key];
    if (c == null) {
      map[key] = CustomerSummary(name: name, phone: phone, lastOrder: o)..spent = o.totalPrice;
    } else {
      c.orders++;
      c.spent += o.totalPrice;
    }
  }
  final added = <CustomerSummary>[];
  for (final sc in saved) {
    final c = sc.phone.isEmpty ? null : map[sc.phone];
    if (c != null) {
      c.saved = sc;
      // The name typed in by the manager is the one they want to see.
      if (sc.name.trim().isNotEmpty) c.name = sc.name.trim();
    } else {
      added.add(CustomerSummary(name: sc.name.trim().isEmpty ? 'Customer' : sc.name.trim(), phone: sc.phone, lastOrder: null, saved: sc)..orders = 0);
    }
  }
  added.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return [...map.values, ...added];
}

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, this.ordersStream, this.savedStream});
  final Stream<List<PosOrder>>? ordersStream;

  /// Customers added by hand (default: live Firestore; tests pass a list).
  final Stream<List<SavedCustomer>>? savedStream;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  late final _orders = widget.ordersStream ?? OrderService.instance.watchHistory();
  // In tests without a saved-customers stream, there are none.
  late final Stream<List<SavedCustomer>> _saved =
      widget.savedStream ?? (widget.ordersStream != null ? Stream.value(const <SavedCustomer>[]) : CustomerRecords.instance.watch());
  String _q = '';
  String _sort = 'recent';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return StreamBuilder<List<SavedCustomer>>(
      stream: _saved,
      builder: (context, savedSnap) => StreamBuilder<List<PosOrder>>(
      stream: _orders,
      builder: (context, snap) {
        if (snap.hasError) return const ErrorState();
        if (!snap.hasData) return const LoadingState();
        var list = buildCustomers(snap.data!, savedSnap.data ?? const []);
        final total = list.length;
        final repeat = list.where((c) => c.orders > 1).length;
        final spentAll = list.fold<double>(0, (t, c) => t + c.spent);
        final visits = list.fold<int>(0, (t, c) => t + c.orders);
        if (_q.isNotEmpty) {
          list = list.where((c) => c.name.toLowerCase().contains(_q) || c.phone.contains(_q)).toList();
        }
        if (_sort == 'spent') list.sort((a, b) => b.spent.compareTo(a.spent));
        if (_sort == 'orders') list.sort((a, b) => b.orders.compareTo(a.orders));
        final existingPhones = {for (final c in list) if (c.phone.isNotEmpty) c.phone};

        return PageBody(
          children: [
            PageHeader(
              title: tr('Customers'),
              subtitle: tr('{0} customers · {1} repeat', [total, repeat]),
              actions: [
                OutlinedButton.icon(
                  key: const Key('customers-import'),
                  onPressed: () => importCustomersFromFile(context),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(tr('Import list')),
                ),
                FilledButton.icon(
                  key: const Key('customers-add'),
                  onPressed: () => showCustomerDialog(context, knownPhones: existingPhones),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: Text(tr('Add customer')),
                ),
              ],
            ),
            ResponsiveGrid(minTileWidth: 170, equalHeights: true, fill: true, children: [
              StatCard(label: tr('Customers'), value: '$total', icon: Icons.groups_outlined, color: p.info, caption: tr('From bills and added by you')),
              StatCard(
                label: tr('Repeat customers'),
                value: '$repeat',
                icon: Icons.repeat_rounded,
                color: p.success,
                caption: total == 0 ? tr('No customers yet') : tr('{0}% came back', [(repeat / total * 100).round()]),
              ),
              StatCard(label: tr('Total spent'), value: Fmt.money(spentAll), icon: Icons.account_balance_wallet_outlined, color: p.primary, caption: '$visits visit${visits == 1 ? '' : 's'}'),
              StatCard(
                label: tr('Avg per customer'),
                value: Fmt.money(total == 0 ? 0 : (spentAll / total).round()),
                icon: Icons.person_outline_rounded,
                color: p.violet,
                caption: tr('Lifetime spend'),
              ),
            ]),
            const SizedBox(height: Space.lg),
            Wrap(
              spacing: Space.md,
              runSpacing: Space.md,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SearchField(width: context.isMobile ? double.infinity : 320, hint: tr('Search name or phone'), onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
                FilterPills<String>(
                  scroll: false,
                  options: [('recent', tr('Recent')), ('spent', tr('Top spenders')), ('orders', tr('Most visits'))],
                  selected: _sort,
                  onSelected: (v) => setState(() => _sort = v),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            if (list.isEmpty)
              EmptyState(
                icon: Icons.groups_outlined,
                title: total == 0 ? tr('No customers yet') : tr('No match'),
                message: total == 0 ? tr('Customers appear here after their bill is completed. You can also add them yourself or import your old list.') : null,
              )
            else
              SurfaceCard(
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: p.border),
                      _CustomerTile(c: list[i], knownPhones: existingPhones),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.c, required this.knownPhones});
  final CustomerSummary c;
  final Set<String> knownPhones;

  /// "Delete my data" request: clears this customer's name and number from
  /// all their bills (the bills and amounts stay).
  Future<void> _remove(BuildContext context) async {
    final ok = await showDangerConfirmDialog(
      context,
      title: tr('Remove {0}\'s data?', [c.name]),
      message: c.lastOrder == null
          ? tr('This customer was added by you and has no bills. Their record will be deleted.')
          : tr('Their name and mobile number will be removed from all their bills. The bills and amounts stay. This cannot be undone.'),
      confirmLabel: tr('Remove'),
    );
    if (!ok || !context.mounted) return;
    try {
      // A customer added by hand: delete the record (they have no bills).
      if (c.saved != null) await CustomerRecords.instance.delete(c.saved!.id);
      final last = c.lastOrder;
      if (last == null) {
        if (context.mounted) showSuccess(context, tr('Customer deleted'));
        return;
      }
      final n = await CustomerPrivacy.instance.removeCustomer(phone: c.phone, name: last.customerName);
      if (context.mounted) showSuccess(context, tr('Removed from {0} bill{1}', [n, n == 1 ? '' : 's']));
    } catch (e) {
      if (context.mounted) showError(context, friendlyError(e, tr('remove the data')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final last = c.lastOrder;
    final saved = c.saved;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: p.primaryTint,
          child: Text(c.name.characters.first.toUpperCase(), style: TextStyle(color: p.primary, fontWeight: FontWeight.w800)),
        ),
        title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text([
          if (c.phone.isNotEmpty) c.phone,
          if (last == null) tr('Added by you · no bills yet') else ...[
            c.orders == 1 ? tr('1 visit') : tr('{0} visits', [c.orders]),
            tr('last {0}', [Fmt.date(last.createdAt)]),
          ],
          if (saved?.marketingOptIn == true) tr('offers OK'),
        ].join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyText(c.spent, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (c.phone.length >= 10)
              IconButton(
                tooltip: tr('Call'),
                icon: const Icon(Icons.call_outlined),
                onPressed: () => launchUrl(Uri.parse('tel:${c.phone}')),
              ),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
        children: [
          if (saved != null && saved.note.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: Space.sm),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.controlR),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.sticky_note_2_outlined, size: 16, color: p.inkSubtle),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(saved.note)),
              ]),
            ),
          if (last != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: Radii.controlR),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Last order · {0}{1}', [Fmt.dateTime(last.createdAt), last.tableNo.isNotEmpty ? ' · ${last.tableNo}' : '']),
                    style: TextStyle(color: p.inkSubtle, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: Space.sm),
                for (final it in last.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text('${it['qty'] ?? 1}× ${it['name']}${(it['size'] ?? 'Standard') != 'Standard' ? ' (${it['size']})' : ''}'),
                  ),
                const SizedBox(height: Space.sm),
                Text(tr('Total {0}', [Fmt.money(last.totalPrice)]), style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.sm,
            children: [
          TextButton.icon(
            key: Key('customer-edit-${c.phone.isEmpty ? c.name : c.phone}'),
            onPressed: () => showCustomerDialog(context, existing: saved, prefill: saved == null ? CustomerRow(name: c.name, phone: c.phone) : null, knownPhones: knownPhones),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(saved == null ? tr('Add note / details') : tr('Edit')),
          ),
          TextButton.icon(
              key: Key('customer-remove-${c.phone.isEmpty ? c.name : c.phone}'),
              style: TextButton.styleFrom(foregroundColor: p.danger),
              onPressed: () => _remove(context),
              icon: const Icon(Icons.person_remove_outlined, size: 18),
              label: Text(tr('Remove customer data')),
            ),
            ],
          ),
        ],
      ),
    );
  }
}
