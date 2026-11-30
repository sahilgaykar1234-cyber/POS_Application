import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/data/firestore_paths.dart';
import '../../core/services/audit_service.dart';

/// Customers added by hand or imported from an old list (CSV), for people
/// who are not on any bill yet. Stored in cafes/{cafeId}/customers; the
/// Customers screen merges them with customers found on bills.

const int kCustomerNameMax = 80;
const int kCustomerNoteMax = 300;

/// Indian mobile → 10 digits ("+91 98250-12345" → "9825012345").
/// '' for empty input, null when it is not a valid mobile number.
String? normalizeMobile(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return '';
  var d = s.replaceAll(RegExp(r'\D'), '');
  if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  return RegExp(r'^[6-9]\d{9}$').hasMatch(d) ? d : null;
}

class SavedCustomer {
  const SavedCustomer({required this.id, required this.name, this.phone = '', this.note = '', this.marketingOptIn = false, this.createdAt});
  final String id;
  final String name;
  final String phone;
  final String note;
  final bool marketingOptIn;
  final DateTime? createdAt;

  factory SavedCustomer.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return SavedCustomer(
      id: d.id,
      name: (m['name'] ?? '').toString(),
      phone: (m['phone'] ?? '').toString(),
      note: (m['note'] ?? '').toString(),
      marketingOptIn: m['marketingOptIn'] == true,
      createdAt: (m['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// One row read from a file, before saving.
class CustomerRow {
  const CustomerRow({required this.name, this.phone = '', this.note = '', this.marketingOptIn = false});
  final String name;
  final String phone;
  final String note;
  final bool marketingOptIn;
}

class CsvParseResult {
  const CsvParseResult(this.rows, this.skipped);
  final List<CustomerRow> rows;

  /// "line 7: phone 12345 is not a mobile number" etc.
  final List<String> skipped;
}

/// Splits CSV text into rows (quotes, commas in quotes, CRLF, BOM, ; or tab).
List<List<String>> splitCsv(String text) {
  var t = text.startsWith('﻿') ? text.substring(1) : text;
  t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final firstLine = t.split('\n').first;
  final sep = firstLine.contains('\t') && !firstLine.contains(',') ? '\t' : (firstLine.contains(';') && !firstLine.contains(',') ? ';' : ',');
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == sep) {
      row.add(cell.toString().trim());
      cell.clear();
    } else if (c == '\n') {
      row.add(cell.toString().trim());
      cell.clear();
      if (row.any((x) => x.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  row.add(cell.toString().trim());
  if (row.any((x) => x.isNotEmpty)) rows.add(row);
  return rows;
}

/// Reads an old customer list. Columns are found by their heading (name,
/// mobile/phone/number, note/notes/remarks, consent/whatsapp/offers); a file
/// without headings is read as name, mobile, note. A number that appears
/// twice is kept once (the last row wins).
CsvParseResult parseCustomerCsv(String text) {
  final all = splitCsv(text);
  if (all.isEmpty) return const CsvParseResult([], []);
  int? nameCol, phoneCol, noteCol, consentCol;
  final head = all.first.map((h) => h.toLowerCase().trim()).toList();
  for (var i = 0; i < head.length; i++) {
    final h = head[i];
    if (nameCol == null && RegExp(r'name').hasMatch(h)) {
      nameCol = i;
    } else if (phoneCol == null && RegExp(r'mobile|phone|number|contact|whatsapp no|cell').hasMatch(h)) {
      phoneCol = i;
    } else if (noteCol == null && RegExp(r'note|remark|comment|birthday|address').hasMatch(h)) {
      noteCol = i;
    } else if (consentCol == null && RegExp(r'consent|whatsapp|offer|marketing|opt').hasMatch(h)) {
      consentCol = i;
    }
  }
  final hasHeader = nameCol != null || phoneCol != null;
  var data = hasHeader ? all.skip(1).toList() : all;
  if (!hasHeader) {
    // No headings: name, mobile, note – or mobile first if it looks like one.
    final first = all.first;
    final phoneFirst = first.isNotEmpty && normalizeMobile(first[0]) != null && normalizeMobile(first[0])!.isNotEmpty;
    nameCol = phoneFirst ? 1 : 0;
    phoneCol = phoneFirst ? 0 : 1;
    noteCol = 2;
  }
  String at(List<String> r, int? i) => i != null && i < r.length ? r[i].trim() : '';
  bool yes(String v) => RegExp(r'^(y|yes|true|1|ha|haan|agreed|ok)$', caseSensitive: false).hasMatch(v.trim());

  final byPhone = <String, CustomerRow>{};
  final noPhone = <CustomerRow>[];
  final skipped = <String>[];
  for (var i = 0; i < data.length; i++) {
    final r = data[i];
    final line = i + (hasHeader ? 2 : 1);
    var name = at(r, nameCol).replaceAll(RegExp(r'\s+'), ' ');
    final rawPhone = at(r, phoneCol);
    final phone = normalizeMobile(rawPhone);
    if (phone == null) {
      skipped.add('line $line: "$rawPhone" is not a mobile number');
      continue;
    }
    if (name.isEmpty && phone.isEmpty) {
      skipped.add('line $line: no name or number');
      continue;
    }
    if (name.isEmpty) name = 'Customer $phone';
    if (name.length > kCustomerNameMax) name = name.substring(0, kCustomerNameMax);
    var note = at(r, noteCol);
    if (note.length > kCustomerNoteMax) note = note.substring(0, kCustomerNoteMax);
    final row = CustomerRow(name: name, phone: phone, note: note, marketingOptIn: yes(at(r, consentCol)));
    if (phone.isEmpty) {
      noPhone.add(row);
    } else {
      byPhone[phone] = row;
    }
  }
  return CsvParseResult([...byPhone.values, ...noPhone], skipped);
}

class ImportResult {
  const ImportResult(this.added, this.updated);
  final int added;
  final int updated;
}

class CustomerRecords {
  CustomerRecords._();
  static final instance = CustomerRecords._();

  CollectionReference<Map<String, dynamic>> get _col => FirestorePaths.customers();

  Stream<List<SavedCustomer>> watch() => _col.snapshots().map((s) => s.docs.map(SavedCustomer.fromDoc).toList());

  Map<String, dynamic> _fields(CustomerRow r, {required String source, bool create = true}) => {
        'name': r.name.trim(),
        'phone': r.phone,
        'note': r.note.trim(),
        'marketingOptIn': r.marketingOptIn,
        'source': source,
        if (create) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// Adds or edits one customer. With a mobile number the record's id is the
  /// number; changing the number of an existing record moves it.
  Future<void> save(CustomerRow r, {SavedCustomer? existing}) async {
    final newId = r.phone.isNotEmpty ? r.phone : (existing?.id ?? _col.doc().id);
    final batch = FirestorePaths.db.batch();
    if (existing != null && existing.id != newId) batch.delete(_col.doc(existing.id));
    final ref = _col.doc(newId);
    final snap = await ref.get();
    batch.set(ref, _fields(r, source: 'manual', create: !snap.exists), SetOptions(merge: true));
    await batch.commit();
  }

  Future<void> delete(String id) => _col.doc(id).delete();

  /// Saves imported rows (in batches). A number already in the list is
  /// updated, never duplicated.
  Future<ImportResult> importRows(List<CustomerRow> rows) async {
    final existing = {for (final d in (await _col.get()).docs) d.id};
    var added = 0, updated = 0;
    for (var i = 0; i < rows.length; i += 400) {
      final batch = FirestorePaths.db.batch();
      for (final r in rows.skip(i).take(400)) {
        final id = r.phone.isNotEmpty ? r.phone : _col.doc().id;
        final isNew = !existing.contains(id);
        batch.set(_col.doc(id), _fields(r, source: 'import', create: isNew), SetOptions(merge: true));
        isNew ? added++ : updated++;
      }
      await batch.commit();
    }
    await AuditService.instance.log('customer.import', details: {'added': added, 'updated': updated});
    return ImportResult(added, updated);
  }

  /// The saved record for a mobile number (POS name lookup), or null.
  Future<SavedCustomer?> byPhone(String phone) async {
    final p = normalizeMobile(phone);
    if (p == null || p.isEmpty) return null;
    final d = await _col.doc(p).get();
    return d.exists ? SavedCustomer.fromDoc(d) : null;
  }
}
