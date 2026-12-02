import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../grow/bill_promo.dart';
import '../orders/bill.dart' show discountLabelOf;
import '../orders/bill_numbers.dart';

/// The receipt as ESC/POS bytes for a 58 mm thermal printer. Shared by the
/// USB and Bluetooth printers, so both print exactly the same bill.
class EscPosReceipt {
  EscPosReceipt._();

  /// 58mm paper = 32 characters per line. 80mm wala ho to 48 kar dena.
  static const int lineWidth = 32;

  /// Logo ki width (dots). 58mm paper max 384. 160-200 achha lagta hai.
  static const int logoWidth = 160;

  // ------------------------------------------------------ ESC/POS basics ---
  static final List<int> _b = [];

  static void _raw(List<int> bytes) => _b.addAll(bytes);

  static void _text(String s) {
    for (final c in s.codeUnits) {
      _b.add(c < 128 ? c : 63); // non-ASCII -> '?'
    }
  }

  static void _line(String s) {
    _text(s);
    _b.add(0x0A);
  }

  static void _align(int n) => _raw([0x1B, 0x61, n]); // 0 left, 1 center, 2 right
  static void _bold(bool on) => _raw([0x1B, 0x45, on ? 1 : 0]);
  static void _size(int n) => _raw([0x1D, 0x21, n]); // 0x00 normal, 0x11 double, 0x01 tall
  static void _divider() => _line('-' * lineWidth);

