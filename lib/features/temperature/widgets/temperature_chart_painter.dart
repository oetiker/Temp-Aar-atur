import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:time_axis_ticks/time_axis_ticks.dart';

import '../../../core/constants/chart_constants.dart';

/// The rows of one series as produced by `rangeDownsample`, with its colour.
class PaintedSeries {
  final List<Map<String, dynamic>> rows;
  final Color color;

  const PaintedSeries(this.rows, this.color);
}

/// Draws a time chart: grid, axes, labels and, per series, a translucent
/// min/max band with a line through the mean.
///
/// Everything is computed by the caller; this painter only maps values to
/// pixels, so a frame costs little more than the drawing itself.
class TemperatureChartPainter extends CustomPainter {
  /// Space around the plot area for the axis labels.
  static const EdgeInsets plotPadding = EdgeInsets.fromLTRB(40, 5, 10, 20);

  static const double _bandAlpha = 0.35;
  static const double _tickLength = 4;
  static const double _labelGap = 6;

  final List<PaintedSeries> series;
  final DateTime minTime;
  final DateTime maxTime;
  final double minValue;
  final double maxValue;
  final TimeTicks timeTicks;
  final List<double> majorValueTicks;
  final List<double> minorValueTicks;
  final String Function(double) formatValue;

  /// Lays out label text; the caller caches the painters between frames.
  final TextPainter Function(String) labelPainter;

  TemperatureChartPainter({
    required this.series,
    required this.minTime,
    required this.maxTime,
    required this.minValue,
    required this.maxValue,
    required this.timeTicks,
    required this.majorValueTicks,
    required this.minorValueTicks,
    required this.formatValue,
    required this.labelPainter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final plot = plotPadding.deflateRect(Offset.zero & size);
    if (plot.width <= 0 || plot.height <= 0) return;

    final minUs = minTime.microsecondsSinceEpoch;
    final spanUs = maxTime.microsecondsSinceEpoch - minUs;
    final valueSpan = maxValue - minValue;
    if (spanUs <= 0 || valueSpan <= 0) return;

    double x(DateTime t) => plot.left + (t.microsecondsSinceEpoch - minUs) / spanUs * plot.width;
    double y(double v) => plot.bottom - (v - minValue) / valueSpan * plot.height;
    bool inX(double px) => px >= plot.left - 0.5 && px <= plot.right + 0.5;
    bool inY(double py) => py >= plot.top - 0.5 && py <= plot.bottom + 0.5;

    final minorGrid = _dots(Colors.white.withValues(alpha: ChartConstants.minorGridAlpha), ChartConstants.minorGridWidth);
    final majorGrid = _dots(Colors.white.withValues(alpha: ChartConstants.majorGridAlpha), ChartConstants.majorGridWidth);

    // Grid: dotted lines, each kind drawn in a single call.
    final minorXs = [for (final t in timeTicks.minor) x(t)].where(inX).toList();
    final majorXs = [for (final t in timeTicks.major) x(t)].where(inX).toList();
    final minorYs = [for (final v in minorValueTicks) y(v)].where(inY).toList();
    final majorYs = [for (final v in majorValueTicks) y(v)].where(inY).toList();
    _drawDotted(canvas, plot, minorXs, minorYs, minorGrid);
    _drawDotted(canvas, plot, majorXs, majorYs, majorGrid);

    // Series: clipped to the plot, since the edge rows lie just outside it.
    canvas.save();
    canvas.clipRect(plot);
    for (final s in series) {
      _drawSeries(canvas, s, x, y);
    }
    canvas.restore();

    // Axes along the left and bottom edges, with tick marks.
    _drawDotted(canvas, plot, [plot.left], [plot.bottom], _dots(Colors.white, 1));
    final tick = Paint()
      ..color = Colors.white
      ..strokeWidth = 1;
    for (final px in majorXs) {
      canvas.drawLine(Offset(px, plot.bottom), Offset(px, plot.bottom + _tickLength), tick);
    }
    for (final py in majorYs) {
      canvas.drawLine(Offset(plot.left - _tickLength, py), Offset(plot.left, py), tick);
    }

    // Labels: time centred under its tick, values right-aligned left of theirs.
    for (final label in timeTicks.labels) {
      final px = x(label.time);
      if (!inX(px)) continue;
      final tp = labelPainter(label.text);
      tp.paint(canvas, Offset(px - tp.width / 2, plot.bottom + _tickLength + 2));
    }
    for (final v in majorValueTicks) {
      final py = y(v);
      if (!inY(py)) continue;
      final tp = labelPainter(formatValue(v));
      tp.paint(canvas, Offset(plot.left - _labelGap - tp.width, py - tp.height / 2));
    }
  }

  void _drawSeries(Canvas canvas, PaintedSeries s, double Function(DateTime) x, double Function(double) y) {
    final band = Path();
    final line = Path();
    // Runs of rows with finite values; NaN rows mark gaps.
    var runStart = 0;
    final rows = s.rows;
    for (var i = 0; i <= rows.length; i++) {
      final isGap = i == rows.length || (rows[i]['v'] as double).isNaN;
      if (!isGap) continue;
      if (i > runStart) _addRun(band, line, rows, runStart, i, x, y);
      runStart = i + 1;
    }
    canvas.drawPath(band, Paint()..color = s.color.withValues(alpha: _bandAlpha));
    canvas.drawPath(
      line,
      Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _addRun(
    Path band,
    Path line,
    List<Map<String, dynamic>> rows,
    int from,
    int to,
    double Function(DateTime) x,
    double Function(double) y,
  ) {
    final xs = [for (var i = from; i < to; i++) x(rows[i]['t'] as DateTime)];
    // The band only shows where a row aggregates several readings.
    var hasRange = false;
    for (var i = from; i < to && !hasRange; i++) {
      hasRange = rows[i]['lo'] != rows[i]['hi'];
    }
    if (hasRange) {
      band.moveTo(xs.first, y(rows[from]['hi'] as double));
      for (var i = from + 1; i < to; i++) {
        band.lineTo(xs[i - from], y(rows[i]['hi'] as double));
      }
      for (var i = to - 1; i >= from; i--) {
        band.lineTo(xs[i - from], y(rows[i]['lo'] as double));
      }
      band.close();
    }
    line.moveTo(xs.first, y(rows[from]['v'] as double));
    for (var i = from + 1; i < to; i++) {
      line.lineTo(xs[i - from], y(rows[i]['v'] as double));
    }
  }

  static Paint _dots(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.square;

  /// Draws vertical lines at [xs] and horizontal lines at [ys] across [plot]
  /// as 1-on-1-off dots.
  static void _drawDotted(Canvas canvas, Rect plot, List<double> xs, List<double> ys, Paint paint) {
    final vertical = (plot.height / 2).ceil();
    final horizontal = (plot.width / 2).ceil();
    final points = Float32List(2 * (xs.length * vertical + ys.length * horizontal));
    var k = 0;
    for (final px in xs) {
      for (var j = 0; j < vertical; j++) {
        points[k++] = px;
        points[k++] = plot.top + 2 * j;
      }
    }
    for (final py in ys) {
      for (var j = 0; j < horizontal; j++) {
        points[k++] = plot.left + 2 * j;
        points[k++] = py;
      }
    }
    if (k > 0) canvas.drawRawPoints(ui.PointMode.points, points, paint);
  }

  @override
  bool shouldRepaint(TemperatureChartPainter old) =>
      !identical(series, old.series) ||
      minTime != old.minTime ||
      maxTime != old.maxTime ||
      minValue != old.minValue ||
      maxValue != old.maxValue ||
      !identical(timeTicks, old.timeTicks);
}
