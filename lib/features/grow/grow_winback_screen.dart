import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/ui.dart';
import '../orders/order_model.dart';
import '../orders/whatsapp_bill.dart';
import '../orders/whatsapp_launch.dart';
import 'grow_marketing_service.dart';
import 'grow_winback.dart';
import 'package:pos_app/core/i18n/tr.dart';

/// Grow › Win back regulars. Only customers who agreed at billing are
/// listed. Messages are opened in WhatsApp one at a time (free); staff tap
/// Send. "Sent" marks and the message text stay on this device.
class WinBackScreen extends StatefulWidget {
  const WinBackScreen({
    super.key,
    required this.cafeId,
    required this.shopName,
    required this.recent,
    this.loadOptedIn,
    this.optOut,
    this.openChat,
    this.now,
  });

  final String cafeId;
  final String shopName;

  /// Orders already loaded for the daily screens.
  final List<PosOrder> recent;

  /// Test hooks (default: Firestore / WhatsApp).
  final Future<List<PosOrder>> Function()? loadOptedIn;
  final Future<int> Function(String phone)? optOut;
  final Future<bool> Function(String number, String text)? openChat;
  final DateTime? now;

  @override
  State<WinBackScreen> createState() => _WinBackScreenState();
}

class _WinBackScreenState extends State<WinBackScreen> {
  static const _awayChoices = [14, 21, 30, 60];
  late final Future<List<PosOrder>> _optedIn = (widget.loadOptedIn ?? GrowMarketingService.instance.optedInBills)();
  final _template = TextEditingController(text: kDefaultWinBackTemplate);
  int _away = 21;
  Map<String, int> _sent = {};
  final Set<String> _stopped = {};

  DateTime get _now => widget.now ?? DateTime.now();
  String get _sentKey => 'grow_winback_sent_v1_${widget.cafeId}';
  String get _templateKey => 'grow_winback_template_v1_${widget.cafeId}';

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  @override
  void dispose() {
    _template.dispose();
    super.dispose();
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(_sentKey) ?? '{}');
      final cutoff = _now.subtract(const Duration(days: 90)).millisecondsSinceEpoch;
      final sent = <String, int>{
        if (raw is Map)
          for (final e in raw.entries)
            if (e.value is int && (e.value as int) > cutoff) e.key.toString(): e.value as int,
      };
      final t = prefs.getString(_templateKey);
      if (!mounted) return;
      setState(() {
        _sent = sent;
        if (t != null && t.trim().isNotEmpty) _template.text = t;
      });
    } catch (_) {}
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sentKey, jsonEncode(_sent));
      await prefs.setString(_templateKey, _template.text);
    } catch (_) {}
  }

  Future<void> _send(Regular r) async {
    final number = normalizeWhatsAppNumber(r.phone);
    if (number == null) return showError(context, tr('This number does not look like a mobile number.'));
    final text = winBackMessage(_template.text, name: r.name, shop: widget.shopName);
    final ok = await (widget.openChat ?? openWhatsAppChat)(number, text);
    if (!mounted) return;
    if (!ok) return showError(context, tr('Could not open WhatsApp.'));
    setState(() => _sent[r.phone] = _now.millisecondsSinceEpoch);
    await _saveLocal();
  }

  Future<void> _stop(Regular r) async {
    final ok = await showConfirmDialog(
      context,
      title: tr('Stop offers for this customer?'),
      message: tr('Use this when the customer asks to stop. They will not be listed again unless they agree at a later bill.'),
      confirmLabel: tr('Stop messages'),
    );
    if (!ok || !mounted) return;
    try {
      await (widget.optOut ?? GrowMarketingService.instance.optOut)(r.phone);
      if (!mounted) return;
      setState(() => _stopped.add(r.phone));
      showSuccess(context, tr('Done. This customer will not get offers.'));
    } catch (_) {
      if (mounted) showError(context, tr('Could not save. Please check your connection.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Win back regulars'))),
      body: FutureBuilder<List<PosOrder>>(
        future: _optedIn,
        builder: (context, snap) {
          if (snap.hasError) return ErrorState(message: tr('Could not load customers. Please check your connection.'));
          if (!snap.hasData) return const LoadingState();
          final list = lapsedRegulars(optedIn: snap.data!, recent: widget.recent, now: _now, awayDays: _away)
              .where((r) => !_stopped.contains(r.phone))
              .toList();
          return PageBody(
            maxWidth: 900,
            children: [
              Text(
                tr('Customers who agreed to get offers on WhatsApp, came at least twice, and have not been back for a while.'),
                style: TextStyle(color: p.inkMuted),
              ),
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(tr('Not seen for'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  for (final d in _awayChoices)
                    ChoiceChip(label: Text(tr('{0} days', [d])), selected: _away == d, onSelected: (_) => setState(() => _away = d)),
                ],
              ),
              const SizedBox(height: Space.lg),
              SectionCard(
                title: tr('Message'),
                subtitle: tr('{name} and {shop} are filled in for each customer. A "Reply STOP" line is added.'),
                icon: Icons.chat_outlined,
                child: TextField(
                  key: const Key('winback-template'),
                  controller: _template,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 500,
                  onChanged: (_) => _saveLocal(),
                ),
              ),
              if (list.isEmpty)
                EmptyState(
                  icon: Icons.favorite_border_rounded,
                  title: tr('No one to win back right now'),
                  message: tr('Customers appear here when they agreed at billing (tick the box in "Settle bill") and have been away for {0} days.', [_away]),
                )
              else
                SectionCard(
                  title: tr('{0} customers', [list.length]),
                  icon: Icons.groups_outlined,
                  child: Column(
                    children: [
                      for (final r in list) _tile(context, r),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, Regular r) {
    final p = context.palette;
    final sentAt = _sent[r.phone];
    final sentDays = sentAt == null ? null : _now.difference(DateTime.fromMillisecondsSinceEpoch(sentAt)).inDays;
    return Container(
      key: Key('winback-${r.phone}'),
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.md,
        runSpacing: Space.xs,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name.isEmpty ? r.phone : '${r.name} · ${r.phone}', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  [
                    tr('{0} visits', [r.visits]),
                    tr('last {0}', [Fmt.date(r.lastVisit)]),
                    Fmt.money(r.spent.round()),
                    if (sentDays != null) sentDays == 0 ? tr('message sent today') : tr('message sent {0} days ago', [sentDays]),
                  ].join(' · '),
                  style: TextStyle(color: sentDays != null ? p.success : p.inkSubtle, fontSize: 12),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: () => _stop(r), child: Text(tr('Stop messages'))),
              const SizedBox(width: Space.xs),
              FilledButton.icon(
                key: Key('winback-send-${r.phone}'),
                onPressed: () => _send(r),
                icon: const Icon(Icons.send_rounded, size: 18),
                label: Text(sentDays == null ? tr('WhatsApp') : tr('Send again')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