  /// Native ESC/POS QR code (GS ( k, model 2). Printers without QR support
  /// skip these bytes; the caption under it still prints.
  static void _qr(String data, {int moduleSize = 5}) {
    final bytes = utf8.encode(data);
    if (bytes.length > 700) return;
    final len = bytes.length + 3;
    _raw([0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]); // model 2
    _raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, moduleSize]); // module size
    _raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]); // error correction M
    _raw([0x1D, 0x28, 0x6B, len & 0xFF, (len >> 8) & 0xFF, 0x31, 0x50, 0x30, ...bytes]); // store
    _raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]); // print
    _b.add(0x0A);
  }

  static String _s(dynamic v) => (v ?? '').toString().trim();

  // Receipt screen jaisa: hamesha 2 decimal (₹ printer me nahi hota, isliye Rs).
  static String _money(num v) => 'Rs ${v.toStringAsFixed(2)}';

  /// Words ke hisaab se wrap (word beech me nahi tutta).
  static List<String> _wrapWords(String text, int width) {
    final out = <String>[];
    var cur = '';
    for (var w in text.split(RegExp(r'\s+'))) {
      if (w.isEmpty) continue;
      while (w.length > width) {
        if (cur.isNotEmpty) {
          out.add(cur);
          cur = '';
        }
        out.add(w.substring(0, width));
        w = w.substring(width);
      }
      if (cur.isEmpty) {
        cur = w;
      } else if (cur.length + 1 + w.length <= width) {
        cur = '$cur $w';
      } else {
        out.add(cur);
        cur = w;
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  /// Wrapped lines, current alignment me.
  static void _para(String s) {
    for (final l in _wrapWords(s, lineWidth)) {
      _line(l);
    }
  }

  /// Center me wrapped text (optional bold).
  static void _centerText(String s, {bool bold = false}) {
    if (s.isEmpty) return;
    _align(1);
    _bold(bold);
    _para(s);
    _bold(false);
    _align(0);
  }

  /// Left + right ek line me. Jagah na ho to 2 line me.
  static void _lr(String l, String r) {
    final pad = lineWidth - l.length - r.length;
    if (pad < 1) {
      _line(l);
      _align(2);
      _line(r);
      _align(0);
    } else {
      _line('$l${' ' * pad}$r');
    }
  }

  /// Shop name: chhota ho to bada font, lamba ho to 2 line, bahut lamba
  /// ho to normal bold font me wrap.
  static void _title(String name) {
    final t = name.trim();
    _align(1);
    _bold(true);
    final big = _wrapWords(t, lineWidth ~/ 2);
    if (big.length <= 2) {
      _size(0x11);
      for (final l in big) {
        _line(l);
      }
    } else {
      _size(0x00);
      _para(t);
    }
    _size(0x00);
    _bold(false);
    _align(0);
  }

  // ------------------------------------------------------------- Logo -------
  /// Base64 image -> ESC/POS raster bytes (GS v 0), Floyd-Steinberg dither.
  static Future<List<int>> _logoBytes(String b64) async {
    final bytes = base64Decode(b64);
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: logoWidth);
    final frame = await codec.getNextFrame();
    final img = frame.image;
    final w = img.width;
    final h = img.height;
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return [];

    // grayscale (transparent = white)
    final gray = List<double>.filled(w * h, 255);
    for (int i = 0; i < w * h; i++) {
      final r = bd.getUint8(i * 4);
      final g = bd.getUint8(i * 4 + 1);
      final bl = bd.getUint8(i * 4 + 2);
      final a = bd.getUint8(i * 4 + 3) / 255.0;
      final lum = 0.299 * r + 0.587 * g + 0.114 * bl;
      gray[i] = lum * a + 255 * (1 - a);
    }

    // dither
    final black = List<bool>.filled(w * h, false);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final i = y * w + x;
        final old = gray[i];
        final nw = old < 128 ? 0.0 : 255.0;
        black[i] = nw == 0.0;
        final err = old - nw;
        if (x + 1 < w) gray[i + 1] += err * 7 / 16;
        if (y + 1 < h) {
          if (x > 0) gray[i + w - 1] += err * 3 / 16;
          gray[i + w] += err * 5 / 16;
          if (x + 1 < w) gray[i + w + 1] += err * 1 / 16;
        }
      }
    }

    final wb = (w + 7) >> 3;
    final out = <int>[
      0x1D, 0x76, 0x30, 0x00,
      wb & 0xFF, (wb >> 8) & 0xFF,
      h & 0xFF, (h >> 8) & 0xFF,
    ];
    for (int y = 0; y < h; y++) {
      for (int xb = 0; xb < wb; xb++) {
        int byte = 0;
        for (int bit = 0; bit < 8; bit++) {
          final x = xb * 8 + bit;
          if (x < w && black[y * w + x]) byte |= (0x80 >> bit);
        }
        out.add(byte);
      }
    }
    return out;
  }

  // ----------------------------------------------------------- Helpers ------
  // Receipt screen jaisa: pehle completedAt, phir createdAt, warna abhi ka time.
  static DateTime _orderDate(Map<String, dynamic> order) {
    for (final key in ['completedAt', 'createdAt']) {
      final ts = order[key];
      if (ts != null) {
        try {
          return (ts as dynamic).toDate() as DateTime;
        } catch (_) {}
      }
    }
    return DateTime.now();
  }

  // ------------------------------------------------------------ Receipt -----
  /// [settings] keys: shopLogoBase64, shopName, tagline, address,
  /// mobileNumber, gstNumber, receiptHeader, receiptFooter, thankYouMessage
  static Future<Uint8List> build({
    required Map<String, dynamic> order,
    required Map<String, dynamic> settings,
    String? orderId,
  }) async {
    _b.clear();
    _raw([0x1B, 0x40]); // init

    // ---- Logo ----
    final logo = _s(settings['shopLogoBase64']);
    if (logo.isNotEmpty) {
      try {
        final bytes = await _logoBytes(logo);
        if (bytes.isNotEmpty) {
          _align(1);
          _raw(bytes);
          _b.add(0x0A);
          _align(0);
        }
      } catch (_) {
        // logo fail ho to bhi receipt print ho
      }
    }

    // ---- Shop details ----
    final shopName = _s(settings['shopName']);
    _title(shopName.isEmpty ? 'SHOP' : shopName.toUpperCase());
    _centerText(_s(settings['tagline']));
    _centerText(_s(settings['address']));
    final phoneShop = _s(settings['mobileNumber']);
    if (phoneShop.isNotEmpty) _centerText('Phone: $phoneShop', bold: true);
    final gst = _s(settings['gstNumber']);
    if (gst.isNotEmpty) _centerText('GSTIN: $gst', bold: true);

    _divider();
    _centerText(_s(settings['receiptHeader']));
    _divider();

    // ---- Bill info ----
    final dt = _orderDate(order);
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStr =
        '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
    // Sequential bill number (26-27/0042); old orders keep #ABCDEF.
    final bill = displayBillNo(order, orderId ?? '');
    _lr(bill.isEmpty ? '' : 'Bill: $bill', dateStr);

    final tableNo = _s(order['tableNo']);
    final table = tableNo.isNotEmpty
        ? (tableNo.toLowerCase().contains('table') ? tableNo : 'Table $tableNo')
        : (order['tokenNo'] != null ? 'Takeaway - Token #${order['tokenNo']}' : 'Counter / Takeaway');
    final rawStatus = _s(order['paymentStatus']);
    final mode = (rawStatus.isEmpty ? 'PAID' : rawStatus)
        .replaceAll('paid_', '')
        .toUpperCase();
    _bold(true);
    _lr(table + ' :', 'Mode: $mode');
    _bold(false);

    final cname = _s(order['customerName']);
    if (cname.trim().isNotEmpty && cname.trim().toLowerCase() != 'walk-in guest') {
      _para('Name: $cname');
    }

    // ---- Items ----
    const nameW = 16, qtyW = 4, amtW = 12;
    _divider();
    _bold(true);
    _line('ITEM'.padRight(nameW) + 'QTY'.padLeft(qtyW) + 'AMOUNT'.padLeft(amtW));
    _bold(false);
    _divider();

    final items = (order['items'] as List?) ?? [];
    double computedSubtotal = 0;
    for (final it in items) {
      final qty = ((it['qty'] ?? 1) as num).toInt();
      final price = ((it['price'] ?? 0) as num).toDouble();
      final size = _s(it['size']);
      final label = (size.isEmpty || size == 'Standard')
          ? _s(it['name'])
          : '${_s(it['name'])} ($size)';
      final amount = price * qty;
      computedSubtotal += amount;

      final nameLines = _wrapWords(label, nameW);
      if (nameLines.isEmpty) nameLines.add('');
      for (int i = 0; i < nameLines.length; i++) {
        if (i == 0) {
          _line(nameLines[i].padRight(nameW) +
              '$qty'.padLeft(qtyW) +
              _money(amount).padLeft(amtW));
        } else {
          _line(nameLines[i]);
        }
      }
      final note = _s(it['note']);
      if (note.isNotEmpty) {
        _align(0);
        _para('  Note: $note');
      }
    }
    _divider();

    // ---- Totals ----
    // Receipt screen ka same formula
    final subtotal =
        ((order['subtotal'] ?? order['totalPrice'] ?? computedSubtotal) as num)
            .toDouble();
    final total = ((order['totalPrice'] ?? subtotal) as num).toDouble();
    final showGst = settings['showGst'] == true || order['hasGst'] == true;
    final gstPct = double.tryParse(
            (settings['gstPercentage'] ?? order['gstPercentage'] ?? '5')
                .toString()) ??
        5.0;
    // Discount (if any) is taken off before GST; old bills have none, so the
    // numbers below are unchanged for them.
    final discount = ((order['discountGiven'] ?? 0) as num).toDouble();
    final taxable = subtotal - discount;
    final taxAmount = showGst
        ? (total - taxable > 0 ? total - taxable : taxable * (gstPct / 100.0))
        : 0.0;

    _lr('Subtotal:', _money(subtotal));
    if (discount > 0) {
      _lr('${discountLabelOf(order).replaceAll('₹', 'Rs ')}:', '-${_money(discount)}');
    }
    if (showGst) {
      _lr('GST ($gstPct%):', _money(taxAmount));
    }
    _divider();
    _bold(true);
    _size(0x01); // double height
    _lr('GRAND TOTAL:', _money(total));
    _size(0x00);
    _bold(false);
    _divider();

    // ---- Footer ----
    _centerText(_s(settings['thankYouMessage']), bold: true);
    _centerText(_s(settings['receiptFooter']));

    // ---- Grow › bill promotions (not on cancelled bills) ----
    if (_s(order['status']).toLowerCase() != 'cancelled') {
      final promo = billPromoOf(settings['billPromoText']);
      if (promo.isNotEmpty) {
        _divider();
        _centerText(promo, bold: true);
      }
      final review = reviewLinkOrNull(settings['googleReviewUrl']);
      if (review != null) {
        _divider();
        _align(1);
        _qr(review);
        _align(0);
        _centerText(kReviewQrCaption);
      }
    }
    _centerText('* POWERED BY CAFE POS *');

    _raw([0x0A, 0x0A, 0x0A, 0x0A]); // feed
    _raw([0x1D, 0x56, 0x42, 0x00]); // cut (cutter na ho to ignore)

    return Uint8List.fromList(_b);
  }
}
