// The reel MP4 writer: real duration in the header (WhatsApp showed 0:01
// for browser-recorded files that said 0), index before the data.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/features/grow/reel/mp4_muxer.dart';

int u32(Uint8List b, int o) => ByteData.sublistView(b).getUint32(o);
int find(Uint8List b, String type) {
  final t = type.codeUnits;
  for (var i = 0; i + 4 <= b.length; i++) {
    if (b[i] == t[0] && b[i + 1] == t[1] && b[i + 2] == t[2] && b[i + 3] == t[3]) return i;
  }
  return -1;
}

void main() {
  final samples = [for (var i = 0; i < 300; i++) Mp4Sample(Uint8List.fromList([0, 0, 0, 2, i % 256, 1]), key: i % 60 == 0)];
  final mp4 = muxH264Mp4(width: 1080, height: 1920, fps: 30, avcC: Uint8List.fromList([1, 0x64, 0, 0x28, 0xff, 0xe1, 0, 0]), samples: samples);

  test('boxes in order: ftyp, moov, mdat', () {
    expect(String.fromCharCodes(mp4.sublist(4, 8)), 'ftyp');
    final moov = find(mp4, 'moov'), mdat = find(mp4, 'mdat');
    expect(moov, greaterThan(0));
    expect(mdat, greaterThan(moov));
    expect(u32(mp4, mdat - 4), 300 * 6 + 8);
    expect(mdat - 4 + 300 * 6 + 8, mp4.length);
  });

  test('10 seconds in the header; sizes, key frames and data offset right', () {
    final mvhd = find(mp4, 'mvhd');
    expect(u32(mp4, mvhd + 16), 1000); // timescale
    expect(u32(mp4, mvhd + 20), 10000); // duration ms
    final mdhd = find(mp4, 'mdhd');
    expect(u32(mp4, mdhd + 20), 90000 * 10);
    final stss = find(mp4, 'stss');
    expect(u32(mp4, stss + 8), 5); // key frames at 1, 61, 121, 181, 241
    final stco = find(mp4, 'stco');
    final offset = u32(mp4, stco + 12);
    expect(mp4.sublist(offset, offset + 6), [0, 0, 0, 2, 0, 1]);
    final tkhd = find(mp4, 'tkhd');
    expect(u32(mp4, tkhd + 80) >> 16, 1080);
    expect(u32(mp4, tkhd + 84) >> 16, 1920);
  });
}
