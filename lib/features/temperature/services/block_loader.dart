import 'dart:async';

/// Fetches the readings for [start]..[end] and reports success.
typedef BlockFetcher = Future<bool> Function(DateTime start, DateTime end);

/// Loads time-series data in fixed, aligned blocks.
///
/// Every instant belongs to exactly one block (7 days, starting on a Monday,
/// UTC), so the same stretch of time always maps to the same request. That
/// makes de-duplication exact: a block is fetched at most once, whether it is
/// loaded, in flight or still queued. Queued blocks closest to the most recent
/// request go first, so after fast panning the current view is not stuck
/// behind blocks for places the user has already left.
class BlockLoader {
  BlockLoader({
    required this.fetch,
    this.blockSize = const Duration(days: 7),
    this.maxConcurrent = 4,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final BlockFetcher fetch;
  final Duration blockSize;
  final int maxConcurrent;
  final DateTime Function() _clock;

  // 1970-01-05 was a Monday.
  static final _origin = DateTime.utc(1970, 1, 5);

  final Set<int> _loaded = {};
  final Map<int, Completer<bool>> _pending = {};
  final List<int> _queue = [];
  int _inFlight = 0;
  int _focus = 0;

  static const Duration _defaultBlockSize = Duration(days: 7);

  /// Index of the default 7-day block containing [t].
  static int blockIndexOf(DateTime t) => _indexOf(t, _defaultBlockSize);

  /// Start (Monday 00:00 UTC) of the default 7-day block [index].
  static DateTime blockStartOf(int index) => _startOf(index, _defaultBlockSize);

  static int _indexOf(DateTime t, Duration size) =>
      (t.toUtc().difference(_origin).inMicroseconds / size.inMicroseconds)
          .floor();

  static DateTime _startOf(int index, Duration size) =>
      _origin.add(size * index);

  int _blockOf(DateTime t) => _indexOf(t, blockSize);

  DateTime _blockStart(int i) => _startOf(i, blockSize);

  /// Block indices covering [start]..[end], without blocks in the future.
  Iterable<int> _blocks(DateTime start, DateTime end) sync* {
    final now = _clock();
    // The end is exclusive: a range ending on a block boundary needs no next block.
    final last = _blockOf(
      (end.isAfter(now) ? now : end).subtract(const Duration(microseconds: 1)),
    );
    for (var i = _blockOf(start); i <= last; i++) {
      yield i;
    }
  }

  /// Makes sure all blocks covering [start]..[end] get loaded. Completes with
  /// true once they are, or false if any of them failed.
  Future<bool> ensure(DateTime start, DateTime end) {
    final blocks = _blocks(start, end).toList();
    if (blocks.isEmpty) return Future.value(true);
    _focus = blocks[blocks.length ~/ 2];

    final waits = <Future<bool>>[];
    for (final i in blocks) {
      if (_loaded.contains(i)) continue;
      final pending = _pending[i];
      if (pending != null) {
        waits.add(pending.future);
        continue;
      }
      final c = Completer<bool>();
      _pending[i] = c;
      _queue.add(i);
      waits.add(c.future);
    }
    // Closest to the current view first.
    _queue.sort((a, b) => (a - _focus).abs().compareTo((b - _focus).abs()));
    _pump();

    if (waits.isEmpty) return Future.value(true);
    return Future.wait(waits).then((results) => results.every((ok) => ok));
  }

  void _pump() {
    while (_inFlight < maxConcurrent && _queue.isNotEmpty) {
      final i = _queue.removeAt(0);
      _inFlight++;
      final start = _blockStart(i);
      var end = _blockStart(i + 1);
      final now = _clock();
      if (end.isAfter(now)) end = now;

      fetch(start, end).then((ok) => ok, onError: (_) => false).then((ok) {
        _inFlight--;
        if (ok) _loaded.add(i);
        // Drop failed blocks from pending so a later request retries them.
        _pending.remove(i)?.complete(ok);
        _pump();
      });
    }
  }

  /// Whether every block covering [start]..[end] (up to now) is loaded.
  bool hasData(DateTime start, DateTime end) =>
      _blocks(start, end).every(_loaded.contains);
}
