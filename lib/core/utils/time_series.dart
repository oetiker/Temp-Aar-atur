// Helpers for sorted time series (`{"t": DateTime, "v": double}` maps).
///
/// Readings arrive roughly every five minutes, so a one-year view holds about
/// 100k points per series. Drawing all of them into a few hundred pixel columns
/// costs hundreds of milliseconds per frame and shows nothing extra. These
/// helpers consolidate a series into calendar buckets (hours, days, weeks,
/// months) that keep their mean, minimum and maximum, so the daily swing stays
/// visible as a band while the work per frame stays bounded.
library;

import 'package:time_axis_ticks/time_axis_ticks.dart';

/// Returns the index of the first point whose time is not before [target].
///
/// [data] must be sorted by `'t'` ascending. Returns `data.length` when every
/// point is before [target].
int lowerBoundByTime(List<Map<String, dynamic>> data, DateTime target) {
  var lo = 0;
  var hi = data.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if ((data[mid]['t'] as DateTime).isBefore(target)) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Bucket sizes for [rangeDownsample], from finest to coarsest. Buckets that
/// mix day and night (such as 6 hours) are left out on purpose: their means
/// would still swing with the daily cycle.
const List<TimeStep> consolidationSteps = [
  TimeStep(TimeUnit.hour, 1),
  TimeStep(TimeUnit.day, 1),
  TimeStep(TimeUnit.week, 1),
  TimeStep(TimeUnit.month, 1),
];

/// Raw readings further apart than this are not connected.
const Duration maxReadingGap = Duration(hours: 1);

/// Reduces the sorted series [data] to what is needed to draw the window
/// [min]..[max] at a resolution of [buckets] pixel columns.
///
/// Every returned row has `'t'`, `'v'`, `'lo'` and `'hi'`. If the window holds
/// no more readings than [buckets], they are passed through with `'lo'` and
/// `'hi'` equal to `'v'`. Otherwise the readings are consolidated into calendar
/// buckets (local time) of the finest of [consolidationSteps] that is at least
/// one column wide: `'t'` is the middle of the bucket, `'v'` the mean, `'lo'`
/// and `'hi'` the extremes.
///
/// Where the data has a gap (raw readings more than [maxReadingGap] apart, or
/// an empty bucket), a row whose values are NaN is inserted, which breaks the
/// line and band. One row beyond each window edge is included so the chart
/// reaches its edges. If the window contains no reading at all, the result is
/// empty, so callers can tell a gap from a range with data.
///
/// Pass a [cache] (one per series) when calling repeatedly for moving windows:
/// consolidated rows are then computed once per bucket size and sliced.
///
/// [data] must be sorted by `'t'` ascending. The rows must not be modified.
List<Map<String, dynamic>> rangeDownsample(
  List<Map<String, dynamic>> data,
  DateTime min,
  DateTime max,
  int buckets, {
  ConsolidationCache? cache,
}) {
  if (data.isEmpty || buckets <= 0 || !max.isAfter(min)) return const [];

  final first = lowerBoundByTime(data, min);
  // End is exclusive: the first point after max.
  final end = lowerBoundByTime(data, max.add(const Duration(microseconds: 1)));
  if (first >= end) return const []; // Nothing inside the window: a gap.

  final isUtc = (data[first]['t'] as DateTime).isUtc;
  int micros(int i) => (data[i]['t'] as DateTime).microsecondsSinceEpoch;
  DateTime at(int us) => DateTime.fromMicrosecondsSinceEpoch(us, isUtc: isUtc);
  Map<String, dynamic> gapRow(int us) => {'t': at(us), 'v': double.nan, 'lo': double.nan, 'hi': double.nan};

  final result = <Map<String, dynamic>>[];

  if (end - first <= buckets) {
    final from = first > 0 ? first - 1 : first;
    final to = end < data.length ? end + 1 : end;
    final maxGap = maxReadingGap.inMicroseconds;
    for (var i = from; i < to; i++) {
      if (i > from && micros(i) - micros(i - 1) > maxGap) {
        result.add(gapRow((micros(i) + micros(i - 1)) ~/ 2));
      }
      final v = data[i]['v'] as double;
      result.add({'t': data[i]['t'], 'v': v, 'lo': v, 'hi': v});
    }
    return result;
  }

  final pixel = Duration(microseconds: max.difference(min).inMicroseconds ~/ buckets);
  final step = consolidationSteps.firstWhere((s) => s.minDuration >= pixel, orElse: () => consolidationSteps.last);

  // Buckets are aligned in local time; one extra bucket on each side of the
  // window lets the chart reach its edges. A bucket starting exactly at max
  // is already the extra one on the right.
  final firstBucket = step.floor(step.floor(min.toLocal()).subtract(const Duration(microseconds: 1)));
  final lastBucket = step.next(step.floor(max.toLocal().subtract(const Duration(microseconds: 1))));

  if (cache == null) return _consolidate(data, step, firstBucket, lastBucket);

  // The whole series, consolidated once per step; cut the window out of it.
  final all = cache._rows(data, step);
  final fromUs = firstBucket.microsecondsSinceEpoch;
  final toUs = lastBucket.microsecondsSinceEpoch;
  var from = _lowerBoundByBucket(all, fromUs);
  var to = _lowerBoundByBucket(all, toUs + 1);
  // A gap is only drawn between two buckets with data.
  while (from < to && (all[from]['v'] as double).isNaN) {
    from++;
  }
  while (to > from && (all[to - 1]['v'] as double).isNaN) {
    to--;
  }
  return all.sublist(from, to);
}

/// Caches whole-series consolidations for [rangeDownsample], one per bucket
/// size. Calendar buckets do not move when the window pans, so the rows of a
/// window are a slice of the whole series' rows. Keep one cache per series;
/// it recomputes when it is handed a different (or grown) list.
class ConsolidationCache {
  List<Map<String, dynamic>>? _source;
  int _sourceLength = -1;
  final Map<TimeStep, List<Map<String, dynamic>>> _byStep = {};

  List<Map<String, dynamic>> _rows(List<Map<String, dynamic>> data, TimeStep step) {
    if (!identical(data, _source) || data.length != _sourceLength) {
      _source = data;
      _sourceLength = data.length;
      _byStep.clear();
    }
    return _byStep[step] ??= _consolidate(
      data,
      step,
      step.floor((data.first['t'] as DateTime).toLocal()),
      step.next(step.floor((data.last['t'] as DateTime).toLocal())),
    );
  }
}

/// First index in [rows] whose bucket starts at or after [us].
int _lowerBoundByBucket(List<Map<String, dynamic>> rows, int us) {
  var lo = 0;
  var hi = rows.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if ((rows[mid]['b'] as int) < us) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Consolidates [data] into [step] buckets from the one starting at
/// [firstBucket] up to and including the one starting at [lastBucket]. Rows
/// carry their bucket start in microseconds under `'b'`; a NaN row marks a run
/// of empty buckets between two with data.
List<Map<String, dynamic>> _consolidate(
  List<Map<String, dynamic>> data,
  TimeStep step,
  DateTime firstBucket,
  DateTime lastBucket,
) {
  final isUtc = (data.first['t'] as DateTime).isUtc;
  int micros(int i) => (data[i]['t'] as DateTime).microsecondsSinceEpoch;
  DateTime at(int us) => DateTime.fromMicrosecondsSinceEpoch(us, isUtc: isUtc);

  final result = <Map<String, dynamic>>[];
  var bucketStart = firstBucket;
  var i = lowerBoundByTime(data, bucketStart);
  var emptyBefore = false;
  while (!bucketStart.isAfter(lastBucket)) {
    final bucketEnd = step.next(bucketStart);
    final startUs = bucketStart.microsecondsSinceEpoch;
    final endUs = bucketEnd.microsecondsSinceEpoch;
    var n = 0;
    var sum = 0.0;
    var low = double.infinity;
    var high = double.negativeInfinity;
    while (i < data.length && micros(i) < endUs) {
      final v = data[i]['v'] as double;
      if (v < low) low = v;
      if (v > high) high = v;
      sum += v;
      n++;
      i++;
    }
    if (n == 0) {
      emptyBefore = true;
    } else {
      if (emptyBefore && result.isNotEmpty) {
        result.add({'t': at(startUs), 'b': startUs, 'v': double.nan, 'lo': double.nan, 'hi': double.nan});
      }
      emptyBefore = false;
      result.add({'t': at((startUs + endUs) ~/ 2), 'b': startUs, 'v': sum / n, 'lo': low, 'hi': high});
    }
    bucketStart = bucketEnd;
  }
  return result;
}

/// Merges two series that are each sorted by `'t'` into a new sorted list.
///
/// Runs in linear time. When both contain a point with the same timestamp, the
/// one from [existing] wins; duplicate timestamps within [incoming] are dropped.
List<Map<String, dynamic>> mergeSortedByTime(
  List<Map<String, dynamic>> existing,
  List<Map<String, dynamic>> incoming,
) {
  final result = <Map<String, dynamic>>[];
  var i = 0;
  var j = 0;
  DateTime? last;

  void add(Map<String, dynamic> point) {
    final t = point['t'] as DateTime;
    if (last != null && t == last) return;
    result.add(point);
    last = t;
  }

  while (i < existing.length && j < incoming.length) {
    final a = existing[i]['t'] as DateTime;
    final b = incoming[j]['t'] as DateTime;
    if (!b.isBefore(a)) {
      // On a tie the existing point goes first, so the incoming one is dropped.
      add(existing[i++]);
    } else {
      add(incoming[j++]);
    }
  }
  while (i < existing.length) {
    add(existing[i++]);
  }
  while (j < incoming.length) {
    add(incoming[j++]);
  }
  return result;
}
