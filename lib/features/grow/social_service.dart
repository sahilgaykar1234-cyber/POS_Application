import 'dart:convert';
import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/web/browser_io.dart';

/// Where a post can go with one tap.
enum SocialTarget { facebook, instagram }

class SocialStatus {
  const SocialStatus({this.available = false, this.connected = false, this.pageName = '', this.instagram = '', this.pages = const []});

  /// One-tap posting is set up for the platform (Meta app registered).
  final bool available;
  final bool connected;
  final String pageName;

  /// Instagram username ('' = the Page has no Instagram business account).
  final String instagram;

  /// When the person manages several Pages and none is chosen yet.
  final List<({String id, String name, String instagram})> pages;

  List<SocialTarget> get targets => [if (connected) SocialTarget.facebook, if (connected && instagram.isNotEmpty) SocialTarget.instagram];

  static const off = SocialStatus();

  factory SocialStatus.fromMap(Map<String, dynamic> m) => SocialStatus(
        available: true,
        connected: m['connected'] == true,
        pageName: (m['pageName'] ?? '').toString(),
        instagram: (m['instagram'] ?? '').toString(),
        pages: [
          if (m['pages'] is List)
            for (final p in (m['pages'] as List).whereType<Map>())
              (id: (p['id'] ?? '').toString(), name: (p['name'] ?? '').toString(), instagram: (p['instagram'] ?? '').toString()),
        ],
      );
}

class PublishResult {
  const PublishResult({this.posted = const [], this.errors = const {}});
  final List<SocialTarget> posted;
  final Map<SocialTarget, String> errors;
}

/// Talks to the Cloud Functions that hold the cafe's Facebook/Instagram
/// connection (the app never sees the access token). Posting sends the
/// image/video once; the server keeps a temporary copy only until Meta has
/// fetched it, then deletes it.
class SocialService extends ChangeNotifier {
  SocialService._();
  static final instance = SocialService._();

  SocialStatus _status = SocialStatus.off;
  SocialStatus get status => _status;
  bool _loaded = false;

  /// Tests can replace the server calls.
  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String name, Map<String, dynamic> data) call = _callFunction;

  static Future<Map<String, dynamic>> _callFunction(String name, Map<String, dynamic> data) async {
    final r = await FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion)
        .httpsCallable(name, options: HttpsCallableOptions(timeout: const Duration(minutes: 3)))
        .call<Object?>(data);
    final v = r.data;
    return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  }

  @visibleForTesting
  static bool Function() isAvailable = () => AppConfig.metaAppId.isNotEmpty;

  @visibleForTesting
  void reset() {
    _status = SocialStatus.off;
    _loaded = false;
  }

  void _set(SocialStatus s) {
    _status = s;
    _loaded = true;
    notifyListeners();
  }

  /// Loads the connection state once per session (or again with [force]).
  Future<SocialStatus> refresh({bool force = false}) async {
    if (!isAvailable()) return _status = SocialStatus.off;
    if (_loaded && !force) return _status;
    try {
      _set(SocialStatus.fromMap(await call('socialStatus', const {})));
    } catch (e) {
      debugPrint('socialStatus: $e');
      _set(const SocialStatus(available: true));
    }
    return _status;
  }

  /// Opens "Log in with Facebook". Returns the new status, or throws a
  /// message to show.
  Future<SocialStatus> connect() async {
    final origin = currentOrigin();
    final redirect = AppConfig.metaRedirectUri(origin);
    final state = base64Url.encode(List<int>.generate(18, (_) => Random.secure().nextInt(256)));
    final url = Uri.https('www.facebook.com', '/${AppConfig.metaGraphVersion}/dialog/oauth', {
      'client_id': AppConfig.metaAppId,
      'redirect_uri': redirect,
      'state': state,
      'response_type': 'code',
      'scope': AppConfig.metaScopes.join(','),
    });
    final res = await oauthPopup(url.toString());
    if (res == null) throw 'The Facebook window was closed. Please try again (allow pop-ups for this site).';
    if (res['error'] != null) throw res['error']!;
    if (res['state'] != state || res['code'] == null) throw 'Facebook did not confirm the login. Please try again.';
    _set(SocialStatus.fromMap(await call('socialConnect', {'code': res['code'], 'redirectUri': redirect})));
    return _status;
  }

  Future<SocialStatus> selectPage(String pageId) async {
    _set(SocialStatus.fromMap(await call('socialSelectPage', {'pageId': pageId})));
    return _status;
  }

  Future<void> disconnect() async {
    await call('socialDisconnect', const {});
    _set(const SocialStatus(available: true));
  }

  /// Posts an image (JPEG) or video (MP4) with [caption].
  Future<PublishResult> publish({required Uint8List bytes, required String mimeType, required String caption, required List<SocialTarget> targets}) async {
    final r = await call('socialPublish', {
      'media': base64Encode(bytes),
      'mimeType': mimeType,
      'caption': caption,
      'targets': [for (final t in targets) t.name],
    });
    SocialTarget? of(Object? v) => SocialTarget.values.where((t) => t.name == v).firstOrNull;
    return PublishResult(
      posted: [if (r['posted'] is List) ...(r['posted'] as List).map(of).whereType<SocialTarget>()],
      errors: {
        if (r['errors'] is Map)
          for (final e in (r['errors'] as Map).entries)
            if (of(e.key) != null) of(e.key)!: e.value.toString(),
      },
    );
  }
}
