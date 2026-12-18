# Local data cache and data filter — design

Date: 2026-12-17
Status: draft, awaiting approval (builder check done)

## Intent

Two things bother the owner of TemperAare:

1. **Fetching is slow.** Every app start loads past data from the server again,
   although readings in the past never change. Loading a year takes the server
   about 11 s (measured 2026-12-17: 0.1 s per week, 11 s per year, almost all
   of it server time; transfer is already gzip-compressed, 1.5 MB per year).
2. **The data sometimes goes haywire.** When the sensor is taken indoors or
   its battery dies, the chart shows nonsense (38.5 °C water, 0.0 °C, −40 °C,
   jumps of several degrees in minutes).

The fix: the app keeps every completed week of readings on the device, and
filters out implausible readings when showing them. The stored data, on the
device and on the server, is never changed by the filter.

## Goals

- A week that lies wholly in the past is fetched from the server at most once
  per device (per browser for the web app), then read from local storage.
- Stored weeks survive app restarts and app updates.
- The chart and the current-temperature display hide implausible readings,
  using automatic rules only (no hand-kept list of bad periods).
- When a rule turns out too tight or too loose, changing the rule in the code
  is all it takes: the raw readings are kept, so old data is re-judged.

## Non-goals

- No server changes. (A server-side week endpoint was considered, see
  Approaches, and may follow later if the first load still feels slow.)
- No change to the in-memory data representation (`Map<String,
  List<Map<String, dynamic>>>` with `'t'` and `'v'`); the cache decodes into it.
- No binary network protocol: gzip already covers transfer size.
- No eviction: all of it fits (estimate below).
- No filter for the battery series.

## Anti-goals

- The filter must never hide normal river data. Over the full history
  (427,291 readings, Dec 2021 – Dec 2026) the rules below hide the two known
  bad episodes and, elsewhere, only 3 isolated readings (rules 1–3) and 6
  single air readings (rule 4; its seventh lies inside the 2026-12-14
  episode), see "Expected effect". A rule set that hides
  ordinary days (calm or foggy days, when air and water are close) is a
  failure even if it catches more bad data.
- A failed or partial fetch must never end up in the cache as if it were the
  complete week.
- The filter must not make the app noticeably slower than today.

## Approaches considered

- **A. Cache on the device only — chosen.** Completed weeks are stored on the
  device in a compact binary form after the first fetch. No server change.
  Repeat visits get the history instantly; the very first view of a long span
  still waits for the server.
- **B. A plus a week endpoint on the server.** The server would serve a
  completed week precomputed and immutable, with HTTP cache headers; faster
  first load and browser caching for free, at the cost of a server change and
  deployment (the server is shared with other projects). Deferred.
- **C. Server-side caching only.** Browsers would gain through their HTTP
  cache, but the phone apps' HTTP client keeps no disk cache. Dropped.

## Part 1: the week cache

### What gets stored

`BlockLoader` already splits time into fixed 7-day blocks (Monday 00:00 UTC
to the next Monday, block index from 1970-01-05). A block is **complete** when
its end lies more than one hour in the past at the time it is fetched (the
server stores readings at reception time, so nothing is added to a closed
week later; the hour covers clock skew).

- A complete block is stored after a successful fetch (HTTP 200, or 204 which
  stores an empty block). A failed fetch stores nothing.
- The block holding "now" is never stored. It is fetched as today and kept
  fresh by `updateLatestData`.
- Startup: today the first `updateLatestData` asks for the last 14 days
  (`last=` with `_lastLatestCall` initialised 14 days back), which would
  re-download complete weeks on every start. It is changed to ask only for
  the time since the start of the current block; earlier weeks come through
  the block loader and thus the cache. (Builder's call how, as long as the
  10-second throttle keeps working.)
- Stored readings are the **raw** readings as the server sent them, for all
  three series, including readings the filter will hide.
- The server's `range=` includes both ends, so a reading exactly on a block
  boundary arrives with both neighbours. A stored block holds only readings
  with `start <= t < end`.

### Where it is stored

A small interface with two platform implementations, picked by conditional
import:

```dart
abstract class BlockStore {
  Future<Uint8List?> read(int blockIndex); // null when not stored or unreadable
  Future<void> write(int blockIndex, Uint8List bytes);
}
```

- Android / iOS: one file per block, `<application support dir>/blocks/<index>.bin`
  (`path_provider`). Written to a temporary name and renamed, so a crash
  cannot leave a half-written block behind.
