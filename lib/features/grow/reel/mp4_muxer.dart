import 'dart:convert';
import 'dart:typed_data';

/// One encoded H.264 frame in "avc" format (length-prefixed NAL units),
/// exactly as the browser's VideoEncoder gives it.
class Mp4Sample {
  const Mp4Sample(this.data, {required this.key});
  final Uint8List data;
  final bool key;
}

/// Writes a plain (not fragmented) MP4 with one H.264 video track and the
/// real duration in its header. Browser recorders write fragmented files
/// with duration 0, which WhatsApp shows as "0:01".
///
/// [avcC] is the encoder's decoder description (AVCDecoderConfigurationRecord).
/// The index (moov) is written before the data so phones can start playing
/// at once.
Uint8List muxH264Mp4({
  required int width,
  required int height,
  required int fps,
  required Uint8List avcC,
  required List<Mp4Sample> samples,
}) {
  if (samples.isEmpty) throw ArgumentError('no frames');
  const timescale = 90000;
  final delta = timescale ~/ fps;
  final mediaDuration = delta * samples.length;
  final durationMs = (samples.length * 1000 / fps).round();

  final ftyp = _box('ftyp', [_str('isom'), _u32(512), _str('isom'), _str('iso2'), _str('avc1'), _str('mp41')]);

  Uint8List moov(int dataOffset) {
    final matrix = [_u32(0x00010000), _u32(0), _u32(0), _u32(0), _u32(0x00010000), _u32(0), _u32(0), _u32(0), _u32(0x40000000)];
    final mvhd = _full('mvhd', 0, 0, [
      _u32(0), _u32(0), _u32(1000), _u32(durationMs), //
      _u32(0x00010000), _u16(0x0100), _u16(0), _u32(0), _u32(0),
      ...matrix,
      for (var i = 0; i < 6; i++) _u32(0),
      _u32(2),
    ]);
    final tkhd = _full('tkhd', 0, 3, [
      _u32(0), _u32(0), _u32(1), _u32(0), _u32(durationMs), //
      _u32(0), _u32(0), _u16(0), _u16(0), _u16(0), _u16(0),
      ...matrix,
      _u32(width << 16), _u32(height << 16),
    ]);
    final mdhd = _full('mdhd', 0, 0, [_u32(0), _u32(0), _u32(timescale), _u32(mediaDuration), _u16(0x55C4), _u16(0)]);
    final hdlr = _full('hdlr', 0, 0, [_u32(0), _str('vide'), _u32(0), _u32(0), _u32(0), Uint8List.fromList([...utf8.encode('VideoHandler'), 0])]);
    final vmhd = _full('vmhd', 0, 1, [_u16(0), _u16(0), _u16(0), _u16(0)]);
    final dinf = _box('dinf', [
      _full('dref', 0, 0, [_u32(1), _full('url ', 0, 1, const [])]),
    ]);
    final avc1 = _box('avc1', [
      Uint8List(6), _u16(1), // reserved, data reference index
      _u16(0), _u16(0), Uint8List(12),
      _u16(width), _u16(height),
      _u32(0x00480000), _u32(0x00480000), _u32(0), _u16(1),
      Uint8List(32), // compressor name
      _u16(0x0018), _u16(0xFFFF),
      _box('avcC', [avcC]),
    ]);
    final stsd = _full('stsd', 0, 0, [_u32(1), avc1]);
    final stts = _full('stts', 0, 0, [_u32(1), _u32(samples.length), _u32(delta)]);
    final keys = [for (var i = 0; i < samples.length; i++) if (samples[i].key) i + 1];
    final stss = _full('stss', 0, 0, [_u32(keys.length), for (final k in keys) _u32(k)]);
    final stsc = _full('stsc', 0, 0, [_u32(1), _u32(1), _u32(samples.length), _u32(1)]);
    final stsz = _full('stsz', 0, 0, [_u32(0), _u32(samples.length), for (final s in samples) _u32(s.data.length)]);
    final stco = _full('stco', 0, 0, [_u32(1), _u32(dataOffset)]);
    final stbl = _box('stbl', [stsd, stts, stss, stsc, stsz, stco]);
    final minf = _box('minf', [vmhd, dinf, stbl]);
    final mdia = _box('mdia', [mdhd, hdlr, minf]);
    final trak = _box('trak', [tkhd, mdia]);
    return _box('moov', [mvhd, trak]);
  }

  // The index size doesn't depend on the offset value, so measure it once.
  final moovSize = moov(0).length;
  final dataStart = ftyp.length + moovSize + 8;
  final dataLen = samples.fold<int>(0, (n, s) => n + s.data.length);

  final out = BytesBuilder(copy: false)
    ..add(ftyp)
    ..add(moov(dataStart))
    ..add(_u32(dataLen + 8))
    ..add(_str('mdat'));
  for (final s in samples) {
    out.add(s.data);
  }
  return out.toBytes();
}

Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();
Uint8List _u16(int v) => (ByteData(2)..setUint16(0, v)).buffer.asUint8List();
Uint8List _str(String s) => Uint8List.fromList(ascii.encode(s));

Uint8List _box(String type, List<Uint8List> parts) {
  final len = 8 + parts.fold<int>(0, (n, p) => n + p.length);
  final b = BytesBuilder(copy: false)
    ..add(_u32(len))
    ..add(_str(type));
  for (final p in parts) {
    b.add(p);
  }
  return b.toBytes();
}

Uint8List _full(String type, int version, int flags, List<Uint8List> parts) =>
    _box(type, [_u32((version << 24) | flags), ...parts]);
