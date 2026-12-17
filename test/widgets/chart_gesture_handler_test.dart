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

  group('inertia', () {
    var clock = Duration.zero;

    void pointer(PointerEvent Function(Duration t) make) => handler.handlePointerEvent(make(clock));

    void update(Offset delta, int pointers, {double scale = 1}) => handler.handleScaleUpdate(
          ScaleUpdateDetails(
            focalPointDelta: delta,
            pointerCount: pointers,
            horizontalScale: scale,
            scale: scale,
          ),
          minTime,
          maxTime,
          size,
          plotLeft: plotLeft,
          plotWidth: plotWidth,
        );

    /// One finger dragging by [step] every 16 ms for [frames] frames.
    void drag(Offset step, {int frames = 8}) {
      var x = 200.0;
      pointer((t) => PointerDownEvent(pointer: 1, position: Offset(x, 300), timeStamp: t));
      handler.handleScaleStart(ScaleStartDetails(pointerCount: 1));
      for (var f = 0; f < frames; f++) {
        clock += const Duration(milliseconds: 16);
        x += step.dx;
        pointer((t) => PointerMoveEvent(pointer: 1, position: Offset(x, 300), timeStamp: t));
        update(step, 1);
      }
    }

    void lift(int id) => pointer((t) => PointerUpEvent(pointer: id, position: const Offset(0, 300), timeStamp: t));

    void tick(int ms) => handler.flingTick(Duration(milliseconds: ms));

    setUp(() => clock = const Duration(seconds: 1));

    test('a flung pan coasts, slows down and keeps the span', () {
      drag(const Offset(10, 0));
      final speedUs = maxTime.difference(minTime).inMicroseconds * 2 * (10 / size.width) / 0.016;
      final span = maxTime.difference(minTime);
      lift(1);
      expect(handler.isFlinging, isTrue);
      final released = maxTime;
      tick(100);
      final first = released.difference(maxTime);
      tick(200);
      final second = released.difference(maxTime) - first;
      expect(second, greaterThan(Duration.zero));
      expect(second, lessThan(first));
      tick(5000);
      expect(handler.isFlinging, isFalse);
      expect(maxTime.difference(minTime), span);
      // In all it coasts on for a sixth of a second's worth of its speed.
      final coasted = released.difference(maxTime).inMicroseconds;
      expect(coasted / speedUs, closeTo(1 / 6, 0.03));
    });

    test('a finger that rests before lifting does not coast', () {
      drag(const Offset(10, 0));
      clock += const Duration(milliseconds: 200);
      lift(1);
      expect(handler.isFlinging, isFalse);
    });

    test('a touch stops the coasting', () {
      drag(const Offset(10, 0));
      lift(1);
      tick(50);
      pointer((t) => PointerDownEvent(pointer: 7, position: const Offset(200, 300), timeStamp: t));
      expect(handler.isFlinging, isFalse);
      final stopped = maxTime;
      tick(150);
      expect(maxTime, stopped);
    });

    test('coasting ends at the present', () {
      maxTime = DateTime.now().subtract(const Duration(hours: 1));
      minTime = maxTime.subtract(const Duration(days: 7));
      drag(const Offset(-30, 0), frames: 3);
      lift(1);
      tick(100);
      tick(200);
      expect(handler.isFlinging, isFalse);
    });

    test('a released pinch keeps zooming once both fingers are up', () {
      var a = 150.0, b = 250.0;
      pointer((t) => PointerDownEvent(pointer: 1, position: Offset(a, 300), timeStamp: t));
      pointer((t) => PointerDownEvent(pointer: 2, position: Offset(b, 300), timeStamp: t));
      handler.handleScaleStart(ScaleStartDetails(pointerCount: 2));
      for (var f = 0; f < 8; f++) {
        clock += const Duration(milliseconds: 16);
        a -= 5;
        b += 5;
        pointer((t) => PointerMoveEvent(pointer: 1, position: Offset(a, 300), timeStamp: t));
        pointer((t) => PointerMoveEvent(pointer: 2, position: Offset(b, 300), timeStamp: t));
        update(Offset.zero, 2, scale: (b - a) / 100);
      }
      lift(1);
      // One finger still down: no coasting yet.
      expect(handler.isFlinging, isFalse);
      lift(2);
      expect(handler.isFlinging, isTrue);
      final released = maxTime.difference(minTime);
      tick(100);
      expect(maxTime.difference(minTime), lessThan(released));
    });

    test('a pinch released at the present keeps zooming there', () {
      maxTime = DateTime.now();
      minTime = maxTime.subtract(const Duration(days: 7));
      var a = 200.0, b = 300.0;
      pointer((t) => PointerDownEvent(pointer: 1, position: Offset(a, 300), timeStamp: t));
      pointer((t) => PointerDownEvent(pointer: 2, position: Offset(b, 300), timeStamp: t));
      handler.handleScaleStart(ScaleStartDetails(pointerCount: 2));
      for (var f = 0; f < 8; f++) {
        clock += const Duration(milliseconds: 16);
        b -= 4;
        pointer((t) => PointerMoveEvent(pointer: 1, position: Offset(a, 300), timeStamp: t));
        pointer((t) => PointerMoveEvent(pointer: 2, position: Offset(b, 300), timeStamp: t));
        update(Offset.zero, 2, scale: (b - a) / 100);
      }
      lift(1);
      lift(2);
      final released = maxTime.difference(minTime);
      tick(100);
      expect(maxTime.difference(minTime), greaterThan(released));
      expect(DateTime.now().difference(maxTime), lessThan(const Duration(seconds: 1)));
    });
  });

  group('mouse wheel', () {
    void wheel(double x, double dy) => handler.handlePointerSignal(
          PointerScrollEvent(position: Offset(x, 300), scrollDelta: Offset(0, dy)),
          minTime,
          maxTime,
          plotLeft: plotLeft,
          plotWidth: plotWidth,
        );

    test('zooming in keeps the time under the cursor in place', () {
      final held = timeAt(150);
      final span = maxTime.difference(minTime);
      wheel(150, -100);
      expect(maxTime.difference(minTime), lessThan(span));
      expectClose(timeAt(150), held);
    });

    test('zooming out keeps the time under the cursor in place', () {
      final held = timeAt(350);
      final span = maxTime.difference(minTime);
      wheel(350, 100);
      expect(maxTime.difference(minTime), greaterThan(span));
      expectClose(timeAt(350), held);
    });

    test('a window at the present stays there and zooms out', () {
      maxTime = DateTime.now();
      minTime = maxTime.subtract(const Duration(days: 2));
      wheel(150, 100);
      expect(maxTime.difference(minTime), greaterThan(const Duration(days: 2)));
      expect(DateTime.now().difference(maxTime).inSeconds.abs(), lessThan(2));
    });
  });
}

Matcher durationCloseTo(Duration expected, Duration delta) => predicate<Duration>(
      (d) => (d - expected).abs() <= delta,
      'within $delta of $expected',
    );
