import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/ui.dart';
import 'customer_records.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Add or edit a customer by hand (e.g. from an old register).
/// [prefill]: a customer known from bills who has no record yet.
Future<void> showCustomerDialog(BuildContext context, {SavedCustomer? existing, CustomerRow? prefill, Set<String> knownPhones = const {}}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CustomerDialog(existing: existing, prefill: prefill, knownPhones: knownPhones),
  );
}

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({this.existing, this.prefill, required this.knownPhones});
  final SavedCustomer? existing;
  final CustomerRow? prefill;
  final Set<String> knownPhones;

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? widget.prefill?.name ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? widget.prefill?.phone ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late bool _optIn = widget.existing?.marketingOptIn ?? false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _isNew => widget.existing == null && widget.prefill == null;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await CustomerRecords.instance.save(
        CustomerRow(name: _name.text.trim(), phone: normalizeMobile(_phone.text) ?? '', note: _note.text.trim(), marketingOptIn: _optIn),
        existing: widget.existing,
      );
      if (!mounted) return;
      Navigator.pop(context);
      showSuccess(context, tr('Customer saved'));
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showError(context, friendlyError(e, tr('save the customer')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final phone = normalizeMobile(_phone.text);
    final duplicate = _isNew && phone != null && phone.isNotEmpty && widget.knownPhones.contains(phone);
    return AlertDialog(
      title: Text(widget.existing == null ? tr('Add customer') : tr('Edit customer')),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('customer-name'),
                  controller: _name,
                  autofocus: true,
                  maxLength: kCustomerNameMax,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: '${tr('Name')} *', counterText: ''),
                  validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null,
                ),
                const SizedBox(height: Space.md),
                TextFormField(
                  key: const Key('customer-phone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ -]'))],
                  decoration: InputDecoration(labelText: tr('Mobile number'), hintText: tr('10-digit mobile'), prefixIcon: const Icon(Icons.phone_outlined)),
                  validator: (v) => normalizeMobile(v) == null ? tr('Please enter a valid 10-digit mobile number.') : null,
                  onChanged: (_) => setState(() {}),
                ),
                if (duplicate)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(tr('This number is already a customer. Saving adds these details to them.'), style: TextStyle(color: p.warning, fontSize: 12)),
                  ),
                const SizedBox(height: Space.md),
                TextFormField(
                  key: const Key('customer-note'),
                  controller: _note,
                  maxLength: kCustomerNoteMax,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: tr('Note (optional)'), hintText: tr('e.g. birthday 12 Mar, likes extra cheese')),
                ),
                CheckboxListTile(
                  key: const Key('customer-optin'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _optIn,
                  onChanged: (v) => setState(() => _optIn = v ?? false),
                  title: Text(tr('Customer agrees to get offers on WhatsApp')),
                  subtitle: Text(tr('Only tick this if they said yes.'), style: TextStyle(color: p.inkSubtle, fontSize: 12)),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('customer-save'), onPressed: _saving ? null : _save, child: Text(_saving ? tr('Saving…') : tr('Save'))),
      ],
    );
  }
}

/// Picks a CSV file (e.g. Excel › Save as › CSV, or Google Sheets ›
/// Download › CSV), shows what was found, then saves it.
/// [pickText] replaces the file picker in tests.
Future<void> importCustomersFromFile(BuildContext context, {Future<String?> Function()? pickText}) async {
  String? text;
  try {
    text = await (pickText ?? _pickCsv)();
  } catch (_) {
    text = null;
  }
  if (text == null || !context.mounted) return;
  final parsed = parseCustomerCsv(text);
  if (parsed.rows.isEmpty) {
    showError(context, tr('No customers found in this file. Use columns: name, mobile (and optionally note).'));
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      final optIns = parsed.rows.where((r) => r.marketingOptIn).length;
      return AlertDialog(
        title: Text(tr('Import {0} customers?', [parsed.rows.length])),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in parsed.rows.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text([r.name, if (r.phone.isNotEmpty) r.phone, if (r.note.isNotEmpty) r.note].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                if (parsed.rows.length > 5) Text(tr('…and {0} more', [parsed.rows.length - 5]), style: TextStyle(color: p.inkSubtle)),
                const SizedBox(height: Space.md),
                Text(tr('A number already in your list is updated, never added twice.'), style: TextStyle(color: p.inkMuted, fontSize: 13)),
                if (optIns > 0)
                  Text(tr('{0} marked as agreeing to WhatsApp offers.', [optIns]), style: TextStyle(color: p.inkMuted, fontSize: 13)),
                if (parsed.skipped.isNotEmpty) ...[
                  const SizedBox(height: Space.md),
                  Text(tr('{0} lines skipped:', [parsed.skipped.length]), style: TextStyle(color: p.warning, fontWeight: FontWeight.w600)),
                  for (final s in parsed.skipped.take(5)) Text(s, style: TextStyle(color: p.inkSubtle, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(key: const Key('import-confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Import'))),
        ],
      );
    },
  );
  if (ok != true || !context.mounted) return;
  try {
    final r = await CustomerRecords.instance.importRows(parsed.rows);
    if (context.mounted) showSuccess(context, tr('Imported: {0} new, {1} updated', [r.added, r.updated]));
  } catch (e) {
    if (context.mounted) showError(context, friendlyError(e, tr('import the customers')));
  }
}

Future<String?> _pickCsv() async {
  final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['csv', 'txt'], withData: true);
  final f = res?.files.single;
  if (f == null || f.bytes == null) return null;
  if (f.size > 5 * 1024 * 1024) throw StateError('too big');
  return utf8.decode(f.bytes!, allowMalformed: true);
}
