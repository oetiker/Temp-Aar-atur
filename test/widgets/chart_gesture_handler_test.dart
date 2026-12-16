import 'dart:ui' show Size;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/widgets/chart_gesture_handler.dart';

void main() {
  const plotLeft = 50.0;
  const plotWidth = 400.0;
  const size = Size(500, 800);

  late DateTime minTime;
  late DateTime maxTime;
  late ChartGestureHandler handler;

  /// Where fingers 1 and 2 are; null before they touch.
  final fingers = <int, double>{};
  var startDistance = 0.0;

  setUp(() {
    minTime = DateTime(2024, 6, 1);
    maxTime = DateTime(2024, 6, 8);
    fingers.clear();
    handler = ChartGestureHandler(onTimeRangeChanged: (newMin, newMax) {
      minTime = newMin;
      maxTime = newMax;
    });
  });

  DateTime timeAt(double x) {
    final span = maxTime.difference(minTime).inMicroseconds;
    return minTime.add(Duration(microseconds: ((x - plotLeft) / plotWidth * span).round()));
  }

  void touch(int id, double x) {
    final position = Offset(x, 300);
    handler.handlePointerEvent(fingers.containsKey(id)
        ? PointerMoveEvent(pointer: id, position: position)
        : PointerDownEvent(pointer: id, position: position));
    fingers[id] = x;
  }

  /// Moves fingers 1 and 2 to [a] and [b], then sends the scale update the
  /// recognizer would: their midpoint and the ratio of their distance to the
  /// one when the gesture started.
  void pinch(double a, double b) {
    if (fingers.isEmpty) {
      handler.handleScaleStart(ScaleStartDetails(pointerCount: 2));
      startDistance = (b - a).abs();
    }
    touch(1, a);
    touch(2, b);
    final scale = (b - a).abs() / startDistance;
    handler.handleScaleUpdate(
      ScaleUpdateDetails(
        localFocalPoint: Offset((a + b) / 2, 300),
        focalPoint: Offset((a + b) / 2, 300),
        horizontalScale: scale,
        scale: scale,
        pointerCount: 2,
      ),
      minTime,
      maxTime,
      size,
      plotLeft: plotLeft,
      plotWidth: plotWidth,
    );
  }

  void expectClose(DateTime actual, DateTime expected) {
    expect(actual.difference(expected).inMilliseconds.abs(), lessThan(10),
        reason: 'expected $expected, got $actual');
  }

  test('a stationary finger keeps its point in time while the other spreads', () {
    final held = timeAt(100);
    pinch(100, 300);
    for (final b in [320.0, 360.0, 400.0, 450.0]) {
      pinch(100, b);
      expectClose(timeAt(100), held);
    }
    // Spread from 200 to 350 px: the span shrinks accordingly.
    expect(maxTime.difference(minTime), durationCloseTo(const Duration(days: 7) * (200 / 350), const Duration(seconds: 1)));
  });

  test('a stationary finger keeps its point in time while the other pinches in', () {
    final held = timeAt(400);
    pinch(200, 400);
    for (final a in [220.0, 260.0, 300.0]) {
      pinch(a, 400);
      expectClose(timeAt(400), held);
    }
  });

  test('two moving fingers both keep their points in time', () {
    final heldA = timeAt(150);
    final heldB = timeAt(250);
    pinch(150, 250);
    pinch(120, 330);
    expectClose(timeAt(120), heldA);
    expectClose(timeAt(330), heldB);
  });

  test('zooming out against the present stops there and keeps the still finger', () {
    maxTime = DateTime.now().subtract(const Duration(days: 1));
    minTime = maxTime.subtract(const Duration(days: 7));
    final held = timeAt(200);
    pinch(200, 400);
    pinch(200, 250);
    expectClose(timeAt(200), held);
    expect(maxTime.isAfter(DateTime.now()), isFalse);
    expect(DateTime.now().difference(maxTime), lessThan(const Duration(seconds: 1)));
  });

  group('when the window ends at the present', () {
    setUp(() {
      maxTime = DateTime.now();
      minTime = maxTime.subtract(const Duration(days: 7));
    });

    void expectAtNow() =>
        expect(DateTime.now().difference(maxTime).abs(), lessThan(const Duration(seconds: 1)));

    test('spreading zooms in by the finger distance and stays at now', () {
      // Neither finger is near the right edge of the plot (x = 450).
      pinch(150, 250);
      pinch(100, 300);
      expectAtNow();
      expect(maxTime.difference(minTime),
          durationCloseTo(const Duration(days: 7) * (100 / 200), const Duration(seconds: 1)));
    });

    test('pinching in zooms out and stays at now', () {
      pinch(200, 400);
      pinch(200, 300);
      expectAtNow();
      expect(maxTime.difference(minTime),
          durationCloseTo(const Duration(days: 14), const Duration(seconds: 1)));
    });
  });
}

Matcher durationCloseTo(Duration expected, Duration delta) => predicate<Duration>(
      (d) => (d - expected).abs() <= delta,
      'within $delta of $expected',
    );