- Web: IndexedDB, one object store `blocks`, key = block index, value =
  bytes (via `package:web` / `dart:js_interop`, no third-party database).
- Tests: an in-memory implementation.

If the store is unavailable (private browsing, disk full, any exception), the
app works as today: it fetches from the network and logs the problem.

### Binary format

All integers little-endian. Variable-length integers are unsigned LEB128;
signed ones are zigzag-encoded first.

```
magic         4 bytes  "TAB1"
version       u8       1
blockStart    varint   epoch seconds of the block start
seriesCount   u8
per series:
  keyLength   u8, key  UTF-8 (e.g. "waterTempFaehrweg")
  count       varint
  count × ( dt varint      seconds since the previous reading
                           (the first: since blockStart)
            dv zig-varint  value in thousandths minus the previous value
                           in thousandths (the first: minus 0) )
```

- Server timestamps are whole seconds (all 1.28 million values checked).
- Values have at most 3 decimals (battery: 3.852 V; temperatures 2), so
  thousandths are lossless; decoding yields `thousandths / 1000`.
- Size: about 1–2 bytes per time delta and 1–2 per value delta, so roughly
  3–4 bytes per reading. About 2,000 readings × 3 series per week gives
  20–25 KB per week, and all history since 2021 roughly 6 MB.
- A file whose magic, version, block start or length does not check out is
  treated as missing (and overwritten by the next fetch). Bumping `version`
  is how a future format change discards the old cache.

### How it plugs in

The block fetcher passed to `BlockLoader` becomes: read the block from the
store; if found, merge it into the in-memory data and report success; if not,
fetch from the server as today, merge, and, if the block is complete, encode
and store it. Decoding goes straight into the existing `{'t': DateTime, 'v':
double}` maps and through the existing `mergeSortedByTime`.

Everything else in the loader (alignment, de-duplication, 4 in parallel,
nearest-to-view first) stays.

## Part 2: the data filter

### Where it runs

The filter runs when data is shown, never when data is fetched or stored.

- The range check that `_processResponseData` applies today on arrival moves
  into the filter, so raw readings reach memory and the cache unchanged.
- `TemperatureService.data` returns the **filtered** view. The chart
  (`temperature_chart.dart`) and the current-temperature circles
  (`temperature_cards_widget.dart`) both read it, so both are filtered.
