/// Calendar units a time axis can step by.
enum TimeUnit { second, minute, hour, day, week, month, year }

/// A calendar step such as "6 hours" or "3 months".
///
/// Steps are calendar-aware: a month step lands on the 1st of each month, an
/// hour step on full hours of the wall clock, even across daylight saving
/// changes.
class TimeStep {
  final TimeUnit unit;
  final int count;

  const TimeStep(this.unit, this.count) : assert(count > 0);

  static const _day = Duration(days: 1);

  /// The shortest interval between two ticks of this step, ignoring daylight
  /// saving changes. Used to reject grids that would be too dense before
  /// generating any ticks.
  Duration get minDuration => switch (unit) {
        TimeUnit.second => Duration(seconds: count),
        TimeUnit.minute => Duration(minutes: count),
        TimeUnit.hour => Duration(hours: count),
        // The last tick of a month can sit closer to the next 1st than count days.
        TimeUnit.day => _day *
            [count, for (final len in const [28, 29, 30, 31]) (len - 1) % count + 1]
                .reduce((a, b) => a < b ? a : b),
        TimeUnit.week => _day * (7 * count),
        TimeUnit.month => _day * (28 * count),
        TimeUnit.year => _day * (365 * count),
      };

  /// The latest tick of this step at or before [t].
  DateTime floor(DateTime t, {int firstDayOfWeek = DateTime.monday}) {
    switch (unit) {
      case TimeUnit.second:
        return _make(t, t.year, t.month, t.day, t.hour, t.minute, t.second - t.second % count);
      case TimeUnit.minute:
        return _make(t, t.year, t.month, t.day, t.hour, t.minute - t.minute % count);
      case TimeUnit.hour:
        return _make(t, t.year, t.month, t.day, t.hour - t.hour % count);
      case TimeUnit.day:
        // Restart the count every month so ticks stay on "nice" days (1, 3, 5, ...).
        return _make(t, t.year, t.month, t.day - (t.day - 1) % count);
      case TimeUnit.week:
        final back = (t.weekday - firstDayOfWeek) % 7;
        var start = _make(t, t.year, t.month, t.day - back);
        if (count > 1) {
          // Align multi-week steps to a fixed phase so they do not jump while panning.
          final weeks = _daysSinceEpoch(start) ~/ 7;
          start = _make(start, start.year, start.month, start.day - 7 * (weeks % count));
        }
        return start;
      case TimeUnit.month:
        return _make(t, t.year, t.month - (t.month - 1) % count);
      case TimeUnit.year:
        return _make(t, t.year - t.year % count);
    }
  }

  /// The tick following [t], which must lie on this step.
  DateTime next(DateTime t) => switch (unit) {
        TimeUnit.second => _make(t, t.year, t.month, t.day, t.hour, t.minute, t.second + count),
        TimeUnit.minute => _make(t, t.year, t.month, t.day, t.hour, t.minute + count),
        TimeUnit.hour => _nextHour(t),
        TimeUnit.day => _nextDay(t),
        TimeUnit.week => _make(t, t.year, t.month, t.day + 7 * count),
        TimeUnit.month => _make(t, t.year, t.month + count),
        TimeUnit.year => _make(t, t.year + count),
      };

  DateTime _nextHour(DateTime t) {
    final candidate = _make(t, t.year, t.month, t.day, t.hour + count);
    // A skipped hour (spring DST change) moves the candidate off the grid, e.g.
    // 02:00 becomes 03:00 for a 2-hour step; get back onto it for later ticks.
    if (candidate.hour % count != 0) {
      final snapped = floor(candidate);
      if (snapped.isAfter(t)) return snapped;
    }
    return candidate;
  }

  DateTime _nextDay(DateTime t) {
    final candidate = _make(t, t.year, t.month, t.day + count);
    // Day steps restart on the 1st; never skip over it.
    final firstOfNextMonth = _make(t, t.year, t.month + 1);
    return candidate.isAfter(firstOfNextMonth) ? firstOfNextMonth : candidate;
  }

  /// All ticks of this step within [min]..[max] (both inclusive).
  List<DateTime> ticks(DateTime min, DateTime max, {int firstDayOfWeek = DateTime.monday, int limit = 10000}) {
    final result = <DateTime>[];
    var t = floor(min, firstDayOfWeek: firstDayOfWeek);
    while (t.isBefore(min)) {
      t = next(t);
    }
    while (!t.isAfter(max) && result.length < limit) {
      // Daylight saving changes can map two wall-clock times to one instant.
      if (result.isEmpty || t.isAfter(result.last)) result.add(t);
      t = next(t);
    }
    return result;
  }

  static int _daysSinceEpoch(DateTime t) =>
      DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(1970, 1, 5)).inDays; // a Monday

  static DateTime _make(DateTime like, int y, [int mo = 1, int d = 1, int h = 0, int mi = 0, int s = 0]) =>
      like.isUtc ? DateTime.utc(y, mo, d, h, mi, s) : DateTime(y, mo, d, h, mi, s);

  @override
  bool operator ==(Object other) => other is TimeStep && other.unit == unit && other.count == count;

  @override
  int get hashCode => Object.hash(unit, count);

  @override
  String toString() => 'TimeStep($count ${unit.name})';
}
