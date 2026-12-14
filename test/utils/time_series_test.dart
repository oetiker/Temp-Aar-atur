import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/core/utils/time_series.dart';

Map<String, dynamic> p(DateTime t, double v) => {'t': t, 'v': v};

void main() {
  final t0 = DateTime.utc(2026, 6, 1);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

  group('minMaxDownsample', () {
    test('returns empty list for empty input', () {
      expect(minMaxDownsample(const [], at(0), at(60), 10), isEmpty);
    });

    test('keeps all points when there are fewer points than buckets', () {
      final data = [p(at(10), 1), p(at(20), 2), p(at(30), 3)];
      final result = minMaxDownsample(data, at(0), at(60), 100);
      expect(result.map((e) => e['v']), [1, 2, 3]);
    });

    test('keeps min and max of each bucket in time order', () {
      // One bucket per 10 minutes; each bucket has a spike and a dip.
      final data = <Map<String, dynamic>>[];
      for (var m = 0; m < 60; m++) {
        final bucket = m ~/ 10;
        final offset = m % 10;
        final v = offset == 3 ? 100.0 + bucket : (offset == 7 ? -100.0 - bucket : 0.0);
        data.add(p(at(m), v));
      }
      final result = minMaxDownsample(data, at(0), at(60), 6);

      expect(result.length, 12); // 2 points per bucket
      for (var b = 0; b < 6; b++) {
        expect(result[2 * b]['v'], 100.0 + b, reason: 'max comes first (offset 3)');
        expect(result[2 * b + 1]['v'], -100.0 - b, reason: 'min comes second (offset 7)');
      }
      final times = result.map((e) => e['t'] as DateTime).toList();
      expect(times, orderedEquals([...times]..sort()));
    });

    test('includes one neighbour on each side so the line reaches the edges', () {
      final data = [for (var m = 0; m <= 120; m += 10) p(at(m), m.toDouble())];
      final result = minMaxDownsample(data, at(35), at(85), 100);
      expect(result.first['t'], at(30));
      expect(result.last['t'], at(90));
      expect(result.map((e) => e['v']), [30, 40, 50, 60, 70, 80, 90]);
    });

    test('returns nothing when the range lies in a gap', () {
      final data = [p(at(0), 1), p(at(10), 2), p(at(500), 3), p(at(510), 4)];
      expect(minMaxDownsample(data, at(100), at(200), 50), isEmpty);
    });

    test('output size is bounded by about two points per bucket', () {
      final data = [for (var m = 0; m < 100000; m++) p(at(m), (m % 37).toDouble())];
      final result = minMaxDownsample(data, at(0), at(100000), 400);
      expect(result.length, lessThanOrEqualTo(2 * 400 + 2));
      // Global extremes survive.
      final values = result.map((e) => e['v'] as double);
      expect(values.reduce((a, b) => a < b ? a : b), 0);
      expect(values.reduce((a, b) => a > b ? a : b), 36);
    });
  });

  group('lowerBoundByTime', () {
    test('finds first index with time >= target', () {
      final data = [for (var m = 0; m < 10; m++) p(at(m * 10), 0)];
      expect(lowerBoundByTime(data, at(-5)), 0);
      expect(lowerBoundByTime(data, at(0)), 0);
      expect(lowerBoundByTime(data, at(15)), 2);
      expect(lowerBoundByTime(data, at(90)), 9);
      expect(lowerBoundByTime(data, at(95)), 10);
    });
  });

  group('mergeSortedByTime', () {
    test('merges interleaved series in time order', () {
      final a = [p(at(0), 0), p(at(20), 2), p(at(40), 4)];
      final b = [p(at(10), 1), p(at(30), 3), p(at(50), 5)];
      expect(mergeSortedByTime(a, b).map((e) => e['v']), [0, 1, 2, 3, 4, 5]);
    });

    test('keeps the existing point when timestamps collide', () {
      final a = [p(at(0), 0), p(at(10), 1)];
      final b = [p(at(10), 99), p(at(20), 2)];
      expect(mergeSortedByTime(a, b).map((e) => e['v']), [0, 1, 2]);
    });

    test('drops duplicates inside the incoming chunk', () {
      final b = [p(at(10), 1), p(at(10), 1), p(at(20), 2)];
      expect(mergeSortedByTime(const [], b).map((e) => e['v']), [1, 2]);
    });

    test('handles prepending an older chunk', () {
      final a = [p(at(100), 10), p(at(110), 11)];
      final b = [p(at(0), 0), p(at(10), 1)];
      expect(mergeSortedByTime(a, b).map((e) => e['v']), [0, 1, 10, 11]);
    });
  });
}
