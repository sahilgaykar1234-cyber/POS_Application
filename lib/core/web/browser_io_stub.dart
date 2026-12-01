import 'dart:typed_data';

/// Result of trying to hand a file to the phone's share sheet.
enum ShareFileResult { shared, cancelled, unsupported }

/// Browser printing is web-only.
bool get canPrintHtml => false;
Future<void> printHtml(String html) async => throw UnsupportedError('Printing needs the web app');

bool canShareFile(String fileName, String mimeType) => false;
Future<ShareFileResult> shareFile(Uint8List bytes, String fileName, String mimeType, {String? text}) async =>
    ShareFileResult.unsupported;

void downloadFile(Uint8List bytes, String fileName, String mimeType) {}

Future<Uint8List?> fetchBytes(String url) async => null;

void openInNewTab(String url) {}

String currentOrigin() => '';

class RecordedVideo {
  const RecordedVideo(this.bytes, this.mimeType);
  final Uint8List bytes;
  final String mimeType;
  bool get isMp4 => mimeType.contains('mp4');
}

Future<Uint8List?> pngToJpeg(Uint8List png, {double quality = 0.92}) async => null;
Future<Uint8List?> shrinkImage(Uint8List bytes, String mime, {int maxSide = 800, double quality = 0.8}) async => null;

String? recordableVideoType() => null;

Future<RecordedVideo?> zoomVideo(Uint8List png, {int seconds = 8, int fps = 30}) async => null;

Future<Map<String, String>?> oauthPopup(String url, {Duration timeout = const Duration(minutes: 5)}) async => null;

String objectUrl(Uint8List bytes, String mimeType) => '';

void revokeObjectUrl(String url) {}
