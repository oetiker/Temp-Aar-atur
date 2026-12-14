import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:time_axis_ticks/time_axis_ticks.dart';

/// A monospaced fake: every character is [px] pixels wide.
LabelMeasurer mono([double px = 7]) => (text) => text.length * px;

final en = TimeTickFormats.intl('en_US');

TimeTicks ticks(DateTime min, DateTime max, double width, {LabelMeasurer? measure, double labelGap = 12}) =>
    computeTimeTicks(min: min, max: max, width: width, measureLabel: measure ?? mono(), formats: en, labelGap: labelGap);

int levelIndex(TimeTicks t) => defaultTimeTickLevels.indexOf(t.level);

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  group('level selection', () {
    test('one day on a phone width gets hour labels', () {
      final t = ticks(DateTime.utc(2026, 7, 15), DateTime.utc(2026, 7, 16), 350);
      expect(t.level.major.unit, TimeUnit.hour);
    });

    test('one year on a phone width gets month or coarser labels', () {
      final t = ticks(DateTime.utc(2025, 9, 1), DateTime.utc(2026, 9, 1), 350);
      expect(t.level.major.unit, anyOf(TimeUnit.month, TimeUnit.year));
    });

    test('a wider chart never gets a coarser level', () {
      final min = DateTime.utc(2026, 6, 3, 7);
      final max = DateTime.utc(2026, 6, 24, 19);
      var previous = defaultTimeTickLevels.length;
      for (var width = 100.0; width <= 3000; width += 50) {
        final index = levelIndex(ticks(min, max, width));
        expect(index, lessThanOrEqualTo(previous), reason: 'width $width');
        previous = index;
      }
    });

    test('wider labels never get a finer level', () {
      final min = DateTime.utc(2026, 6, 3);
      final max = DateTime.utc(2026, 6, 10);
      final narrow = levelIndex(ticks(min, max, 400, measure: mono(5)));
      final wide = levelIndex(ticks(min, max, 400, measure: mono(12)));
      expect(wide, greaterThan(narrow));
    });

    test('labels never come closer than the gap', () {
      final starts = [DateTime.utc(2026, 1, 1), DateTime.utc(2026, 3, 27, 13), DateTime.utc(2026, 8, 30, 22, 17)];
      final spans = [
        const Duration(minutes: 20),
        const Duration(hours: 4),
        const Duration(days: 1),
        const Duration(days: 7),
        const Duration(days: 45),
        const Duration(days: 420),
        const Duration(days: 4000),
      ];
      for (final start in starts) {
        for (final span in spans) {
          for (final width in [200.0, 350.0, 900.0]) {
            final end = start.add(span);
            final result = ticks(start, end, width);
            final pxPerMicro = width / span.inMicroseconds;
            final labels = result.labels;
            expect(labels.length, greaterThanOrEqualTo(1), reason: '$start + $span @ $width');
            for (var i = 1; i < labels.length; i++) {
              final distance = labels[i].time.difference(labels[i - 1].time).inMicroseconds * pxPerMicro;
              final needed = (labels[i].text.length + labels[i - 1].text.length) * 7 / 2 + 12;
              expect(distance, greaterThanOrEqualTo(needed), reason: '${labels[i - 1]} / ${labels[i]}');
            }
          }
        }
      }
    });

    test('minor lines are at least the minimum spacing apart', () {
      final min = DateTime.utc(2026, 7, 1);
      final max = DateTime.utc(2026, 7, 8);
      final result = ticks(min, max, 400);
      final all = [...result.minor, ...result.major]..sort();
      final pxPerMicro = 400 / max.difference(min).inMicroseconds;
      for (var i = 1; i < all.length; i++) {
        expect(all[i].difference(all[i - 1]).inMicroseconds * pxPerMicro, greaterThanOrEqualTo(6));
      }
    });

    test('a degenerate window gives no ticks', () {
      final t = DateTime.utc(2026, 7, 1);
      expect(ticks(t, t, 400).labels, isEmpty);
      expect(ticks(t, t.add(const Duration(days: 1)), 0).labels, isEmpty);
      expect(ticks(t.add(const Duration(days: 1)), t, 400).labels, isEmpty);
    });

    test('falls back to the coarsest level when nothing fits', () {
      final result = ticks(DateTime.utc(1900), DateTime.utc(2100), 30);
      expect(result.level, defaultTimeTickLevels.last);
    });

    test('custom levels are honoured', () {
      const only = TimeTickLevel(TimeStep(TimeUnit.day, 1), TimeStep(TimeUnit.week, 1));
      final result = computeTimeTicks(
        min: DateTime.utc(2026, 7, 1),
        max: DateTime.utc(2026, 8, 1),
        width: 600,
        measureLabel: mono(),
        formats: en,
        levels: const [only],
      );
      expect(result.level, only);
      expect(result.major.every((t) => t.weekday == DateTime.monday), isTrue);
    });
  });

  group('result', () {
    final result = ticks(DateTime.utc(2026, 7, 1), DateTime.utc(2026, 7, 3), 600);

    test('minor ticks never repeat a major tick', () {
      expect(result.minor.toSet().intersection(result.major.toSet()), isEmpty);
      expect(result.minor, isNotEmpty);
    });

    test('labelAt finds labels by instant', () {
      for (final l in result.labels) {
        expect(result.labelAt(l.time), l.text);
        expect(result.labelAt(l.time.toLocal()), l.text);
      }
      expect(result.labelAt(result.minor.first), '');
    });

    test('ticks follow the zone of min', () {
      expect(result.major.every((t) => t.isUtc), isTrue);
      final local = ticks(DateTime(2026, 7, 1), DateTime.utc(2026, 7, 3), 600);
      expect(local.major.every((t) => !t.isUtc), isTrue);
      expect(local.major.every((t) => t.minute == 0), isTrue);
    });
  });

  group('formats', () {
    test('label each tick by the coarsest unit it falls on', () {
      expect(en.format(DateTime.utc(2026, 7, 15, 6), TimeUnit.hour), '06:00');
      expect(en.format(DateTime.utc(2026, 7, 15), TimeUnit.hour), 'Wed 15');
      expect(en.format(DateTime.utc(2026, 7, 1), TimeUnit.hour), 'Jul');
      expect(en.format(DateTime.utc(2027), TimeUnit.hour), '2027');
      expect(en.format(DateTime.utc(2026, 7, 15), TimeUnit.day), 'Wed 15');
      expect(en.format(DateTime.utc(2026, 8, 1), TimeUnit.day), 'Aug');
      expect(en.format(DateTime.utc(2026, 4, 1), TimeUnit.month), 'Apr');
      expect(en.format(DateTime.utc(2027), TimeUnit.month), '2027');
      expect(en.format(DateTime.utc(2030), TimeUnit.year), '2030');
      expect(en.format(DateTime.utc(2026, 7, 15, 6, 30, 15), TimeUnit.second), '06:30:15');
      expect(en.format(DateTime.utc(2026, 7, 15, 6, 30), TimeUnit.second), '06:30');
    });

    test('week labels stay uniform, even on the 1st', () {
      expect(en.format(DateTime.utc(2026, 6, 1), TimeUnit.week), 'Jun 1');
      expect(en.format(DateTime.utc(2026, 6, 8), TimeUnit.week), 'Jun 8');
    });

    test('a custom week format, e.g. calendar weeks', () {
      final kw = TimeTickFormats.intl('de', (t) => 'KW ${isoWeekNumber(t)}');
      expect(kw.format(DateTime.utc(2026, 12, 14), TimeUnit.week), 'KW 51');
    });

    test('honour the locale', () {
      final de = TimeTickFormats.intl('de');
      expect(de.format(DateTime.utc(2026, 7, 15), TimeUnit.day), 'Mi. 15');
      expect(de.format(DateTime.utc(2026, 3, 1), TimeUnit.month), 'Mär');
    });

    test('a day axis across a month boundary names the month', () {
      final result = ticks(DateTime.utc(2026, 7, 27), DateTime.utc(2026, 8, 5), 900);
      expect(result.level.major.unit, TimeUnit.day);
      expect(result.labelAt(DateTime.utc(2026, 8, 1)), 'Aug');
    });
  });

  test('isoWeekNumber', () {
    expect(isoWeekNumber(DateTime.utc(2026, 1, 1)), 1); // a Thursday
    expect(isoWeekNumber(DateTime.utc(2026, 12, 31)), 53);
    expect(isoWeekNumber(DateTime.utc(2027, 1, 3)), 53);
    expect(isoWeekNumber(DateTime.utc(2027, 1, 4)), 1);
    expect(isoWeekNumber(DateTime.utc(2024, 12, 30)), 1);
    expect(isoWeekNumber(DateTime(2026, 12, 14, 23, 30)), 51);
  });

  group('TextPainterLabelMeasurer', () {
    testWidgets('measures, caches and scales', (tester) async {
      final measure = TextPainterLabelMeasurer(style: const TextStyle(fontSize: 10));
      final short = measure('Jul');
      expect(short, greaterThan(0));
      expect(measure('July 2026'), greaterThan(short));
      expect(measure('Jul'), short);

      final scaled = TextPainterLabelMeasurer(
        style: const TextStyle(fontSize: 10),
        textScaler: const TextScaler.linear(2),
      );
      expect(scaled('Jul'), closeTo(short * 2, 1));
    });

    testWidgets('works as a LabelMeasurer', (tester) async {
      final result = computeTimeTicks(
        min: DateTime.utc(2026, 7, 1),
        max: DateTime.utc(2026, 7, 8),
        width: 350,
        measureLabel: TextPainterLabelMeasurer(style: const TextStyle(fontSize: 10)).call,
        formats: en,
      );
      expect(result.labels, isNotEmpty);
    });
  });
}
