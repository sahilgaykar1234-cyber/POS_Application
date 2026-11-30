import 'dart:convert';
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

  static TextStyle _style(double size, Color color, {FontWeight weight = FontWeight.w700, double height = 1.12}) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        decoration: TextDecoration.none,
      );

  String? get _qrData => switch (recipe.qr) {
        PosterQr.none => null,
        PosterQr.review => inputs.reviewUrl,
        PosterQr.link => recipe.link.trim().isEmpty ? null : recipe.link.trim(),
      };

  @override
  Widget build(BuildContext context) {
    final t = PosterTheme.at(recipe.theme);
    final story = recipe.size == PosterSize.story;
    final w = recipe.size.width, h = recipe.size.height;
    final photos = recipe.usePhoto ? inputs.photos : const <Uint8List>[];
    final qr = _qrData;

    return SizedBox(
      width: w,
      height: h,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.top, t.bottom]),
        ),
        child: Stack(
          children: [
            // Soft decoration circles.
            Positioned(right: -160, top: -160, child: _circle(460, t.accent.withValues(alpha: 0.12))),
            Positioned(left: -120, bottom: story ? 380 : 160, child: _circle(300, t.accent.withValues(alpha: 0.08))),
            Padding(
              padding: EdgeInsets.fromLTRB(64, story ? 120 : 56, 64, story ? 120 : 52),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _brand(t),
                  SizedBox(height: story ? 72 : 36),
                  if (recipe.headline.trim().isNotEmpty) _headline(t),
                  SizedBox(height: story ? 48 : 28),
                  Expanded(child: _middle(t, photos, story)),
                  SizedBox(height: story ? 48 : 24),
                  if (recipe.detail.trim().isNotEmpty)
                    Text(recipe.detail.trim(), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: _style(story ? 46 : 38, t.ink.withValues(alpha: 0.92), weight: FontWeight.w500, height: 1.25)),
                  if (recipe.showContact || qr != null) ...[
                    SizedBox(height: story ? 64 : 28),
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

  Widget _circle(double d, Color c) => Container(width: d, height: d, decoration: BoxDecoration(shape: BoxShape.circle, color: c));

  Widget _brand(PosterTheme t) {
    Uint8List? logo;
    try {
      if (inputs.logoBase64 != null) logo = base64Decode(inputs.logoBase64!);
    } catch (_) {}
    final name = inputs.shopName.trim();
    return Row(
      children: [
        if (logo != null) ...[
          Container(
            width: 104,
            height: 104,
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            clipBehavior: Clip.antiAlias,
            child: Image.memory(logo, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ),
          const SizedBox(width: 28),
        ],
        Expanded(
          child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(46, t.ink, weight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _headline(PosterTheme t) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(999)),
          child: Text(recipe.headline.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(44, t.onAccent, weight: FontWeight.w800)),
        ),
      );

  Widget _middle(PosterTheme t, List<Uint8List> photos, bool story) {
    final title = recipe.title.trim();
    final offer = recipe.offer.trim();
    if (recipe.template == PosterTemplate.dailyFlyer) return _menuBoard(t, title, story);
    if (photos.isEmpty) {
      // Big type poster.
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (title.isNotEmpty)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 952),
                  child: Text(title, textAlign: TextAlign.center, maxLines: 3, style: _style(story ? 120 : 104, t.ink, weight: FontWeight.w800, height: 1.08)),
                ),
              ),
            ),
          if (offer.isNotEmpty) ...[
            SizedBox(height: story ? 56 : 32),
            _offerBadge(t, offer, story ? 300 : 240),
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
              if (offer.isNotEmpty) Positioned(right: -24, bottom: -24, child: _offerBadge(t, offer, story ? 280 : 220)),
            ],
          ),
        ),
        if (title.isNotEmpty) ...[
          SizedBox(height: story ? 48 : 28),
          Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: _style(story ? 76 : 62, t.ink, weight: FontWeight.w800)),
        ],
      ],
    );
  }

  /// Counter flyer: one dish per line, "Name — ₹price".
  Widget _menuBoard(PosterTheme t, String title, bool story) {
    final lines = title.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).take(6).toList();
    final fs = story ? 58.0 : 48.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 44, vertical: story ? 48 : 28),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(36), border: Border.all(color: t.accent.withValues(alpha: 0.6), width: 3)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final l in lines)
            Builder(builder: (_) {
              final i = l.lastIndexOf(' — ');
              final name = i < 0 ? l : l.substring(0, i);
              final price = i < 0 ? '' : l.substring(i + 3);
              return Row(
                children: [
                  Icon(Icons.circle, size: fs * 0.3, color: t.accent),
                  const SizedBox(width: 20),
                  Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(fs, t.ink, weight: FontWeight.w700))),
                  if (price.isNotEmpty) ...[
                    const SizedBox(width: 20),
                    Text(price, style: _style(fs, t.accent, weight: FontWeight.w800)),
                  ],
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

  Widget _offerBadge(PosterTheme t, String offer, double d) => Container(
        width: d,
        height: d,
        padding: EdgeInsets.all(d * 0.12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.accent,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 6),
          boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: d * 0.9),
            child: Text(offer, textAlign: TextAlign.center, maxLines: 3, style: _style(d * 0.2, t.onAccent, weight: FontWeight.w800, height: 1.05)),
          ),
        ),
      );

  Widget _footer(PosterTheme t, String? qr, bool story) {
    final fs = story ? 36.0 : 30.0;
    Widget line(IconData icon, String text, int maxLines) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: EdgeInsets.only(top: fs * 0.12), child: Icon(icon, size: fs * 1.05, color: t.accent)),
              const SizedBox(width: 14),
              Expanded(
                child: Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis,
                    style: _style(fs, t.ink.withValues(alpha: 0.95), weight: FontWeight.w600, height: 1.3)),
              ),
            ],
          ),
        );
    final contact = <Widget>[
      if (inputs.phone.trim().isNotEmpty) line(Icons.call_rounded, inputs.phone.trim(), 1),
      if (inputs.address.trim().isNotEmpty) line(Icons.location_on_rounded, inputs.address.trim(), 3),
    ];
    final qrSize = story ? 220.0 : 176.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: recipe.showContact && contact.isNotEmpty
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: contact)
              : const SizedBox.shrink(),
        ),
        if (qr != null) ...[
          const SizedBox(width: 24),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: QrImageView(data: qr, size: qrSize, padding: EdgeInsets.zero, backgroundColor: Colors.white),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: qrSize + 24,
                child: Text(PosterTexts.qrCaption(recipe.qr, recipe.lang), textAlign: TextAlign.center, maxLines: 2,
                    style: _style(story ? 28 : 24, t.ink, weight: FontWeight.w700, height: 1.2)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
