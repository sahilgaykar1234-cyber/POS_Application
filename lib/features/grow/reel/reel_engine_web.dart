import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

import '../../../core/web/browser_io.dart';
import 'mp4_muxer.dart';
import 'reel_script.dart';

/// Draws and records a [ReelScript] in the browser: canvas 2D at 30 fps.
/// Encoded frame by frame with WebCodecs into a proper MP4 (real duration,
/// so WhatsApp/Instagram show 0:10, and no dropped frames). Browsers
/// without WebCodecs fall back to MediaRecorder. Silent video. Nothing is
/// uploaded.

bool get _hasWebCodecs => web.window.has('VideoEncoder') && web.window.has('VideoFrame');

bool get canMakeReels => _hasWebCodecs || recordableVideoType() != null;

// ------------------------------------------------------------------ fonts --

const _family = 'ReelSans, ReelDeva, ReelGuj, sans-serif';
Future<void>? _fonts;

/// The app's own fonts (Inter + Noto for Hindi/Marathi/Gujarati), so reels
/// look like the app and Indian scripts render offline.
Future<void> _loadFonts() => _fonts ??= () async {
      Future<void> one(String family, String asset) async {
        try {
          final url = ui_web.assetManager.getAssetUrl(asset);
          final face = web.FontFace(family, 'url($url)'.toJS);
          await face.load().toDart;
          web.document.fonts.add(face);
        } catch (_) {}
      }

      await Future.wait([
        one('ReelSans', 'assets/fonts/Inter-ExtraBold.ttf'),
        one('ReelDeva', 'assets/fonts/NotoSansDevanagari-Bold.ttf'),
        one('ReelGuj', 'assets/fonts/NotoSansGujarati-Bold.ttf'),
      ]);
    }();

Future<web.HTMLImageElement?> _image(Uint8List? bytes) async {
  if (bytes == null || bytes.isEmpty) return null;
  final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
  try {
    final img = web.HTMLImageElement()..src = url;
    await img.decode().toDart;
    return img;
  } catch (_) {
    return null;
  } finally {
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }
}

String _css(Color c, [double alpha = 1]) {
  final v = c.toARGB32();
  final a = ((v >> 24) & 0xff) / 255 * alpha;
  return 'rgba(${(v >> 16) & 0xff},${(v >> 8) & 0xff},${v & 0xff},${a.toStringAsFixed(3)})';
}

// ---------------------------------------------------------------- painter --

/// Draws frame [t] (seconds) of a reel.
class ReelPainter {
  ReelPainter(this.ctx, this.s, {this.photos = const [], this.logo});

  final web.CanvasRenderingContext2D ctx;
  final ReelScript s;
  final List<web.HTMLImageElement> photos;
  final web.HTMLImageElement? logo;

  static const double w = 1080, h = 1920;

  void _fill(String css) => ctx.fillStyle = css.toJS;
  void _font(double px, [int weight = 800]) => ctx.font = '$weight ${px.round()}px $_family';

  void frame(double t) {
    ctx.save();
    _background(t);
    switch (ReelScript.sceneAt(t)) {
      case 0:
        _hook(t);
      case 1:
        _hero(t);
      case 2:
        _detail(t);
      default:
        _outro(t);
    }
    _transitions(t);
    _progressBar(t);
    ctx.restore();
  }

