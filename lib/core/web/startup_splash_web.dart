import 'package:web/web.dart' as web;

/// Tells web/index.html that the app's first real screen is ready, so its
/// splash (the only one the user sees on web) can fade out.
void hideStartupSplash() {
  web.window.dispatchEvent(web.Event('brandlift-app-ready'));
}
