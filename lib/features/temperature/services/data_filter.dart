/// Display-time filter that hides implausible water and air readings.
///
/// A port of `hidden()` in
/// docs/superpowers/specs/2026-12-17-data-filter-reference.py; on the same
/// input it must hide exactly the same readings.
library;

import '../models/data_loading_level.dart';

/// Thresholds of the filter rules.
class DataFilterRules {
  DataFilterRules._();

  // Rule 1: plausible ranges, both ends included.
  static const double waterMin = -10.0;
  static const double waterMax = 30.0;
  static const double airMin = -20.0;
  static const double airMax = 50.0;

  // Rule 2: a water reading more than [spikeLimit] off the median of the
  // readings within [spikeWindow] on either side is hidden, if that window
  // holds at least [spikeMinReadings] readings.
  static const Duration spikeWindow = Duration(minutes: 30);
  static const double spikeLimit = 0.4;
  static const int spikeMinReadings = 3;

  // Rule 3: if the water readings within [unstableWindow] on either side
  // span more than [unstableSpan], the whole window is hidden, and so are
  // the air readings in it less than [airCloseLimit] from the water.
  static const Duration unstableWindow = Duration(hours: 1);
  static const double unstableSpan = 2.0;
  static const double airCloseLimit = 2.0;

  // Rule 4: a range-valid air reading more than [airSpikeLimit] above both
  // its range-valid neighbours, or more than that below both, is hidden if
  // the neighbours are at most [airSpikeSpan] apart.
  static const double airSpikeLimit = 4.0;
  static const Duration airSpikeSpan = Duration(hours: 1);
}

/// Times (microseconds since epoch) of the readings the filter hides.
class HiddenSets {
  const HiddenSets(this.water, this.air);
  final Set<int> water;
  final Set<int> air;
}

/// Applies the filter rules to whole series. Rows are `{'t': DateTime,
/// 'v': double}` as the repository stores them. Both [water] and [air] must
/// be sorted by time with no two rows at the same time; the rules compare
/// neighbours and the result is keyed by time.
HiddenSets findHidden(
  List<Map<String, dynamic>> water,
  List<Map<String, dynamic>> air,
) {
  final hiddenWater = <int>{};
  final hiddenAir = <int>{};

  // Rule 1.
  final times = <int>[];
  final values = <double>[];
  for (final row in water) {
    final t = (row['t'] as DateTime).microsecondsSinceEpoch;
    final v = row['v'] as double;
    if (v >= DataFilterRules.waterMin && v <= DataFilterRules.waterMax) {
      times.add(t);
      values.add(v);
    } else {
      hiddenWater.add(t);
    }
  }
  final airByTime = <int, double>{};
  final airTimes = <int>[];
  final airValues = <double>[];
  for (final row in air) {
    final t = (row['t'] as DateTime).microsecondsSinceEpoch;
    final v = row['v'] as double;
    airByTime[t] = v;
    if (v >= DataFilterRules.airMin && v <= DataFilterRules.airMax) {
      airTimes.add(t);
      airValues.add(v);
    } else {
      hiddenAir.add(t);
    }
  }

  // Rule 2.
  final spikeWindow = DataFilterRules.spikeWindow.inMicroseconds;
  for (var i = 0; i < times.length; i++) {
    final lo = _lowerBound(times, times[i] - spikeWindow);
    final hi = _upperBound(times, times[i] + spikeWindow);
    if (hi - lo >= DataFilterRules.spikeMinReadings &&
        (values[i] - _median(values, lo, hi)).abs() >
            DataFilterRules.spikeLimit) {
      hiddenWater.add(times[i]);
    }
  }

  // Rule 3: the union of all unstable windows.
  final unstableWindow = DataFilterRules.unstableWindow.inMicroseconds;
  final unstable = List<bool>.filled(times.length, false);
  for (var i = 0; i < times.length; i++) {
    final lo = _lowerBound(times, times[i] - unstableWindow);
    final hi = _upperBound(times, times[i] + unstableWindow);
    var min = values[lo];
    var max = values[lo];
    for (var k = lo + 1; k < hi; k++) {
      if (values[k] < min) min = values[k];
      if (values[k] > max) max = values[k];
    }
    if (max - min > DataFilterRules.unstableSpan) {
      unstable.fillRange(lo, hi, true);
    }
  }
  for (var i = 0; i < times.length; i++) {
    if (!unstable[i]) continue;
    hiddenWater.add(times[i]);
    // Air is judged here only where a range-valid water reading has the
    // same timestamp.
    final a = airByTime[times[i]];
    if (a != null && (a - values[i]).abs() < DataFilterRules.airCloseLimit) {
      hiddenAir.add(times[i]);
    }
  }

  // Rule 4: single air spikes, judged against the range-valid neighbours
  // whether rule 3 hides them or not. The first and the newest reading lack
  // a neighbour and are never hidden here.
  final airSpikeSpan = DataFilterRules.airSpikeSpan.inMicroseconds;
  const limit = DataFilterRules.airSpikeLimit;
  for (var i = 1; i < airTimes.length - 1; i++) {
    if (airTimes[i + 1] - airTimes[i - 1] > airSpikeSpan) continue;
    final v = airValues[i];
    final before = airValues[i - 1];
    final after = airValues[i + 1];
    final up = v - before > limit && v - after > limit;
    final down = before - v > limit && after - v > limit;
    if (up || down) hiddenAir.add(airTimes[i]);
  }

  return HiddenSets(hiddenWater, hiddenAir);
}

