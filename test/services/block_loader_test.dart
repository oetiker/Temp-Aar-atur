import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_loader.dart';

void main() {
  // A Monday, so block boundaries are easy to read.
  final origin = DateTime.utc(2026, 6, 1);
  final now = DateTime.utc(2026, 12, 1);
  DateTime day(int d) => origin.add(Duration(days: d));

  late List<(DateTime, DateTime)> requested;
  late Map<DateTime, Completer<bool>> open;

  BlockLoader loader({int maxConcurrent = 2}) => BlockLoader(
        fetch: (start, end) {
          requested.add((start, end));
          final c = Completer<bool>();
          open[start] = c;
          return c.future;
        },
        maxConcurrent: maxConcurrent,
        clock: () => now,
      );

  setUp(() {
    requested = [];
    open = {};
  });

  test('requests whole, aligned 7-day blocks', () async {
    final l = loader();
    unawaited(l.ensure(day(3), day(10)));
    expect(requested.toSet(), {(day(0), day(7)), (day(7), day(14))});
  });

  test('never requests a block twice, also while it is queued or in flight', () async {
    final l = loader(maxConcurrent: 1);
    unawaited(l.ensure(day(0), day(20)));
    unawaited(l.ensure(day(5), day(25)));
    unawaited(l.ensure(day(1), day(2)));
    // One in flight, the rest queued; finish everything.
    while (open.values.any((c) => !c.isCompleted)) {
      for (final c in open.values.where((c) => !c.isCompleted).toList()) {
        c.complete(true);
      }
      await Future<void>.delayed(Duration.zero);
    }
    final starts = requested.map((r) => r.$1).toList();
    expect(starts.toSet().length, starts.length, reason: 'no duplicate requests');
    expect(starts.toSet(), {day(0), day(7), day(14), day(21)});
  });

  test('runs up to maxConcurrent requests in parallel', () {
    final l = loader(maxConcurrent: 3);
    unawaited(l.ensure(day(0), day(70)));
    expect(requested.length, 3);
  });

  test('serves the most recently requested view first', () async {
    final l = loader(maxConcurrent: 1);
    unawaited(l.ensure(day(0), day(70))); // blocks 0..9, block 4 or 5 goes first
    unawaited(l.ensure(day(140), day(147))); // user jumped elsewhere
    open[requested.single.$1]!.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(requested[1].$1, day(140), reason: 'the new view jumps the queue');
  });

  test('ensure completes when its blocks are loaded, and hasData reflects it', () async {
    final l = loader();
    var done = false;
    final f = l.ensure(day(0), day(10)).then((ok) => done = ok);
    expect(l.hasData(day(0), day(10)), isFalse);
    for (final c in open.values) {
      c.complete(true);
    }
    await f;
    expect(done, isTrue);
    expect(l.hasData(day(0), day(10)), isTrue);
    expect(l.hasData(day(0), day(15)), isFalse);
  });

  test('a failed block is retried on the next request', () async {
    final l = loader();
    final f = l.ensure(day(0), day(5));
    open[day(0)]!.complete(false);
    expect(await f, isFalse);
    unawaited(l.ensure(day(0), day(5)));
    expect(requested.length, 2);
  });

  test('a range ending on a block boundary does not request the next block', () {
    final l = loader();
    unawaited(l.ensure(day(0), day(7)));
    expect(requested, [(day(0), day(7))]);
  });

  test('ignores the future and clips the current block to now', () {
    final l = loader();
    unawaited(l.ensure(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 30))));
    expect(requested.length, 1);
    expect(requested.single.$2, now);
    expect(l.hasData(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 30))), isFalse);
  });

  test('loadedRanges merges adjacent blocks', () async {
    final l = loader(maxConcurrent: 5);
    final f = l.ensure(day(0), day(20));
    for (final c in open.values) {
      c.complete(true);
    }
    await f;
    expect(l.loadedRanges.length, 1);
    expect(l.loadedRanges.single.start, day(0));
    expect(l.loadedRanges.single.end, day(21));
  });
}
