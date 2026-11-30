import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_planner.dart';

/// What the merchant posted or skipped, kept ONLY on this device (no
/// Firebase). Used so the same idea isn't suggested again too soon.
class IdeaHistoryStore extends ChangeNotifier {
  IdeaHistoryStore._();
  static final instance = IdeaHistoryStore._();

  @visibleForTesting
  static Future<SharedPreferences> Function() prefs = SharedPreferences.getInstance;

  static String _key(String cafeId) => 'grow_ideas_v1_$cafeId';

  Future<Map<String, dynamic>> _raw(String cafeId) async {
    try {
      final v = jsonDecode((await prefs()).getString(_key(cafeId)) ?? '{}');
      return v is Map ? Map<String, dynamic>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _write(String cafeId, Map<String, dynamic> raw) async {
    try {
      await (await prefs()).setString(_key(cafeId), jsonEncode(raw));
    } catch (_) {}
    notifyListeners();
  }

  Future<PlannerHistory> load(String cafeId) async {
    final r = await _raw(cafeId);
    final decided = <String, String>{
      if (r['decided'] is Map)
        for (final e in (r['decided'] as Map).entries) e.key.toString(): e.value.toString(),
    };
    final last = <String, DateTime>{
      if (r['last'] is Map)
        for (final e in (r['last'] as Map).entries)
          if (DateTime.tryParse(e.value.toString()) != null) e.key.toString(): DateTime.parse(e.value.toString()),
    };
    final known = r['known'] is List ? (r['known'] as List).map((e) => e.toString()).toSet() : null;
    return PlannerHistory(decided: decided, lastByTopic: last, knownItemIds: known);
  }

  /// First visit: every dish on the menu counts as known (nothing is "new").
  Future<void> seedKnownItems(String cafeId, Iterable<String> itemIds) async {
    final r = await _raw(cafeId);
    if (r['known'] is List) return;
    r['known'] = itemIds.toList();
    await _write(cafeId, r);
  }

  /// [status]: 'posted' or 'skipped'.
  Future<void> record(String cafeId, MarketingIdea idea, String status, {DateTime? now}) async {
    final r = await _raw(cafeId);
    final today = now ?? DateTime.now();
    final decided = Map<String, dynamic>.from(r['decided'] is Map ? r['decided'] as Map : {});
    final last = Map<String, dynamic>.from(r['last'] is Map ? r['last'] as Map : {});
    decided[idea.id] = status;
    last[idea.topic] = ymd(idea.day);
    // Keep the file small: decisions of the last 3 days, topics of 90 days.
    final keep = {for (var i = 0; i < 3; i++) ymd(today.subtract(Duration(days: i)))};
    decided.removeWhere((k, _) => !keep.contains(k.split('|').first));
    last.removeWhere((_, v) {
      final d = DateTime.tryParse(v.toString());
      return d == null || today.difference(d).inDays > 90;
    });
    r['decided'] = decided;
    r['last'] = last;
    if (idea.kind == IdeaKind.newItem && r['known'] is List) {
      r['known'] = {...(r['known'] as List).map((e) => e.toString()), idea.subject}.toList();
    }
    await _write(cafeId, r);
  }
}
