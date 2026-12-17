import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'temperature_repository.dart';
import 'block_cache.dart';
import 'block_codec.dart';
import 'block_loader.dart';
import 'block_store.dart';
import 'block_store_factory.dart';
import 'raw_readings.dart';
import '../models/data_loading_level.dart';
import '../../../core/exceptions/temperature_exceptions.dart';

class TemperatureRepositoryImpl implements TemperatureRepository {
  static DateTime Function() _clock = DateTime.now;
  static Duration Function(int attempt) _retryDelay =
      (attempt) => Duration(seconds: (attempt + 1) * 2);
  static RawReadings _readings = RawReadings();
  // Completed weeks are kept on the device; the rest comes from the network.
  static BlockCache _cache = _newCache(createBlockStore());
  // Fixed 7-day blocks, fetched at most once each and up to 4 in parallel.
  static BlockLoader _blocks = _newLoader();

  static BlockCache _newCache(BlockStore store) => BlockCache(
        store: store,
        network: (start, end) => _fetchWithStartEndParameters(
          (start.millisecondsSinceEpoch / 1000).floor(),
          (end.millisecondsSinceEpoch / 1000).floor(),
        ),
        merge: _mergeBatch,
        clock: () => _clock(),
      );

  static BlockLoader _newLoader() =>
      BlockLoader(fetch: _cache.fetch, clock: () => _clock());

  /// Resets the state shared by all instances, with a [store], [clock] and
  /// retry delay of the test's choosing. Not used by the app.
  @visibleForTesting
  static void resetForTesting({
    required BlockStore store,
    required DateTime Function() clock,
    Duration retryDelay = Duration.zero,
  }) {
    _clock = clock;
    _retryDelay = (_) => retryDelay;
    _readings = RawReadings();
    _cache = _newCache(store);
    _blocks = _newLoader();
    _isOffline = false;
    _onDataUpdated = null;
    _lastLatestCall = _currentBlockStart();
  }

  static int _currentBlockStart() =>
      BlockLoader.blockStartOf(BlockLoader.blockIndexOf(_clock()))
          .millisecondsSinceEpoch ~/
      1000;

  static Function()? _onDataUpdated; // Callback for when data is updated
  
  @override
  Map<String, List<Map<String, dynamic>>> get data => _readings.data;

  @override
  int get revision => _readings.revision;

  @override
  List<DataRange> changesSince(int revision) => _readings.changesSince(revision);
  
  // Shared like the data and the block loader.
  static bool _isOffline = false;
  
  @override
  bool get isOffline => _isOffline;
  
  // `last=` covers only the current week; the weeks before come from the
  // block loader (see [updateLatestData]).
  static int _lastLatestCall = _currentBlockStart();
  
  @override
  Future<bool> updateLatestData({int maxRetries = 3}) async {
    int now = (_clock().millisecondsSinceEpoch / 1000).floor();
    int interval = now - _lastLatestCall;
    if (interval < 10) {
      return true;
    }

    // Until it has succeeded once, every call also makes sure the week before
    // the current one is there. The loader de-duplicates loaded and pending
    // blocks, so asking again is cheap. Its failure does not change the result.
    final results = await Future.wait([
      _fetchWithLastParameter(interval, maxRetries: maxRetries),
      _ensurePreviousWeek(),
    ]);
    return results.first;
  }

  static Future<bool> _ensurePreviousWeek() {
    final current = BlockLoader.blockIndexOf(_clock());
    return _blocks.ensure(
      BlockLoader.blockStartOf(current - 1),
      BlockLoader.blockStartOf(current),
    );
  }
  
  @override
  Future<bool> loadDataForRange(DataRange range, {int maxRetries = 3}) {
    return _blocks.ensure(range.start, range.end);
  }
  
