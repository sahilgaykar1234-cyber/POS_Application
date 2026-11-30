import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/data/firestore_paths.dart';
import '../../core/services/audit_service.dart';
import '../orders/order_model.dart';

/// Firebase access for Grow › Win back. Reads only when the manager opens
/// the list; the only writes are "stop messages" (consent withdrawn), which
/// update that customer's own bills – no new collections.
class GrowMarketingService {
  GrowMarketingService._();
  static final instance = GrowMarketingService._();

  CollectionReference<Map<String, dynamic>> get _orders => FirestorePaths.orders();

  /// Bills where the customer agreed to get offers (single-field query, no
  /// extra index). One read per such bill, only when the list is opened.
  Future<List<PosOrder>> optedInBills() async {
    final q = await _orders.where('marketingOptIn', isEqualTo: true).get();
    return q.docs.map(PosOrder.fromDoc).toList();
  }

  /// The customer asked to stop: every bill of theirs is marked
  /// `marketingOptIn: false`. Cancelled bills are skipped (they are final
  /// and never used for messages). Returns how many bills were changed.
  Future<int> optOut(String phone) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return 0;
    final q = await _orders.where('customerPhone', isEqualTo: digits).get();
    final docs = q.docs.where((d) => (d.data()['status'] ?? '') != 'cancelled' && d.data()['marketingOptIn'] != false).toList();
    for (var i = 0; i < docs.length; i += 400) {
      final batch = FirestorePaths.db.batch();
      for (final d in docs.skip(i).take(400)) {
        batch.update(d.reference, {'marketingOptIn': false});
      }
      await batch.commit();
    }
    await AuditService.instance.log('customer.marketingOptOut', details: {'phone': maskPhone(digits), 'bills': docs.length});
    return docs.length;
  }
}
