import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Turns gestures on the chart area into new time windows.
///
/// * a horizontal drag pans (dragging right shows earlier data),
/// * a vertical drag zooms (up zooms out, down zooms in),
/// * a pinch zooms by its horizontal scale, keeping the data under each
///   finger in place (a finger that stays still holds its point in time);
///   a pinch on a window that ends at the present keeps it there and zooms
///   by the change in finger distance alone,
/// * the mouse wheel zooms.
class ChartGestureHandler {
  static const Duration minSpan = Duration(hours: 4);
  static const Duration maxSpan = Duration(days: 30 * 14);

  /// No data before this.
  static final DateTime _earliest = DateTime(2020);

  /// Receives every new time window; loading data for it is the caller's job.
  final void Function(DateTime, DateTime) onTimeRangeChanged;

  ChartGestureHandler({required this.onTimeRangeChanged});

  /// True when the window ends at the present, give or take a fiftieth of
  /// its span (at least five minutes).
  static bool isAtNow(DateTime minTime, DateTime maxTime) {
    final span = maxTime.difference(minTime);
    final tolerance = Duration(
      microseconds: max(const Duration(minutes: 5).inMicroseconds, span.inMicroseconds ~/ 50),
    );
    return DateTime.now().difference(maxTime) <= tolerance;
  }

  /// Where each pointer on the chart is, in local coordinates.
  final Map<int, double> _pointerX = {};

  /// A two-finger pinch from its first update: per finger, where it was
  /// then and the time under it.
  List<({int id, double startX, int timeUs})>? _fingers;

  /// Any other pinch from its first update: the time under the focal point,
  /// the window span and the scale reported then.
  ({int timeUs, int spanUs, double scale})? _focalAnchor;

  /// Whether the current pinch has had its first update.
  bool _pinchBegun = false;

  /// A pinch that began with the window at the present: the span and the
  /// spread (finger distance, or scale with more fingers) at its first update.
  ({int spanUs, double spread})? _nowPin;

