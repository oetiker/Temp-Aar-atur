import 'package:flutter/foundation.dart';

import 'block_codec.dart';
import 'data_filter.dart';
import 'temperature_repository.dart';
import 'temperature_repository_impl.dart';
import '../models/data_loading_level.dart';

class TemperatureService {
  final TemperatureRepository _repository;
  static int _lastLoggedCount = 0;

  TemperatureService({TemperatureRepository? repository})
    : _repository = repository ?? TemperatureRepositoryImpl();

  static const String waterKey = 'waterTempFaehrweg';
  static const String airKey = 'airTempFaehrweg';

  /// How old the newest good reading may be to still count as current.
  static const Duration currentMaxAge = Duration(minutes: 60);

  final DataFilter _filter = DataFilter();
  int _seenRevision = 0;
  SeriesMap _filtered = {};

  /// The repository's data without the readings the filter hides. Water and
  /// air are filtered, other series pass through. Rebuilt only after the
  /// repository's revision changed.
  SeriesMap get data {
    final revision = _repository.revision;
    if (revision != _seenRevision) {
      final raw = _repository.data;
      final water = raw[waterKey] ?? const <Map<String, dynamic>>[];
      final air = raw[airKey] ?? const <Map<String, dynamic>>[];
      _filter.update(water, air, _repository.changesSince(_seenRevision));
      final hidden = _filter.hidden;
      _filtered = {
        for (final entry in raw.entries)
          entry.key: entry.key == waterKey
              ? _without(entry.value, hidden.water)
              : entry.key == airKey
              ? _without(entry.value, hidden.air)
              : entry.value,
      };
      _seenRevision = revision;
      final totalPoints = _filtered.values.fold<int>(
        0,
        (sum, list) => sum + list.length,
      );
      // Only log when data count changes significantly to avoid spam
      if ((totalPoints - _lastLoggedCount).abs() > 100) {
        debugPrint(
          '[TemperatureService] Data rebuilt: $totalPoints total points across ${_filtered.keys.length} sensors',
        );
        _lastLoggedCount = totalPoints;
      }
    }
    return _filtered;
  }

  static List<Map<String, dynamic>> _without(
    List<Map<String, dynamic>> rows,
    Set<int> hidden,
  ) {
    if (hidden.isEmpty) return rows;
    return [
      for (final r in rows)
        if (!hidden.contains((r['t'] as DateTime).microsecondsSinceEpoch)) r,
    ];
  }

  /// The newest unhidden reading of [key]: [lastGood] is its time (null if
  /// there is none), [value] its value if it is at most [currentMaxAge] old
  /// at [now], else null.
  ({double? value, DateTime? lastGood}) current(String key, DateTime now) {
    final rows = data[key];
    if (rows == null || rows.isEmpty) return (value: null, lastGood: null);
    final last = rows.last;
    final lastGood = last['t'] as DateTime;
    final fresh = now.difference(lastGood) <= currentMaxAge;
    return (value: fresh ? last['v'] as double : null, lastGood: lastGood);
  }

  bool get isOffline => _repository.isOffline;

  /// Load latest temperature readings for display on current tab.
  /// Implements 10-second minimum interval to prevent excessive API calls during rapid screen transitions.
  Future<bool> update({int maxRetries = 3}) async {
    try {
      await _repository.updateLatestData(maxRetries: maxRetries);
      return true;
    } catch (e) {
      // For backward compatibility, catch exceptions and return false
      return false;
    }
  }

  /// Load temperature data for chart display with intelligent buffering.
  /// Buffer prevents gaps during pan/zoom gestures by pre-loading adjacent time periods.
  Future<bool> load(
    DateTime start,
    DateTime end, {
    Duration? buffer,
    int maxRetries = 3,
  }) async {
    try {
      final requestedRange = DataRange(start: start, end: end);
      final rangeWithBuffer = buffer != null
          ? requestedRange.withBuffer(buffer)
          : requestedRange;

      await _repository.loadDataForRange(
        rangeWithBuffer,
        maxRetries: maxRetries,
      );
      return true;
    } catch (e) {
      // For backward compatibility, catch exceptions and return false
      return false;
    }
  }
}
