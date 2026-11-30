import 'dart:math' as math;

import '../poster_models.dart';

/// A reel is NOT the poster zoomed: it is a 10-second, 4-scene motion
/// design (hook → hero dish → offer/detail → brand outro) with kinetic
/// text, a popping price badge, photo camera moves, particles, scene
/// transitions. Silent (music can be added in Instagram). This file is the plan (what is
/// shown when); reel_engine_web.dart draws it. Pure (unit-tested).

enum ReelStyle { dish, combo, offer, festival, review, generic }

class ReelScript {
  const ReelScript({
    required this.style,
    required this.theme,
    required this.lang,
    required this.hook,
    required this.title,
    this.badge = '',
    this.detail = '',
    required this.shopName,
    this.phone = '',
    required this.cta,
    this.photoCount = 0,
    this.hasLogo = false,
  });

  final ReelStyle style;
  final PosterTheme theme;
  final PosterLang lang;

  /// Scene 1 big words ("Dish of the Day", "Happy Hour", greeting…).
  final String hook;

  /// Scene 2 main text (dish name, combo, greeting).
  final String title;

  /// Price / offer badge ('' = none).
  final String badge;

  /// Scene 3 line (typewriter).
  final String detail;
  final String shopName;
  final String phone;

  /// Outro button ("Order now", "Visit us today"…).
  final String cta;
  final int photoCount;
  final bool hasLogo;

  static const double seconds = 10;
  static const int width = 1080, height = 1920, fps = 30;

  // Scene boundaries (seconds).
  static const double hookEnd = 2.3, heroEnd = 6.6, detailEnd = 8.5;

  static ReelStyle styleOf(PosterTemplate t) => switch (t) {
        PosterTemplate.special || PosterTemplate.newItem => ReelStyle.dish,
        PosterTemplate.combo => ReelStyle.combo,
        PosterTemplate.happyHour => ReelStyle.offer,
        PosterTemplate.festival => ReelStyle.festival,
        PosterTemplate.reviewUs => ReelStyle.review,
        _ => ReelStyle.generic,
      };

  factory ReelScript.fromRecipe(PosterRecipe r, {required String shopName, String phone = '', int photoCount = 0, bool hasLogo = false}) {
    final style = styleOf(r.template);
    final title = r.title.trim().isNotEmpty ? r.title.trim() : r.headline.trim();
    return ReelScript(
      style: style,
      theme: PosterTheme.at(r.theme),
      lang: r.lang,
      hook: r.headline.trim().isNotEmpty ? r.headline.trim() : title,
      title: title,
      badge: r.offer.trim(),
      detail: r.detail.trim(),
      shopName: shopName.trim(),
      phone: phone.trim(),
      cta: PosterTexts.line(style == ReelStyle.review ? 'reviewCta' : (style == ReelStyle.festival ? 'visitToday' : 'orderNow'), r.lang),
      photoCount: r.usePhoto ? photoCount.clamp(0, 2) : 0,
      hasLogo: hasLogo,
    );
  }

  /// Which scene is on screen at [t]: 0 hook, 1 hero, 2 detail, 3 outro.
  static int sceneAt(double t) => t < hookEnd ? 0 : (t < heroEnd ? 1 : (t < detailEnd ? 2 : 3));
}

// --------------------------------------------------------------- motion ----

/// 0..1 progress of [t] between [a] and [b] (clamped).
double seg(double t, double a, double b) => b <= a ? (t >= b ? 1 : 0) : ((t - a) / (b - a)).clamp(0.0, 1.0);

double easeOutCubic(double x) => 1 - math.pow(1 - x, 3).toDouble();
double easeInCubic(double x) => x * x * x;
double easeInOutCubic(double x) => x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;

/// Overshoots a little, then settles (pop-in).
double easeOutBack(double x, [double s = 1.70158]) {
  final c3 = s + 1;
  return 1 + c3 * math.pow(x - 1, 3) + s * math.pow(x - 1, 2);
}

/// Springy bounce (badge pop).
double easeOutElastic(double x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  const c4 = (2 * math.pi) / 3;
  return math.pow(2, -10 * x) * math.sin((x * 10 - 0.75) * c4) + 1;
}

/// Linear interpolation.
double lerp(double a, double b, double x) => a + (b - a) * x;

/// Deterministic pseudo-random 0..1 for particle [i] and [salt] (same reel
/// every time it is made).
double rnd(int i, int salt) {
  final v = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453;
  return v - v.floorToDouble();
}

/// Characters shown by a typewriter at progress [x].
String typewriter(String text, double x) {
  final chars = text.runes.toList();
  final n = (chars.length * x.clamp(0.0, 1.0)).round();
  return String.fromCharCodes(chars.take(n));
}
