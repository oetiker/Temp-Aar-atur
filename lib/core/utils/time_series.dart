// Helpers for sorted time series (`{"t": DateTime, "v": double}` maps).
///
/// Readings arrive roughly every five minutes, so a one-year view holds about
/// 100k points per series. Drawing all of them into a few hundred pixel columns
/// costs hundreds of milliseconds per frame and shows nothing extra. These
/// helpers reduce a series to at most two points (min and max) per bucket,
/// which keeps spikes and dips visible while bounding the work per frame.
library;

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

/// Reduces the sorted series [data] to the points needed to draw the window
/// [min]..[max] at a resolution of [buckets] columns.
///
/// For each bucket the lowest and the highest reading are kept, in time order.
/// One point just outside the window on each side is included so the line
/// reaches the chart edges. If the window contains no reading at all, the result
/// is empty, so callers can tell a gap from a range with data.
///
/// [data] must be sorted by `'t'` ascending; the returned maps are the original
/// point objects, not copies.
List<Map<String, dynamic>> minMaxDownsample(
  List<Map<String, dynamic>> data,
  DateTime min,
  DateTime max,
  int buckets,
) {
  if (data.isEmpty || buckets <= 0 || !max.isAfter(min)) return const [];

  final first = lowerBoundByTime(data, min);
  // End is exclusive: the first point after max.
  final end = lowerBoundByTime(data, max.add(const Duration(microseconds: 1)));
  final maxMicros = max.microsecondsSinceEpoch;

  if (first >= end) return const []; // Nothing inside the window: a gap.

  final result = <Map<String, dynamic>>[];
  if (first > 0) result.add(data[first - 1]);

  final count = end - first;
  if (count <= 2 * buckets) {
    result.addAll(data.getRange(first, end));
  } else {
    final minMicros = min.microsecondsSinceEpoch;
    final bucketMicros = (maxMicros - minMicros) / buckets;
    var i = first;
    while (i < end) {
      final bucket =
          (((data[i]['t'] as DateTime).microsecondsSinceEpoch - minMicros) / bucketMicros)
              .floor();
      var lowIdx = i;
      var highIdx = i;
      var low = data[i]['v'] as double;
      var high = low;
      i++;
      while (i < end) {
        final t = (data[i]['t'] as DateTime).microsecondsSinceEpoch;
        if (((t - minMicros) / bucketMicros).floor() != bucket) break;
        final v = data[i]['v'] as double;
        if (v < low) {
          low = v;
          lowIdx = i;
        } else if (v > high) {
          high = v;
          highIdx = i;
        }
        i++;
      }
      if (lowIdx == highIdx) {
        result.add(data[lowIdx]);
      } else if (lowIdx < highIdx) {
        result..add(data[lowIdx])..add(data[highIdx]);
      } else {
        result..add(data[highIdx])..add(data[lowIdx]);
      }
    }
  }

  if (end < data.length) result.add(data[end]);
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
