import 'package:flutter_test/flutter_test.dart';

import 'mock_temperature_repository.dart';

Map<String, List<Map<String, dynamic>>> series(int fromMinute, int toMinute) =>
    {
      'water': [
        for (final m in [fromMinute, toMinute])
          {'t': DateTime.utc(2026, 12, 14, 11, m), 'v': 1.0},
      ],
    };

void main() {
  test('setMockData bumps the revision and logs a span over the new data', () {
    final repo = MockTemperatureRepository();
    repo.setMockData(series(5, 9));
    expect(repo.revision, 1);
    final spans = repo.changesSince(0);
    expect(spans.single.start, DateTime.utc(2026, 12, 14, 11, 5));
    expect(spans.single.end, DateTime.utc(2026, 12, 14, 11, 9));
    expect(repo.changesSince(1), isEmpty);
  });

  test('replacing data also covers the old data, which may disappear', () {
    final repo = MockTemperatureRepository();
    repo.setMockData(series(5, 9));
    repo.setMockData(series(20, 30));
    final span = repo.changesSince(1).single;
    expect(span.start, DateTime.utc(2026, 12, 14, 11, 5));
    expect(span.end, DateTime.utc(2026, 12, 14, 11, 30));
  });

  test('reset never rewinds the revision', () {
    final repo = MockTemperatureRepository();
    repo.setMockData(series(5, 9));
    repo.reset();
    expect(repo.revision, 2);
    expect(
      repo.changesSince(1).single.start,
      DateTime.utc(2026, 12, 14, 11, 5),
    );
  });
}
