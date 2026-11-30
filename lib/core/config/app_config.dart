/// Platform-wide constants. The product is a generic multi-cafe POS; each
/// cafe's own name/logo comes from its data, never from here.
class AppConfig {
  AppConfig._();

  static const String appName = 'BrandLift POS';
  static const String appTagline = 'Point of Sale for Cafes & Restaurants';

  /// Must match `setGlobalOptions({ region })` in functions/index.js.
  static const String functionsRegion = 'asia-south1';

  // ---------------------------------------------------------------------------
  // One-tap posting to Facebook & Instagram (Grow › Today).
  //
  // The App ID of BrandLift's Meta (Facebook) developer app. It is public;
  // the App Secret lives only in Cloud Functions (secret META_APP_SECRET).
  // Empty = not set up yet: "Post" then uses the phone's share sheet.
  // Must match META_APP_ID in functions/.env and the Graph API version there.
  // ---------------------------------------------------------------------------
  static const String metaAppId = '';
  static const String metaGraphVersion = 'v23.0';

  /// Permissions asked when a cafe connects its Facebook Page + Instagram.
  static const List<String> metaScopes = [
    'pages_show_list',
    'pages_read_engagement',
    'pages_manage_posts',
    'business_management',
    'instagram_basic',
    'instagram_content_publish',
  ];

  /// Page Facebook sends the person back to (web/meta-callback.html).
  static String metaRedirectUri(String origin) => '$origin/meta-callback.html';

  // ---------------------------------------------------------------------------
  // Username logins (e.g. "flammywood" / "123").
  //
  // Firebase Auth needs an email and a 6+ character password, so a username
  // login is stored as a Firebase account "<username>@pos.example.com" and the
  // typed PIN is prefixed before it is sent. Nothing is stored in Firestore.
  // MUST stay identical to tools/admin/lib/login.js.
  // ---------------------------------------------------------------------------
  static const String usernameDomain = 'pos.example.com';
  static const String pinPrefix = 'cafepos-';

  static bool isUsername(String input) => !input.contains('@');

  /// What the user typed (username or email) → Firebase Auth email.
  static String loginEmail(String input) {
    final s = input.trim().toLowerCase();
    return isUsername(s) ? '$s@$usernameDomain' : s;
  }

  /// What the user typed as password → Firebase Auth password.
  static String loginPassword(String identifier, String password) =>
      isUsername(identifier.trim()) ? '$pinPrefix$password' : password;

  /// "flammywood@pos.example.com" → "flammywood" (for display).
  static String displayLogin(String email) =>
      email.endsWith('@$usernameDomain') ? email.substring(0, email.length - usernameDomain.length - 1) : email;
}
