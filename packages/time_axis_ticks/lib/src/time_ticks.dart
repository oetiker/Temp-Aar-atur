import 'package:intl/intl.dart';

import 'time_step.dart';

/// Returns the rendered width of [text] in logical pixels.
typedef LabelMeasurer = double Function(String text);

/// One grid level: fine [minor] grid lines and labelled [major] lines.
class TimeTickLevel {
  final TimeStep minor;
  final TimeStep major;

  const TimeTickLevel(this.minor, this.major);

  @override
  String toString() => 'TimeTickLevel(minor: $minor, major: $major)';
}

const _s = TimeUnit.second;
const _mi = TimeUnit.minute;
const _h = TimeUnit.hour;
const _d = TimeUnit.day;
const _w = TimeUnit.week;
const _mo = TimeUnit.month;
const _y = TimeUnit.year;

/// The default levels, from finest to coarsest.
///
/// Derived from the grid table of RRDtool's `rrd_graph`, with the label
/// spacing left to label measurement instead of fixed seconds-per-pixel limits.
const List<TimeTickLevel> defaultTimeTickLevels = [
  TimeTickLevel(TimeStep(_s, 1), TimeStep(_s, 5)),
  TimeTickLevel(TimeStep(_s, 5), TimeStep(_s, 15)),
  TimeTickLevel(TimeStep(_s, 10), TimeStep(_s, 30)),
  TimeTickLevel(TimeStep(_s, 15), TimeStep(_mi, 1)),
  TimeTickLevel(TimeStep(_s, 30), TimeStep(_mi, 2)),
  TimeTickLevel(TimeStep(_mi, 1), TimeStep(_mi, 5)),
  TimeTickLevel(TimeStep(_mi, 2), TimeStep(_mi, 10)),
  TimeTickLevel(TimeStep(_mi, 5), TimeStep(_mi, 15)),
  TimeTickLevel(TimeStep(_mi, 5), TimeStep(_mi, 30)),
  TimeTickLevel(TimeStep(_mi, 10), TimeStep(_h, 1)),
  TimeTickLevel(TimeStep(_mi, 30), TimeStep(_h, 2)),
  TimeTickLevel(TimeStep(_mi, 30), TimeStep(_h, 3)),
  TimeTickLevel(TimeStep(_h, 1), TimeStep(_h, 6)),
  TimeTickLevel(TimeStep(_h, 3), TimeStep(_h, 12)),
  TimeTickLevel(TimeStep(_h, 6), TimeStep(_d, 1)),
  TimeTickLevel(TimeStep(_h, 12), TimeStep(_d, 2)),
  TimeTickLevel(TimeStep(_d, 1), TimeStep(_w, 1)),
  TimeTickLevel(TimeStep(_d, 1), TimeStep(_mo, 1)),
  TimeTickLevel(TimeStep(_w, 1), TimeStep(_mo, 1)),
  TimeTickLevel(TimeStep(_w, 1), TimeStep(_mo, 2)),
  TimeTickLevel(TimeStep(_mo, 1), TimeStep(_mo, 3)),
  TimeTickLevel(TimeStep(_mo, 1), TimeStep(_mo, 6)),
  TimeTickLevel(TimeStep(_mo, 1), TimeStep(_y, 1)),
  TimeTickLevel(TimeStep(_mo, 3), TimeStep(_y, 2)),
  TimeTickLevel(TimeStep(_mo, 6), TimeStep(_y, 5)),
  TimeTickLevel(TimeStep(_y, 1), TimeStep(_y, 10)),
  TimeTickLevel(TimeStep(_y, 5), TimeStep(_y, 50)),
];

/// How labels are written. Each label uses the coarsest unit its tick falls
/// on, so a day axis reads "Mon 14, Tue 15, ..., Dec, ..., 2027".
class TimeTickFormats {
  final String Function(DateTime) second;
  final String Function(DateTime) minute;

  /// A day boundary on an hour axis, e.g. "Tue 15".
  final String Function(DateTime) dayInHours;

  /// A tick on a day axis, e.g. "Tue 15".
  final String Function(DateTime) day;

  /// A tick on a week axis, e.g. "15 Dec" or a calendar week number.
  final String Function(DateTime) week;
  final String Function(DateTime) month;
  final String Function(DateTime) year;

  const TimeTickFormats({
    required this.second,
    required this.minute,
    required this.dayInHours,
    required this.day,
    required this.week,
    required this.month,
    required this.year,
  });

  /// Locale-aware formats from `intl`. Pass [week] to label weeks differently,
  /// e.g. with [isoWeekNumber].
  factory TimeTickFormats.intl([String? locale, String Function(DateTime)? week]) {
    final hms = DateFormat.Hms(locale);
    final hm = DateFormat.Hm(locale);
    final dayFmt = DateFormat('E d', locale);
    final monthDay = DateFormat.MMMd(locale);
    final month = DateFormat.LLL(locale);
    final year = DateFormat.y(locale);
    return TimeTickFormats(
      second: hms.format,
      minute: hm.format,
      dayInHours: dayFmt.format,
      day: dayFmt.format,
      week: week ?? monthDay.format,
      month: month.format,
      year: year.format,
    );
  }

