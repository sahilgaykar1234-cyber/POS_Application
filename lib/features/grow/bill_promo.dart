/// Grow › promotions on bills: the offer line and Google review QR that are
/// added to every receipt (screen, PDF, browser print, thermal printer and
/// WhatsApp text). Pure helpers, unit-tested.
library;

/// Longest offer line kept (about 3 lines on a 58 mm receipt).
const int kBillPromoMaxLength = 120;

/// The review link if it is a usable web address (https only, because it is
/// printed as a QR code that customers scan), otherwise null.
String? reviewLinkOrNull(Object? raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty || s.length > 500) return null;
  final u = Uri.tryParse(s);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || !u.host.contains('.')) return null;
  return s;
}

/// The offer line, trimmed and shortened to [kBillPromoMaxLength].
String billPromoOf(Object? raw) {
  final s = (raw ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length <= kBillPromoMaxLength ? s : s.substring(0, kBillPromoMaxLength).trimRight();
}

/// Caption printed under the review QR code.
const String kReviewQrCaption = 'Loved it? Scan to review us on Google';
