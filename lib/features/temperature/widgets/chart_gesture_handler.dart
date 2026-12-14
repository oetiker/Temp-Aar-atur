import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Turns gestures on the chart area into new time windows.
///
/// * a horizontal drag pans (dragging right shows earlier data),
/// * a vertical drag zooms (up zooms out, down zooms in),
/// * a pinch zooms by its horizontal scale,
/// * the mouse wheel zooms.
class ChartGestureHandler {
  static const Duration minSpan = Duration(hours: 4);
  static const Duration maxSpan = Duration(days: 30 * 14);

  /// Receives every new time window; loading data for it is the caller's job.
  final void Function(DateTime, DateTime) onTimeRangeChanged;

  ChartGestureHandler({required this.onTimeRangeChanged});

  double _lastScale = 1;

  void handleScaleStart(ScaleStartDetails details) {
    _lastScale = 1;
  }

  void handleScaleUpdate(ScaleUpdateDetails details, DateTime minTime, DateTime maxTime, Size size) {
    if (details.pointerCount >= 2) {
      final scale = details.horizontalScale;
      if (scale <= 0) return;
      final factor = _lastScale / scale;
      _lastScale = scale;
      _emit(_zoom(factor, minTime, maxTime));
      return;
    }

    final delta = details.focalPointDelta;
    if (delta.dx.abs() <= 0.5 && delta.dy.abs() <= 0.5) return;
    if (delta.dx.abs() >= delta.dy.abs()) {
      _emit(_pan(delta.dx, minTime, maxTime, size.width));
    } else {
      // Up (negative dy) zooms out.
      _emit(_zoom(1.0 - (delta.dy / size.height) * 5.0, minTime, maxTime));
    }
  }

  void handlePointerSignal(PointerSignalEvent event, DateTime minTime, DateTime maxTime) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    // One wheel notch (about 100 px) zooms by about 20 %.
    _emit(_zoom(1.0 + event.scrollDelta.dy / 500, minTime, maxTime));
  }

  void _emit((DateTime, DateTime) range) => onTimeRangeChanged(range.$1, range.$2);

  (DateTime, DateTime) _pan(double deltaX, DateTime minTime, DateTime maxTime, double width) {
    final span = maxTime.difference(minTime).inMicroseconds;
    // Dragging right (positive deltaX) moves back in time.
    final offset = Duration(microseconds: (-(deltaX / width) * span * 2.0).round());
    var newMin = minTime.add(offset);
    var newMax = maxTime.add(offset);

    final earliest = DateTime(2020);
    final latest = DateTime.now();
    final spanDuration = Duration(microseconds: span);
    if (newMin.isBefore(earliest)) {
      newMin = earliest;
      newMax = earliest.add(spanDuration);
    }
    if (newMax.isAfter(latest)) {
      newMax = latest;
      newMin = latest.subtract(spanDuration);
    }
    return (newMin, newMax);
  }

  (DateTime, DateTime) _zoom(double factor, DateTime minTime, DateTime maxTime) {
    final span = maxTime.difference(minTime).inMicroseconds;
    final newSpan = (span * factor).clamp(minSpan.inMicroseconds.toDouble(), maxSpan.inMicroseconds.toDouble());
    final center = (minTime.microsecondsSinceEpoch + maxTime.microsecondsSinceEpoch) / 2;
    var newMin = DateTime.fromMicrosecondsSinceEpoch((center - newSpan / 2).round());
    var newMax = DateTime.fromMicrosecondsSinceEpoch((center + newSpan / 2).round());

    final earliest = DateTime(2020);
    final latest = DateTime.now();
    if (newMin.isBefore(earliest)) newMin = earliest;
    if (newMax.isAfter(latest)) newMax = latest;
    return (newMin, newMax);
  }
}