  /// Feed every pointer event on the chart here, before the gesture
  /// recognizers see it: the scale details only carry the fingers' midpoint.
  void handlePointerEvent(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerMoveEvent) {
      _pointerX[event.pointer] = event.localPosition.dx;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointerX.remove(event.pointer);
    }
  }

  void handleScaleStart(ScaleStartDetails details) {
    // The recognizer restarts the gesture whenever a finger is added or lifted.
    _resetPinch();
  }

  void _resetPinch() {
    _fingers = null;
    _focalAnchor = null;
    _pinchBegun = false;
    _nowPin = null;
  }

  /// [plotLeft] and [plotWidth] give the horizontal extent of the plot area
  /// in the gesture's local coordinates, where [minTime] and [maxTime] lie.
  void handleScaleUpdate(
    ScaleUpdateDetails details,
    DateTime minTime,
    DateTime maxTime,
    Size size, {
    required double plotLeft,
    required double plotWidth,
  }) {
    if (details.pointerCount >= 2) {
      _emit(_pinch(details, minTime, maxTime, plotLeft, plotWidth));
      return;
    }
    _resetPinch();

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

  /// The window maps time linearly onto the plot. Two fingers fix that
  /// mapping: each keeps the time it touched. Where the result would pass
  /// the present or the first data, the finger that moved least keeps its
  /// time and the zoom stops at that edge.
  (DateTime, DateTime) _pinch(
    ScaleUpdateDetails details,
    DateTime minTime,
    DateTime maxTime,
    double plotLeft,
    double plotWidth,
  ) {
    if (plotWidth <= 0) return (minTime, maxTime);
    final minUs = minTime.microsecondsSinceEpoch;
    final spanUs = maxTime.difference(minTime).inMicroseconds;
    double fractionAt(double x) => (x - plotLeft) / plotWidth;
    int timeAt(double x) => minUs + (fractionAt(x) * spanUs).round();

    double spread() => _pointerX.length == 2
        ? (_pointerX.values.first - _pointerX.values.last).abs()
        : details.horizontalScale;
    if (!_pinchBegun) {
      _pinchBegun = true;
      if (isAtNow(minTime, maxTime)) _nowPin = (spanUs: spanUs, spread: spread());
    }
    final pin = _nowPin;
    if (pin != null) {
      // Treat the right finger as resting on the present.
      final current = spread();
      if (current <= 0) return (minTime, maxTime);
      return _anchored(DateTime.now().microsecondsSinceEpoch, 1, pin.spanUs * pin.spread / current);
    }

    if (_pointerX.length == 2) {
      final fingers = _fingers ??= [
        for (final MapEntry(key: id, value: x) in _pointerX.entries) (id: id, startX: x, timeUs: timeAt(x)),
      ];
      final xa = _pointerX[fingers[0].id];
      final xb = _pointerX[fingers[1].id];
      if (xa == null || xb == null) return (minTime, maxTime);
      // Fingers on top of each other, or crossed over: nothing sensible to show.
      if ((xb - xa).abs() < 1) return (minTime, maxTime);
      final span = (fingers[1].timeUs - fingers[0].timeUs) / (xb - xa) * plotWidth;
      if (span <= 0) return (minTime, maxTime);
      final aHeld = (xa - fingers[0].startX).abs() <= (xb - fingers[1].startX).abs();
      return aHeld
          ? _anchored(fingers[0].timeUs, fractionAt(xa), span)
          : _anchored(fingers[1].timeUs, fractionAt(xb), span);
    }

    // More fingers: keep the time under their midpoint and follow the scale.
    final scale = details.horizontalScale;
    if (scale <= 0) return (minTime, maxTime);
    final fraction = fractionAt(details.localFocalPoint.dx);
    final anchor = _focalAnchor ??= (
      timeUs: minUs + (fraction * spanUs).round(),
      spanUs: spanUs,
      // The first update may already carry some scale (from the slop).
      scale: scale,
    );
    return _anchored(anchor.timeUs, fraction, anchor.spanUs * anchor.scale / scale);
  }

  /// The window of about [spanUs] that puts [timeUs] at [fraction] of the
  /// plot width; the span shrinks where it would pass an edge.
  (DateTime, DateTime) _anchored(int timeUs, double fraction, double spanUs) {
    final earliestUs = _earliest.microsecondsSinceEpoch;
    final latestUs = DateTime.now().microsecondsSinceEpoch;
    var span = spanUs;
    if (fraction < 1 && timeUs + (1 - fraction) * span > latestUs) {
      span = (latestUs - timeUs) / (1 - fraction);
    }
    if (fraction > 0 && timeUs - fraction * span < earliestUs) {
      span = (timeUs - earliestUs) / fraction;
    }
    span = span.clamp(minSpan.inMicroseconds.toDouble(), maxSpan.inMicroseconds.toDouble());
    final minUs = timeUs - fraction * span;
    return _clip(
      DateTime.fromMicrosecondsSinceEpoch(minUs.round()),
      DateTime.fromMicrosecondsSinceEpoch((minUs + span).round()),
    );
  }

  (DateTime, DateTime) _pan(double deltaX, DateTime minTime, DateTime maxTime, double width) {
    final span = maxTime.difference(minTime).inMicroseconds;
    // Dragging right (positive deltaX) moves back in time.
    final offset = Duration(microseconds: (-(deltaX / width) * span * 2.0).round());
    var newMin = minTime.add(offset);
    var newMax = maxTime.add(offset);

    final earliest = _earliest;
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
    return _clip(
      DateTime.fromMicrosecondsSinceEpoch((center - newSpan / 2).round()),
      DateTime.fromMicrosecondsSinceEpoch((center + newSpan / 2).round()),
    );
  }

  (DateTime, DateTime) _clip(DateTime newMin, DateTime newMax) {
    final earliest = _earliest;
    final latest = DateTime.now();
    if (newMin.isBefore(earliest)) newMin = earliest;
    if (newMax.isAfter(latest)) newMax = latest;
    return (newMin, newMax);
  }
}
