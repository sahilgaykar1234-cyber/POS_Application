import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Menu photos are saved inside the menu item itself (Firestore), as a
/// small JPEG "data:" link — no Firebase Storage needed. Older items may
/// still have a normal https link; both work everywhere.
const kMenuPhotoMaxSide = 480;
const kMenuPhotoQuality = 0.72;

/// Largest photo kept in a menu item (Firestore documents max 1 MB).
const kMenuPhotoMaxBytes = 180 * 1024;

/// Phone photos up to this size can be picked; they are shrunk first.
const kMenuPhotoMaxInput = 15 * 1024 * 1024;

const _prefix = 'data:image/jpeg;base64,';

String menuPhotoDataUrl(Uint8List jpeg) => '$_prefix${base64Encode(jpeg)}';

bool isInlinePhoto(String? url) => url != null && url.startsWith('data:image/');

final Map<String, Uint8List?> _decoded = {};

/// The photo bytes for an inline photo, or null for a web link.
Uint8List? inlinePhotoBytes(String url) {
  if (!isInlinePhoto(url)) return null;
  return _decoded.putIfAbsent(url, () {
    try {
      return base64Decode(url.substring(url.indexOf(',') + 1));
    } catch (_) {
      return null;
    }
  });
}

/// Shows a menu photo whether it is inline or a web link.
Widget menuPhoto(String url, {BoxFit fit = BoxFit.cover, required Widget fallback}) {
  if (isInlinePhoto(url)) {
    final b = inlinePhotoBytes(url);
    if (b == null) return fallback;
    return Image.memory(b, fit: fit, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback);
  }
  return Image.network(url, fit: fit, errorBuilder: (_, _, _) => fallback);
}