  // Background: brand gradient + drifting light blobs (+ confetti on festivals).
  void _background(double t) {
    final g = ctx.createLinearGradient(0, 0, w * 0.4, h);
    g.addColorStop(0, _css(s.theme.top));
    g.addColorStop(1, _css(s.theme.bottom));
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);
    for (var i = 0; i < 4; i++) {
      final x = w * (0.2 + 0.6 * rnd(i, 1)) + math.sin(t * 0.7 + i) * 90;
      final y = h * (0.15 + 0.7 * rnd(i, 2)) + math.cos(t * 0.5 + i * 2) * 120;
      final r = 220 + 160 * rnd(i, 3);
      final rg = ctx.createRadialGradient(x, y, 0, x, y, r);
      rg.addColorStop(0, _css(s.theme.accent, 0.18));
      rg.addColorStop(1, _css(s.theme.accent, 0));
      ctx.fillStyle = rg;
      ctx.fillRect(x - r, y - r, r * 2, r * 2);
    }
    if (s.style == ReelStyle.festival) _confetti(t);
  }

  void _confetti(double t) {
    final colors = [s.theme.accent, const Color(0xFFFFFFFF), const Color(0xFFF472B6), const Color(0xFF34D399), const Color(0xFF60A5FA)];
    for (var i = 0; i < 70; i++) {
      final speed = 180 + 260 * rnd(i, 4);
      final y = ((rnd(i, 5) * h + t * speed) % (h + 80)) - 40;
      final x = rnd(i, 6) * w + math.sin(t * 2 + i) * 30;
      ctx.save();
      ctx.translate(x, y);
      ctx.rotate(t * (1 + rnd(i, 7) * 3) + i);
      _fill(_css(colors[i % colors.length], 0.9));
      ctx.fillRect(-9, -5, 18, 10);
      ctx.restore();
    }
  }

  // Scene 1 – hook: logo pops, then the headline word by word.
  void _hook(double t) {
    final out = easeInCubic(seg(t, 1.95, ReelScript.hookEnd));
    ctx.save();
    ctx.globalAlpha = 1 - out;
    ctx.translate(0, -160 * out);

    final pop = easeOutBack(seg(t, 0.05, 0.6));
    _logoBadge(w / 2, 360, 120 * pop);
    ctx.globalAlpha = (1 - out) * seg(t, 0.35, 0.8);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    _font(46, 700);
    _fill(_css(s.theme.ink, 0.95));
    ctx.fillText(s.shopName.toUpperCase(), w / 2, 540);
    ctx.globalAlpha = 1 - out;

    // Kinetic headline.
    final fs = _fitFont(s.hook, w - 140, 150, 3);
    _font(fs);
    final lines = _wrap(s.hook, w - 140);
    final words = <(String, int, int)>[];
    for (var li = 0; li < lines.length; li++) {
      final ws = lines[li].split(' ');
      for (var wi = 0; wi < ws.length; wi++) {
        words.add((ws[wi], li, wi));
      }
    }
    final lh = fs * 1.12;
    final top = h * 0.5 - (lines.length - 1) * lh / 2;
    for (var li = 0; li < lines.length; li++) {
      final ws = lines[li].split(' ');
      final widths = [for (final x in ws) ctx.measureText(x).width];
      final space = ctx.measureText(' ').width;
      final total = widths.fold<double>(0, (a, b) => a + b) + space * (ws.length - 1);
      var x = (w - total) / 2;
      for (var wi = 0; wi < ws.length; wi++) {
        final idx = words.indexWhere((e) => e.$2 == li && e.$3 == wi);
        final p = seg(t, 0.55 + idx * 0.13, 0.95 + idx * 0.13);
        final e = easeOutBack(p);
        ctx.save();
        ctx.globalAlpha = (1 - out) * p;
        ctx.translate(x + widths[wi] / 2, top + li * lh + 90 * (1 - e));
        ctx.scale(0.6 + 0.4 * e, 0.6 + 0.4 * e);
        ctx.textAlign = 'center';
        ctx.shadowColor = 'rgba(0,0,0,0.35)';
        ctx.shadowBlur = 24;
        _fill(_css(s.theme.ink));
        ctx.fillText(ws[wi], 0, 0);
        ctx.restore();
        x += widths[wi] + space;
      }
    }
    // Accent underline grows.
    final bar = easeOutCubic(seg(t, 1.2, 1.7));
    _fill(_css(s.theme.accent));
    _roundRect(w / 2 - 220 * bar, top + (lines.length - 1) * lh + fs * 0.75, 440 * bar, 16, 8);
    ctx.fill();
    ctx.restore();
  }

  // Scene 2 – hero: photo with a camera move, name wipes in, badge pops.
  void _hero(double t) {
    final p = seg(t, ReelScript.hookEnd, ReelScript.heroEnd);
    final out = easeInCubic(seg(t, ReelScript.heroEnd - 0.35, ReelScript.heroEnd));
    ctx.save();
    ctx.translate(0, -h * 0.25 * out);
    ctx.globalAlpha = 1 - out * 0.6;

    if (photos.isNotEmpty) {
      if (photos.length >= 2 && s.style == ReelStyle.combo) {
        final a = easeOutCubic(seg(t, ReelScript.hookEnd, ReelScript.hookEnd + 0.6));
        _photoRect(photos[0], -w * (1 - a), 0, w, h * 0.5, p, 1);
        _photoRect(photos[1], w * (1 - a), h * 0.5, w, h * 0.5, p, -1);
        // Spinning "+".
        final pp = easeOutBack(seg(t, ReelScript.hookEnd + 0.5, ReelScript.hookEnd + 1.0));
        ctx.save();
        ctx.translate(w / 2, h * 0.5);
        ctx.rotate((1 - pp) * math.pi);
        ctx.scale(pp, pp);
        _fill(_css(s.theme.accent));
        ctx.beginPath();
        ctx.arc(0, 0, 80, 0, math.pi * 2);
        ctx.fill();
        _fill(_css(s.theme.onAccent));
        _font(120);
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('+', 0, 6);
        ctx.restore();
      } else {
        _photoRect(photos[0], 0, 0, w, h, p, 1);
      }
      // Darken the bottom for the text.
      final g = ctx.createLinearGradient(0, h * 0.45, 0, h);
      g.addColorStop(0, 'rgba(0,0,0,0)');
      g.addColorStop(1, 'rgba(0,0,0,0.82)');
      ctx.fillStyle = g;
      ctx.fillRect(0, h * 0.45, w, h * 0.55);
    } else {
      _sunburst(t);
    }

    // Dish name: accent bar wipes, then the text slides out of it.
    final hasPhoto = photos.isNotEmpty;
    final fs = _fitFont(s.title, w - 160, hasPhoto ? 104 : 140, hasPhoto ? 2 : 3);
    _font(fs);
    final lines = _wrap(s.title, w - 160);
    final lh = fs * 1.12;
    final baseY = hasPhoto ? h - 420 - (lines.length - 1) * lh : h * 0.42 - (lines.length - 1) * lh / 2;
    final wipe = easeOutCubic(seg(t, ReelScript.hookEnd + 0.35, ReelScript.hookEnd + 0.75));
    _fill(_css(s.theme.accent));
    _roundRect(70, baseY - fs * 0.75, 18, (lines.length - 1) * lh + fs * 1.5 * wipe, 9);
    ctx.fill();
    for (var i = 0; i < lines.length; i++) {
      final a = easeOutCubic(seg(t, ReelScript.hookEnd + 0.55 + i * 0.12, ReelScript.hookEnd + 1.05 + i * 0.12));
      ctx.save();
      ctx.beginPath();
      ctx.rect(100, baseY + i * lh - lh, w - 120, lh * 1.6);
      ctx.clip();
      ctx.textAlign = 'left';
      ctx.textBaseline = 'middle';
      ctx.shadowColor = 'rgba(0,0,0,0.45)';
      ctx.shadowBlur = 20;
      _fill(hasPhoto ? 'rgba(255,255,255,1)' : _css(s.theme.ink));
      ctx.fillText(lines[i], 120 - 260 * (1 - a), baseY + i * lh);
      ctx.restore();
    }

    // Price / offer badge: elastic pop, burst, shine, gentle pulse.
    if (s.badge.isNotEmpty) {
      final pt = ReelScript.hookEnd + 1.25;
      final pop = easeOutElastic(seg(t, pt, pt + 0.9));
      final cx = w - 250.0, cy = hasPhoto ? h * 0.56 : h * 0.68;
      _burst(cx, cy, seg(t, pt, pt + 0.8));
      ctx.save();
      ctx.translate(cx, cy);
      ctx.rotate(-0.35 * (1 - pop) - 0.08);
      final pulse = 1 + 0.035 * math.sin((t - pt) * 6) * seg(t, pt + 1, pt + 1.2);
      ctx.scale(pop * pulse, pop * pulse);
      ctx.shadowColor = 'rgba(0,0,0,0.4)';
      ctx.shadowBlur = 40;
      _fill(_css(s.theme.accent));
      ctx.beginPath();
      _star(0, 0, 200, 176, 18);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.strokeStyle = 'rgba(255,255,255,0.9)'.toJS;
      ctx.lineWidth = 8;
      ctx.beginPath();
      ctx.arc(0, 0, 150, 0, math.pi * 2);
      ctx.stroke();
      // Shine sweep.
      final sh = seg(t, pt + 0.9, pt + 1.5);
      if (sh > 0 && sh < 1) {
        ctx.save();
        ctx.beginPath();
        ctx.arc(0, 0, 176, 0, math.pi * 2);
        ctx.clip();
        final sx = lerp(-260, 260, sh);
        final sg = ctx.createLinearGradient(sx - 60, -200, sx + 60, 200);
        sg.addColorStop(0, 'rgba(255,255,255,0)');
        sg.addColorStop(0.5, 'rgba(255,255,255,0.55)');
        sg.addColorStop(1, 'rgba(255,255,255,0)');
        ctx.fillStyle = sg;
        ctx.fillRect(-200, -200, 400, 400);
        ctx.restore();
      }
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      _fill(_css(s.theme.onAccent));
      final bf = _fitFont(s.badge, 250, 86, 2);
      _font(bf);
      final bl = _wrap(s.badge, 250);
      for (var i = 0; i < bl.length; i++) {
        ctx.fillText(bl[i], 0, (i - (bl.length - 1) / 2) * bf * 1.05);
      }
      ctx.restore();
    }
    ctx.restore();
  }

  // Scene 3 – offer stamp / review stars / detail line (typewriter).
  void _detail(double t) {
    final a = ReelScript.heroEnd;
    final inP = easeOutCubic(seg(t, a, a + 0.45));
    final out = easeInCubic(seg(t, ReelScript.detailEnd - 0.3, ReelScript.detailEnd));
    ctx.save();
    ctx.translate(0, h * 0.3 * (1 - inP) - 120 * out);
    ctx.globalAlpha = 1 - out;
    // Panel.
    _fill(_css(s.theme.accent, 0.14));
    _roundRect(70, h * 0.28, w - 140, h * 0.44, 60);
    ctx.fill();

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    var y = h * 0.4;
    if (s.style == ReelStyle.review) {
      for (var i = 0; i < 5; i++) {
        final sp = easeOutBack(seg(t, a + 0.3 + i * 0.12, a + 0.6 + i * 0.12));
        ctx.save();
        ctx.translate(w / 2 + (i - 2) * 150, y);
        ctx.scale(sp, sp);
        _fill(_css(s.theme.accent == const Color(0xFFFFFFFF) ? const Color(0xFFFBBF24) : s.theme.accent));
        ctx.beginPath();
        _star(0, 0, 62, 26, 5);
        ctx.fill();
        ctx.restore();
      }
      y += 200;
    } else if (s.badge.isNotEmpty && (s.style == ReelStyle.offer || s.style == ReelStyle.combo)) {
      // Stamp drops in with an impact ring.
      final st = seg(t, a + 0.3, a + 0.65);
      final sc = lerp(2.4, 1, easeOutCubic(st));
      ctx.save();
      ctx.translate(w / 2, y);
      ctx.rotate(-0.12);
      ctx.scale(sc, sc);
      ctx.globalAlpha = (1 - out) * st;
      final fs = _fitFont(s.badge, w - 300, 170, 1);
      _font(fs);
      _fill(_css(s.theme.ink));
      ctx.fillText(s.badge, 0, 0);
      ctx.restore();
      final ring = seg(t, a + 0.65, a + 1.2);
      if (ring > 0 && ring < 1) {
        ctx.save();
        ctx.globalAlpha = (1 - ring) * 0.8;
        ctx.strokeStyle = _css(s.theme.accent).toJS;
        ctx.lineWidth = 14 * (1 - ring) + 2;
        ctx.beginPath();
        ctx.arc(w / 2, y, 200 + 400 * ring, 0, math.pi * 2);
        ctx.stroke();
        ctx.restore();
      }
      y += 220;
    } else {
      final fs = _fitFont(s.title, w - 240, 110, 2);
      _font(fs);
      _fill(_css(s.theme.ink));
      final lines = _wrap(s.title, w - 240);
      for (var i = 0; i < lines.length; i++) {
        ctx.fillText(lines[i], w / 2, y + i * fs * 1.1);
      }
      y += 140 + (lines.length - 1) * fs * 1.1;
    }
    final text = s.detail.isNotEmpty ? s.detail : s.cta;
    final fs = _fitFont(text, w - 240, 64, 3);
    _font(fs, 700);
    _fill(_css(s.theme.ink, 0.95));
    final shown = typewriter(text, seg(t, a + 0.7, a + 1.6));
    final lines = _wrap(shown, w - 240);
    for (var i = 0; i < lines.length; i++) {
      ctx.fillText(lines[i], w / 2, y + i * fs * 1.25);
    }
    ctx.restore();
  }

  // Scene 4 – brand outro with a pulsing call to action.
  void _outro(double t) {
    final a = ReelScript.detailEnd;
    final p = easeOutBack(seg(t, a, a + 0.5));
    _logoBadge(w / 2, h * 0.34, 170 * p);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.globalAlpha = seg(t, a + 0.2, a + 0.6);
    final fs = _fitFont(s.shopName, w - 160, 92, 2);
    _font(fs);
    _fill(_css(s.theme.ink));
    final lines = _wrap(s.shopName, w - 160);
    for (var i = 0; i < lines.length; i++) {
      ctx.fillText(lines[i], w / 2, h * 0.5 + i * fs * 1.1);
    }
    // CTA pill.
    final c = easeOutBack(seg(t, a + 0.4, a + 0.8));
    final pulse = 1 + 0.05 * math.sin((t - a) * 7) * seg(t, a + 0.8, a + 1.0);
    ctx.save();
    ctx.translate(w / 2, h * 0.64);
    ctx.scale(c * pulse, c * pulse);
    _font(60);
    final tw = ctx.measureText(s.cta).width + 120;
    ctx.shadowColor = 'rgba(0,0,0,0.35)';
    ctx.shadowBlur = 30;
    _fill(_css(s.theme.accent));
    _roundRect(-tw / 2, -70, tw, 140, 70);
    ctx.fill();
    ctx.shadowBlur = 0;
    _fill(_css(s.theme.onAccent));
    ctx.fillText(s.cta, 0, 4);
    ctx.restore();
    if (s.phone.isNotEmpty) {
      ctx.globalAlpha = seg(t, a + 0.7, a + 1.0);
      _font(56, 700);
      _fill(_css(s.theme.ink, 0.95));
      ctx.fillText(s.phone, w / 2, h * 0.75);
    }
    ctx.globalAlpha = 1;
  }

  // Circle wipe between hook and hero; flash into the outro.
  void _transitions(double t) {
    final c = seg(t, ReelScript.hookEnd - 0.3, ReelScript.hookEnd + 0.3);
    if (c > 0 && c < 1) {
      final r = math.sin(c * math.pi) * h * 1.1;
      _fill(_css(s.theme.accent));
      ctx.beginPath();
      ctx.arc(w / 2, h / 2, r, 0, math.pi * 2);
      ctx.fill();
    }
    final f = seg(t, ReelScript.detailEnd - 0.08, ReelScript.detailEnd + 0.25);
    if (f > 0 && f < 1) {
      _fill('rgba(255,255,255,${(math.sin(f * math.pi) * 0.6).toStringAsFixed(3)})');
      ctx.fillRect(0, 0, w, h);
    }
  }

  void _progressBar(double t) {
    _fill('rgba(255,255,255,0.25)');
    ctx.fillRect(60, 70, w - 120, 8);
    _fill('rgba(255,255,255,0.9)');
    ctx.fillRect(60, 70, (w - 120) * (t / ReelScript.seconds).clamp(0, 1), 8);
  }

  // ---------------------------------------------------------- pieces ----

  void _logoBadge(double x, double y, double r) {
    if (r <= 0.5) return;
    ctx.save();
    ctx.shadowColor = 'rgba(0,0,0,0.3)';
    ctx.shadowBlur = 30;
    _fill('#ffffff');
    ctx.beginPath();
    ctx.arc(x, y, r, 0, math.pi * 2);
    ctx.fill();
    ctx.shadowBlur = 0;
    final l = logo;
    if (l != null && l.naturalWidth > 0) {
      ctx.beginPath();
      ctx.arc(x, y, r * 0.86, 0, math.pi * 2);
      ctx.clip();
      final k = math.min(r * 1.5 / l.naturalWidth, r * 1.5 / l.naturalHeight);
      ctx.drawImage(l, x - l.naturalWidth * k / 2, y - l.naturalHeight * k / 2, l.naturalWidth * k, l.naturalHeight * k);
    } else {
      _fill(_css(s.theme.top));
      _font(r);
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(s.shopName.isEmpty ? '★' : s.shopName.characters1.toUpperCase(), x, y + r * 0.05);
    }
    ctx.restore();
  }

  /// Photo cover-fitted in a rect, with a slow zoom + pan ([dir] = pan side).
  void _photoRect(web.HTMLImageElement img, double x, double y, double rw, double rh, double p, int dir) {
    final iw = img.naturalWidth.toDouble(), ih = img.naturalHeight.toDouble();
    if (iw == 0 || ih == 0) return;
    final zoom = lerp(1.18, 1.02, easeInOutCubic(p));
    final k = math.max(rw / iw, rh / ih) * zoom;
    final dw = iw * k, dh = ih * k;
    final pan = lerp(-1, 1, p) * dir * (dw - rw) / 2;
    ctx.save();
    ctx.beginPath();
    ctx.rect(x, y, rw, rh);
    ctx.clip();
    ctx.drawImage(img, x + (rw - dw) / 2 + pan, y + (rh - dh) / 2, dw, dh);
    ctx.restore();
  }

  void _sunburst(double t) {
    ctx.save();
    ctx.translate(w / 2, h * 0.45);
    ctx.rotate(t * 0.25);
    _fill(_css(s.theme.accent, 0.08));
    for (var i = 0; i < 16; i++) {
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.arc(0, 0, h, i * math.pi / 8, i * math.pi / 8 + math.pi / 16);
      ctx.closePath();
      ctx.fill();
    }
    ctx.restore();
  }

  void _burst(double x, double y, double p) {
    if (p <= 0 || p >= 1) return;
    for (var i = 0; i < 14; i++) {
      final ang = i / 14 * math.pi * 2 + rnd(i, 9);
      final d = 180 + 220 * easeOutCubic(p) * (0.6 + 0.4 * rnd(i, 10));
      _fill(_css(i.isEven ? s.theme.accent : const Color(0xFFFFFFFF), 1 - p));
      ctx.beginPath();
      ctx.arc(x + math.cos(ang) * d, y + math.sin(ang) * d, 12 * (1 - p) + 3, 0, math.pi * 2);
      ctx.fill();
    }
  }

  void _star(double cx, double cy, double outer, double inner, int points) {
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outer : inner;
      final a = i * math.pi / points - math.pi / 2;
      final px = cx + math.cos(a) * r, py = cy + math.sin(a) * r;
      if (i == 0) {
        ctx.moveTo(px, py);
      } else {
        ctx.lineTo(px, py);
      }
    }
    ctx.closePath();
  }

  void _roundRect(double x, double y, double rw, double rh, double r) {
    final rr = math.min(r, math.min(rw.abs(), rh.abs()) / 2);
    ctx.beginPath();
    ctx.moveTo(x + rr, y);
    ctx.arcTo(x + rw, y, x + rw, y + rh, rr);
    ctx.arcTo(x + rw, y + rh, x, y + rh, rr);
    ctx.arcTo(x, y + rh, x, y, rr);
    ctx.arcTo(x, y, x + rw, y, rr);
    ctx.closePath();
  }

  List<String> _wrap(String text, double maxW) {
    final out = <String>[];
    var line = '';
    for (final word in text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty)) {
      final next = line.isEmpty ? word : '$line $word';
      if (line.isNotEmpty && ctx.measureText(next).width > maxW) {
        out.add(line);
        line = word;
      } else {
        line = next;
      }
    }
    if (line.isNotEmpty) out.add(line);
    return out.isEmpty ? [''] : out;
  }

  /// Largest font size (≤ [max]) that fits [text] in [maxLines] lines.
  double _fitFont(String text, double maxW, double max, int maxLines) {
    var size = max;
    while (size > 36) {
      _font(size);
      final lines = _wrap(text, maxW);
      final widest = lines.map((l) => ctx.measureText(l).width).fold<double>(0, math.max);
      if (lines.length <= maxLines && widest <= maxW) break;
      size -= 6;
    }
    return size;
  }
}

