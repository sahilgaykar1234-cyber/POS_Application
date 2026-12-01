import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

enum ShareFileResult { shared, cancelled, unsupported }

bool get canPrintHtml => true;

/// Prints [html] from a hidden iframe: only the receipt is printed, never the
/// app around it. Resolves when the print dialog has been opened.
Future<void> printHtml(String html) async {
  final frame = web.document.createElement('iframe') as web.HTMLIFrameElement;
  frame.setAttribute('aria-hidden', 'true');
  frame.style.cssText = 'position:fixed;right:0;bottom:0;width:1px;height:1px;border:0;opacity:0;pointer-events:none;';
  final loaded = Completer<void>();
  frame.onload = ((web.Event _) {
    if (!loaded.isCompleted) loaded.complete();
  }).toJS;
  frame.srcdoc = html.toJS;
  web.document.body!.append(frame);
  await loaded.future.timeout(const Duration(seconds: 5), onTimeout: () {});
  // Let the logo image decode before the print snapshot.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  final w = frame.contentWindow;
  if (w == null) throw StateError('Could not open the print view');
  w.focus();
  w.print();
  // Keep the frame while the print dialog may still read it.
  Timer(const Duration(minutes: 1), () => frame.remove());
}

web.File _file(Uint8List bytes, String fileName, String mimeType) =>
    web.File([bytes.toJS].toJS, fileName, web.FilePropertyBag(type: mimeType));

bool canShareFile(String fileName, String mimeType) {
  try {
    final probe = _file(Uint8List(1), fileName, mimeType);
    return web.window.navigator.canShare(web.ShareData(files: [probe].toJS));
  } catch (_) {
    return false;
  }
}

/// Opens the phone's share sheet with the file attached (the user picks
/// WhatsApp and the chat, then sends). Nothing is sent automatically.
Future<ShareFileResult> shareFile(Uint8List bytes, String fileName, String mimeType, {String? text}) async {
  final f = _file(bytes, fileName, mimeType);
  final data = text == null ? web.ShareData(files: [f].toJS) : web.ShareData(files: [f].toJS, text: text);
  try {
    if (!web.window.navigator.canShare(data)) return ShareFileResult.unsupported;
    await web.window.navigator.share(data).toDart;
    return ShareFileResult.shared;
  } catch (e) {
    // AbortError = the user closed the share sheet.
    return e.toString().contains('AbortError') ? ShareFileResult.cancelled : ShareFileResult.unsupported;
  }
}

/// Saves the file (e.g. to attach it in WhatsApp Web).
void downloadFile(Uint8List bytes, String fileName, String mimeType) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}

