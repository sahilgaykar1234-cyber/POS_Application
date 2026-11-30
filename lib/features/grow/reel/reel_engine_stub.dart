import 'dart:typed_data';

import '../../../core/web/browser_io.dart';
import 'reel_script.dart';

/// Reels are made in the browser (web app only).
bool get canMakeReels => false;

Future<RecordedVideo?> makeReel(
  ReelScript script, {
  List<Uint8List> photos = const [],
  Uint8List? logo,
  void Function(double progress)? onProgress,
}) async =>
    null;

Future<Uint8List?> reelFrame(ReelScript script, double t, {List<Uint8List> photos = const [], Uint8List? logo}) async => null;