extension on String {
  String get characters1 => runes.isEmpty ? '' : String.fromCharCode(runes.first);
}

// -------------------------------------------------------------- recorder --

/// Records [script] as a video (about [ReelScript.seconds] seconds of real
/// time). [onProgress] gets 0..1. Null if this browser can't record video.
Future<RecordedVideo?> makeReel(
  ReelScript script, {
  List<Uint8List> photos = const [],
  Uint8List? logo,
  void Function(double progress)? onProgress,
}) async {
  if (_hasWebCodecs) {
    try {
      final mp4 = await _encodeMp4(script, photos: photos, logo: logo, onProgress: onProgress);
      if (mp4 != null) return mp4;
    } catch (_) {
      // Fall back to the recorder below.
    }
  }
  final type = recordableVideoType();
  if (type == null) return null;
  await _loadFonts();
  final imgs = [for (final p in photos) await _image(p)].whereType<web.HTMLImageElement>().toList();
  final logoImg = await _image(logo);

  final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = ReelScript.width
    ..height = ReelScript.height;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
  final painter = ReelPainter(ctx, script, photos: imgs, logo: logoImg);
  painter.frame(0);

  // Frames are pushed one by one (captureStream(0) + requestFrame), so none
  // are lost when the browser paints less often (e.g. a dimmed screen).
  final stream = canvas.captureStream(0);
  final track = stream.getVideoTracks().toDart.first as web.CanvasCaptureMediaStreamTrack;
  try {
    final recorder = web.MediaRecorder(stream, web.MediaRecorderOptions(mimeType: type, videoBitsPerSecond: 6000000));
    final chunks = <web.Blob>[];
    final stopped = Completer<void>();
    recorder.ondataavailable = ((web.BlobEvent e) {
      if (e.data.size > 0) chunks.add(e.data);
    }).toJS;
    recorder.onstop = ((web.Event _) => stopped.complete()).toJS;
    recorder.start(1000);
    track.requestFrame();
    final sw = Stopwatch()..start();
    final totalMs = (ReelScript.seconds * 1000).round();
    final ticker = Timer.periodic(Duration(milliseconds: (1000 / ReelScript.fps).floor()), (_) {
      final t = sw.elapsedMilliseconds / 1000;
      painter.frame(math.min(t, ReelScript.seconds));
      track.requestFrame();
      onProgress?.call((t / ReelScript.seconds).clamp(0, 1).toDouble());
    });
    await Future<void>.delayed(Duration(milliseconds: totalMs + 200));
    ticker.cancel();
    recorder.stop();
    await stopped.future.timeout(const Duration(seconds: 10));
    final mime = type.split(';').first;
    final blob = web.Blob(chunks.toJS, web.BlobPropertyBag(type: mime));
    final bytes = (await blob.arrayBuffer().toDart).toDart.asUint8List();
    return bytes.isEmpty ? null : RecordedVideo(bytes, mime);
  } finally {
    for (final tr in stream.getTracks().toDart) {
      tr.stop();
    }
  }
}