- The temperature circles on the first tab show the newest reading that
  passed the filter, as long as it is at most 60 minutes old (measured
  against the current time). Older than that, a circle shows the same "?" it
  shows today when there is no data, plus a line "offline since <time>"
  (de: "offline seit …", fr: "hors ligne depuis …", via the app's ARB files),
  where <time> is the time of that last good reading: "H:mm" when it was
  today, "d.M. H:mm" otherwise. Without any good reading, only "?" is shown.
  This also covers a sensor that has stopped sending. The box with the last measurement time and battery voltage
  keeps using the raw battery series. A reading may be shown and then hidden
  after a later refresh (the rules look up to one hour ahead); that is
  accepted.
- The filtered view is computed when the raw data changes, not on every
  build. Recomputing everything after each 10-minute refresh is too much for
  a long history; new readings only affect about the last two hours (the
  rules look at most one hour each way), so only that tail needs redoing.

### Rules

Applied to the water series (`waterTempFaehrweg`) and the air series
(`airTempFaehrweg`). Battery passes unchanged.

1. **Range** (as today): water outside −10…30 °C and air outside −20…50 °C is
   hidden. This catches the sensor's error codes (−127, +127.93) and 38.52 °C.
2. **Spike**: a water reading that differs by more than 0.4 °C from the
   median of the water readings within ±30 minutes of it (itself included) is
   hidden. With fewer than 3 readings in that window, the reading is kept.
   (Normal data: 99.9 % of readings within 0.1 °C of that median, maximum
   0.5 °C in five years.)
3. **Unstable**: when the water readings within ±1 hour of a reading span
   more than 2.0 °C (max − min), all water readings in that window are hidden,
   and so are the air readings in it that are within 2 °C of the water
   reading at the same time (the whole sensor was out of the river). (Normal
   data: span at most 1.25 °C.)
4. **Air spike** (added 2026-12-18): an air reading more than 4.0 °C above
   both its neighbours, or more than 4.0 °C below both, is hidden when those
   neighbours are at most 1 hour apart. Neighbours are the previous and next
   air readings that passed rule 1. This catches a single reading taken just
   after the sensor came back from indoors (13.6 °C between 7.8 and 6.9 on
   2026-12-14 14:48), which rule 3 keeps because the air there is more than
   2 °C away from the water.

Rules 2 and 3 work on the readings that passed rule 1. Windows are measured in
time, not in reading counts, so gaps in the data need no special handling;
at the newest reading the window simply has no future part.

Exact semantics (the reference is
[2026-12-17-data-filter-reference.py](2026-12-17-data-filter-reference.py),
which produced every number in this document; the Dart code must hide exactly
the same readings on the same input):

- Windows include both ends (`t - w <= u <= t + w`).
- The median of an even count is the mean of the two middle values.
- Rule 3 hides the union of all windows whose span exceeds 2.0 °C.
- Rule 3 considers air only at times that have a water reading which passed
  rule 1; an air reading without such a partner is judged by rule 1 alone.
- Air and water readings are paired by identical timestamp (the server sends
  all series of a station with the same timestamps).
- Rule 4 works on the air readings that passed rule 1, sorted by time
  (`A[0..n-1]` at `T[0..n-1]`). Reading `i` with `0 < i < n-1` is hidden when
  `T[i+1] - T[i-1] <= 1 h` and either `A[i] - A[i-1] > 4.0` and
  `A[i] - A[i+1] > 4.0`, or `A[i-1] - A[i] > 4.0` and `A[i+1] - A[i] > 4.0`.
  The first and the newest air reading are never hidden by rule 4.
- Rule 4 is independent of rules 2 and 3: a neighbour counts whether rule 3
  hides it or not. Its result is added to the hidden air readings.

### Expected effect (simulated over all data, 2021-12-02 – 2026-12-17)

- Range: 376 water readings hidden (error codes, 2025-09-30 – 10-01 and
  2026-12-14).
- Spike + unstable: 216 water and 115 air readings hidden, in these stretches:
  the battery failure 2025-09-20 – 10-01 (jitter early on, everything from
  09-29 21:10 until the battery swap), the indoor session 2026-12-14 14:10 –
  16:38 and 2026-12-15 06:48 – 17:18, and single readings on 2022-09-28,
  2024-06-25 and 2026-08-28.
- Air spike: 7 single air readings hidden (2023-11-29 08:36, 2023-12-25 09:12,
  2024-03-23 09:52, 2025-03-20 08:42, 2025-03-31 08:40, 2026-09-12 08:31,
  2026-12-14 14:48 UTC), none of them hidden by the other rules. A ±30 minute
  median rule for air was rejected: at any threshold that catches 2026-12-14
  14:48 it also cuts the tops off sunny stretches (51 to 356 readings).
- Known and accepted: the quiet stretch 2026-12-14 16:40 – 12-15 06:40 (water
  7.5 → 5.9 °C, air about 1 °C lower, moving together) stays visible. A rule
  that also caught it ("water moves like the air") would hide 14 to 80 normal
  days, which violates the anti-goal.

## Testing

- **Codec:** round trip of real blocks (bit-exact values and timestamps), an
  empty block, readings on the block boundary, corrupt and truncated input
  (decodes to "missing", never throws), wrong version.
- **Store:** the in-memory store in unit tests; the IO store against a
  temporary directory; the web store by running the app in Chrome.
- **Fetcher:** complete block from network is stored; current block is not
  stored; a failed fetch is not stored; a stored block is served without a
  network call.
- **Filter:** small synthetic cases per rule, plus fixtures cut from the real
  data: 2025-09-29 – 10-02 (battery failure), 2026-12-14 – 12-16 (indoors),
  and a calm foggy week 2026-02-09 – 02-16 where nothing may be hidden. The
  expected hidden stretches are the ones listed above.
- **Incremental recompute:** filtering the full data once gives the same
  result as filtering it in pieces as new readings arrive, and as older
  blocks are merged in from the cache.
- **Fixtures:** input and expected hidden timestamps are generated with the
  reference script from real data and committed under `test/fixtures/`.

## Left to the builder

- Package versions (`path_provider` latest stable), file and class names.
- How the filtered view tracks changes (a revision counter on the repository
  or a callback) and the exact tail length recomputed (at least 2 hours plus
  the newest reading's window).
- Whether to store the cache from inside `TemperatureRepositoryImpl` or a
  wrapper around its fetcher.
- How the web IndexedDB calls are wrapped, as long as no extra database
  package comes in.
