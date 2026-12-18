import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:temp_aar_ature/features/temperature/services/block_loader.dart';
import 'package:temp_aar_ature/features/temperature/services/block_store.dart';
import 'package:temp_aar_ature/features/temperature/models/data_loading_level.dart';
import 'package:temp_aar_ature/features/temperature/services/temperature_repository_impl.dart';

// The repository keeps its state in statics; every test file runs in its own
// isolate and setUp resets that state with a fixed clock and a memory store.
void main() {
  // A Wednesday: the current week started on Monday 2026-12-14.
  final wednesday = DateTime.utc(2026, 12, 16, 12);
  final currentWeekStart = DateTime.utc(2026, 12, 14);
  final previousWeekStart = DateTime.utc(2026, 12, 7);
  final previousWeekIndex = BlockLoader.blockIndexOf(previousWeekStart);

  late DateTime now;
  late MemoryBlockStore store;
  late List<Uri> requests;
  late bool previousWeekFails;
  // While set, range= requests wait for it before they are answered.
  Completer<void>? rangeGate;
  late TemperatureRepositoryImpl repository;

  String body(List<List<String>> water) =>
      json.encode({'waterTempFaehrweg': water});

  // Readings the server holds for each kind of request.
  const shared = ['2026-12-13T23:59:00.0Z', '12.0']; // in both responses
  const faulty = ['2026-12-10T08:00:00.0Z', '38.52'];

  Future<http.Response> answer(http.Request request) async {
    requests.add(request.url);
    final query = request.url.query;
    if (query.startsWith('range=')) await rangeGate?.future;
    if (query.startsWith('last=')) {
      return http.Response(
        body([
          shared,
          ['2026-12-16T11:59:00.0Z', '9.5'],
        ]),
        200,
      );
    }
    if (previousWeekFails) return http.Response('boom', 500);
    return http.Response(body([faulty, shared]), 200);
  }

  Future<T> withServer<T>(Future<T> Function() action) =>
      http.runWithClient(action, () => MockClient(answer));

  Iterable<Uri> lastRequests() =>
      requests.where((u) => u.query.startsWith('last='));
  Iterable<Uri> rangeRequests() =>
      requests.where((u) => u.query.startsWith('range='));

  setUp(() {
    now = wednesday;
    store = MemoryBlockStore();
    requests = [];
    previousWeekFails = false;
    rangeGate = null;
    TemperatureRepositoryImpl.resetForTesting(store: store, clock: () => now);
    repository = TemperatureRepositoryImpl();
  });

  void expectStartupRequests(DateTime clock) {
    final intervalSeconds = int.parse(
      RegExp(r'last=(\d+)s').firstMatch(lastRequests().single.query)!.group(1)!,
    );
    final expected = clock.difference(currentWeekStart).inSeconds;
    expect((intervalSeconds - expected).abs(), lessThanOrEqualTo(5));
    final startEpoch = previousWeekStart.millisecondsSinceEpoch ~/ 1000;
    final endEpoch = currentWeekStart.millisecondsSinceEpoch ~/ 1000;
    expect(rangeRequests().single.query, 'range=$startEpoch-$endEpoch');
  }

  test(
    'the first update asks last= for the current week and ranges the previous',
    () async {
      expect(await withServer(repository.updateLatestData), isTrue);
      expect(requests, hasLength(2));
      expectStartupRequests(wednesday);
    },
  );

  test('the same holds in the first minutes of a Monday', () async {
    now = DateTime.utc(2026, 12, 14, 0, 5);
    TemperatureRepositoryImpl.resetForTesting(store: store, clock: () => now);
    expect(await withServer(repository.updateLatestData), isTrue);
    expectStartupRequests(now);
  });

  test('a failed previous week does not change the result', () async {
    previousWeekFails = true;
    expect(await withServer(repository.updateLatestData), isTrue);
    expect(repository.data['waterTempFaehrweg'], isNotEmpty);
  });

  test(
    'a slow previous week holds up the result only for the bounded wait',
    () async {
      TemperatureRepositoryImpl.resetForTesting(
        store: store,
        clock: () => now,
        previousWeekWait: const Duration(milliseconds: 50),
      );
      previousWeekFails = true;
      final gate = rangeGate = Completer<void>();

      final watch = Stopwatch()..start();
      expect(await withServer(repository.updateLatestData), isTrue);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(repository.data['waterTempFaehrweg'], isNotEmpty);
      expect(rangeRequests(), hasLength(1));

      // Let the previous week finish (it fails) before the next test.
      gate.complete();
      final previousWeek = DataRange(
        start: previousWeekStart,
        end: currentWeekStart,
      );
      expect(
        await withServer(() => repository.loadDataForRange(previousWeek)),
        isFalse,
      );
      expect(await store.read(previousWeekIndex), isNull);
    },
  );

  test(
    'the previous week is asked again until it succeeded, then not any more',
    () async {
      previousWeekFails = true;
      await withServer(repository.updateLatestData);
      final failedAttempts = rangeRequests().length;
      expect(failedAttempts, greaterThan(0));

      now = now.add(const Duration(seconds: 11));
      previousWeekFails = false;
      await withServer(repository.updateLatestData);
      expect(rangeRequests().length, failedAttempts + 1);

      now = now.add(const Duration(seconds: 11));
      await withServer(repository.updateLatestData);
      expect(rangeRequests().length, failedAttempts + 1);
      expect(lastRequests(), hasLength(3));
    },
  );

  test('a second call within 10 seconds sends nothing', () async {
    await withServer(repository.updateLatestData);
    final sent = requests.length;
    now = now.add(const Duration(seconds: 9));
    expect(await withServer(repository.updateLatestData), isTrue);
    expect(requests, hasLength(sent));
  });

  test('an out-of-range reading is kept', () async {
    await withServer(repository.updateLatestData);
    final values = repository.data['waterTempFaehrweg']!.map((p) => p['v']);
    expect(values, contains(38.52));
  });

  test('a reading delivered by last= and range= appears once', () async {
    await withServer(repository.updateLatestData);
    final times = repository.data['waterTempFaehrweg']!.map(
      (p) => p['t'] as DateTime,
    );
    expect(
      times.where((t) => t == DateTime.utc(2026, 12, 13, 23, 59)),
      hasLength(1),
    );
    expect(times.toSet(), hasLength(times.length));
  });

  test('the complete previous week is stored', () async {
    await withServer(repository.updateLatestData);
    expect(await store.read(previousWeekIndex), isNotNull);
  });

  test('a failed previous week is not stored', () async {
    previousWeekFails = true;
    await withServer(repository.updateLatestData);
    expect(await store.read(previousWeekIndex), isNull);
  });
}