const _avcCodecs = ['avc1.640028', 'avc1.4d0028', 'avc1.42e028', 'avc1.640032', 'avc1.42e032'];

/// Frame-by-frame H.264 encode, then a plain MP4 with the real duration.
/// Runs faster than real time on most phones and never drops frames.
Future<RecordedVideo?> _encodeMp4(
  ReelScript script, {
  List<Uint8List> photos = const [],
  Uint8List? logo,
  void Function(double progress)? onProgress,
}) async {
  const w = ReelScript.width, h = ReelScript.height, fps = ReelScript.fps;
  web.VideoEncoderConfig config(String codec) => web.VideoEncoderConfig(
        codec: codec,
        width: w,
        height: h,
        bitrate: 6000000,
        framerate: fps,
      );
  web.VideoEncoderConfig? chosen;
  for (final c in _avcCodecs) {
    try {
      final s = await web.VideoEncoder.isConfigSupported(config(c)).toDart;
      if (s.supported) {
        chosen = config(c);
        break;
      }
    } catch (_) {}
  }
  if (chosen == null) return null;

  await _loadFonts();
  final imgs = [for (final p in photos) await _image(p)].whereType<web.HTMLImageElement>().toList();
  final logoImg = await _image(logo);
  final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = w
    ..height = h;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
  final painter = ReelPainter(ctx, script, photos: imgs, logo: logoImg);

  final samples = <Mp4Sample>[];
  Uint8List? avcC;
  Object? failure;
  final encoder = web.VideoEncoder(web.VideoEncoderInit(
    output: ((web.EncodedVideoChunk chunk, [JSObject? meta]) {
      final data = Uint8List(chunk.byteLength);
      chunk.copyTo(data.toJS);
      samples.add(Mp4Sample(data, key: chunk.type == 'key'));
      final desc = meta?.getProperty<JSObject?>('decoderConfig'.toJS)?.getProperty<JSAny?>('description'.toJS);
      if (desc != null && avcC == null) {
        avcC = desc.isA<JSArrayBuffer>()
            ? (desc as JSArrayBuffer).toDart.asUint8List()
            : Uint8List.fromList((desc as JSUint8Array).toDart);
      }
    }).toJS,
    error: ((JSAny e) => failure = e).toJS,
  ));
  try {
    encoder.configure(chosen);
    final total = (ReelScript.seconds * fps).round();
    final frameUs = 1000000 ~/ fps;
    for (var i = 0; i < total; i++) {
      if (failure != null) return null;
      painter.frame(i / fps);
      final frame = web.VideoFrame(canvas, web.VideoFrameInit(timestamp: i * frameUs, duration: frameUs));
      encoder.encode(frame, web.VideoEncoderEncodeOptions(keyFrame: i % (fps * 2) == 0));
      frame.close();
      // Don't queue too many frames; let the page breathe so the progress
      // bar moves.
      while (encoder.encodeQueueSize > 6) {
        await Future<void>.delayed(const Duration(milliseconds: 4));
      }
      if (i % 3 == 0) {
        onProgress?.call(i / total);
        await Future<void>.delayed(Duration.zero);
      }
    }
    await encoder.flush().toDart.timeout(const Duration(seconds: 30));
    onProgress?.call(1);
    if (failure != null || avcC == null || samples.length < total ~/ 2) return null;
    return RecordedVideo(muxH264Mp4(width: w, height: h, fps: fps, avcC: avcC!, samples: samples), 'video/mp4');
  } finally {
    try {
      encoder.close();
    } catch (_) {}
  }
}

/// Draws one frame into a fresh canvas and returns it as PNG (cover image /
/// tests).
Future<Uint8List?> reelFrame(ReelScript script, double t, {List<Uint8List> photos = const [], Uint8List? logo}) async {
  await _loadFonts();
  final imgs = [for (final p in photos) await _image(p)].whereType<web.HTMLImageElement>().toList();
  final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = ReelScript.width
    ..height = ReelScript.height;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
  ReelPainter(ctx, script, photos: imgs, logo: await _image(logo)).frame(t);
  final done = Completer<web.Blob?>();
  canvas.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/png');
  final b = await done.future;
  return b == null ? null : (await b.arrayBuffer().toDart).toDart.asUint8List();
}