/// Keeps a [HiddenSets] up to date as readings arrive, re-judging only the
/// stretches around the spans that changed.
class DataFilter {
  /// Rule 3 reaches 1 h from a reading to a window centre, whose window
  /// reaches 1 h further, so a change can alter readings up to 2 h away.
  static const Duration _reach = Duration(hours: 2);

  /// Judging a reading takes the readings up to 2 h either side of it (a
  /// centre 1 h away, and its window 1 h further), so the readings up to
  /// [_reach] from the change need 2 h more of context. The brief said 3 h,
  /// which cuts the windows short at the edge of the reach.
  static const Duration _context = Duration(hours: 4);

  final Set<int> _water = {};
  final Set<int> _air = {};

  HiddenSets get hidden => HiddenSets(_water, _air);

  /// Re-judges the readings around each of the [changed] spans. [water] and
  /// [air] are the full series, sorted by time, already holding the new
  /// readings.
  void update(
    List<Map<String, dynamic>> water,
    List<Map<String, dynamic>> air,
    List<DataRange> changed,
  ) {
    for (final span in _merge(changed)) {
      final reachLo = span.start.subtract(_reach).microsecondsSinceEpoch;
      final reachHi = span.end.add(_reach).microsecondsSinceEpoch;
      final ctxLo = span.start.subtract(_context).microsecondsSinceEpoch;
      final ctxHi = span.end.add(_context).microsecondsSinceEpoch;

      _water.removeWhere((t) => t >= reachLo && t <= reachHi);
      _air.removeWhere((t) => t >= reachLo && t <= reachHi);

      final found = findHidden(
        _slice(water, ctxLo, ctxHi),
        _slice(air, ctxLo, ctxHi),
      );
      _water.addAll(found.water.where((t) => t >= reachLo && t <= reachHi));
      _air.addAll(found.air.where((t) => t >= reachLo && t <= reachHi));
    }
  }

  /// Spans sorted by start, with overlapping ones joined.
  static List<DataRange> _merge(List<DataRange> spans) {
    final sorted = [...spans]..sort((x, y) => x.start.compareTo(y.start));
    final merged = <DataRange>[];
    for (final s in sorted) {
      if (merged.isNotEmpty && !s.start.isAfter(merged.last.end)) {
        final last = merged.removeLast();
        merged.add(
          DataRange(
            start: last.start,
            end: s.end.isAfter(last.end) ? s.end : last.end,
          ),
        );
      } else {
        merged.add(s);
      }
    }
    return merged;
  }

  /// Rows with time in `[lo, hi]` (microseconds), found by binary search.
  static List<Map<String, dynamic>> _slice(
    List<Map<String, dynamic>> rows,
    int lo,
    int hi,
  ) {
    int time(int i) => (rows[i]['t'] as DateTime).microsecondsSinceEpoch;
    var a = 0;
    var b = rows.length;
    while (a < b) {
      final mid = (a + b) >> 1;
      if (time(mid) < lo) {
        a = mid + 1;
      } else {
        b = mid;
      }
    }
    final start = a;
    b = rows.length;
    while (a < b) {
      final mid = (a + b) >> 1;
      if (time(mid) <= hi) {
        a = mid + 1;
      } else {
        b = mid;
      }
    }
    return rows.sublist(start, a);
  }
}

/// Median of `values[lo..hi)`; for an even count the mean of the middle two,
/// like Python's `statistics.median`.
double _median(List<double> values, int lo, int hi) {
  final sorted = values.sublist(lo, hi)..sort();
  final n = sorted.length;
  final mid = n ~/ 2;
  return n.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

/// First index whose time is `>= t`.
int _lowerBound(List<int> times, int t) {
  var lo = 0;
  var hi = times.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (times[mid] < t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// First index whose time is `> t`.
int _upperBound(List<int> times, int t) {
  var lo = 0;
  var hi = times.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (times[mid] <= t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}