  /// The label for [t], a tick of a [labelUnit] axis.
  String format(DateTime t, TimeUnit labelUnit) {
    final midnight = t.hour == 0 && t.minute == 0 && t.second == 0;
    // Week labels stay uniform; switching to month names would mix schemes.
    if (labelUnit == TimeUnit.week) return week(t);
    if (midnight && t.day == 1 && t.month == 1) return year(t);
    if (labelUnit == TimeUnit.year) return year(t);
    if (midnight && t.day == 1) return month(t);
    if (labelUnit == TimeUnit.month) return month(t);
    if (midnight) return labelUnit == TimeUnit.day ? day(t) : dayInHours(t);
    if (t.second == 0) return minute(t);
    return second(t);
  }

}

/// The ISO 8601 week number of [t] (weeks start on Monday, week 1 holds the
/// year's first Thursday).
int isoWeekNumber(DateTime t) {
  final date = DateTime.utc(t.year, t.month, t.day);
  final thursday = date.add(Duration(days: 4 - date.weekday));
  final firstOfYear = DateTime.utc(thursday.year, 1, 1);
  return thursday.difference(firstOfYear).inDays ~/ 7 + 1;
}

/// A labelled tick.
class TimeTickLabel {
  final DateTime time;
  final String text;

  const TimeTickLabel(this.time, this.text);

  @override
  String toString() => 'TimeTickLabel($time, "$text")';
}

/// The result of [computeTimeTicks].
class TimeTicks {
  /// The chosen level.
  final TimeTickLevel level;

  /// Major grid lines, each with its label.
  final List<TimeTickLabel> labels;

  /// Minor grid lines that do not coincide with a major one.
  final List<DateTime> minor;

  TimeTicks({required this.level, required this.labels, required this.minor});

  late final Map<int, String> _textByTime = {
    for (final l in labels) l.time.microsecondsSinceEpoch: l.text,
  };

  /// The major grid lines.
  List<DateTime> get major => [for (final l in labels) l.time];

  /// The label text at [t], or an empty string if [t] is not a major tick.
  String labelAt(DateTime t) => _textByTime[t.microsecondsSinceEpoch] ?? '';
}

/// Picks the finest grid level for the window [min]..[max] drawn [width]
/// logical pixels wide such that
///
/// * minor grid lines are at least [minMinorSpacing] pixels apart, and
/// * no two labels, centred on their ticks, come closer than [labelGap].
///
/// Labels are measured with [measureLabel], so the result adapts to font,
/// text scaling and locale. Ticks are calendar-aligned in the time zone of
/// [min] (local unless it is UTC).
TimeTicks computeTimeTicks({
  required DateTime min,
  required DateTime max,
  required double width,
  required LabelMeasurer measureLabel,
  TimeTickFormats? formats,
  double labelGap = 12,
  double minMinorSpacing = 6,
  int firstDayOfWeek = DateTime.monday,
  List<TimeTickLevel> levels = defaultTimeTickLevels,
}) {
  assert(levels.isNotEmpty);
  final fmt = formats ?? TimeTickFormats.intl();
  if (!min.isUtc) max = max.toLocal();
  if (min.isUtc) max = max.toUtc();

  final spanMicros = max.microsecondsSinceEpoch - min.microsecondsSinceEpoch;
  if (spanMicros <= 0 || width <= 0) {
    return TimeTicks(level: levels.last, labels: const [], minor: const []);
  }
  final pxPerMicro = width / spanMicros;
  double px(Duration d) => d.inMicroseconds * pxPerMicro;

  TimeTicks build(TimeTickLevel level, List<TimeTickLabel> labels) {
    final majorSet = {for (final l in labels) l.time.microsecondsSinceEpoch};
    final minor = [
      for (final t in level.minor.ticks(min, max, firstDayOfWeek: firstDayOfWeek))
        if (!majorSet.contains(t.microsecondsSinceEpoch)) t,
    ];
    return TimeTicks(level: level, labels: labels, minor: minor);
  }

  for (final level in levels) {
    if (px(level.minor.minDuration) < minMinorSpacing) continue;
    // Labels cannot fit if even the shortest interval is narrower than the gap.
    if (px(level.major.minDuration) < labelGap) continue;

    final times = level.major.ticks(min, max, firstDayOfWeek: firstDayOfWeek);
    final labels = <TimeTickLabel>[];
    var fits = true;
    double? prevHalf;
    DateTime? prevTime;
    for (final t in times) {
      final text = fmt.format(t, level.major.unit);
      final half = measureLabel(text) / 2;
      if (prevTime != null) {
        final distance = (t.microsecondsSinceEpoch - prevTime.microsecondsSinceEpoch) * pxPerMicro;
        if (distance < prevHalf! + half + labelGap) {
          fits = false;
          break;
        }
      }
      labels.add(TimeTickLabel(t, text));
      prevHalf = half;
      prevTime = t;
    }
    if (fits) return build(level, labels);
  }

  final last = levels.last;
  return build(last, [
    for (final t in last.major.ticks(min, max, firstDayOfWeek: firstDayOfWeek))
      TimeTickLabel(t, fmt.format(t, last.major.unit)),
  ]);
}
