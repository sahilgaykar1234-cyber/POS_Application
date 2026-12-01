// Runs in a real browser: flutter test --platform chrome test/web/reel_web_test.dart
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import 'package:pos_app/features/grow/poster_models.dart';
import 'package:pos_app/features/grow/reel/reel_engine.dart';
import 'package:pos_app/features/grow/reel/reel_script.dart';

/// A 600×400 "food photo" made on a canvas.
Future<Uint8List> photo(String color) async {
  final c = web.document.createElement('canvas') as web.HTMLCanvasElement
    ..width = 600
    ..height = 400;
  final ctx = c.getContext('2d') as web.CanvasRenderingContext2D;
  ctx.fillStyle = color.toJS;
  ctx.fillRect(0, 0, 600, 400);
  ctx.fillStyle = '#ffffff'.toJS;
  ctx.beginPath();
  ctx.arc(300, 200, 120, 0, 6.3);
  ctx.fill();
  final done = Completer<web.Blob?>();
  c.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/png');
  return (await (await done.future)!.arrayBuffer().toDart).toDart.asUint8List();
}

ReelScript script(PosterTemplate t, PosterLang lang, {int photos = 1, String offer = '₹249'}) => ReelScript.fromRecipe(
      PosterRecipe.start(t, lang: lang).copyWith(title: t == PosterTemplate.combo ? 'Margherita + Thums Up' : 'Seven Cheese Wonder Pizza', offer: offer),
      shopName: 'Flamy Wood',
      phone: '98250 12345',
      photoCount: photos,
    );

void main() {
  test('records a 10-second animated video', () async {
    expect(canMakeReels, isTrue);
    final progress = <double>[];
    final v = await makeReel(script(PosterTemplate.combo, PosterLang.en, photos: 2), photos: [await photo('#b45309'), await photo('#15803d')], onProgress: progress.add);
    expect(v, isNotNull);
    expect(v!.mimeType, startsWith('video/'));
    expect(v.bytes.length, greaterThan(20 * 1024));
    expect(progress.last, closeTo(1, 0.05));
    // A real player must read the full length (WhatsApp showed 0:01 when
    // the file said duration 0).
    final video = web.document.createElement('video') as web.HTMLVideoElement..muted = true;
    final loaded = Completer<void>();
    video.onloadedmetadata = ((web.Event _) => loaded.complete()).toJS;
    video.src = web.URL.createObjectURL(web.Blob([v.bytes.toJS].toJS, web.BlobPropertyBag(type: v.mimeType)));
    await loaded.future.timeout(const Duration(seconds: 20));
    expect(v.mimeType, 'video/mp4');
    expect(video.duration, closeTo(ReelScript.seconds, 0.3));
    expect(video.videoWidth, ReelScript.width);
    // ignore: avoid_print
    print('reel: ${v.mimeType}, ${(v.bytes.length / 1024).round()} KB, ${video.duration}s');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('every style and language draws every moment without errors', () async {
    final p1 = await photo('#b45309'), p2 = await photo('#15803d');
    var i = 0;
    for (final t in PosterTemplate.values) {
      for (final lang in [PosterLang.en, PosterLang.gu, PosterLang.hi]) {
        for (final photos in [0, 1, 2]) {
          final s = script(t, lang, photos: photos);
          // One moment in each scene and transition, varied per case.
          for (final sec in [0.4 + (i++ % 3) * 0.3, 2.3, 3.6 + (i % 4) * 0.5, 7.2, 8.5, 9.6]) {
            final png = await reelFrame(s, sec, photos: [p1, p2].take(photos).toList());
            expect(png, isNotNull, reason: '$t $lang $photos @$sec');
            expect(png!.length, greaterThan(2000));
          }
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('frames differ over time (it is animated, not a still poster)', () async {
    final s = script(PosterTemplate.special, PosterLang.en);
    final p = await photo('#b45309');
    final a = await reelFrame(s, 0.3, photos: [p]);
    final b = await reelFrame(s, 1.5, photos: [p]);
    final c = await reelFrame(s, 4.0, photos: [p]);
    final d = await reelFrame(s, 9.5, photos: [p]);
    expect({a!.length, b!.length, c!.length, d!.length}.length, 4);
  });

}
