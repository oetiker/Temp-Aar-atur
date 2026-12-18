import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/raw_readings.dart';

Map<String, dynamic> p(int minute, double v) => {
  't': DateTime.utc(2026, 12, 14, 11, minute),
  'v': v,
};

DateTime at(int minute) => DateTime.utc(2026, 12, 14, 11, minute);

void main() {
  late RawReadings readings;

  setUp(() => readings = RawReadings());

  test('starts empty at revision 0 with no changes', () {
    expect(readings.data, isEmpty);
    expect(readings.revision, 0);
    expect(readings.changesSince(0), isEmpty);
  });

  test('a batch logs one span over all its series, bumping once', () {
    final grew = readings.merge({
      'water': [p(5, 1), p(9, 2)],
      'air': [p(2, 3), p(7, 4)],
    });
    expect(grew, isTrue);
    expect(readings.revision, 1);
    final spans = readings.changesSince(0);
    expect(spans, hasLength(1));
    expect(spans.single.start, at(2));
    expect(spans.single.end, at(9));
  });

  test('merging the same readings again changes nothing', () {
    readings.merge({
      'water': [p(5, 1)],
    });
    final grew = readings.merge({
      'water': [p(5, 1)],
    });
    expect(grew, isFalse);
    expect(readings.revision, 1);
    expect(readings.changesSince(1), isEmpty);
  });

  test('a batch that grows one series spans the whole batch', () {
    readings.merge({
      'water': [p(5, 1)],
      'air': [p(6, 1)],
    });
    readings.merge({
      'water': [p(5, 1)], // known
      'air': [p(6, 1), p(8, 2)], // grows
    });
    expect(readings.revision, 2);
    final spans = readings.changesSince(1);
    expect(spans.single.start, at(5));
    expect(spans.single.end, at(8));
  });

  test('keeps series sorted when batches arrive out of order', () {
    readings.merge({
      'water': [p(9, 2)],
    });
    readings.merge({
      'water': [p(3, 1)],
    });
    expect(readings.data['water']!.map((e) => e['v']), [1, 2]);
  });

  test('changesSince returns later spans in order', () {
    readings.merge({
      'water': [p(1, 1)],
    });
    readings.merge({
      'water': [p(2, 1)],
    });
    readings.merge({
      'water': [p(3, 1)],
    });
    expect(readings.changesSince(3), isEmpty);
    expect(readings.changesSince(1).map((s) => s.start), [at(2), at(3)]);
    expect(readings.changesSince(0).map((s) => s.start), [at(1), at(2), at(3)]);
  });

  test('empty batches and empty series do not bump the revision', () {
    expect(readings.merge({}), isFalse);
    expect(readings.merge({'water': []}), isFalse);
    expect(readings.revision, 0);
  });

  test('when the log is too short, one span covers all data', () {
    final log = RawReadings(maxLogEntries: 3);
    for (var m = 1; m <= 5; m++) {
      log.merge({
        'water': [p(m, 1)],
      });
    }
    expect(log.revision, 5);
    // The log holds revisions 3..5, so it still reaches back to 2.
    expect(log.changesSince(2).map((s) => s.start), [at(3), at(4), at(5)]);
    // From revision 1 on it would need revision 2, which was dropped.
    final spans = log.changesSince(1);
    expect(spans, hasLength(1));
    expect(spans.single.start, at(1));
    expect(spans.single.end, at(5));
  });

  test('the default log keeps 256 entries', () {
    for (var m = 0; m < 300; m++) {
      readings.merge({
        'water': [
          {'t': DateTime.utc(2026, 1, 1).add(Duration(minutes: m)), 'v': 1.0},
        ],
      });
    }
    expect(readings.changesSince(300 - 256), hasLength(256));
    expect(readings.changesSince(300 - 257), hasLength(1));
  });
}
