import 'package:flutter_test/flutter_test.dart';
import 'package:time_axis_ticks/time_axis_ticks.dart';

/// True when the local time zone switches to summer time on 2026-03-29 and
/// back on 2026-10-25, as in Central Europe. Run with `TZ=Europe/Zurich`.
bool get _centralEuropeanDst =>
    DateTime(2026, 3, 29, 1).timeZoneOffset != DateTime(2026, 3, 29, 4).timeZoneOffset &&
    DateTime(2026, 10, 25, 1).timeZoneOffset != DateTime(2026, 10, 25, 4).timeZoneOffset;

void main() {
  group('floor', () {
    test('hours snap to multiples of the count', () {
      expect(const TimeStep(TimeUnit.hour, 6).floor(DateTime.utc(2026, 7, 15, 14, 37)), DateTime.utc(2026, 7, 15, 12));
    });

    test('minutes and seconds snap to multiples of the count', () {
      expect(const TimeStep(TimeUnit.minute, 15).floor(DateTime.utc(2026, 7, 15, 14, 37, 12)),
          DateTime.utc(2026, 7, 15, 14, 30));
      expect(const TimeStep(TimeUnit.second, 30).floor(DateTime.utc(2026, 7, 15, 14, 37, 42)),
          DateTime.utc(2026, 7, 15, 14, 37, 30));
    });

    test('weeks start on Monday by default', () {
      // 2026-12-16 is a Wednesday.
      expect(const TimeStep(TimeUnit.week, 1).floor(DateTime.utc(2026, 12, 16, 9)), DateTime.utc(2026, 12, 14));
    });

    test('weeks honour firstDayOfWeek', () {
      expect(
        const TimeStep(TimeUnit.week, 1).floor(DateTime.utc(2026, 12, 16, 9), firstDayOfWeek: DateTime.sunday),
        DateTime.utc(2026, 12, 13),
      );
    });

    test('a Monday floors to itself', () {
      expect(const TimeStep(TimeUnit.week, 1).floor(DateTime.utc(2026, 12, 14)), DateTime.utc(2026, 12, 14));
    });

    test('months and years snap to multiples of the count', () {
      expect(const TimeStep(TimeUnit.month, 3).floor(DateTime.utc(2026, 5, 20)), DateTime.utc(2026, 4, 1));
      expect(const TimeStep(TimeUnit.month, 6).floor(DateTime.utc(2026, 12, 31)), DateTime.utc(2026, 7, 1));
      expect(const TimeStep(TimeUnit.year, 10).floor(DateTime.utc(2026, 5, 20)), DateTime.utc(2020));
    });
  });

  group('day steps', () {
    test('restart on the 1st of every month', () {
      final ticks = const TimeStep(TimeUnit.day, 2).ticks(DateTime.utc(2026, 7, 28), DateTime.utc(2026, 8, 4));
      expect(ticks, [
        DateTime.utc(2026, 7, 29),
        DateTime.utc(2026, 7, 31),
        DateTime.utc(2026, 8, 1),
        DateTime.utc(2026, 8, 3),
      ]);
    });

    test('never skip the 1st, even in February', () {
      final ticks = const TimeStep(TimeUnit.day, 5).ticks(DateTime.utc(2026, 2, 20), DateTime.utc(2026, 3, 7));
      expect(ticks, [
        DateTime.utc(2026, 2, 21),
        DateTime.utc(2026, 2, 26),
        DateTime.utc(2026, 3, 1),
        DateTime.utc(2026, 3, 6),
      ]);
    });
  });

  group('multi-week steps', () {
    test('keep their phase whatever the window', () {
      const step = TimeStep(TimeUnit.week, 2);
      final wide = step.ticks(DateTime.utc(2026, 1, 1), DateTime.utc(2026, 6, 1)).toSet();
      for (var offset = 0; offset < 21; offset++) {
        final start = DateTime.utc(2026, 2, 1).add(Duration(days: offset));
        final window = step.ticks(start, start.add(const Duration(days: 40)));
        expect(window, isNotEmpty);
        expect(wide.containsAll(window), isTrue, reason: 'window starting $start');
        for (final t in window) {
          expect(t.weekday, DateTime.monday);
        }
      }
    });
  });

  group('ticks', () {
    test('include both ends when they fall on the step', () {
      final ticks = const TimeStep(TimeUnit.hour, 1).ticks(DateTime.utc(2026, 7, 1, 10), DateTime.utc(2026, 7, 1, 12));
      expect(ticks, [DateTime.utc(2026, 7, 1, 10), DateTime.utc(2026, 7, 1, 11), DateTime.utc(2026, 7, 1, 12)]);
    });

    test('stop at the limit', () {
      final ticks =
          const TimeStep(TimeUnit.second, 1).ticks(DateTime.utc(2026), DateTime.utc(2027), limit: 100);
      expect(ticks, hasLength(100));
    });

    test('keep the time zone of the input', () {
      expect(const TimeStep(TimeUnit.day, 1).ticks(DateTime.utc(2026, 7, 1), DateTime.utc(2026, 7, 3)).every((t) => t.isUtc),
          isTrue);
      expect(const TimeStep(TimeUnit.day, 1).ticks(DateTime(2026, 7, 1), DateTime(2026, 7, 3)).every((t) => !t.isUtc),
          isTrue);
    });
  });

  group('daylight saving time (local zone)', () {
    final skip = _centralEuropeanDst ? false : 'needs TZ=Europe/Zurich or another Central European zone';

    for (final (name, day) in [('spring', DateTime(2026, 3, 29)), ('autumn', DateTime(2026, 10, 25))]) {
      for (final count in [1, 2, 3, 6]) {
        test('$count-hour ticks on the $name change day stay on the wall clock', () {
          final ticks = TimeStep(TimeUnit.hour, count).ticks(day, day.add(const Duration(hours: 30)));
          // The skipped spring hour 02:00 shows up as 03:00; every other tick is on the grid.
          final offGrid = ticks.where((t) => t.hour % count != 0).toList();
          expect(offGrid.length, lessThanOrEqualTo(1), reason: '$ticks');
          if (offGrid.isNotEmpty) expect(offGrid.single.hour, 3);
          for (var i = 0; i < ticks.length; i++) {
            expect(ticks[i].minute, 0);
            if (i > 0) expect(ticks[i].isAfter(ticks[i - 1]), isTrue);
          }
          expect(ticks.last.isAfter(day.add(const Duration(hours: 24))), isTrue);
        }, skip: skip);
      }

      test('day ticks on the $name change day are midnights', () {
        final ticks = const TimeStep(TimeUnit.day, 1).ticks(DateTime(day.year, day.month, day.day - 2), DateTime(day.year, day.month, day.day + 2));
        expect(ticks, hasLength(5));
        for (final t in ticks) {
          expect((t.hour, t.minute), (0, 0), reason: '$t');
        }
        final lengths = {for (var i = 1; i < ticks.length; i++) ticks[i].difference(ticks[i - 1]).inHours};
        expect(lengths, containsAll([24, name == 'spring' ? 23 : 25]));
      }, skip: skip);
    }

    test('hourly ticks are unique across the repeated autumn hour', () {
      final ticks = const TimeStep(TimeUnit.hour, 1).ticks(DateTime(2026, 10, 25), DateTime(2026, 10, 25, 6));
      expect(ticks.toSet(), hasLength(ticks.length));
    }, skip: skip);
  });

  test('minDuration never exceeds the real span', () {
    for (final level in defaultTimeTickLevels) {
      for (final step in [level.minor, level.major]) {
        final ticks = step.ticks(DateTime.utc(2020), DateTime.utc(2040), limit: 50);
        for (var i = 1; i < ticks.length; i++) {
          expect(ticks[i].difference(ticks[i - 1]) >= step.minDuration, isTrue, reason: '$step at ${ticks[i]}');
        }
      }
    }
  });

  test('equality', () {
    expect(const TimeStep(TimeUnit.hour, 6), const TimeStep(TimeUnit.hour, 6));
    expect(const TimeStep(TimeUnit.hour, 6), isNot(const TimeStep(TimeUnit.hour, 3)));
  });
}
