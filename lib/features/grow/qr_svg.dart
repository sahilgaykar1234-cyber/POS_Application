import 'package:qr/qr.dart';

/// [data] as a QR code in plain SVG (for the browser-printed receipt, which
/// is a standalone HTML page). Null if the text is too long for a QR code.
String? qrSvg(String data, {String size = '26mm'}) {
  final QrImage img;
  try {
    img = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
  } catch (_) {
    return null;
  }
  final n = img.moduleCount;
  const quiet = 2;
  final b = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n + quiet * 2} ${n + quiet * 2}" '
        'width="$size" height="$size" shape-rendering="crispEdges">')
    ..write('<rect width="100%" height="100%" fill="#fff"/><path fill="#000" d="');
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (img.isDark(y, x)) b.write('M${x + quiet} ${y + quiet}h1v1h-1z');
    }
  }
  b.write('"/></svg>');
  return b.toString();
}