/// Downloads [url] into memory (e.g. a menu photo for a poster). Null if it
/// fails – Firebase Storage needs a CORS setting for this (docs/SETUP.md).
Future<Uint8List?> fetchBytes(String url) async {
  try {
    final res = await web.window.fetch(url.toJS).toDart;
    if (!res.ok) return null;
    final buf = await res.arrayBuffer().toDart;
    return buf.toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Opens [url] in a new tab.
void openInNewTab(String url) => web.window.open(url, '_blank');

/// The web address the app runs on, e.g. "https://suratpos.web.app".
String currentOrigin() => web.window.location.origin;

/// A short video made in the browser.
class RecordedVideo {
  const RecordedVideo(this.bytes, this.mimeType);
  final Uint8List bytes;
  final String mimeType;
  bool get isMp4 => mimeType.contains('mp4');
}

Future<web.HTMLImageElement> _loadImage(Uint8List bytes, String mime) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  try {
    final img = web.HTMLImageElement()..src = url;
    await img.decode().toDart;
    return img;
  } finally {
    Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
  }
}

/// PNG → JPEG (Instagram only accepts JPEG photos). Null if it fails.
Future<Uint8List?> pngToJpeg(Uint8List png, {double quality = 0.92}) async {
  try {
    final img = await _loadImage(png, 'image/png');
    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
      ..width = img.naturalWidth
      ..height = img.naturalHeight;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    ctx.fillStyle = '#ffffff'.toJS;
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(img, 0, 0);
    final done = Completer<web.Blob?>();
    canvas.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/jpeg', quality.toJS);
    final blob = await done.future.timeout(const Duration(seconds: 10));
    if (blob == null) return null;
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Shrinks a photo so its longest side is at most [maxSide] and saves it
/// as JPEG (white behind transparent parts). Null if the browser can't.
Future<Uint8List?> shrinkImage(Uint8List bytes, String mime, {int maxSide = 800, double quality = 0.8}) async {
  try {
    final img = await _loadImage(bytes, mime).timeout(const Duration(seconds: 15));
    final w = img.naturalWidth, h = img.naturalHeight;
    if (w == 0 || h == 0) return null;
    final scale = (maxSide / (w > h ? w : h)).clamp(0.0, 1.0);
    final cw = (w * scale).round(), ch = (h * scale).round();
    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
      ..width = cw
      ..height = ch;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    ctx.fillStyle = '#ffffff'.toJS;
    ctx.fillRect(0, 0, cw, ch);
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImageScaled(img, 0, 0, cw.toDouble(), ch.toDouble());
    final done = Completer<web.Blob?>();
    canvas.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/jpeg', quality.toJS);
    final blob = await done.future.timeout(const Duration(seconds: 10));
    if (blob == null) return null;
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Best video type this browser can record: MP4 first (Instagram needs
/// it), else WebM. Null if it can't record at all.
String? recordableVideoType() {
  try {
    for (final t in const ['video/mp4;codecs=avc1', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm']) {
      if (web.MediaRecorder.isTypeSupported(t)) return t;
    }
  } catch (_) {}
  return null;
}

/// A [seconds]-long vertical video from a poster image: a slow zoom-in with
/// a fade at the start ("Ken Burns"), recorded in the browser – nothing is
/// uploaded. Null if this browser can't record video.
Future<RecordedVideo?> zoomVideo(Uint8List png, {int seconds = 8, int fps = 30}) async {
  final type = recordableVideoType();
  if (type == null) return null;
  try {
    final img = await _loadImage(png, 'image/png');
    final w = img.naturalWidth, h = img.naturalHeight;
    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
      ..width = w
      ..height = h;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    void frame(double t) {
      // t: 0..1. Ease-out zoom from 100 % to 108 %, fade in over the first 0.4 s.
      final e = 1 - (1 - t) * (1 - t);
      final scale = 1 + 0.08 * e;
      final dw = w * scale, dh = h * scale;
      ctx.globalAlpha = 1;
      ctx.fillStyle = '#000000'.toJS;
      ctx.fillRect(0, 0, w, h);
      ctx.globalAlpha = (t * seconds / 0.4).clamp(0, 1).toDouble();
      ctx.drawImage(img, (w - dw) / 2, (h - dh) / 2, dw, dh);
      ctx.globalAlpha = 1;
    }

    frame(0);
    final stream = canvas.captureStream(fps);
    final recorder = web.MediaRecorder(stream, web.MediaRecorderOptions(mimeType: type, videoBitsPerSecond: 5000000));
    final chunks = <web.Blob>[];
    final stopped = Completer<void>();
    recorder.ondataavailable = ((web.BlobEvent e) {
      if (e.data.size > 0) chunks.add(e.data);
    }).toJS;
    recorder.onstop = ((web.Event _) => stopped.complete()).toJS;
    recorder.start(1000);
    final sw = Stopwatch()..start();
    final total = seconds * 1000;
    final ticker = Timer.periodic(Duration(milliseconds: (1000 / fps).round()), (_) {
      frame((sw.elapsedMilliseconds / total).clamp(0, 1).toDouble());
    });
    await Future<void>.delayed(Duration(milliseconds: total + 150));
    ticker.cancel();
    recorder.stop();
    await stopped.future.timeout(const Duration(seconds: 10));
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
    final blob = web.Blob(chunks.toJS, web.BlobPropertyBag(type: type.split(';').first));
    final bytes = (await blob.arrayBuffer().toDart).toDart.asUint8List();
    return bytes.isEmpty ? null : RecordedVideo(bytes, type.split(';').first);
  } catch (_) {
    return null;
  }
}

/// Opens [url] in a popup (e.g. "Log in with Facebook") and waits for the
/// page at our own origin to post back {code, state} or {error}. Null if
/// the popup was blocked or closed.
Future<Map<String, String>?> oauthPopup(String url, {Duration timeout = const Duration(minutes: 5)}) async {
  final popup = web.window.open(url, 'brandlift_connect', 'width=600,height=720');
  if (popup == null) return null;
  final done = Completer<Map<String, String>?>();
  final origin = web.window.location.origin;
  final JSFunction handler = ((web.MessageEvent e) {
    if (e.origin != origin || done.isCompleted) return;
    final data = e.data.dartify();
    if (data is Map && data['type'] == 'brandlift-oauth') {
      done.complete({for (final k in ['code', 'state', 'error']) if (data[k] != null) k: data[k].toString()});
    }
  }).toJS;
  web.window.addEventListener('message', handler);
  final watch = Timer.periodic(const Duration(milliseconds: 700), (_) {
    if (popup.closed && !done.isCompleted) {
      // Give a just-sent message a moment to arrive.
      Timer(const Duration(milliseconds: 500), () {
        if (!done.isCompleted) done.complete(null);
      });
    }
  });
  try {
    return await done.future.timeout(timeout, onTimeout: () => null);
  } finally {
    watch.cancel();
    web.window.removeEventListener('message', handler);
  }
}

/// A temporary address for [bytes] (e.g. to play a video just made).
String objectUrl(Uint8List bytes, String mimeType) =>
    web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType)));

void revokeObjectUrl(String url) => web.URL.revokeObjectURL(url);
