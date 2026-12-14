import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/core/utils/time_series.dart';

Map<String, dynamic> p(DateTime t, double v) => {'t': t, 'v': v};

void main() {
  final t0 = DateTime.utc(2026, 6, 1);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

  group('rangeDownsample', () {
    // Local time: buckets follow the local calendar.
    final day0 = DateTime(2026, 6, 1);
    DateTime local(int minutes) => day0.add(Duration(minutes: minutes));

    /// Readings every 5 minutes from [fromMin] to [toMin], value = f(minute).
    List<Map<String, dynamic>> series(int fromMin, int toMin, double Function(int) f) => [
          for (var m = fromMin; m <= toMin; m += 5) p(local(m), f(m)),
        ];

    test('returns empty list for empty input', () {
      expect(rangeDownsample(const [], at(0), at(60), 10), isEmpty);
    });

    test('passes readings through when there are no more than buckets', () {
      final data = [p(at(10), 1), p(at(20), 2), p(at(30), 3)];
      final result = rangeDownsample(data, at(0), at(60), 100);
      expect(result.map((e) => e['v']), [1, 2, 3]);
      expect(result.map((e) => e['lo']), [1, 2, 3]);
      expect(result.map((e) => e['hi']), [1, 2, 3]);
      expect(result.map((e) => e['t']), [at(10), at(20), at(30)]);
    });

    test('includes one raw neighbour on each side so the chart reaches the edges', () {
      final data = [for (var m = 0; m <= 120; m += 10) p(at(m), m.toDouble())];
      final result = rangeDownsample(data, at(35), at(85), 100);
      expect(result.first['t'], at(30));
      expect(result.last['t'], at(90));
      expect(result.map((e) => e['v']), [30, 40, 50, 60, 70, 80, 90]);
    });

    test('breaks raw readings more than an hour apart', () {
      final data = [p(at(0), 1), p(at(10), 2), p(at(200), 3), p(at(210), 4)];
      final result = rangeDownsample(data, at(0), at(210), 100);
      expect(result.map((e) => e['t']), [at(0), at(10), at(105), at(200), at(210)]);
      expect((result[2]['v'] as double).isNaN, isTrue);
      expect((result[2]['lo'] as double).isNaN, isTrue);
    });

    test('returns nothing when the range lies in a gap', () {
      final data = [p(at(0), 1), p(at(10), 2), p(at(500), 3), p(at(510), 4)];
      expect(rangeDownsample(data, at(100), at(200), 50), isEmpty);
    });

    test('consolidates into hours when a pixel is under an hour', () {
      // One day in 30 columns: 48 minutes per column.
      final data = series(-120, 26 * 60, (m) => (m % 60).toDouble());
      final result = rangeDownsample(data, local(0), local(24 * 60), 30);
      // The hour before the window, 24 hours, and the hour after.
      expect(result, hasLength(26));
      expect(result.first['t'], local(-30));
      expect(result.last['t'], local(24 * 60 + 30));
      for (final row in result) {
        expect(row['lo'], 0);
        expect(row['hi'], 55);
        expect(row['v'], 27.5);
      }
    });

    test('consolidates into local days when a pixel spans hours', () {
      // Ten days in 100 columns: 2.4 hours per column. Day d has values d .. d+1.
      final data = series(-2 * 1440, 12 * 1440, (m) => (m / 1440).floor() + (m % 1440) / 1440);
      final result = rangeDownsample(data, local(0), local(10 * 1440), 100);
      expect(result, hasLength(12)); // 10 days plus the day before and after
      for (var d = -1; d <= 10; d++) {
        final row = result[d + 1];
        expect(row['t'], DateTime(2026, 6, 1 + d, 12));
        expect(row['lo'], d.toDouble());
        expect(row['hi'], closeTo(d + 1, 0.01));
        expect(row['v'], closeTo(d + 0.5, 0.01));
      }
    });

    test('inserts a break for empty buckets', () {
      // Days 0-2 and 6-9 have data, days 3-5 none.
      final data = [
        ...series(0, 3 * 1440 - 5, (m) => 1),
        ...series(6 * 1440, 10 * 1440 - 5, (m) => 2),
      ];
      final result = rangeDownsample(data, local(0), local(10 * 1440), 100);
      final values = result.map((e) => e['v'] as double).toList();
      expect(values.where((v) => v.isNaN), hasLength(1));
      final gap = values.indexWhere((v) => v.isNaN);
      expect(values.sublist(0, gap), everyElement(1));
      expect(values.sublist(gap + 1), everyElement(2));
      expect(result[gap]['t'], DateTime(2026, 6, 7));
    });

    test('keeps the time zone of the data', () {
      final local = [for (var m = 0; m < 1000; m++) p(DateTime(2026, 6, 1).add(Duration(minutes: m)), 1)];
      final result = rangeDownsample(local, DateTime(2026, 6, 1), DateTime(2026, 6, 1, 16), 10);
      expect(result.every((e) => !(e['t'] as DateTime).isUtc), isTrue);
    });

    test('a year of readings becomes daily rows that keep the extremes', () {
      final data = [for (var m = 0; m < 365 * 1440; m += 5) p(at(m), (m % 37).toDouble())];
      final result = rangeDownsample(data, at(0), at(365 * 1440), 1300);
      expect(result.length, lessThanOrEqualTo(368));
      expect(result.map((e) => e['lo'] as double).reduce((a, b) => a < b ? a : b), 0);
      expect(result.map((e) => e['hi'] as double).reduce((a, b) => a > b ? a : b), 36);
      final times = result.map((e) => e['t'] as DateTime).toList();
      expect(times, orderedEquals([...times]..sort()));
    });
  });

  group('ConsolidationCache', () {
    test('slices give exactly the uncached result', () {
      // 120 days of 5-minute readings with a 4-day hole in the middle.
      final start = DateTime(2026, 5, 1);
      final data = [
        for (var m = 0; m < 120 * 1440; m += 5)
          if (m < 50 * 1440 || m >= 54 * 1440)
            p(start.add(Duration(minutes: m)), (m % 1440) / 100 + m / 100000),
      ];
      final cache = ConsolidationCache();
      for (final days in [1, 3, 20, 90]) {
        for (var offset = 0; offset < 120 - days; offset += 7) {
          final min = start.add(Duration(days: offset, minutes: 37));
          final max = min.add(Duration(days: days));
          for (final buckets in [40, 300, 1300]) {
            final plain = rangeDownsample(data, min, max, buckets);
            final cached = rangeDownsample(data, min, max, buckets, cache: cache);
            expect(cached.length, plain.length, reason: '$days days from $min @ $buckets');
            for (var i = 0; i < plain.length; i++) {
              for (final k in ['t', 'v', 'lo', 'hi']) {
                final a = plain[i][k];
                final b = cached[i][k];
                if (a is double && a.isNaN) {
                  expect((b as double).isNaN, isTrue);
                } else {
                  expect(b, a, reason: '$k of row $i, $days days from $min @ $buckets');
                }
              }
            }
          }
        }
      }
    });

    test('recomputes when the data list changes', () {
      final start = DateTime(2026, 5, 1);
      final a = [for (var m = 0; m < 10 * 1440; m += 5) p(start.add(Duration(minutes: m)), 1)];
      final b = [for (var m = 0; m < 10 * 1440; m += 5) p(start.add(Duration(minutes: m)), 2)];
      final cache = ConsolidationCache();
      final max = start.add(const Duration(days: 10));
      expect(rangeDownsample(a, start, max, 50, cache: cache).first['v'], 1);
      expect(rangeDownsample(b, start, max, 50, cache: cache).first['v'], 2);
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
