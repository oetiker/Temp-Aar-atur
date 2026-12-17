import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_codec.dart';

void main() {
  final start = DateTime.utc(2026, 11, 30);

  SeriesMap sample() => {
    'waterTempFaehrweg': [
      {'t': DateTime.parse('2026-12-02T00:19:19.0Z'), 'v': 8.31},
      {'t': DateTime.parse('2026-12-02T00:19:26.0Z'), 'v': -127.0},
    ],
    'batFaehrweg': [
      {'t': DateTime.parse('2026-12-02T00:19:19.0Z'), 'v': 3.852},
    ],
  };

  void expectSame(SeriesMap decoded, SeriesMap series) {
    expect(decoded.keys, unorderedEquals(series.keys));
    for (final k in series.keys) {
      expect(decoded[k]!.map((p) => p['v']), series[k]!.map((p) => p['v']));
      expect(decoded[k]!.map((p) => p['t']), series[k]!.map((p) => p['t']));
      expect(decoded[k]!.every((p) => (p['t'] as DateTime).isUtc), isTrue);
    }
  }

  test('round trip keeps values and timestamps exactly', () {
    final series = sample();
    expectSame(decodeBlock(encodeBlock(start, series), start)!, series);
  });

  test('empty block round trips to an empty map', () {
    expect(decodeBlock(encodeBlock(start, {}), start), isEmpty);
  });

  test('a gap of several days between readings round trips', () {
    final series = <String, List<Map<String, dynamic>>>{
      'a': [
        {'t': DateTime.utc(2026, 11, 30, 0, 0, 5), 'v': 1.0},
        {'t': DateTime.utc(2026, 12, 5, 12, 0, 1), 'v': 2.5},
      ],
    };
    expectSame(decodeBlock(encodeBlock(start, series), start)!, series);
  });

  test('starts with TAB1 and version 1', () {
    final bytes = encodeBlock(start, sample());
    expect(bytes.sublist(0, 4), 'TAB1'.codeUnits);
    expect(bytes[4], 1);
  });

  group('decodes to null on', () {
    // magic, version and block start of an empty block, without seriesCount.
    final empty = encodeBlock(start, {});
    final header = empty.sublist(0, empty.length - 1);
    final good = encodeBlock(start, sample());

    test('bad magic', () {
      final b = Uint8List.fromList(good)..[0] ^= 0xff;
      expect(decodeBlock(b, start), isNull);
    });

    test('wrong version', () {
      final b = Uint8List.fromList(good)..[4] = 2;
      expect(decodeBlock(b, start), isNull);
    });

    test('wrong block start', () {
      expect(decodeBlock(good, start.add(const Duration(days: 7))), isNull);
    });

    test('every truncation, without throwing', () {
      for (var n = 0; n < good.length; n++) {
        expect(decodeBlock(good.sublist(0, n), start), isNull, reason: '$n');
      }
    });

    test('trailing bytes', () {
      final b = Uint8List.fromList([...good, 0]);
      expect(decodeBlock(b, start), isNull);
    });

    test('an overlong varint', () {
      final b = Uint8List.fromList([
        ...'TAB1'.codeUnits,
        1,
        ...List.filled(12, 0x80),
        0,
      ]);
      expect(decodeBlock(b, start), isNull);
    });

    test('a huge reading count', () {
      final b = Uint8List.fromList([
        ...header,
        1,
        1,
        0x61,
        0xff,
        0xff,
        0xff,
        0xff,
        0x0f,
      ]);
      expect(decodeBlock(b, start), isNull);
    });

    test('invalid UTF-8 in a key', () {
      final b = Uint8List.fromList([...header, 1, 1, 0xff, 0]);
      expect(decodeBlock(b, start), isNull);
    });
  });

  test('size stays near 4 bytes per reading', () {
    final series = <String, List<Map<String, dynamic>>>{};
    for (final k in ['a', 'b', 'c']) {
      series[k] = [
        for (var i = 0; i < 2016; i++)
          {
            't': start.add(Duration(seconds: 300 * (i + 1))),
            'v': (10000 + i * 60) / 1000, // whole thousandths, so lossless
          },
      ];
    }
    final bytes = encodeBlock(start, series);
    expect(bytes.length, lessThan(2016 * 3 * 5));
    expectSame(decodeBlock(bytes, start)!, series);
  });
}
