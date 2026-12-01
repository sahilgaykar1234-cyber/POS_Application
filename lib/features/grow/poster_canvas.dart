import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_theme.dart';
import 'poster_models.dart';

/// What a poster shows besides its recipe: the cafe's details and the
/// photos (already downloaded, so the poster can be saved as a PNG).
class PosterInputs {
  const PosterInputs({
    this.shopName = '',
    this.phone = '',
    this.address = '',
    this.logoBase64,
    this.reviewUrl,
    this.photos = const [],
  });
  final String shopName;
  final String phone;
  final String address;
  final String? logoBase64;
  final String? reviewUrl;

  /// 0–2 photos (menu items or a photo picked on this device).
  final List<Uint8List> photos;
}

/// The poster at its real pixel size (1080 × 1080 or 1080 × 1920). Wrap it
/// in a FittedBox to preview; capture it with a RepaintBoundary at
/// pixelRatio 1 to get the full-size PNG.
class PosterCanvas extends StatelessWidget {
  const PosterCanvas({super.key, required this.recipe, required this.inputs});
  final PosterRecipe recipe;
  final PosterInputs inputs;

  static TextStyle _style(double size, Color color, {FontWeight weight = FontWeight.w700, double height = 1.12, double spacing = 0, bool shadow = false}) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: spacing,
        decoration: TextDecoration.none,
        shadows: shadow ? const [Shadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 6))] : null,
      );

  /// Letter spacing only for Latin text (it breaks Indian scripts' joins).
  static double _track(String text, double v) => RegExp(r'^[\x00-\x7F₹—–]*$').hasMatch(text) ? v : 0;

  String? get _qrData => switch (recipe.qr) {
        PosterQr.none => null,
        PosterQr.review => inputs.reviewUrl,
        PosterQr.link => recipe.link.trim().isEmpty ? null : recipe.link.trim(),
      };

  IconData get _motif => switch (recipe.template) {
        PosterTemplate.festival => Icons.celebration_rounded,
        PosterTemplate.reviewUs => Icons.star_rounded,
        PosterTemplate.happyHour => Icons.local_cafe_rounded,
        PosterTemplate.combo => Icons.fastfood_rounded,
        PosterTemplate.announcement => Icons.campaign_rounded,
        _ => Icons.restaurant_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final t = PosterTheme.at(recipe.theme);
    final story = recipe.size == PosterSize.story;
    final w = recipe.size.width, h = recipe.size.height;
    final photos = recipe.usePhoto ? inputs.photos : const <Uint8List>[];
    final qr = _qrData;
    final detail = recipe.detail.trim();

    return SizedBox(
      width: w,
      height: h,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.top, t.bottom]),
        ),
        child: Stack(
          children: [
            // Light rays from the centre, a soft glow and a dotted corner:
            // depth without stealing attention from the dish.
            Positioned.fill(child: CustomPaint(painter: _RaysPainter(t.ink.withValues(alpha: 0.045), center: Alignment(0, story ? -0.1 : -0.05)))),
            Positioned(
              left: -w * 0.2,
              right: -w * 0.2,
              top: h * (story ? 0.18 : 0.12),
              height: h * 0.6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(colors: [t.accent.withValues(alpha: 0.18), t.accent.withValues(alpha: 0)]),
                ),
              ),
            ),
            Positioned(right: 40, top: story ? 300 : 150, child: CustomPaint(size: const Size(180, 180), painter: _DotsPainter(t.ink.withValues(alpha: 0.14)))),
            Positioned(left: 40, bottom: story ? 520 : 300, child: CustomPaint(size: const Size(140, 140), painter: _DotsPainter(t.ink.withValues(alpha: 0.1)))),
            if (photos.isEmpty && recipe.template != PosterTemplate.dailyFlyer)
              Positioned(
                right: -60,
                bottom: story ? 420 : 210,
                child: Transform.rotate(angle: -0.25, child: Icon(_motif, size: story ? 460 : 360, color: t.ink.withValues(alpha: 0.06))),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(60, story ? 110 : 48, 60, story ? 100 : 44),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _brand(t, story),
                  SizedBox(height: story ? 64 : 30),
                  if (recipe.headline.trim().isNotEmpty) _headline(t, story),
                  SizedBox(height: story ? 40 : 18),
                  Expanded(child: _middle(t, photos, story)),
                  if (detail.isNotEmpty) ...[
                    SizedBox(height: story ? 40 : 18),
                    _detail(t, detail, story),
                  ],
                  if (recipe.showContact || qr != null) ...[
                    SizedBox(height: story ? 56 : 24),
                    _footer(t, qr, story),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Logo + name, centred, with thin rules either side.
  Widget _brand(PosterTheme t, bool story) {
    Uint8List? logo;
    try {
      if (inputs.logoBase64 != null) logo = base64Decode(inputs.logoBase64!);
    } catch (_) {}
    final name = inputs.shopName.trim();
    final d = story ? 120.0 : 96.0;
    Widget rule() => Container(width: story ? 70 : 50, height: 3, color: t.accent.withValues(alpha: 0.8));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        rule(),
        const SizedBox(width: 22),
        if (logo != null) ...[
          Container(
            width: d,
            height: d,
            padding: EdgeInsets.all(d * 0.1),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: t.accent, width: 5),
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6))],
            ),
            clipBehavior: Clip.antiAlias,
            child: ClipOval(child: Image.memory(logo, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink())),
          ),
          const SizedBox(width: 22),
        ],
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _style(story ? 52 : 42, t.ink, weight: FontWeight.w900, spacing: _track(name, 1.5), shadow: true),
          ),
        ),
        const SizedBox(width: 22),
        rule(),
      ],
    );
  }

  /// Ribbon: "✦ New on the Menu ✦".
  Widget _headline(PosterTheme t, bool story) {
    final text = recipe.headline.trim();
    final fs = story ? 42.0 : 34.0;
    return Center(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: fs * 0.9, vertical: fs * 0.32),
        decoration: BoxDecoration(
          color: t.accent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 6))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: fs * 0.8, color: t.onAccent),
            SizedBox(width: fs * 0.4),
            Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(fs, t.onAccent, weight: FontWeight.w900, spacing: _track(text, 1.2)))),
            SizedBox(width: fs * 0.4),
            Icon(Icons.auto_awesome, size: fs * 0.8, color: t.onAccent),
          ],
        ),
      ),
    );
  }

  /// "—— Come taste it first! ——"
  Widget _detail(PosterTheme t, String detail, bool story) {
    final fs = story ? 44.0 : 34.0;
    Widget rule() => Expanded(child: Container(height: 2, color: t.ink.withValues(alpha: 0.35)));
    return Row(
      children: [
        rule(),
        const SizedBox(width: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Text(detail, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: _style(fs, t.ink, weight: FontWeight.w600, height: 1.25).copyWith(fontStyle: FontStyle.italic)),
        ),
        const SizedBox(width: 22),
        rule(),
      ],
    );
  }

  Widget _middle(PosterTheme t, List<Uint8List> photos, bool story) {
    final title = recipe.title.trim();
    final offer = recipe.offer.trim();
    if (recipe.template == PosterTemplate.dailyFlyer) return _menuBoard(t, title, story);
    if (photos.isEmpty) {
      // Big type poster: the dish name is the hero, price as a starburst.
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (title.isNotEmpty)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 940),
                  child: Text(title, textAlign: TextAlign.center, maxLines: 3,
                      style: _style(story ? 132 : 108, t.ink, weight: FontWeight.w900, height: 1.02, shadow: true)),
                ),
              ),
            ),
          if (offer.isNotEmpty) ...[
            SizedBox(height: story ? 56 : 26),
            _offerBadge(t, offer, story ? 320 : 230),
          ],
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Row(
                  children: [
                    for (var i = 0; i < photos.length; i++) ...[
                      if (i > 0) const SizedBox(width: 20),
                      Expanded(child: _photo(photos[i], t)),
                    ],
                  ],
                ),
              ),
              if (photos.length == 2)
                Center(
                  child: Container(
                    width: 96,
                    height: 96,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 6)),
                    child: Text('+', style: _style(64, t.onAccent, weight: FontWeight.w800, height: 1)),
                  ),
                ),
              if (offer.isNotEmpty) Positioned(right: -30, bottom: -30, child: _offerBadge(t, offer, story ? 290 : 220)),
            ],
          ),
        ),
        if (title.isNotEmpty) ...[
          SizedBox(height: story ? 44 : 22),
          Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: _style(story ? 80 : 64, t.ink, weight: FontWeight.w900, height: 1.05, shadow: true)),
        ],
      ],
    );
  }

  /// Counter flyer: one dish per line, "Name — ₹price".
  Widget _menuBoard(PosterTheme t, String title, bool story) {
    final lines = title.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).take(6).toList();
    final fs = story ? 58.0 : 46.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 44, vertical: story ? 48 : 26),
      decoration: BoxDecoration(color: t.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(32), border: Border.all(color: t.accent.withValues(alpha: 0.7), width: 3)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final l in lines)
            Builder(builder: (_) {
              final i = l.lastIndexOf(' — ');
              final name = i < 0 ? l : l.substring(0, i);
              final price = i < 0 ? '' : l.substring(i + 3);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Icon(Icons.star_rounded, size: fs * 0.6, color: t.accent),
                  const SizedBox(width: 16),
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(fs, t.ink, weight: FontWeight.w700))),
                  if (price.isNotEmpty) ...[
                    // Dotted leader between the dish and its price.
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(14, 0, 14, fs * 0.22),
                        child: CustomPaint(size: const Size(double.infinity, 4), painter: _LeaderPainter(t.ink.withValues(alpha: 0.4))),
                      ),
                    ),
                    Text(price, style: _style(fs, t.accent, weight: FontWeight.w900)),
                  ] else
                    const Spacer(),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _photo(Uint8List bytes, PosterTheme t) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          border: Border.all(color: Colors.white, width: 8),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 30, offset: Offset(0, 14))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => ColoredBox(color: t.bottom)),
      );

  /// Tilted starburst sticker with the price or offer.
  Widget _offerBadge(PosterTheme t, String offer, double d) => Transform.rotate(
        angle: -0.12,
        child: SizedBox(
          width: d,
          height: d,
          child: CustomPaint(
            painter: _StarburstPainter(t.accent, Colors.white),
            child: Padding(
              padding: EdgeInsets.all(d * 0.2),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: d * 0.9),
                    child: Text(offer, textAlign: TextAlign.center, maxLines: 3, style: _style(d * 0.22, t.onAccent, weight: FontWeight.w900, height: 1.02)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  /// Contact strip: phone and address on the left, QR on the right,
  /// in one rounded glass panel so it reads as a single block.
  Widget _footer(PosterTheme t, String? qr, bool story) {
    final fs = story ? 34.0 : 26.0;
    final phone = inputs.phone.trim();
    final address = inputs.address.trim();
    final showContact = recipe.showContact && (phone.isNotEmpty || address.isNotEmpty);
    final qrSize = story ? 190.0 : 128.0;
    Widget chip(IconData icon) => Container(
          width: fs * 1.6,
          height: fs * 1.6,
          decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
          child: Icon(icon, size: fs * 0.95, color: t.onAccent),
        );
    return Container(
      padding: EdgeInsets.all(story ? 28 : 18),
      decoration: BoxDecoration(
        color: t.ink.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: t.ink.withValues(alpha: 0.18), width: 2),
      ),
      child: Row(
        children: [
          Expanded(
            child: showContact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (phone.isNotEmpty)
                        Row(children: [
                          chip(Icons.call_rounded),
                          SizedBox(width: fs * 0.6),
                          Expanded(child: Text(phone, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(fs * 1.25, t.ink, weight: FontWeight.w800, spacing: 1))),
                        ]),
                      if (phone.isNotEmpty && address.isNotEmpty) SizedBox(height: fs * 0.55),
                      if (address.isNotEmpty)
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          chip(Icons.location_on_rounded),
                          SizedBox(width: fs * 0.6),
                          Expanded(
                            child: Text(address, maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: _style(fs, t.ink.withValues(alpha: 0.9), weight: FontWeight.w600, height: 1.3)),
                          ),
                        ]),
                    ],
                  )
                : Center(
                    child: Text(inputs.shopName.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(fs * 1.2, t.ink, weight: FontWeight.w800)),
                  ),
          ),
          if (qr != null) ...[
            SizedBox(width: story ? 28 : 20),
            Container(width: 2, height: qrSize, color: t.ink.withValues(alpha: 0.2)),
            SizedBox(width: story ? 28 : 20),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: QrImageView(data: qr, size: qrSize, padding: EdgeInsets.zero, backgroundColor: Colors.white),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: qrSize + 50,
                  child: Text(PosterTexts.qrCaption(recipe.qr, recipe.lang), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: _style(story ? 26 : 19, t.ink, weight: FontWeight.w800, height: 1.15)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.color, {required this.center});
  final Color color;
  final Alignment center;

  @override
  void paint(Canvas canvas, Size size) {
    final c = center.alongSize(size);
    final r = size.longestSide * 1.2;
    final paint = Paint()..color = color;
    const n = 18;
    for (var i = 0; i < n; i++) {
      final a = (i * 2) * math.pi / n;
      final b = a + math.pi / n;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + r * math.cos(a), c.dy + r * math.sin(a))
          ..lineTo(c.dx + r * math.cos(b), c.dy + r * math.sin(b))
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RaysPainter old) => old.color != color || old.center != center;
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const gap = 22.0;
    for (var y = 0.0; y <= size.height; y += gap) {
      for (var x = 0.0; x <= size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 4, p);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

class _LeaderPainter extends CustomPainter {
  _LeaderPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 14) {
      canvas.drawCircle(Offset(x, size.height / 2), 2.5, p);
    }
  }

  @override
  bool shouldRepaint(_LeaderPainter old) => old.color != color;
}

class _StarburstPainter extends CustomPainter {
  _StarburstPainter(this.fill, this.stroke);
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer * 0.86;
    const points = 22;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outer : inner;
      final a = -math.pi / 2 + i * math.pi / points;
      final o = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    path.close();
    // Flat offset shadow (drawShadow is slow to capture as a PNG).
    canvas.drawPath(path.shift(Offset(0, size.shortestSide * 0.04)), Paint()..color = const Color(0x33000000));
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawCircle(c, inner * 0.84, Paint()
      ..color = stroke.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.018);
  }

  @override
  bool shouldRepaint(_StarburstPainter old) => old.fill != fill || old.stroke != stroke;
}
