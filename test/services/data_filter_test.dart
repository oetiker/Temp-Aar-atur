import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/models/data_loading_level.dart';
import 'package:temp_aar_ature/features/temperature/services/data_filter.dart';

/// A fixture from test/fixtures/filter, made by tool/filter_fixtures.py.
class _Fixture {
  _Fixture(this.water, this.air, this.hiddenWater, this.hiddenAir);
  final List<Map<String, dynamic>> water;
  final List<Map<String, dynamic>> air;
  final Set<int> hiddenWater;
  final Set<int> hiddenAir;
}

_Fixture _loadFixture(String name) {
  final json = jsonDecode(
    File('test/fixtures/filter/$name.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<Map<String, dynamic>> rows(String key) => [
    for (final List<dynamic> r in json[key])
      {'t': DateTime.parse(r[0] as String), 'v': (r[1] as num).toDouble()},
  ];
  Set<int> times(String key) => {
    for (final t in json[key])
      DateTime.parse(t as String).microsecondsSinceEpoch,
  };
  return _Fixture(
    rows('water'),
    rows('air'),
    times('hiddenWater'),
    times('hiddenAir'),
  );
}

final _t0 = DateTime.utc(2026, 1, 1, 12);

/// One reading every 5 minutes from [_t0], with the given values.
List<Map<String, dynamic>> _series(List<double> values) => [
  for (var i = 0; i < values.length; i++)
    {'t': _t0.add(Duration(minutes: 5 * i)), 'v': values[i]},
];

int _at(int index) =>
    _t0.add(Duration(minutes: 5 * index)).microsecondsSinceEpoch;

void main() {
  for (final name in ['battery-2025', 'indoors-2026', 'fog-2026']) {
    test('$name hides exactly what the reference hides', () {
      final f = _loadFixture(name);
      final h = findHidden(f.water, f.air);
      expect(h.water, f.hiddenWater);
      expect(h.air, f.hiddenAir);
    });
  }

  test('the fixtures exercise the rules', () {
    expect(_loadFixture('battery-2025').hiddenWater, isNotEmpty);
    expect(_loadFixture('indoors-2026').hiddenAir, isNotEmpty);
  });

  test(
    'range: 30.0 water is kept, 30.01 hidden; -20 air kept, -20.1 hidden',
    () {
      // Readings an hour apart, so neither spike nor unstable windows overlap.
      final water = [
        {'t': _t0, 'v': 30.0},
        {'t': _t0.add(const Duration(hours: 3)), 'v': 30.01},
        {'t': _t0.add(const Duration(hours: 6)), 'v': -10.0},
        {'t': _t0.add(const Duration(hours: 9)), 'v': -10.01},
      ];
      final air = [
        {'t': _t0, 'v': -20.0},
        {'t': _t0.add(const Duration(hours: 3)), 'v': -20.1},
        {'t': _t0.add(const Duration(hours: 6)), 'v': 50.0},
        {'t': _t0.add(const Duration(hours: 9)), 'v': 50.1},
      ];
      final h = findHidden(water, air);
      int at(int hours) =>
          _t0.add(Duration(hours: hours)).microsecondsSinceEpoch;
      expect(h.water, {at(3), at(9)});
      expect(h.air, {at(3), at(9)});
    },
  );

  test('spike: a single 0.5 deviation among steady readings is hidden, 0.4 is kept', () {
    // Base 0.5 so that 0.9 - 0.5 is exactly 0.4 in floating point (with a
    // base of 10, 10.4 - 10 is 0.40000000000000036, which the reference hides).
    final h = findHidden(
      _series([
        0.5,
        0.5,
        0.5,
        0.5,
        1.0,
        0.5,
        0.5,
        0.5,
        0.5,
        0.5,
        0.5,
        0.5,
        0.9,
        0.5,
        0.5,
      ]),
      const [],
    );
    expect(h.water, {_at(4)});
    expect(h.air, isEmpty);
  });

  test('spike: fewer than 3 readings in the window keeps the reading', () {
    // 31 minutes apart: each window holds the reading alone, or two at most.
    final water = [
      {'t': _t0, 'v': 10.0},
      {'t': _t0.add(const Duration(minutes: 31)), 'v': 11.0},
      {'t': _t0.add(const Duration(minutes: 62)), 'v': 10.0},
    ];
    expect(findHidden(water, const []).water, isEmpty);
  });

  test('spike: window ends are inclusive', () {
    // Readings 30 min apart: the window of the middle one is all three
    // (median 10.0), so 10.5 is hidden; open ends would leave it alone.
    final water = [
      {'t': _t0, 'v': 10.0},
      {'t': _t0.add(const Duration(minutes: 30)), 'v': 10.5},
      {'t': _t0.add(const Duration(minutes: 60)), 'v': 10.0},
    ];
    expect(findHidden(water, const []).water, {
      _t0.add(const Duration(minutes: 30)).microsecondsSinceEpoch,
    });
  });

  test('spike: the median of an even count is the mean of the middle two', () {
    // All four share one window. Median (10.0 + 10.2) / 2 = 10.1, so 10.45 is
    // 0.35 off and kept; taking the lower middle value 10.0 would hide it.
    final water = [
      {'t': _t0, 'v': 9.9},
      {'t': _t0.add(const Duration(minutes: 10)), 'v': 10.45},
      {'t': _t0.add(const Duration(minutes: 20)), 'v': 10.2},
      {'t': _t0.add(const Duration(minutes: 30)), 'v': 10.0},
    ];
    expect(findHidden(water, const []).water, isEmpty);
  });

  test('unstable: a 2.1 span hides the whole window and the close air readings only', () {
    // A slow ramp (no spike) from 10.0 to 12.1 over an hour, then steady.
    final values = <double>[
      for (var i = 0; i < 6; i++) 10.0,
      for (var i = 1; i <= 12; i++) 10.0 + 2.1 * i / 12,
      for (var i = 0; i < 30; i++) 12.1,
    ];
    final water = _series(values);
    // Air is within 2 °C of the water except at readings 6 and 29.
    final air = _series([
      for (var i = 0; i < values.length; i++)
        i == 6 || i == 29 ? values[i] - 5 : values[i] - 1,
    ]);
    final h = findHidden(water, air);

    // Only windows centred on readings 5..17 hold both 10.0 (index <= 5)
    // and 12.1 (index >= 17); 12.1 - 10.175 would be 1.925. Their union, at
    // 12 readings per hour each way, is readings 0..29.
    final unstable = {for (var i = 0; i <= 29; i++) i};
    expect(h.water, {for (final i in unstable) _at(i)});
    expect(h.air, {
      for (final i in unstable)
        if (i != 6 && i != 29) _at(i),
    });
  });

  test(
    'unstable: air without a range-valid water partner is judged by range only',
    () {
      final values = <double>[
        for (var i = 0; i < 6; i++) 10.0,
        for (var i = 1; i <= 12; i++) 10.0 + 2.1 * i / 12,
        for (var i = 0; i < 6; i++) 12.1,
      ];
      final water = _series(values)
        ..[8] = {'t': _t0.add(const Duration(minutes: 40)), 'v': 99.0};
      final air = _series(values);
      final h = findHidden(water, air);
      expect(h.water, contains(_at(8)));
      expect(h.air, isNot(contains(_at(8))));
      expect(h.air, contains(_at(9)));
    },
  );

  test('air spike: a single reading 4.5 above both neighbours is hidden, 4.0 is kept', () {
    // 14.5 - 10.0 and 14.0 - 10.0 are exact in binary floating point (4.5
    // and 4.0), so the kept 14.0 tests the strict > 4.0 right at the limit
    // without rounding noise; with decimal fractions the difference may
    // round to just above or below 4.0.
    final h = findHidden(
      const [],
      _series([10.0, 10.0, 14.5, 10.0, 10.0, 10.0, 14.0, 10.0, 10.0]),
    );
    expect(h.water, isEmpty);
    expect(h.air, {_at(2)});
  });

  test('air spike: a downward spike is hidden too', () {
    final h = findHidden(
      const [],
      _series([10.0, 10.0, 5.5, 10.0, 10.0, 10.0, 6.0, 10.0, 10.0]),
    );
    expect(h.air, {_at(2)});
  });

  test('air spike: neighbours more than 1 h apart keep the reading', () {
    final air = [
      {'t': _t0, 'v': 10.0},
      {'t': _t0.add(const Duration(minutes: 30)), 'v': 15.0},
      {'t': _t0.add(const Duration(minutes: 61)), 'v': 10.0},
      // Neighbours exactly 1 h apart: the bound is inclusive.
      {'t': _t0.add(const Duration(minutes: 91)), 'v': 15.0},
      {'t': _t0.add(const Duration(minutes: 121)), 'v': 10.0},
    ];
    expect(findHidden(const [], air).air, {
      _t0.add(const Duration(minutes: 91)).microsecondsSinceEpoch,
    });
  });

  test('air spike: first and newest readings are kept', () {
    final h = findHidden(const [], _series([15.0, 10.0, 10.0, 10.0, 15.0]));
    expect(h.air, isEmpty);
  });

  test('air spike: a two-reading bump is kept', () {
    final h = findHidden(
      const [],
      _series([10.0, 10.0, 15.0, 15.0, 10.0, 10.0]),
    );
    expect(h.air, isEmpty);
  });

  test('air spike: neighbours hidden by the range rule do not count', () {
    // 99.0 fails rule 1, so the neighbours of 15.0 are 10.0 and 10.0.
    final h = findHidden(
      const [],
      _series([10.0, 10.0, 15.0, 99.0, 10.0, 10.0]),
    );
    expect(h.air, {_at(2), _at(3)});
  });

  test('empty series give empty sets', () {
    final h = findHidden(const [], const []);
    expect(h.water, isEmpty);
    expect(h.air, isEmpty);
  });

  group('DataFilter', () {
    // Merges [rows] into [into], keeping it sorted with unique times.
    void merge(
      List<Map<String, dynamic>> into,
      List<Map<String, dynamic>> rows,
    ) {
      final byTime = {
        for (final r in into) (r['t'] as DateTime).microsecondsSinceEpoch: r,
        for (final r in rows) (r['t'] as DateTime).microsecondsSinceEpoch: r,
      };
      final keys = byTime.keys.toList()..sort();
      into
        ..clear()
        ..addAll([for (final k in keys) byTime[k]!]);
    }

    for (final name in ['battery-2025', 'indoors-2026']) {
      test('feeding $name in random 6 h pieces gives the same result as one '
          'pass', () {
        final f = _loadFixture(name);
        final first = f.water.first['t'] as DateTime;
        final last = f.water.last['t'] as DateTime;
        final pieces = <int>[];
        for (
          var t = first;
          !t.isAfter(last);
          t = t.add(const Duration(hours: 6))
        ) {
          pieces.add(pieces.length);
        }
        pieces.shuffle(Random(42));

        bool inPiece(Map<String, dynamic> r, int k) {
          final t = r['t'] as DateTime;
          final start = first.add(Duration(hours: 6 * k));
          return !t.isBefore(start) &&
              t.isBefore(start.add(const Duration(hours: 6)));
        }

        final water = <Map<String, dynamic>>[];
        final air = <Map<String, dynamic>>[];
        final filter = DataFilter();
        for (final k in pieces) {
          final w = f.water.where((r) => inPiece(r, k)).toList();
          final a = f.air.where((r) => inPiece(r, k)).toList();
          merge(water, w);
          merge(air, a);
          final start = first.add(Duration(hours: 6 * k));
          filter.update(water, air, [
            DataRange(start: start, end: start.add(const Duration(hours: 6))),
          ]);
        }
        final expected = findHidden(f.water, f.air);
        expect(filter.hidden.water, expected.water);
        expect(filter.hidden.air, expected.air);
        expect(filter.hidden.water, f.hiddenWater);
      });
    }

    test('appending readings one by one gives the same result as one pass', () {
      final f = _loadFixture('battery-2025');
      final water = <Map<String, dynamic>>[];
      final air = <Map<String, dynamic>>[];
      final filter = DataFilter();
      // The first 600 readings are enough to cross hidden stretches.
      final n = min(600, f.water.length);
      for (var i = 0; i < n; i++) {
        final w = f.water[i];
        water.add(w);
        final t = w['t'] as DateTime;
        air.addAll(f.air.where((r) => r['t'] == t));
        filter.update(water, air, [DataRange(start: t, end: t)]);
      }
      final expected = findHidden(water, air);
      expect(filter.hidden.water, expected.water);
      expect(filter.hidden.air, expected.air);
    });

    test('one update with the whole span equals findHidden', () {
      final f = _loadFixture('indoors-2026');
      final filter = DataFilter();
      filter.update(f.water, f.air, [
        DataRange(
          start: f.water.first['t'] as DateTime,
          end: f.water.last['t'] as DateTime,
        ),
      ]);
      expect(filter.hidden.water, f.hiddenWater);
      expect(filter.hidden.air, f.hiddenAir);
    });
  });
}
