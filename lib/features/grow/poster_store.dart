import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'poster_models.dart';

/// Saved poster designs, kept ONLY in this browser / device (never in
/// Firebase). Each cafe has its own list; newest first; at most [maxSaved].
/// Clearing the browser's site data removes them.
class PosterStore extends ChangeNotifier {
  PosterStore._();
  static final instance = PosterStore._();

  static const maxSaved = 30;
  static String _key(String cafeId) => 'grow_posters_v1_$cafeId';

  /// Tests can use their own preferences.
  @visibleForTesting
  static Future<SharedPreferences> Function() prefs = SharedPreferences.getInstance;

  Future<List<PosterRecipe>> load(String cafeId) async {
    try {
      return PosterRecipe.listFromJson((await prefs()).getString(_key(cafeId)));
    } catch (_) {
      return [];
    }
  }

  /// Adds or replaces [r] (same id) at the top. Returns false if the browser
  /// refused to store it (private mode, storage full).
  Future<bool> save(String cafeId, PosterRecipe r) async {
    try {
      final list = await load(cafeId)
        ..removeWhere((e) => e.id == r.id)
        ..insert(0, r.copyWith(savedAt: DateTime.now()));
      final ok = await (await prefs()).setString(_key(cafeId), PosterRecipe.listToJson(list.take(maxSaved).toList()));
      notifyListeners();
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<void> delete(String cafeId, String id) async {
    try {
      final list = await load(cafeId)
        ..removeWhere((e) => e.id == id);
      await (await prefs()).setString(_key(cafeId), PosterRecipe.listToJson(list));
    } catch (_) {}
    notifyListeners();
  }
}
