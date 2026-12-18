import 'dart:convert';
import 'dart:typed_data';

/// Series name -> readings, each `{'t': DateTime (UTC), 'v': double}`.
typedef SeriesMap = Map<String, List<Map<String, dynamic>>>;

const List<int> _magic = [0x54, 0x41, 0x42, 0x31]; // "TAB1"
const int _version = 1;

// All arithmetic below avoids bit shifts and 64-bit reads: on the web ints are
// doubles and bitwise operators truncate to 32 bits. Values stay below 2^53.
const int _maxSafe = 9007199254740992; // 2^53
const int _maxVarintBytes = 8;

/// Encodes one block of readings (see the design's "Binary format").
Uint8List encodeBlock(DateTime blockStart, SeriesMap series) {
  if (series.length > 255) {
    throw ArgumentError('too many series: ${series.length}');
  }
  final out = <int>[..._magic, _version];
  final startSeconds = blockStart.millisecondsSinceEpoch ~/ 1000;
  _writeVarint(out, startSeconds);
  out.add(series.length);
  series.forEach((key, points) {
    final keyBytes = utf8.encode(key);
    if (keyBytes.length > 255) {
      throw ArgumentError('series name too long: $key');
    }
    out
      ..add(keyBytes.length)
      ..addAll(keyBytes);
    _writeVarint(out, points.length);
    var prevSeconds = startSeconds;
    var prevThousandths = 0;
    for (final p in points) {
      final seconds = (p['t'] as DateTime).millisecondsSinceEpoch ~/ 1000;
      final thousandths = ((p['v'] as num) * 1000).round();
      _writeVarint(out, seconds - prevSeconds);
      _writeVarint(out, _zigzag(thousandths - prevThousandths));
      prevSeconds = seconds;
      prevThousandths = thousandths;
    }
  });
  return Uint8List.fromList(out);
}

/// Decodes a block, or returns null if [bytes] is malformed or belongs to a
/// block other than [expectedStart]. Never throws.
SeriesMap? decodeBlock(Uint8List bytes, DateTime expectedStart) {
  try {
    return _decode(bytes, expectedStart);
  } catch (_) {
    return null;
  }
}

SeriesMap? _decode(Uint8List bytes, DateTime expectedStart) {
  final r = _Reader(bytes);
  for (final m in _magic) {
    if (r.byte() != m) return null;
  }
  if (r.byte() != _version) return null;
  final startSeconds = r.varint();
  if (startSeconds != expectedStart.millisecondsSinceEpoch ~/ 1000) {
    return null;
  }
  final seriesCount = r.byte();
  final result = <String, List<Map<String, dynamic>>>{};
  for (var s = 0; s < seriesCount; s++) {
    final keyLength = r.byte();
    final key = utf8.decode(r.take(keyLength), allowMalformed: false);
    final count = r.varint();
    // Every reading takes at least two bytes: rejects absurd counts before
    // anything is allocated.
    if (count * 2 > r.remaining) return null;
    final points = <Map<String, dynamic>>[];
    var seconds = startSeconds;
    var thousandths = 0;
    for (var i = 0; i < count; i++) {
      seconds += r.varint();
      thousandths += _unzigzag(r.varint());
      if (seconds > _maxSafe || thousandths.abs() > _maxSafe) return null;
      points.add({
        't': DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
        'v': thousandths / 1000,
      });
    }
    if (result.containsKey(key)) return null;
    result[key] = points;
  }
  if (r.remaining != 0) return null;
  return result;
}

int _zigzag(int n) => n >= 0 ? n * 2 : -n * 2 - 1;

int _unzigzag(int z) => z.isEven ? z ~/ 2 : -((z + 1) ~/ 2);

void _writeVarint(List<int> out, int value) {
  if (value < 0) throw ArgumentError('negative varint: $value');
  var v = value;
  while (v >= 128) {
    out.add(v % 128 + 128);
    v ~/= 128;
  }
  out.add(v);
}

/// Bounds-checked reader; throws [FormatException] on any overrun, which
/// [decodeBlock] turns into null.
class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  int _pos = 0;

  int get remaining => _bytes.length - _pos;

  int byte() {
    if (_pos >= _bytes.length) throw const FormatException('truncated');
    return _bytes[_pos++];
  }

  Uint8List take(int n) {
    if (n > remaining) throw const FormatException('truncated');
    final view = Uint8List.sublistView(_bytes, _pos, _pos + n);
    _pos += n;
    return view;
  }

  int varint() {
    var result = 0;
    var factor = 1;
    for (var i = 0; i < _maxVarintBytes; i++) {
      final b = byte();
      result += (b % 128) * factor;
      if (b < 128) {
        if (result > _maxSafe) throw const FormatException('too large');
        return result;
      }
      factor *= 128;
    }
    throw const FormatException('overlong varint');
  }
}