  Future<bool> _fetchWithLastParameter(int intervalSeconds, {int maxRetries = 3}) async {
    int now = (_clock().millisecondsSinceEpoch / 1000).floor();

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        debugPrint('[TemperatureRepositoryImpl] Fetching latest data (interval: $intervalSeconds s, attempt: $attempt)');
        final response = await http.get(
          Uri.parse(
              'https://temperaare.ch/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg,batFaehrweg?last=${intervalSeconds}s'),
          headers: {
            HttpHeaders.acceptHeader: 'application/json',
            HttpHeaders.authorizationHeader: 'as8jkhaksdlfhahjsfdf'
          },
        ).timeout(const Duration(seconds: 100));

        debugPrint('[TemperatureRepositoryImpl] Response status: ${response.statusCode}');
        if (response.statusCode != 200 && response.statusCode != 204) {
          debugPrint('[TemperatureRepositoryImpl] Response body: ${response.body}');
        }

      switch (response.statusCode) {
        case 200:
          try {
            _mergeBatch(parseResponse(json.decode(response.body)));
            _isOffline = false;
            _lastLatestCall = now;
            return true;
          } catch (e, stack) {
            debugPrint('[TemperatureRepositoryImpl] Exception while merging latest data: $e\n$stack');
            rethrow;
          }
        case 204: // no content
          _lastLatestCall = now;
          _isOffline = false;
          return true;
        case 401:
          throw TemperatureAuthException();
        case 404:
          throw TemperatureNotFoundException();
        default:
          throw TemperatureApiException(
              'Unexpected status: ${response.statusCode}');
      }
      } catch (e) {
        debugPrint('[TemperatureRepositoryImpl] Exception during fetch: $e');
        if (attempt == maxRetries - 1) {
          _isOffline = true;
          return false;
        }
        await Future.delayed(_retryDelay(attempt));
      }
    }

    _isOffline = true;
    return false;
  }
  
  /// Fetches one block; null after the retries failed, `{}` for no content.
  static Future<SeriesMap?> _fetchWithStartEndParameters(int startEpoch, int endEpoch, {int maxRetries = 3}) async {
    // Safety check: Never request data from the future
    final nowEpoch = (_clock().millisecondsSinceEpoch / 1000).floor();
    if (endEpoch > nowEpoch) {
      endEpoch = nowEpoch;
    }
    if (startEpoch > nowEpoch) {
      // If start is in future, no valid data range exists
      return null;
    }

    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        debugPrint('[TemperatureRepositoryImpl] Fetching data for range $startEpoch-$endEpoch (attempt: $attempt)');
        final response = await http.get(
          Uri.parse(
              'https://temperaare.ch/REST/v1/fetch/waterTempFaehrweg,airTempFaehrweg,batFaehrweg?range=$startEpoch-$endEpoch'),
          headers: {
            HttpHeaders.acceptHeader: 'application/json',
            HttpHeaders.authorizationHeader: 'as8jkhaksdlfhahjsfdf'
          },
        ).timeout(const Duration(seconds: 10));

        debugPrint('[TemperatureRepositoryImpl] Response status: ${response.statusCode}');
        if (response.statusCode != 200 && response.statusCode != 204) {
          debugPrint('[TemperatureRepositoryImpl] Response body: ${response.body}');
        }

        switch (response.statusCode) {
          case 200:
            final series = parseResponse(json.decode(response.body));
            _isOffline = false;
            return series;
          case 204: // no content
            _isOffline = false;
            return {};
          default:
            debugPrint('[TemperatureRepositoryImpl] Unexpected status code: ${response.statusCode}');
            if (attempt == maxRetries - 1) {
              _isOffline = true;
              return null;
            }
            break;
        }
      } catch (e) {
        debugPrint('[TemperatureRepositoryImpl] Exception during fetch: $e');
        if (attempt == maxRetries - 1) {
          _isOffline = true;
          return null;
        }
        await Future.delayed(_retryDelay(attempt));
      }
    }

    _isOffline = true;
    return null;
  }
  
  /// Plausible value ranges (inclusive) per series. Readings outside are sensor
  /// faults (e.g. 38.5 °C water in Dec 2026) and are dropped on arrival.
  static const Map<String, (double, double)> plausibleRanges = {
    'airTempFaehrweg': (-20.0, 50.0),
    'waterTempFaehrweg': (-10.0, 30.0),
  };

  /// Whether [value] is a believable reading for the series [key]. Series
  /// without a range (e.g. the battery voltage) accept everything.
  static bool isPlausibleReading(String key, double value) {
    final range = plausibleRanges[key];
    if (range == null) return true;
    return value >= range.$1 && value <= range.$2;
  }

  /// Parses a server response into readings, sorted by time per series.
  /// Nothing is filtered: every row the server sent is kept.
  static SeriesMap parseResponse(Map<String, dynamic> json) {
    final series = <String, List<Map<String, dynamic>>>{};
    for (final entry in json.entries) {
      final points = <Map<String, dynamic>>[
        for (final List<dynamic> row in entry.value)
          {'t': DateTime.parse(row[0]), 'v': double.parse(row[1])},
      ];
      // The server returns rows in time order; sort only if it ever does not.
      for (var i = 1; i < points.length; i++) {
        if ((points[i]['t'] as DateTime).isBefore(points[i - 1]['t'] as DateTime)) {
          points.sort((a, b) => (a['t'] as DateTime).compareTo(b['t'] as DateTime));
          break;
        }
      }
      series[entry.key] = points;
    }
    return series;
  }

  /// The one merge path for `last=` data and blocks (from the network or the
  /// store): records the change and tells the listener.
  static void _mergeBatch(SeriesMap batch) {
    if (_readings.merge(batch) && _onDataUpdated != null) {
      debugPrint('[TemperatureRepositoryImpl] Notifying data updated callback');
      _onDataUpdated!();
    }
  }

  /// Set callback to be notified when data is updated
  static void setDataUpdatedCallback(Function() callback) {
    _onDataUpdated = callback;
  }

  /// Clear the data updated callback
  static void clearDataUpdatedCallback() {
    _onDataUpdated = null;
  }
}
