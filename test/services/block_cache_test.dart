import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:temp_aar_ature/features/temperature/services/block_cache.dart';
import 'package:temp_aar_ature/features/temperature/services/block_codec.dart';
import 'package:temp_aar_ature/features/temperature/services/block_loader.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store.dart';

/// A store whose operations throw, to prove storing is best effort.
class _ThrowingStore implements BlockStore {
  @override
  Future<Uint8List?> read(int blockIndex) async => throw StateError('read');

  @override
  Future<void> write(int blockIndex, Uint8List bytes) async =>
      throw StateError('write');
}

void main() {
  final now = DateTime.utc(2026, 12, 17, 12);
  // Complete week: Mon 2026-12-07 .. Mon 2026-12-14.
  final start = DateTime.utc(2026, 12, 7);
  final end = DateTime.utc(2026, 12, 14);
  final index = BlockLoader.blockIndexOf(start);

  Map<String, dynamic> reading(DateTime t, double v) => {'t': t, 'v': v};

  SeriesMap weekData() => {
    'water': [
      reading(start, 10.5),
      reading(start.add(const Duration(days: 3)), 11.25),
    ],
    'air': [reading(start.add(const Duration(hours: 5)), 3)],
  };

  late MemoryBlockStore store;
  late int networkCalls;
  late List<SeriesMap> merged;
  late List<(DateTime, DateTime)> networkArgs;
  late SeriesMap? answer;

  BlockCache make({
    BlockStore? withStore,
    DateTime Function()? clock,
    Future<SeriesMap?> Function(DateTime, DateTime)? network,
  }) => BlockCache(
    store: withStore ?? store,
    network:
        network ??
        (s, e) async {
          networkCalls++;
          networkArgs.add((s, e));
          return answer;
        },
    merge: merged.add,
    clock: clock ?? () => now,
  );

  final originalDebugPrint = debugPrint;
  tearDown(() => debugPrint = originalDebugPrint);

  setUp(() {
    // Best-effort failures are logged on purpose; keep test output clean.
    debugPrint = (String? message, {int? wrapWidth}) {};
    store = MemoryBlockStore();
    networkCalls = 0;
    merged = [];
    networkArgs = [];
    answer = weekData();
  });

  test('block arithmetic round-trips and aligns on Monday UTC', () {
    expect(BlockLoader.blockStartOf(index), start);
    expect(BlockLoader.blockIndexOf(start), index);
    expect(
      BlockLoader.blockIndexOf(end.subtract(const Duration(microseconds: 1))),
      index,
    );
    expect(BlockLoader.blockIndexOf(end), index + 1);
    expect(BlockLoader.blockStartOf(index).weekday, DateTime.monday);
  });

  test(
    'a complete block is fetched once, then served from the store',
    () async {
      expect(await make().fetch(start, end), isTrue);
      expect(await make().fetch(start, end), isTrue);
      expect(networkCalls, 1);
      expect(merged, hasLength(2));
      expect(merged[1], merged[0]);
      expect(merged[1]['water'], hasLength(2));
    },
  );

  test('the end is handed to the network unchanged', () async {
    final partialEnd = DateTime.utc(2026, 12, 10, 8);
    await make().fetch(start, partialEnd);
    expect(networkArgs.single, (start, partialEnd));
  });

  test('a partly fetched block is merged but never stored', () async {
    final partialEnd = DateTime.utc(2026, 12, 10, 8);
    expect(await make().fetch(start, partialEnd), isTrue);
    expect(merged, hasLength(1));
    expect(await store.read(index), isNull);
  });

  test('the current block is merged but not stored', () async {
    final current = DateTime.utc(2026, 12, 14);
    answer = {
      'water': [reading(current.add(const Duration(hours: 1)), 9)],
    };
    expect(await make().fetch(current, now), isTrue);
    expect(merged.single['water'], hasLength(1));
    expect(await store.read(BlockLoader.blockIndexOf(current)), isNull);
  });

  test('a block that ended less than an hour ago is not stored', () async {
    final clock = end.add(const Duration(minutes: 30));
    expect(await make(clock: () => clock).fetch(start, end), isTrue);
    expect(merged, hasLength(1));
    expect(await store.read(index), isNull);
  });

  test('a block that ended more than an hour ago is stored', () async {
    final clock = end.add(const Duration(minutes: 61));
    await make(clock: () => clock).fetch(start, end);
    expect(await store.read(index), isNotNull);
  });

  test('completeness uses the clock at request time, not at arrival', () async {
    var time = end.add(const Duration(minutes: 30));
    final cache = make(
      clock: () => time,
      network: (s, e) async {
        time = end.add(const Duration(hours: 5)); // slow answer
        return weekData();
      },
    );
    await cache.fetch(start, end);
    expect(await store.read(index), isNull);
  });

  test('a failed fetch stores nothing and returns false', () async {
    answer = null;
    expect(await make().fetch(start, end), isFalse);
    expect(merged, isEmpty);
    expect(await store.read(index), isNull);
  });

  test(
    'readings on the block end boundary are not stored with this block',
    () async {
      answer = {
        'water': [
          reading(start.subtract(const Duration(seconds: 1)), 1),
          reading(start, 2),
          reading(end.subtract(const Duration(seconds: 1)), 3),
          reading(end, 4),
        ],
      };
      await make().fetch(start, end);
      final times = [
        for (final p in merged.single['water']!) p['t'] as DateTime,
      ];
      expect(times, [start, end.subtract(const Duration(seconds: 1))]);

      final stored = decodeBlock((await store.read(index))!, start)!;
      expect(stored['water'], hasLength(2));
      expect(stored['water']!.last['v'], 3);
    },
  );

  test(
    'a 204 stores an empty block and serves it without a network call',
    () async {
      answer = {};
      expect(await make().fetch(start, end), isTrue);
      expect(await store.read(index), isNotNull);
      expect(await make().fetch(start, end), isTrue);
      expect(networkCalls, 1);
      expect(merged, [<String, List<Map<String, dynamic>>>{}, {}]);
    },
  );

  test('a response missing a series stores the others', () async {
    answer = {
      'water': [reading(start, 10)],
    };
    await make().fetch(start, end);
    final stored = decodeBlock((await store.read(index))!, start)!;
    expect(stored.keys, ['water']);
    expect(stored['water'], hasLength(1));
  });

  test('corrupt stored bytes are refetched and overwritten', () async {
    await store.write(index, Uint8List.fromList([1, 2, 3]));
    expect(await make().fetch(start, end), isTrue);
    expect(networkCalls, 1);
    expect(decodeBlock((await store.read(index))!, start), isNotNull);
  });

  test('a stored block of another start is refetched', () async {
    await store.write(
      index,
      encodeBlock(start.add(const Duration(days: 7)), {}),
    );
    await make().fetch(start, end);
    expect(networkCalls, 1);
  });

  test('a store that throws on read falls through to the network', () async {
    final cache = make(withStore: _ThrowingStore(), clock: () => now);
    expect(await cache.fetch(start, end), isTrue);
    expect(networkCalls, 1);
    expect(merged, hasLength(1));
  });

  test(
    'unencodable data is still merged, returns true, stores nothing',
    () async {
      answer = {
        'water': [
          reading(start.add(const Duration(hours: 2)), 1),
          reading(start.add(const Duration(hours: 1)), 2), // not sorted
        ],
      };
      expect(await make().fetch(start, end), isTrue);
      expect(merged.single['water'], hasLength(2));
      expect(await store.read(index), isNull);
    },
  );

  test('a store that throws on write does not fail the fetch', () async {
    final cache = make(withStore: _Writethrow(), clock: () => now);
    expect(await cache.fetch(start, end), isTrue);
    expect(merged, hasLength(1));
  });

  test('an exception from merge is not swallowed', () async {
    final cache = BlockCache(
      store: store,
      network: (s, e) async => weekData(),
      merge: (_) => throw StateError('bug'),
      clock: () => now,
    );
    await expectLater(cache.fetch(start, end), throwsStateError);
  });
}

/// Reads fine (empty) but throws on write.
class _Writethrow implements BlockStore {
  @override
  Future<Uint8List?> read(int blockIndex) async => null;

  @override
  Future<void> write(int blockIndex, Uint8List bytes) async =>
      throw StateError('write');
}
