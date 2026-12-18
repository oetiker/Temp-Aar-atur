# Local Week Cache and Data Filter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Completed weeks of readings are fetched once and then read from device storage, and implausible readings are hidden when data is shown, without changing stored data.

**Architecture:** A binary codec and a platform `BlockStore` (files on Android/iOS, IndexedDB on the web) sit behind a `BlockCache` that becomes `BlockLoader`'s fetcher. The repository keeps raw readings and reports which time spans changed; `TemperatureService` keeps an incrementally updated filtered view (`DataFilter`) that the chart and the temperature circles read.

**Tech Stack:** Flutter / Dart 3.14, `path_provider` ^2.1.6, `web` ^1.1.2 (`dart:js_interop`), `flutter_test`. Python 3 only for generating test fixtures.

**Spec:** [docs/superpowers/specs/2026-12-17-local-cache-and-data-filter-design.md](../specs/2026-12-17-local-cache-and-data-filter-design.md), filter reference [2026-12-17-data-filter-reference.py](../specs/2026-12-17-data-filter-reference.py).

## Global Constraints

- Work on branch `feat/local-cache`. Run `flutter analyze` (no issues) and `flutter test --exclude-tags network` before every commit.
- No server changes. No database packages; the only new dependencies are `path_provider: ^2.1.6` and `web: ^1.1.2`.
- Stored data is raw: the cache and `TemperatureRepository.data` hold every reading the server sent. Only `TemperatureService.data` is filtered.
- Block = 7 days from Monday 00:00 UTC (`BlockLoader`'s existing alignment). A block is **complete** when `blockEnd` is more than 1 hour before the clock at fetch time. Only complete blocks are stored. A stored block holds readings with `start <= t < end`.
- Binary format, magic `"TAB1"`, version `1`, exactly as in the spec's "Binary format" section; values in thousandths.
- Filter thresholds: range water −10…30 °C, air −20…50 °C; spike 0.4 °C vs median within ±30 min (at least 3 readings); unstable span > 2.0 °C within ±1 h; air hidden in unstable windows when |air − water| < 2 °C. Semantics exactly as the spec's "Exact semantics" list; the Dart filter must hide exactly the readings the reference script hides.
- Circles: last good reading if at most 60 min old, else "?" plus "offline since <time>" ("H:mm" same local day, else "d.M. H:mm"); en "offline since {time}", de "offline seit {time}", fr "hors ligne depuis {time}".
- Every user-visible change needs a `CHANGES.d/` fragment with `- de:` and `- fr:` sub-bullets (see `CHANGES.d/README.md`); check with `dart run tool/release/whatsnew.dart --check CHANGES.d`.
- English for code, comments and names.

## Review Focus

1. **Storage unavailable** (Safari/Firefox private mode, full disk, unwritable directory): the app must keep working from the network; `read` returns null and `write` never throws. Tests in Task 2.
2. **Corrupt or foreign cache content** (truncated file, old version, wrong block start): treated as missing, fetched again and overwritten. Tests in Tasks 1 and 3.
3. **Same reading from cache and from the network** (the `last=` refresh overlaps a cached block): decoded timestamps must be UTC and equal to `DateTime.parse` of the server string, so `mergeSortedByTime` drops the duplicate. Test in Task 1.
4. **Empty or partial responses** (HTTP 204, a series missing from the response): a complete block is still stored (empty or with the series present) and decodes back to the same content. Test in Task 3.
5. **No good reading at all** (fresh install offline, or everything hidden): circles show "?" with no "offline since" line, and nothing throws on empty lists. Tests in Tasks 7 and 8.

---

### Task 1: Block codec

**Files:**
- Create: `lib/features/temperature/services/block_codec.dart`
- Test: `test/services/block_codec_test.dart`

**Interfaces:**
- Produces:
  - `typedef SeriesMap = Map<String, List<Map<String, dynamic>>>;` (points are `{'t': DateTime (UTC), 'v': double}`)
  - `Uint8List encodeBlock(DateTime blockStart, SeriesMap series)`
  - `SeriesMap? decodeBlock(Uint8List bytes, DateTime expectedStart)` — null on any malformation, never throws.

- [ ] **Step 1: Write the failing tests**

```dart
test('round trip keeps values and timestamps exactly', () {
  final start = DateTime.utc(2026, 11, 30);
  final series = <String, List<Map<String, dynamic>>>{
    'waterTempFaehrweg': [
      {'t': DateTime.parse('2026-12-02T00:19:19.0Z'), 'v': 8.31},
      {'t': DateTime.parse('2026-12-02T00:19:26.0Z'), 'v': -127.0},
    ],
    'batFaehrweg': [
      {'t': DateTime.parse('2026-12-02T00:19:19.0Z'), 'v': 3.852},
    ],
  };
  final decoded = decodeBlock(encodeBlock(start, series), start)!;
  expect(decoded.keys, unorderedEquals(series.keys));
  for (final k in series.keys) {
    expect(decoded[k]!.map((p) => p['v']), series[k]!.map((p) => p['v']));
    expect(decoded[k]!.map((p) => p['t']), series[k]!.map((p) => p['t']));
    expect(decoded[k]!.every((p) => (p['t'] as DateTime).isUtc), isTrue);
  }
});
test('empty block round trips to an empty map', ...);           // encodeBlock(start, {}) -> {}
test('a gap of several days between readings round trips', ...); // dt > 65535 s
test('starts with TAB1 and version 1', ...);                     // bytes[0..3] == 'TAB1'.codeUnits, bytes[4] == 1
test('decodes to null on bad magic, wrong version, wrong block start, truncation', ...);
  // each: flip a magic byte / set bytes[4] = 2 / pass expectedStart + 7 days /
  // every prefix bytes.sublist(0, n) for n < length -> null, no exception
test('size stays near 4 bytes per reading', ...);
  // 3 series x 2016 readings every 300 s, values drifting by 0.06 -> bytes.length < 2016 * 3 * 5
```

- [ ] **Step 2: Run** `flutter test test/services/block_codec_test.dart` — expected: FAIL (file not found).
- [ ] **Step 3: Implement** `encodeBlock` / `decodeBlock` in `block_codec.dart`: unsigned LEB128 varints, zigzag for value deltas, value thousandths via `(v * 1000).round()`, decode `thousandths / 1000`, timestamps via `DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true)`. Trailing bytes after the last series also count as malformed.
- [ ] **Step 4: Run** the test file — expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Cache: binary block codec"`.

### Task 2: Block stores

**Files:**
- Create: `lib/features/temperature/services/block_store.dart` (interface + `MemoryBlockStore`), `block_store_io.dart`, `block_store_web.dart`, `block_store_memory_factory.dart`, `block_store_factory.dart`
- Modify: `pubspec.yaml` (add `path_provider: ^2.1.6`, `web: ^1.1.2`)
- Test: `test/services/block_store_test.dart`, `test/services/block_store_web_test.dart` (tagged `@TestOn('browser')`)

**Interfaces:**
- Produces:
  - `abstract class BlockStore { Future<Uint8List?> read(int blockIndex); Future<void> write(int blockIndex, Uint8List bytes); }` — implementations never throw; failures are logged with `debugPrint` and read as null.
  - `class MemoryBlockStore implements BlockStore`
  - `class IoBlockStore implements BlockStore { IoBlockStore({Future<Directory> Function()? directory}); }` — default directory `<getApplicationSupportDirectory()>/blocks`; file `<index>.bin`; write to `<index>.bin.tmp` then rename.
  - `class WebBlockStore implements BlockStore` — IndexedDB database `temperaare`, object store `blocks`, key = block index, value = `JSUint8Array`.
  - `BlockStore createBlockStore()` exported by `block_store_factory.dart` via `export 'block_store_memory_factory.dart' if (dart.library.io) 'block_store_io.dart' if (dart.library.js_interop) 'block_store_web.dart';` — each of those three files defines `createBlockStore()`.

- [ ] **Step 1: Write the failing tests** (`block_store_test.dart`, run against `MemoryBlockStore` and `IoBlockStore` on a `Directory.systemTemp.createTempSync()`):

```dart
test('read of an unknown block is null', ...);
test('write then read returns the same bytes', ...);
test('a second write replaces the first', ...);
test('IoBlockStore on an unwritable directory: write does not throw, read is null', ...);
  // directory provider returns a path below a file (File(...).createSync(); Directory('${file.path}/x'))
test('IoBlockStore leaves no .tmp file after write', ...);
```
`block_store_web_test.dart` (`@TestOn('browser')`): the first three tests against `WebBlockStore`.

- [ ] **Step 2: Run** `flutter test test/services/block_store_test.dart` — expected: FAIL.
- [ ] **Step 3: Implement** the four files and add the dependencies (`flutter pub get`).
- [ ] **Step 4: Run** `flutter test test/services/block_store_test.dart` and `flutter test --platform chrome test/services/block_store_web_test.dart` — expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Cache: block stores for files and IndexedDB"`.

### Task 3: BlockCache (cache in front of the network)

**Files:**
- Create: `lib/features/temperature/services/block_cache.dart`
- Modify: `lib/features/temperature/services/block_loader.dart` (expose block arithmetic)
- Test: `test/services/block_cache_test.dart`

**Interfaces:**
- Consumes: `encodeBlock`, `decodeBlock`, `SeriesMap` (Task 1); `BlockStore` (Task 2).
- Produces:
  - In `BlockLoader`: `static int blockIndexOf(DateTime t)` and `static DateTime blockStartOf(int index)` for the default 7-day size (the existing private `_blockOf` / `_blockStart` use them when `blockSize` is 7 days).
  - `class BlockCache { BlockCache({required BlockStore store, required Future<SeriesMap?> Function(DateTime start, DateTime end) network, required void Function(SeriesMap series) merge, DateTime Function()? clock}); Future<bool> fetch(DateTime start, DateTime end); }` — `fetch` has `BlockFetcher`'s signature. `network` returns null on failure and `{}` for HTTP 204.

Behaviour of `fetch(start, end)`: `index = BlockLoader.blockIndexOf(start)`; if the store has a block that decodes with `expectedStart == start` → `merge` it, return true, no network call. Otherwise call `network`; null → return false, store nothing. Otherwise keep only points with `start <= t < blockEnd` where `blockEnd = BlockLoader.blockStartOf(index + 1)`, `merge` them, and if `blockEnd.isBefore(clock().subtract(Duration(hours: 1)))` write `encodeBlock(start, trimmed)`. Return true. A store failure never turns success into false.

- [ ] **Step 1: Write the failing tests** (fake `network` counts calls; `MemoryBlockStore`; clock fixed at `DateTime.utc(2026, 12, 17, 12)`):

```dart
test('a complete block is fetched once, then served from the store', ...);
  // two BlockCache instances sharing one store: second fetch -> network calls == 1, merged data equal
test('the current block is merged but not stored', ...);        // block of 2026-12-14
test('a block that ended less than an hour ago is not stored', ...); // clock = blockEnd + 30 min
test('a failed fetch stores nothing and returns false', ...);
test('readings on the block end boundary are not stored with this block', ...);
test('a 204 stores an empty block and serves it without a network call', ...);
test('a response missing a series stores the others', ...);
test('corrupt stored bytes are refetched and overwritten', ...);
```

- [ ] **Step 2: Run** `flutter test test/services/block_cache_test.dart` — expected: FAIL.
- [ ] **Step 3: Implement** `BlockCache` and the two static helpers.
- [ ] **Step 4: Run** `flutter test test/services/` — expected: PASS (block_loader tests unchanged).
- [ ] **Step 5: Commit** `git commit -m "Cache: serve complete weeks from the block store"`.

### Task 4: Repository keeps raw data, uses the cache, reports changes

**Files:**
- Modify: `lib/features/temperature/services/temperature_repository.dart`, `temperature_repository_impl.dart`
- Modify: `test/mocks/mock_temperature_repository.dart`, `test/repositories/temperature_repository_impl_test.dart`

**Interfaces:**
- Consumes: `BlockCache`, `createBlockStore()`, `BlockLoader.blockStartOf/blockIndexOf`.
- Produces on `TemperatureRepository`:
  - `int get revision;` — increases on every change of `data`.
  - `List<DataRange> changesSince(int revision);` — spans (first to last timestamp of each merged batch) changed after `revision`; if the log no longer reaches back that far, one span covering all data.
- Produces on `TemperatureRepositoryImpl`: `static SeriesMap parseResponse(Map<String, dynamic> json)` — all rows, no filtering, timestamps via `DateTime.parse`, sorted per series.
- `isPlausibleReading` and `plausibleRanges` stay until Task 5, which replaces them with the filter's range rule and deletes them with their tests.

Changes in `TemperatureRepositoryImpl`:
- `_fetchWithStartEndParameters` becomes the `network` function of a `BlockCache` (returns `parseResponse(...)`, `{}` on 204, null after the retries fail); the cache's `merge` goes through the same merge path as `last=` data.
- That merge path no longer filters; it records `(revision, span)` and bumps `revision` when a series grew, then calls `_onDataUpdated`. Keep the log at the last 256 entries.
- `_lastLatestCall` starts at `BlockLoader.blockStartOf(BlockLoader.blockIndexOf(DateTime.now()))` (epoch seconds) instead of 14 days back, so startup asks `last=` only for the current week.

- [ ] **Step 1: Write the failing tests** in `temperature_repository_impl_test.dart`:

```dart
test('parseResponse keeps out-of-range readings', () {
  final s = TemperatureRepositoryImpl.parseResponse({
    'waterTempFaehrweg': [['2026-12-14T11:02:00.0Z', '38.52'], ['2026-12-14T11:07:00.0Z', '7.1']],
  });
  expect(s['waterTempFaehrweg']!.map((p) => p['v']), [38.52, 7.1]);
});
test('parseResponse sorts rows by time', ...);
```
Update `MockTemperatureRepository`: `setMockData` bumps `revision` and logs one span covering the new data; implement `changesSince`.

- [ ] **Step 2: Run** `flutter test test/repositories/` — expected: FAIL.
- [ ] **Step 3: Implement** the interface additions and the repository changes above.
- [ ] **Step 4: Run** `flutter test --exclude-tags network` — expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Repository: keep raw readings, load weeks through the cache"`.

### Task 5: Data filter (whole series) with fixtures from the reference

**Files:**
- Create: `lib/features/temperature/services/data_filter.dart`
- Create: `tool/filter_fixtures.py`, `test/fixtures/filter/*.json`
- Test: `test/services/data_filter_test.dart`
- Modify: `temperature_repository_impl.dart` (delete `isPlausibleReading`, `plausibleRanges`), `test/repositories/temperature_repository_impl_test.dart` (drop the `isPlausibleReading` group)

**Interfaces:**
- Consumes: `SeriesMap`.
- Produces:
  - `class HiddenSets { final Set<int> water; final Set<int> air; }` — microseconds since epoch of hidden readings.
  - `HiddenSets findHidden(List<Map<String, dynamic>> water, List<Map<String, dynamic>> air)` — the reference script's `hidden()` in Dart, inputs sorted by time.
  - Constants in `class DataFilterRules`: `waterMin = -10.0`, `waterMax = 30.0`, `airMin = -20.0`, `airMax = 50.0`, `spikeWindow = Duration(minutes: 30)`, `spikeLimit = 0.4`, `spikeMinReadings = 3`, `unstableWindow = Duration(hours: 1)`, `unstableSpan = 2.0`, `airCloseLimit = 2.0`.

Floating-point operations must match the reference: median of an even count is `(a + b) / 2`, deviation is `(w - median).abs()`, span is `max - min`, comparisons strictly `>` / `<` as in the script.

`tool/filter_fixtures.py` (run with `python3 -I`): loads the reference via `importlib.util.spec_from_file_location`, reads API JSON from a directory argument, and for each fixture span writes `{"water": [[iso, value]...], "air": [...], "hiddenWater": [iso...], "hiddenAir": [iso...]}` computed by the reference's `hidden()` **on the fixture data alone**. Spans: `battery-2025` 2025-09-29T00:00Z – 2025-10-02T00:00Z, `indoors-2026` 2026-12-14T00:00Z – 2026-12-16T00:00Z, `fog-2026` 2026-02-09T00:00Z – 2026-02-16T00:00Z. Get the input data with the year download used in the design (`/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg?range=<start>-<end>`).

- [ ] **Step 1: Generate fixtures** — `python3 -I tool/filter_fixtures.py <dir with downloaded JSON> test/fixtures/filter`; expected: three files; `fog-2026` has empty `hiddenWater` and `hiddenAir`.
- [ ] **Step 2: Write the failing tests:**

```dart
for (final name in ['battery-2025', 'indoors-2026', 'fog-2026']) {
  test('$name hides exactly what the reference hides', () {
    final f = loadFixture(name);            // test helper parsing the JSON
    final h = findHidden(f.water, f.air);
    expect(h.water, f.hiddenWater);
    expect(h.air, f.hiddenAir);
  });
}
test('range: 30.0 water is kept, 30.01 hidden; -20 air kept, -20.1 hidden', ...);
test('spike: a single 0.5 deviation among steady readings is hidden, 0.4 is kept', ...);
test('spike: fewer than 3 readings in the window keeps the reading', ...);
test('unstable: a 2.1 span hides the whole window and the close air readings only', ...);
test('empty series give empty sets', ...);
```

- [ ] **Step 3: Run** `flutter test test/services/data_filter_test.dart` — expected: FAIL.
- [ ] **Step 4: Implement** `findHidden` (time windows by binary search over the sorted times).
- [ ] **Step 5: Run** `flutter test --exclude-tags network` — expected: PASS.
- [ ] **Step 6: Commit** `git commit -m "Filter: hide implausible water and air readings"`.

### Task 6: Incremental filter

**Files:**
- Modify: `lib/features/temperature/services/data_filter.dart`
- Test: `test/services/data_filter_test.dart`

**Interfaces:**
- Consumes: `findHidden`, `DataRange`.
- Produces: `class DataFilter { HiddenSets get hidden; void update(List<Map<String, dynamic>> water, List<Map<String, dynamic>> air, List<DataRange> changed); }`

Algorithm for `update`: for each changed span `[a, b]`, the hidden status can change only for readings in `[a − 2 h, b + 2 h]` (rule 3 reaches 1 h to a window centre, whose window reaches 1 h further). Remove hidden entries in that range, run `findHidden` on the readings in `[a − 3 h, b + 3 h]`, and add back the results that fall in `[a − 2 h, b + 2 h]`. Merge overlapping spans first.

- [ ] **Step 1: Write the failing tests:**

```dart
test('feeding a fixture in random block-sized pieces gives the same result as one pass', ...);
  // shuffle 6 h pieces of battery-2025 and indoors-2026, merge each into growing lists,
  // call update with the piece's span; final hidden == findHidden(all)
test('appending readings one by one gives the same result as one pass', ...);
```

- [ ] **Step 2: Run** — expected: FAIL. **Step 3: Implement.** **Step 4: Run** — expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Filter: update only the spans that changed"`.

### Task 7: Service serves filtered data and the current reading

**Files:**
- Modify: `lib/features/temperature/services/temperature_service.dart`
- Test: `test/services/temperature_service_test.dart`

**Interfaces:**
- Consumes: `TemperatureRepository.revision`, `changesSince`, `DataFilter`.
- Produces:
  - `TemperatureService.data` — water and air without hidden readings; other series unchanged. Rebuilt only when `revision` changed since the last call (the filtered lists are cached).
  - `({double? value, DateTime? lastGood}) current(String key, DateTime now)` — `lastGood` = time of the newest reading in the filtered series (null if none); `value` = its value if `now.difference(lastGood) <= Duration(minutes: 60)`, else null.

- [ ] **Step 1: Write the failing tests** (mock repository):

```dart
test('data hides a 38.52 water reading but keeps it in the repository', ...);
test('data is not rebuilt while the revision is unchanged', ...); // identical() list on second access
test('current: last good value within 60 minutes', ...);   // reading at now-59min -> value set
test('current: older than 60 minutes gives null value and its time', ...); // now-61min
test('current: no readings gives null value and null lastGood', ...);
test('current: newest reading hidden, previous good one is reported', ...);
```

- [ ] **Step 2: Run** — expected: FAIL. **Step 3: Implement.** **Step 4: Run** `flutter test --exclude-tags network` — expected: PASS.
- [ ] **Step 5: Commit** `git commit -m "Service: filtered data and current reading"`.

### Task 8: Temperature circles show "offline since"

**Files:**
- Modify: `lib/features/temperature/widgets/temperature_cards_widget.dart`, `lib/core/widgets/blur_shapes.dart`
- Modify: `lib/l10n/app_en.arb`, `app_de.arb`, `app_fr.arb` (then `flutter gen-l10n` if the generated files are committed, as they are today)
- Create: `CHANGES.d/new/<utc-time>-<hex>-data-filter-cache.md`
- Test: `test/widget_test.dart` or a new `test/widgets/temperature_cards_test.dart`

**Interfaces:**
- Consumes: `TemperatureService.current`.
- Produces: `BlurShapes.circle(..., String? note)` — an extra small line under the subtitle when non-null; l10n key `offlineSince` with placeholder `time` (String): en "offline since {time}", de "offline seit {time}", fr "hors ligne depuis {time}".

The circles use `current(key, DateTime.now())`: value → `toStringAsFixed(1)` as today; null value → "?" and, if `lastGood` is set, `note: offlineSince(format)` with `DateFormat('H:mm')` when `lastGood.toLocal()` is on today's local date, else `DateFormat('d.M. H:mm')`. The accessibility label uses the same values.

Changelog fragment:

```markdown
- Past readings are kept on the device, so the history loads much faster after the first time.
  - de: Vergangene Messwerte werden auf dem Gerät gespeichert, der Verlauf lädt danach viel schneller.
  - fr: Les mesures passées sont conservées sur l'appareil ; l'historique se charge ensuite bien plus vite.
- Implausible readings, for example while the sensor is out of the water, are hidden; the temperature shows "offline since" when there is no current reading.
  - de: Unplausible Messwerte, etwa wenn der Sensor nicht im Wasser ist, werden ausgeblendet; ohne aktuellen Wert zeigt die Temperatur «offline seit».
  - fr: Les mesures invraisemblables, par exemple quand le capteur est hors de l'eau, sont masquées ; sans mesure actuelle, la température indique « hors ligne depuis ».
```

- [ ] **Step 1: Write the failing widget tests** (service on a mock repository):

```dart
testWidgets('a current water reading shows its value', ...);           // '8.3 °C', no 'offline since'
testWidgets('water older than 60 minutes shows ? and offline since', ...); // '? °C' and 'offline since 14:10' (today)
testWidgets('offline since an earlier day shows the date', ...);       // 'offline since 15.12. 14:10'
testWidgets('no readings at all shows ? without offline since', ...);
```

- [ ] **Step 2: Run** — expected: FAIL. **Step 3: Implement**, add the ARB keys and the fragment. **Step 4: Run** `flutter test --exclude-tags network` and `dart run tool/release/whatsnew.dart --check CHANGES.d` — expected: PASS / within the store limits.
- [ ] **Step 5: Commit** `git commit -m "Circles: show offline since when there is no current reading"`.

### Task 9: Documentation and end-to-end check

**Files:**
- Modify: `CLAUDE.md` (Data Layer list: `block_codec.dart`, `block_store*.dart`, `block_cache.dart`, `data_filter.dart`; Data Flow: cache step and filter step)

- [ ] **Step 1: Update `CLAUDE.md`** with one line per new file and the two data-flow steps.
- [ ] **Step 2: Check in Chrome:** `flutter run -d chrome`, open the chart, zoom out to a year, reload the page: the second load makes no `range=` requests for complete weeks (browser network panel) and the chart shows the same data. In the chart, 2025-09-30 and 2026-12-15 show no spikes.
- [ ] **Step 3: Run** `flutter analyze` and `flutter test --exclude-tags network` — expected: no issues, all pass.
- [ ] **Step 4: Commit** `git commit -m "Docs: cache and filter in CLAUDE.md"`.
